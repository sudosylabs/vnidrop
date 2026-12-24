import Image, { type StaticImageData } from "next/image";
import type { ReactNode } from "react";
import shoppers from "@/images/market-shoppers.jpg";
import stall from "@/images/market-stall.jpg";
import vegetables from "@/images/market-vegetables.jpg";
import { BrandMark } from "./brand";
import styles from "./photo.module.css";

/** The three files the home page sends, in the order the app lists them. */
export const samplePhotos: readonly StaticImageData[] = [stall, vegetables, shoppers];

/** A printed photo standing for a file. `sealed` adds the cover it wears while it crosses. */
export function Photo({ photo, sealed, part, children }: {
  photo: StaticImageData;
  sealed?: boolean;
  part?: string;
  children?: ReactNode;
}) {
  return (
    <div className={styles.photo} data-part={part}>
      <Image src={photo} alt="" loading="eager" unoptimized />
      {sealed ? <span className={styles.seal} data-part="seal"><BrandMark /></span> : null}
      {children}
    </div>
  );
}
