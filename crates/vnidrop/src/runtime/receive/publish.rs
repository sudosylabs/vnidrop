use super::*;

#[derive(Clone, Copy)]
struct ReceivedTransfer<'a> {
    protocol_id: u64,
    origin: ReceiveOrigin<'a>,
}

#[derive(Clone, Copy)]
enum ReceiveOrigin<'a> {
    Invitation {
        local_id: &'a str,
    },
    Targeted {
        id: &'a str,
        sink_destination: Option<&'a str>,
    },
}

impl<'a> ReceiveOrigin<'a> {
    fn targeted_sink(self) -> Option<(&'a str, &'a str)> {
        match self {
            Self::Targeted {
                id,
                sink_destination: Some(key),
            } => Some((id, key)),
            Self::Targeted {
                sink_destination: None,
                ..
            }
            | Self::Invitation { .. } => None,
        }
    }
}

#[derive(Clone, Copy)]
struct ExportFile<'a> {
    relative_path: &'a str,
    hash: Hash,
    expected_size: u64,
}

struct OutputSinkFile<'a> {
    sink: &'a dyn ReceiveOutputSink,
    relative_path: String,
    terminal: bool,
}

impl<'a> OutputSinkFile<'a> {
    fn start(sink: &'a dyn ReceiveOutputSink, relative_path: String) -> Result<Self> {
        sink.start_file(relative_path.clone())
            .map_err(anyhow::Error::new)?;
        Ok(Self {
            sink,
            relative_path,
            terminal: false,
        })
    }

    fn write(&self, bytes: Vec<u8>) -> Result<()> {
        self.sink
            .write_chunk(self.relative_path.clone(), bytes)
            .map_err(anyhow::Error::new)
    }

    fn finish(mut self) -> Result<()> {
        // finish_file is terminal even when the foreign implementation reports
        // an error; implementations must release their open resource before
        // returning so Rust never invokes two terminal callbacks.
        self.terminal = true;
        self.sink
            .finish_file(self.relative_path.clone())
            .map_err(anyhow::Error::new)
    }
}

impl Drop for OutputSinkFile<'_> {
    fn drop(&mut self) {
        if !self.terminal {
            self.terminal = true;
            if let Err(error) = self.sink.abort_file(
                self.relative_path.clone(),
                "transfer interrupted before file completion".to_string(),
            ) {
                tracing::warn!(
                    %error,
                    relative_path = %self.relative_path,
                    "failed to abort receive output sink file"
                );
            }
        }
    }
}

struct OutputSinkFileV2<'a> {
    sink: &'a dyn ReceiveOutputSinkV2,
    relative_path: String,
    terminal: bool,
    writer: Option<std::fs::File>,
}

impl<'a> OutputSinkFileV2<'a> {
    fn start(sink: &'a dyn ReceiveOutputSinkV2, relative_path: String) -> Result<Self> {
        sink.start_file(relative_path.clone())
            .map_err(anyhow::Error::new)?;
        let mut output = Self {
            sink,
            relative_path,
            terminal: false,
            writer: None,
        };
        if let Some(fd) = sink.writable_file_descriptor(output.relative_path.clone())? {
            output.writer =
                Some(duplicate_output_descriptor(fd).map_err(VnidropError::filesystem)?);
        }
        Ok(output)
    }

    fn write(&mut self, bytes: Vec<u8>) -> Result<()> {
        use std::io::Write;
        if let Some(writer) = &mut self.writer {
            writer.write_all(&bytes).map_err(VnidropError::filesystem)?;
            Ok(())
        } else {
            self.sink
                .write_chunk(self.relative_path.clone(), bytes)
                .map_err(anyhow::Error::new)
        }
    }

    fn finish(mut self) -> Result<crate::api::PublishedOutput> {
        if let Some(writer) = self.writer.take() {
            if writer
                .metadata()
                .map_err(VnidropError::filesystem)?
                .is_file()
            {
                writer.sync_all().map_err(VnidropError::filesystem)?;
            }
        }
        self.terminal = true;
        self.sink
            .finish_file(self.relative_path.clone())
            .map_err(anyhow::Error::new)
    }
}

