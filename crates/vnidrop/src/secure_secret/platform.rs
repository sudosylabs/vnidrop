use std::{
    collections::HashMap,
    fs::{File, OpenOptions},
    path::{Path, PathBuf},
    sync::{Arc, Mutex},
};

#[cfg(windows)]
use std::fs::TryLockError;
#[cfg(unix)]
use std::io;

#[cfg(any(target_os = "android", target_os = "windows", target_os = "linux"))]
use super::map_store_error;
use super::{
    SecretHandle, SecretMaterial, SecureSecretStore, SecureSecretStoreError, HANDLE_NAMESPACE,
    HANDLE_VERSION,
};
use crate::error::VnidropError;

#[cfg(any(test, all(feature = "integration-test-store", debug_assertions)))]
static TEST_STORES: std::sync::OnceLock<
    std::sync::Mutex<std::collections::HashMap<std::path::PathBuf, Arc<dyn SecureSecretStore>>>,
> = std::sync::OnceLock::new();

#[cfg(any(test, all(feature = "integration-test-store", debug_assertions)))]
pub(crate) fn install_platform_secret_store_for_test(
    app_data_dir: &Path,
    store: Arc<dyn SecureSecretStore>,
) {
    TEST_STORES
        .get_or_init(Default::default)
        .lock()
        .expect("test stores")
        .entry(app_data_dir.to_path_buf())
        .or_insert_with(|| scope_store(app_data_dir, store));
}

#[cfg(any(test, all(feature = "integration-test-store", debug_assertions)))]
fn platform_secret_store_for_test(app_data_dir: &Path) -> Option<Arc<dyn SecureSecretStore>> {
    TEST_STORES
        .get_or_init(Default::default)
        .lock()
        .expect("test stores")
        .get(app_data_dir)
        .cloned()
}

/// Physical names are `vnidrop/v1/scope-<profile>/...`. `<profile>` began as a
/// hash of the profile path, but iOS moves an app's data container on every
/// reinstall and update, so the chosen value is kept in the profile itself.
struct ScopedSecretStore {
    inner: Arc<dyn SecureSecretStore>,
    scope_file: PathBuf,
    profile: Mutex<String>,
}

const SCOPE_FILE_NAME: &str = "protected-secrets.scope";

pub(crate) struct ProfileLock {
    _file: File,
}

pub(crate) fn lock_profile(app_data_dir: &Path) -> Result<ProfileLock, VnidropError> {
    let file = OpenOptions::new()
        .create(true)
        .truncate(false)
        .read(true)
        .write(true)
        .open(app_data_dir.join("protected-secrets.lock"))
        .map_err(VnidropError::filesystem)?;
    lock_exclusive_nonblocking(&file)?;
    Ok(ProfileLock { _file: file })
}

/// Acquire an exclusive advisory lock without blocking.
///
/// Prefer `libc::flock` on Unix: Rust's `File::try_lock` still returns
/// `ErrorKind::Unsupported` on Android even though the kernel supports flock.
fn lock_exclusive_nonblocking(file: &File) -> Result<(), VnidropError> {
    #[cfg(unix)]
    {
        use std::os::fd::AsRawFd;
        let rc = unsafe { libc::flock(file.as_raw_fd(), libc::LOCK_EX | libc::LOCK_NB) };
        if rc == 0 {
            return Ok(());
        }
        let err = io::Error::last_os_error();
        Err(match err.kind() {
            io::ErrorKind::WouldBlock => VnidropError::SecureStorageUnavailable {
                reason: "another protected core is already using this profile".to_string(),
            },
            _ => VnidropError::filesystem(err),
        })
    }
    #[cfg(windows)]
    {
        match file.try_lock() {
            Ok(()) => Ok(()),
            Err(TryLockError::WouldBlock) => Err(VnidropError::SecureStorageUnavailable {
                reason: "another protected core is already using this profile".to_string(),
            }),
            Err(TryLockError::Error(err)) => Err(VnidropError::filesystem(err)),
        }
    }
    #[cfg(not(any(unix, windows)))]
    {
        let _ = file;
        Err(VnidropError::SecureStorageUnavailable {
            reason: "profile locking is unsupported on this platform".to_string(),
        })
    }
}

