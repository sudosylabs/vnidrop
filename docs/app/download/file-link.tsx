import type { ReactNode } from "react";
import { formatBytes, type ReleaseAsset } from "@/lib/release";
import styles from "./file-link.module.css";

export function FileList({ children }: { children: ReactNode }) {
  return <ul className={styles.files}>{children}</ul>;
}

/** `current` is the version the page is about. A file from an older release names its own version and checksums. */
export function FileLink({ asset, label, current }: { asset: ReleaseAsset; label: string; current?: string }) {
  const older = current !== undefined && asset.version !== current;

  return (
    <li>
      <a href={asset.url}>{label}</a>
      <span className={styles.size}>{formatBytes(asset.bytes)}</span>
      <span className={styles.detail}>{asset.name}</span>
      {older ? (
        <span className={styles.detail}>
          Version {asset.version}, <a href={asset.checksumsUrl}>its checksums</a>
        </span>
      ) : null}
    </li>
  );
}

export function StoreLink({ href, children, detail }: { href: string; children: ReactNode; detail?: string }) {
  return (
    <li>
      <a href={href}>{children}</a>
      {detail ? <span className={styles.detail}>{detail}</span> : null}
    </li>
  );
}