impl Drop for OutputSinkFileV2<'_> {
    fn drop(&mut self) {
        if !self.terminal {
            drop(self.writer.take());
            self.terminal = true;
            if let Err(error) = self.sink.abort_file(
                self.relative_path.clone(),
                "transfer interrupted before file completion".to_string(),
            ) {
                tracing::warn!(%error, relative_path = %self.relative_path, "failed to abort receive output sink file");
            }
        }
    }
}

#[cfg(unix)]
fn duplicate_output_descriptor(fd: i32) -> io::Result<std::fs::File> {
    use std::os::fd::{FromRawFd, OwnedFd};

    // The foreign sink retains this descriptor through the terminal callback.
    let duplicated = unsafe { libc::fcntl(fd, libc::F_DUPFD_CLOEXEC, 0) };
    if duplicated < 0 {
        return Err(io::Error::last_os_error());
    }
    Ok(std::fs::File::from(unsafe {
        OwnedFd::from_raw_fd(duplicated)
    }))
}

#[cfg(not(unix))]
fn duplicate_output_descriptor(_fd: i32) -> io::Result<std::fs::File> {
    Err(io::ErrorKind::Unsupported.into())
}

impl CoreInner {
    pub(in crate::runtime) async fn export_collection(
        &self,
        transfer_id: u64,
        file_sizes: &[u64],
        target: ReceiveTarget,
        collection: Collection,
    ) -> Result<()> {
        let transfer_local_id = self
            .repository
            .transfer_local_id(transfer_id)
            .await
            .map_err(VnidropError::repository)?;
        let received_transfer = ReceivedTransfer {
            protocol_id: transfer_id,
            origin: ReceiveOrigin::Invitation {
                local_id: &transfer_local_id,
            },
        };
        self.export_received_collection(received_transfer, file_sizes, target, collection)
            .await
    }

    pub(in crate::runtime) async fn export_targeted_collection(
        &self,
        targeted_id: &str,
        transfer_id: u64,
        file_sizes: &[u64],
        target: ReceiveTarget,
        collection: Collection,
    ) -> Result<()> {
        let destination = match &target {
            ReceiveTarget::OutputSinkV2(_, Some(verifier)) => Some(verifier.destination_key()),
            _ => None,
        };
        if destination
            .as_ref()
            .is_some_and(|key| key.is_empty() || key.len() as u64 > self.limits.max_path_bytes)
        {
            return Err(VnidropError::invalid_input(anyhow::anyhow!(
                "invalid output destination key"
            ))
            .into());
        }
        let transfer = ReceivedTransfer {
            protocol_id: transfer_id,
            origin: ReceiveOrigin::Targeted {
                id: targeted_id,
                sink_destination: destination.as_deref(),
            },
        };
        self.export_received_collection(transfer, file_sizes, target, collection)
            .await
    }

    async fn export_received_collection(
        &self,
        received_transfer: ReceivedTransfer<'_>,
        file_sizes: &[u64],
        target: ReceiveTarget,
        collection: Collection,
    ) -> Result<()> {
        anyhow::ensure!(
            collection.len() == file_sizes.len(),
            "collection file count differs from its size list"
        );
        // Invitation names were checked before the payload fetch.
        if let (ReceiveOrigin::Targeted { .. }, ReceiveTarget::Directory(directory)) =
            (received_transfer.origin, &target)
        {
            for (name, _) in collection.iter() {
                safe_output_path(directory, name).map_err(VnidropError::filesystem)?;
            }
        }
        let total_files = file_sizes.len() as u64;
        for (i, ((name, hash), &expected_size)) in collection.iter().zip(file_sizes).enumerate() {
            let file = ExportFile {
                relative_path: name.as_ref(),
                hash: *hash,
                expected_size,
            };
            match &target {
                ReceiveTarget::Directory(output_dir) => {
                    self.export_blob_to_directory(
                        received_transfer,
                        total_files,
                        i as u64,
                        output_dir,
                        file,
                    )
                    .await?;
                }
                ReceiveTarget::OutputSink(output_sink) => {
                    self.export_blob_to_sink(
                        received_transfer.protocol_id,
                        total_files,
                        i as u64,
                        output_sink.as_ref(),
                        file,
                    )
                    .await?;
                }
                ReceiveTarget::OutputSinkV2(output_sink, verifier) => {
                    if let Some(verifier) = verifier {
                        if self
                            .verify_sink_output(received_transfer, file, verifier.clone())
                            .await?
                        {
                            continue;
                        }
                    }
                    self.export_blob_to_sink_v2(
                        received_transfer,
                        total_files,
                        i as u64,
                        (output_sink.as_ref(), verifier.as_deref()),
                        file,
                    )
                    .await?;
                }
            }
        }
        Ok(())
    }

