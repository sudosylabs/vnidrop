import type { CSSProperties, ReactNode } from "react";
import styles from "./device.module.css";

type Model = "iphone" | "pixel";

/** Side buttons, measured from the top of the body in the phone's own points. */
const keys: Record<Model, readonly { top: number; height: number; right?: boolean }[]> = {
  iphone: [
    { top: 166, height: 34 },
    { top: 228, height: 62 },
    { top: 304, height: 62 },
    { top: 262, height: 100, right: true },
  ],
  pixel: [
    { top: 300, height: 48, right: true },
    { top: 384, height: 104, right: true },
  ],
};

function IphoneStatusBar() {
  return (
    <svg className={styles.status} viewBox="0 0 402 62" fill="currentColor" aria-hidden="true">
      <rect x="138" y="14" width="126" height="37" rx="18.5" fill="#000" />
      <circle cx="244" cy="32.5" r="6.2" fill="#0D0E1C" />
      <circle cx="244" cy="32.5" r="3" fill="#1D2150" />
      <text x="72" y="39" textAnchor="middle" fontFamily="-apple-system,'SF Pro Text',system-ui,sans-serif" fontSize="17" fontWeight="600">9:41</text>
      <g transform="translate(292 26.5)">
        <rect y="8" width="3.4" height="5" rx="1" />
        <rect x="5" y="5.6" width="3.4" height="7.4" rx="1" />
        <rect x="10" y="3" width="3.4" height="10" rx="1" />
        <rect x="15" width="3.4" height="13" rx="1" />
      </g>
      <g transform="translate(317 26.5)" fill="none" stroke="currentColor" strokeWidth="2.3">
        <path d="M1.2 4.6a10.6 10.6 0 0 1 14.6 0M4 7.8a6.6 6.6 0 0 1 9 0" />
        <path d="M8.5 13L6 10.3a3.6 3.6 0 0 1 5 0z" fill="currentColor" stroke="none" />
      </g>
      <g transform="translate(341 26)">
        <rect x=".6" y=".6" width="25" height="12.8" rx="4" fill="none" stroke="currentColor" strokeOpacity=".4" strokeWidth="1.1" />
        <rect x="2.4" y="2.4" width="19" height="9.2" rx="2.5" />
        <path d="M27.2 4.8v4.4c1-.4 1.6-1.2 1.6-2.2s-.6-1.8-1.6-2.2z" opacity=".45" />
      </g>
    </svg>
  );
}

function PixelStatusBar() {
  return (
    <svg className={styles.status} viewBox="0 0 412 52" fill="currentColor" aria-hidden="true">
      <circle cx="206" cy="27" r="12" fill="#000" />
      <circle cx="206" cy="27" r="5.4" fill="#10111C" />
      <circle cx="206" cy="27" r="2.4" fill="#20264F" />
      <text x="28" y="33" fontFamily="Roboto,system-ui,sans-serif" fontSize="15.5" fontWeight="500">9:41</text>
      <path d="M330 22.5a14 14 0 0 1 18 0L339 34z" />
      <path d="M365 20v14h-14z" />
      <rect x="371" y="21.5" width="9" height="13" rx="2" />
      <rect x="373.5" y="19.6" width="4" height="3" rx="1" />
    </svg>
  );
}

/** A phone drawn around captures of the app. Its frame, camera, status bar and home bar are drawn, not captured. */
export function Device({ model, className, children }: { model: Model; className?: string; children: ReactNode }) {
  return (
    <div className={`${styles.device} ${model === "pixel" ? styles.pixel : ""} ${className ?? ""}`}>
      {keys[model].map((key) => (
        <span
          key={`${key.right}-${key.top}`}
          className={`${styles.key} ${key.right ? styles.right : ""}`}
          style={{ "--y": key.top, "--h": key.height } as CSSProperties}
        />
      ))}
      <span className={styles.rim} />
      <span className={styles.bezel} />
      <div className={styles.glass}>
        {children}
        {model === "iphone" ? <IphoneStatusBar /> : <PixelStatusBar />}
        <span className={styles.home} />
      </div>
    </div>
  );
}

/** One capture on the glass. `ground` continues the capture's own color up behind the status bar. */
export function Screen({ ground, children }: { ground?: string; children: ReactNode }) {
  return (
    <div className={styles.screen} data-part="screen" style={ground ? { background: ground } : undefined}>
      {children}
    </div>
  );
}
