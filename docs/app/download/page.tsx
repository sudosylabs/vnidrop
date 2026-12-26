import type { Metadata } from "next";
import Image from "next/image";
import type { ReactNode } from "react";
import { CopyCommand } from "@/components/copy-command";
import { Device, Screen } from "@/components/device";
import { SiteHeader } from "@/components/site-header";
import androidHome from "@/images/android-home.webp";
import iphoneHome from "@/images/iphone-home.webp";
import linuxHome from "@/images/linux-home.webp";
import macHome from "@/images/mac-home.webp";
import windowsHome from "@/images/windows-home.webp";
import { platforms, type PlatformId } from "@/lib/platforms";
import {
  appleStoreUrl,
  formatBytes,
  githubRepoUrl,
  homebrewInstall,
  loadLatestRelease,
  windowsStoreUrl,
  type LatestRelease,
} from "@/lib/release";
import { FileLink, FileList, StoreLink } from "./file-link";
import { PreviewDownloads } from "./preview-downloads";
import styles from "./page.module.css";

export const metadata: Metadata = {
  title: "Get VniDrop",
  description:
    "Get VniDrop for Windows, Mac, Linux, iPhone, iPad and Android, from the app stores or as a direct download with checksums.",
};

type Download = {
  /** The main button when this is the visitor's own platform. */
  action?: { href: string; label: string };
  /** The same choice as a row, when it is not. */
  store?: ReactNode;
  files?: ReactNode;
  commands?: readonly string[];
  note?: ReactNode;
  picture: ReactNode;
};

function describe(release: LatestRelease): Record<PlatformId, Download> {
  const { version, windowsExe, dmg, dmgIntel, deb, rpm, apk } = release;
  const macStore = `${appleStoreUrl}?platform=mac`;
  const iosStore = `${appleStoreUrl}?platform=iphone`;

  return {
    windows: {
      action: { href: windowsStoreUrl, label: "Open Microsoft Store" },
      store: <StoreLink href={windowsStoreUrl} detail="Signed">Microsoft Store</StoreLink>,
      files: windowsExe ? <FileLink asset={windowsExe} label="Installer" current={version} /> : null,
      note: windowsExe ? (
        <>
          The installer is not signed, so Windows may show a SmartScreen warning. Check its{" "}
          <span className="nowrap">SHA-256</span> checksum before you run it.
        </>
      ) : null,
      picture: <div className="window"><Image src={windowsHome} alt="VniDrop on Windows" unoptimized /></div>,
    },
    macos: {
      action: { href: macStore, label: "Open App Store" },
      store: <StoreLink href={macStore} detail="For Apple silicon">App Store</StoreLink>,
      files: dmg || dmgIntel ? (
        <>
          {dmg ? <FileLink asset={dmg} label="Disk image for Apple silicon" current={version} /> : null}
          {dmgIntel ? <FileLink asset={dmgIntel} label="Disk image for Intel" current={version} /> : null}
        </>
      ) : null,
      commands: [homebrewInstall],
      note: "The App Store version is for Apple silicon. The disk images are signed and notarized, and update themselves.",
      picture: <div className="window"><Image src={macHome} alt="VniDrop on a Mac" unoptimized /></div>,
    },
    linux: {
      files: deb || rpm ? (
        <>
          {deb ? <FileLink asset={deb} label="DEB package" current={version} /> : null}
          {rpm ? <FileLink asset={rpm} label="RPM package" current={version} /> : null}
        </>
      ) : null,
      commands: [
        ...(deb ? [`sudo apt install ./${deb.name}`] : []),
        ...(rpm ? [`sudo dnf install ./${rpm.name}`] : []),
      ],
      note: deb || rpm ? "Installing this way also installs what VniDrop depends on." : null,
      picture: <div className="window"><Image src={linuxHome} alt="VniDrop on Linux" unoptimized /></div>,
    },
    ios: {
      action: { href: iosStore, label: "Open App Store" },
      store: <StoreLink href={iosStore}>App Store</StoreLink>,
      picture: (
        <Device model="iphone">
          <Screen><Image src={iphoneHome} alt="VniDrop on an iPhone" unoptimized /></Screen>
        </Device>
      ),
    },
    android: {
      action: apk ? { href: apk.url, label: `Download APK, ${formatBytes(apk.bytes)}` } : undefined,
      store: apk ? <FileLink asset={apk} label="APK file" current={version} /> : null,
      note: apk
        ? "Open the APK. When Android asks, allow your browser to install apps. You can turn that off afterward. Google Play is still in closed testing."
        : null,
      picture: (
        <Device model="pixel">
          <Screen><Image src={androidHome} alt="VniDrop on an Android phone" unoptimized /></Screen>
        </Device>
      ),
    },
  };
}

export default async function DownloadPage() {
  const release = await loadLatestRelease();
  const downloads = describe(release);

  return (
    <>
      <SiteHeader current="download" />
      <main id="main-content" tabIndex={-1}>
        <section className="page-title pad">
          <div className="inner">
            <h1>Get VniDrop</h1>
            <p className="lead">Version {release.version}, {release.channel}. Both devices need it.</p>
          </div>
        </section>

        <div className="pad">
          <div className={`${styles.platforms} inner`}>
            {/* Every platform is here twice: large, and as a row. The mark that lib/platforms.ts puts on the
                page shows the visitor's own platform large and the others as rows. Without it, all are rows. */}
            {platforms.map(({ id, name, needs }) => {
              const { action, files, commands, note, picture } = downloads[id];
              return (
                <section key={id} className={styles.own} data-for={id} aria-label={name}>
                  <div>
                    <h2>{name}</h2>
                    <p className="soft">{needs}{bits(id)}</p>
                    {action ? <p className="actions"><a className="btn" href={action.href}>{action.label}</a></p> : null}
                    {files ? <div className={styles.files}><FileList>{files}</FileList></div> : null}
                    {commands?.map((command) => <CopyCommand key={command} command={command} />)}
                    {note ? <p className={styles.note}>{note}</p> : null}
                  </div>
                  {picture}
                </section>
              );
            })}
            {platforms.map(({ id, name, needs }) => {
              const { store, files, commands, note } = downloads[id];
              return (
                <section key={id} id={id} className={styles.row} data-for={id} aria-label={name}>
                  <div>
                    <h2>{name}</h2>
                    <p className="soft">{needs}{bits(id)}</p>
                  </div>
                  <div>
                    {store || files ? <FileList>{store}{files}</FileList> : <p>There is no download in this release.</p>}
                    {commands?.map((command) => <CopyCommand key={command} command={command} />)}
                    {note ? <p className={styles.note}>{note}</p> : null}
                  </div>
                </section>
              );
            })}
            <p className={styles.check}>
              Check a file against its SHA-256 checksum.{" "}
              <a href={release.checksumsUrl}>Checksums for {release.version}</a>,{" "}
              <a href={release.tagUrl}>release notes</a>, <a href={`${githubRepoUrl}/releases`}>all releases</a>.
            </p>
          </div>
        </div>

        <PreviewDownloads />
      </main>
    </>
  );
}

function bits(id: PlatformId): ReactNode {
  return id === "windows" || id === "linux" ? <>, <span className="nowrap">64-bit</span></> : null;
}