    async fn verify_sink_output(
        &self,
        transfer: ReceivedTransfer<'_>,
        file: ExportFile<'_>,
        verifier: Arc<dyn TargetedOutputVerifier>,
    ) -> Result<bool> {
        let relative_path = validated_relative_string(file.relative_path)?;
        // An invitation can only reuse a recorded publication. Never adopt an
        // unrelated same-name file, even if it happens to contain identical data.
        let checkpoint = match transfer.origin {
            ReceiveOrigin::Invitation { local_id } => self
                .repository
                .published_document(local_id, &relative_path)
                .await
                .map_err(VnidropError::repository)?
                .map(|locator| (locator, true)),
            ReceiveOrigin::Targeted {
                id,
                sink_destination: Some(destination),
            } => {
                self.targeted_transfers
                    .sink_output_checkpoint(id, &relative_path, destination)
                    .await?
            }
            ReceiveOrigin::Targeted {
                sink_destination: None,
                ..
            } => None,
        };
        let Some((locator, published)) = checkpoint else {
            return Ok(false);
        };
        let timeout = self.connection_timeout();
        let ExportFile {
            hash,
            expected_size,
            ..
        } = file;
        tokio::task::spawn_blocking(move || {
            let Some(descriptor) =
                verifier.open_published_output(relative_path, locator, published)?
            else {
                return Ok(false);
            };
            Ok(crate::filesystem::verify_owned_descriptor(
                descriptor,
                hash,
                expected_size,
                timeout,
            )?)
        })
        .await?
    }

    async fn export_blob_to_directory(
        &self,
        transfer: ReceivedTransfer<'_>,
        total_files: u64,
        current_file_index: u64,
        output_dir: &Path,
        file: ExportFile<'_>,
    ) -> Result<()> {
        let ExportFile {
            relative_path,
            hash,
            expected_size,
        } = file;
        if relative_path.len() as u64 > self.limits.max_path_bytes {
            anyhow::bail!(
                "output path exceeds {} bytes: {relative_path}",
                self.limits.max_path_bytes
            );
        }
        let path = std::path::absolute(safe_output_path(output_dir, relative_path)?)
            .map_err(VnidropError::filesystem)?;
        let locator = path.to_string_lossy().into_owned();
        let previous = match transfer.origin {
            ReceiveOrigin::Targeted { id, .. } => {
                self.targeted_transfers
                    .receive_output_identity(id, &locator)
                    .await?
            }
            ReceiveOrigin::Invitation { local_id } => {
                self.repository.output_identity(local_id, &locator).await?
            }
        };
        if let Some(identity) = previous {
            let published =
                tokio::task::spawn_blocking(move || find_published_output(&path, &identity, hash))
                    .await
                    .map_err(VnidropError::internal)?
                    .map_err(VnidropError::filesystem)?;
            if let Some(published) = published {
                let published = published.to_string_lossy().into_owned();
                return self
                    .record_path_artifact(transfer, relative_path, &published, expected_size)
                    .await;
            }
        }
        let (pending_file, writer) =
            AtomicOutputFile::create_tracked(output_dir, relative_path, Some(&self.app_data_dir))
                .map_err(VnidropError::filesystem)?;
        let (tx, rx) = async_channel::bounded::<Bytes>(2);
        let writer_task = std::thread::spawn(move || write_stream_to_blocking_writer(writer, rx));
        let stream = self.store.export_ranges(hash, 0..u64::MAX).stream();
        let mut export = BufferedExport::new(stream, relative_path, expected_size);
        let stream_result: Result<_> = async {
            while let Some(chunk) = export.next_chunk().await? {
                tx.send(Bytes::from(chunk))
                    .await
                    .map_err(|_| anyhow::anyhow!("export writer closed for {relative_path}"))?;
                export.report_progress(self, transfer.protocol_id, total_files, current_file_index);
            }
            export.finish()
        }
        .await;
        // Closing the channel flushes the writer. Join it even after a send
        // fails so the filesystem error survives the closed-channel symptom.
        drop(tx);
        let writer = wait_for_writer(writer_task)
            .await
            .map_err(VnidropError::internal)?
            .map_err(VnidropError::filesystem)?;
        let exported_size = stream_result?;
        let identity = tokio::task::spawn_blocking(move || {
            writer.sync_all()?;
            output_file_identity(&writer)
        })
        .await
        .map_err(VnidropError::internal)?
        .map_err(VnidropError::filesystem)?;
        // Publication preserves the staged file identity across a crash.
        match transfer.origin {
            ReceiveOrigin::Targeted { id, .. } => {
                self.targeted_transfers
                    .record_receive_output(id, &locator, &identity)
                    .await?
            }
            ReceiveOrigin::Invitation { local_id } => {
                self.repository
                    .checkpoint_output(local_id, &locator, &identity)
                    .await?
            }
        }
        let published_locator = match pending_file.commit().map_err(VnidropError::filesystem) {
            Ok(published) => published.to_string_lossy().into_owned(),
            Err(error) => {
                if matches!(error, VnidropError::DestinationExists { .. }) {
                    match transfer.origin {
                        ReceiveOrigin::Targeted { id, .. } => {
                            self.targeted_transfers
                                .forget_receive_output(id, &locator)
                                .await?
                        }
                        ReceiveOrigin::Invitation { local_id } => {
                            self.repository.forget_output(local_id, &locator).await?
                        }
                    }
                }
                return Err(error.into());
            }
        };
        self.record_path_artifact(transfer, relative_path, &published_locator, exported_size)
            .await
    }

