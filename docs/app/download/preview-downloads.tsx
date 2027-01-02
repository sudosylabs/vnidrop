"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import { githubPreviewUrl, loadLatestPreview, type PreviewRelease } from "@/lib/release";
import { FileLink, FileList } from "./file-link";
import styles from "./preview-downloads.module.css";

type PreviewState =
  | { status: "loading" | "unavailable" | "empty" }
  | { status: "ready"; release: PreviewRelease };

export function PreviewDownloads() {
  const [state, setState] = useState<PreviewState>({ status: "loading" });
  const [attempt, setAttempt] = useState(0);

  useEffect(() => {
    const controller = new AbortController();
    let active = true;
    const timeout = window.setTimeout(() => controller.abort(), 10_000);
    loadLatestPreview(controller.signal)
      .then((release) => {
        if (active) setState(release ? { status: "ready", release } : { status: "empty" });
      })
      .catch(() => {
        if (active) setState({ status: "unavailable" });
      })
      .finally(() => window.clearTimeout(timeout));
    return () => {
      active = false;
      window.clearTimeout(timeout);
      controller.abort();
    };
  }, [attempt]);

  function retry() {
    setState({ status: "loading" });
    setAttempt((value) => value + 1);
  }

  return (
    <section id="preview" className={`${styles.previews} pad`} aria-labelledby="preview-heading">
      <div className="inner">
        <h2 className="section-heading" id="preview-heading">Previews</h2>
        <div className={styles.about}>
          <p>
            Try changes before they reach the stores. Previews may be unfinished. They exist for Windows, Mac, Linux
            and Android, not for iPhone or iPad.
          </p>
          <p>
            On a computer, a preview replaces the installed app and uses its data. On Android it installs next to the
            normal app, with data of its own.
          </p>
          <p>
            Previews need newer systems than the downloads above: Windows 11, macOS 26, Android 10, and Ubuntu 26.04 or
            Fedora 44.
          </p>
          <p><Link href="/guide/#previews">Installing and updating previews</Link></p>
        </div>
        <div className={styles.state} role={state.status === "unavailable" ? "alert" : "status"}>
          {state.status === "loading" ? (
            <>
              <h3>Looking for previews</h3>
              <p>Asking GitHub for the latest one.</p>
              <div className={styles.working}><i /></div>
              <noscript><p><a href={githubPreviewUrl}>Previews on GitHub</a></p></noscript>
            </>
          ) : null}
          {state.status === "empty" ? (
            <>
              <h3>No recent preview</h3>
              <p>The downloads above are the latest version.</p>
              <p><a href={githubPreviewUrl}>Look for older previews on GitHub</a></p>
            </>
          ) : null}
          {state.status === "unavailable" ? (
            <>
              <h3>Couldn’t load previews</h3>
              <p>GitHub didn’t answer. The downloads above still work.</p>
              <div className="actions">
                <button type="button" className="btn-quiet" onClick={retry}>Try again</button>
                <a href={githubPreviewUrl}>Previews on GitHub</a>
              </div>
            </>
          ) : null}
          {state.status === "ready" ? <PreviewFiles release={state.release} /> : null}
        </div>
      </div>
    </section>
  );
}

function PreviewFiles({ release }: { release: PreviewRelease }) {
  const label = `${release.version}-preview.${release.number}`;
  const files = [
    ["Windows", release.windowsExe],
    ["Mac, Apple silicon", release.dmg],
    ["Mac, Intel", release.dmgIntel],
    ["Linux, DEB", release.deb],
    ["Linux, RPM", release.rpm],
    ["Android", release.apk],
  ] as const;
  const published = new Date(release.publishedAt).toLocaleDateString("en-US", { dateStyle: "long", timeZone: "UTC" });

  return (
    <>
      <h3>{label}</h3>
      <p className="soft">Published <time dateTime={release.publishedAt}>{published}</time></p>
      <div className={styles.files}>
        <FileList>
          {files.map(([name, asset]) =>
            asset ? <FileLink key={name} asset={asset} label={name} current={label} /> : null)}
        </FileList>
      </div>
      <p>
        <a href={release.checksumsUrl}>Checksums for {label}</a>, <a href={release.tagUrl}>release notes</a>,{" "}
        <a href={release.manifestUrl}>build manifest</a>.
      </p>
    </>
  );
}
