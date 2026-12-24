import Link from "next/link";
import styles from "./brand.module.css";

export function Brand() {
  return (
    <Link className={styles.brand} href="/" aria-label="VniDrop home">
      <span className={styles.lockup} />
    </Link>
  );
}

/** The bare mark, without a tile, in its light violet for a dark ground. */
export function BrandMark() {
  return (
    <svg viewBox="9 8 58 60" fill="#C5A8FF" aria-hidden="true">
      <g transform="translate(2 0) scale(0.72)">
        <path d="M13 30 H28 Q32 30 32 34 V55 C32 67 39 73 50 73 C61 73 68 67 68 55 V37 H84 Q89 37 89 42 V55 C89 77 73 91 50 91 C27 91 11 77 11 55 V32 Q11 30 13 30Z" />
        <path d="M47 11 Q49 9 51 11 L62 22 Q64 24 63 27 L55 42 Q53 46 50 43 L38 32 Q36 30 38 27Z" />
      </g>
    </svg>
  );
}