    async fn record_path_artifact(
        &self,
        transfer: ReceivedTransfer<'_>,
        relative_path: &str,
        locator: &str,
        exported_size: u64,
    ) -> Result<()> {
        if let ReceiveOrigin::Invitation { local_id } = transfer.origin {
            self.repository
                .record_received_artifact(ReceivedArtifactInsert {
                    transfer_local_id: local_id,
                    protocol_transfer_id: transfer.protocol_id,
                    relative_path,
                    locator_kind: ReceivedLocatorKind::FilesystemPath,
                    locator,
                    logical_size: exported_size,
                })
                .await
                .map_err(VnidropError::repository)?;
        }
        Ok(())
    }

    async fn export_blob_to_sink(
        &self,
        transfer_id: u64,
        total_files: u64,
        current_file_index: u64,
        output_sink: &dyn ReceiveOutputSink,
        file: ExportFile<'_>,
    ) -> Result<()> {
        let ExportFile {
            relative_path,
            hash,
            expected_size,
        } = file;
        if relative_path.len() as u64 > self.limits.max_path_bytes {
            anyhow::bail!(
                "output path exceeds {} bytes: {relative_path}",
                self.limits.max_path_bytes
            );
        }
        let relative_path = validated_relative_string(relative_path)?;
        let output_file = OutputSinkFile::start(output_sink, relative_path.clone())?;
        let stream = self.store.export_ranges(hash, 0..u64::MAX).stream();
        let mut export = BufferedExport::new(stream, &relative_path, expected_size);
        while let Some(chunk) = export.next_chunk().await? {
            output_file.write(chunk)?;
            export.report_progress(self, transfer_id, total_files, current_file_index);
            // The synchronous foreign write may have been the only blocking
            // call in this poll, so yield before publishing or writing again.
            tokio::task::yield_now().await;
        }

        export.finish()?;
        output_file.finish()?;
        Ok(())
    }