/// Opens the profile marker without locking so in-process restart tests can
/// reopen the same directory after dropping the previous core.
#[cfg(test)]
pub(crate) fn unlocked_profile_for_test(app_data_dir: &Path) -> Result<ProfileLock, VnidropError> {
    let file = OpenOptions::new()
        .create(true)
        .truncate(false)
        .read(true)
        .write(true)
        .open(app_data_dir.join("protected-secrets.lock"))
        .map_err(VnidropError::filesystem)?;
    Ok(ProfileLock { _file: file })
}

impl ScopedSecretStore {
    fn new(app_data_dir: &Path, inner: Arc<dyn SecureSecretStore>) -> Self {
        let scope_file = app_data_dir.join(SCOPE_FILE_NAME);
        let profile = std::fs::read_to_string(&scope_file)
            .ok()
            .map(|value| value.trim().to_string())
            .filter(|value| is_profile_id(value))
            .unwrap_or_else(|| {
                blake3::hash(app_data_dir.to_string_lossy().as_bytes())
                    .to_hex()
                    .to_string()
            });
        Self {
            inner,
            scope_file,
            profile: Mutex::new(profile),
        }
    }

    fn logical_prefix() -> String {
        format!("{HANDLE_NAMESPACE}/{HANDLE_VERSION}/")
    }

    fn physical_prefix_for(profile: &str) -> String {
        format!("{HANDLE_NAMESPACE}/{HANDLE_VERSION}/scope-{profile}/")
    }

    fn physical_prefix(&self) -> String {
        Self::physical_prefix_for(&self.profile.lock().expect("scope profile"))
    }

    fn physical_handle(
        &self,
        handle: &SecretHandle,
    ) -> Result<SecretHandle, SecureSecretStoreError> {
        let suffix = handle
            .as_str()
            .strip_prefix(&Self::logical_prefix())
            .ok_or(SecureSecretStoreError::Corrupted)?;
        Ok(SecretHandle(format!("{}{suffix}", self.physical_prefix())))
    }

    fn persist_profile(&self, profile: &str) -> Result<(), SecureSecretStoreError> {
        let scope_file = &self.scope_file;
        if std::fs::read_to_string(scope_file).is_ok_and(|value| value.trim() == profile) {
            return Ok(());
        }
        let staging = scope_file.with_extension("scope.tmp");
        std::fs::write(&staging, profile)
            .and_then(|()| std::fs::rename(&staging, scope_file))
            .map_err(|_| SecureSecretStoreError::Unavailable)
    }
}

fn is_profile_id(value: &str) -> bool {
    value.len() == 64 && value.bytes().all(|byte| byte.is_ascii_hexdigit())
}

/// Splits `vnidrop/v1/scope-<profile>/<rest>` into `<profile>` and the logical
/// handle `vnidrop/v1/<rest>`.
fn split_physical(handle: &SecretHandle) -> Option<(&str, SecretHandle)> {
    let rest = handle
        .as_str()
        .strip_prefix(&ScopedSecretStore::logical_prefix())?
        .strip_prefix("scope-")?;
    let (profile, suffix) = rest.split_once('/')?;
    is_profile_id(profile).then(|| {
        (
            profile,
            SecretHandle(format!("{}{suffix}", ScopedSecretStore::logical_prefix())),
        )
    })
}

impl SecureSecretStore for ScopedSecretStore {
    fn put(
        &self,
        handle: &SecretHandle,
        material: SecretMaterial,
    ) -> Result<(), SecureSecretStoreError> {
        self.inner.put(&self.physical_handle(handle)?, material)
    }

    fn get(&self, handle: &SecretHandle) -> Result<SecretMaterial, SecureSecretStoreError> {
        self.inner.get(&self.physical_handle(handle)?)
    }

    fn delete(&self, handle: &SecretHandle) -> Result<(), SecureSecretStoreError> {
        self.inner.delete(&self.physical_handle(handle)?)
    }

