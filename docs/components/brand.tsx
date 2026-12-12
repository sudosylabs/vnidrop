import Link from "next/link";
import Image from "next/image";
import styles from "./brand.module.css";

export function Brand() {
  return (
    <Link className={styles.brand} href="/" aria-label="VniDrop home">
      <Image src="/brand-lockup.svg" width={103} height={26} alt="VniDrop" unoptimized />
    </Link>
  );
}