    async fn export_blob_to_sink_v2(
        &self,
        transfer: ReceivedTransfer<'_>,
        total_files: u64,
        current_file_index: u64,
        sink: (
            &dyn ReceiveOutputSinkV2,
            Option<&dyn TargetedOutputVerifier>,
        ),
        file: ExportFile<'_>,
    ) -> Result<()> {
        let ExportFile {
            relative_path,
            hash,
            expected_size,
        } = file;
        if relative_path.len() as u64 > self.limits.max_path_bytes {
            anyhow::bail!(
                "output path exceeds {} bytes: {relative_path}",
                self.limits.max_path_bytes
            );
        }
        let relative_path = validated_relative_string(relative_path)?;
        let mut output_file = OutputSinkFileV2::start(sink.0, relative_path.clone())?;
        let stream = self.store.export_ranges(hash, 0..u64::MAX).stream();
        let mut export = BufferedExport::new(stream, &relative_path, expected_size);
        while let Some(chunk) = export.next_chunk().await? {
            output_file.write(chunk)?;
            export.report_progress(self, transfer.protocol_id, total_files, current_file_index);
            tokio::task::yield_now().await;
        }

        let exported_size = export.finish()?;
        let checkpoint = transfer.origin.targeted_sink().zip(sink.1);
        if let Some(((id, destination), verifier)) = checkpoint {
            let locator = verifier.pending_output_locator(relative_path.clone())?;
            self.targeted_transfers
                .record_sink_output(id, &relative_path, destination, &locator, false)
                .await?;
        }
        let published = match output_file.finish() {
            Ok(published) => published,
            Err(error) => {
                if matches!(
                    error.downcast_ref::<VnidropError>(),
                    Some(VnidropError::DestinationExists { .. })
                ) {
                    if let Some(((id, destination), _)) = checkpoint {
                        self.targeted_transfers
                            .forget_sink_output(id, &relative_path, destination)
                            .await?;
                    }
                }
                return Err(error);
            }
        };
        if let Some(((id, destination), _)) = checkpoint {
            self.targeted_transfers
                .record_sink_output(id, &relative_path, destination, &published.locator, true)
                .await?;
        }
        if let ReceiveOrigin::Invitation { local_id } = transfer.origin {
            self.repository
                .record_received_artifact(ReceivedArtifactInsert {
                    transfer_local_id: local_id,
                    protocol_transfer_id: transfer.protocol_id,
                    relative_path: &relative_path,
                    locator_kind: published.locator_kind,
                    locator: &published.locator,
                    logical_size: exported_size,
                })
                .await
                .map_err(VnidropError::repository)?;
        }
        Ok(())
    }
}

#[cfg(all(test, unix))]
mod descriptor_tests {
    use std::os::fd::AsRawFd;

    use super::*;

    struct DescriptorSink {
        file: std::fs::File,
        invalid_descriptor: bool,
        callbacks: Mutex<Vec<&'static str>>,
    }

    impl ReceiveOutputSinkV2 for DescriptorSink {
        fn start_file(&self, _: String) -> Result<(), VnidropError> {
            self.callbacks.lock().unwrap().push("start");
            Ok(())
        }

        fn writable_file_descriptor(&self, _: String) -> Result<Option<i32>, VnidropError> {
            Ok(Some(if self.invalid_descriptor {
                -1
            } else {
                self.file.as_raw_fd()
            }))
        }

        fn write_chunk(&self, _: String, _: Vec<u8>) -> Result<(), VnidropError> {
            panic!("descriptor writes must stay in Rust");
        }

        fn finish_file(&self, _: String) -> Result<crate::api::PublishedOutput, VnidropError> {
            self.callbacks.lock().unwrap().push("finish");
            Ok(crate::api::PublishedOutput {
                locator_kind: ReceivedLocatorKind::AndroidDocument,
                locator: "content://output".into(),
            })
        }

        fn abort_file(&self, _: String, _: String) -> Result<(), VnidropError> {
            self.callbacks.lock().unwrap().push("abort");
            Ok(())
        }
    }

    #[test]
    fn descriptor_sink_streams_in_rust_and_leaves_the_platform_descriptor_open() {
        use std::io::{Read, Seek, SeekFrom};

        let mut sink = DescriptorSink {
            file: tempfile::tempfile().unwrap(),
            invalid_descriptor: false,
            callbacks: Mutex::default(),
        };
        let mut output = OutputSinkFileV2::start(&sink, "received".into()).unwrap();
        output.write(vec![1; 512]).unwrap();
        output.write(vec![2; 513]).unwrap();
        output.finish().unwrap();

        let mut bytes = Vec::new();
        sink.file.seek(SeekFrom::Start(0)).unwrap();
        sink.file.read_to_end(&mut bytes).unwrap();
        assert_eq!(bytes, [vec![1; 512], vec![2; 513]].concat());
        assert_eq!(*sink.callbacks.lock().unwrap(), ["start", "finish"]);
    }

    #[test]
    fn an_unusable_descriptor_aborts_once_after_start() {
        let sink = DescriptorSink {
            file: tempfile::tempfile().unwrap(),
            invalid_descriptor: true,
            callbacks: Mutex::default(),
        };
        assert!(OutputSinkFileV2::start(&sink, "received".into()).is_err());
        assert_eq!(*sink.callbacks.lock().unwrap(), ["start", "abort"]);
    }
}