    fn list_handles(&self) -> Result<Vec<SecretHandle>, SecureSecretStoreError> {
        let current = self.profile.lock().expect("scope profile").clone();
        Ok(self
            .inner
            .list_handles()?
            .iter()
            .filter_map(split_physical)
            .filter(|(profile, _)| *profile == current)
            .map(|(_, logical)| logical)
            .collect())
    }

    fn recover_scope(&self, known: &[SecretHandle]) -> Result<(), SecureSecretStoreError> {
        let current = self.profile.lock().expect("scope profile").clone();
        if known.is_empty() {
            return self.persist_profile(&current);
        }
        let mut matches: HashMap<String, usize> = HashMap::new();
        for handle in self.inner.list_handles()? {
            if let Some((profile, logical)) = split_physical(&handle) {
                if known.contains(&logical) {
                    *matches.entry(profile.to_string()).or_default() += 1;
                }
            }
        }
        // Handles carry random UUIDs, so they only appear under another scope
        // when this profile's folder moved. Stay put when the current scope
        // still has any of them or when two old scopes would compete.
        let adopted = if matches.contains_key(&current) {
            current
        } else {
            let best = matches.values().copied().max().unwrap_or(0);
            let mut leaders = matches
                .into_iter()
                .filter(|(_, count)| *count == best && best > 0)
                .map(|(profile, _)| profile);
            match (leaders.next(), leaders.next()) {
                (Some(profile), None) => profile,
                _ => current,
            }
        };
        self.persist_profile(&adopted)?;
        *self.profile.lock().expect("scope profile") = adopted;
        Ok(())
    }
}

pub(crate) fn scope_store(
    app_data_dir: &Path,
    store: Arc<dyn SecureSecretStore>,
) -> Arc<dyn SecureSecretStore> {
    Arc::new(ScopedSecretStore::new(app_data_dir, store))
}

#[cfg(any(target_os = "macos", target_os = "ios"))]
pub(crate) fn platform_secret_store(
    app_data_dir: &Path,
) -> Result<Arc<dyn SecureSecretStore>, VnidropError> {
    #[cfg(any(test, all(feature = "integration-test-store", debug_assertions)))]
    if let Some(store) = platform_secret_store_for_test(app_data_dir) {
        return Ok(store);
    }
    Ok(scope_store(
        app_data_dir,
        Arc::new(super::apple::AppleKeychainSecretStore::new()),
    ))
}

#[cfg(target_os = "android")]
pub(crate) fn platform_secret_store(
    app_data_dir: &Path,
) -> Result<Arc<dyn SecureSecretStore>, VnidropError> {
    #[cfg(any(test, all(feature = "integration-test-store", debug_assertions)))]
    if let Some(store) = platform_secret_store_for_test(app_data_dir) {
        return Ok(store);
    }
    super::android::native::create_store_from_android_runtime()
        .map(|store| scope_store(app_data_dir, store))
        .map_err(map_store_error)
}

#[cfg(target_os = "windows")]
pub(crate) fn platform_secret_store(
    app_data_dir: &Path,
) -> Result<Arc<dyn SecureSecretStore>, VnidropError> {
    #[cfg(any(test, all(feature = "integration-test-store", debug_assertions)))]
    if let Some(store) = platform_secret_store_for_test(app_data_dir) {
        return Ok(store);
    }
    super::windows::WindowsDpapiSecretStore::new(app_data_dir.join("protected-secrets-v1"))
        .map(|store| scope_store(app_data_dir, Arc::new(store)))
        .map_err(map_store_error)
}

#[cfg(target_os = "linux")]
pub(crate) fn platform_secret_store(
    app_data_dir: &Path,
) -> Result<Arc<dyn SecureSecretStore>, VnidropError> {
    #[cfg(any(test, all(feature = "integration-test-store", debug_assertions)))]
    if let Some(store) = platform_secret_store_for_test(app_data_dir) {
        return Ok(store);
    }
    super::linux::LinuxSecretServiceStore::connect()
        .map(|store| scope_store(app_data_dir, Arc::new(store)))
        .map_err(map_store_error)
}
