import Image, { type StaticImageData } from "next/image";
import type { ReactNode } from "react";
import shoppers from "@/images/market-shoppers.jpg";
import stall from "@/images/market-stall.jpg";
import vegetables from "@/images/market-vegetables.jpg";
import { BrandMark } from "./brand";
import styles from "./photo.module.css";

/** The three files the home page sends, in the order the app lists them. */
export const samplePhotos: readonly StaticImageData[] = [stall, vegetables, shoppers];

/**
 * A printed photo standing for a file. `sealed` adds the cover it wears while it crosses, with the
 * brand mark on it, or a lock where the page is explaining that the data is encrypted.
 */
export function Photo({ photo, sealed, part, children }: {
  photo: StaticImageData;
  sealed?: "mark" | "lock";
  part?: string;
  children?: ReactNode;
}) {
  return (
    <div className={styles.photo} data-part={part}>
      <Image src={photo} alt="" loading="eager" unoptimized />
      {sealed ? <span className={styles.seal} data-part="seal">{sealed === "lock" ? <Lock /> : <BrandMark />}</span> : null}
      {children}
    </div>
  );
}

function Lock() {
  return (
    <svg viewBox="0 0 24 24" fill="none" aria-hidden="true">
      <path d="M7.5 11V7.5a4.5 4.5 0 0 1 9 0V11" stroke="#fff" strokeWidth="2.25" />
      <rect x="4" y="10.5" width="16" height="11" rx="2.5" fill="#fff" />
      <path d="M12 14.5v3" stroke="var(--ink)" strokeWidth="2.25" strokeLinecap="round" />
    </svg>
  );
}
