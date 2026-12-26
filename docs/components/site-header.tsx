import Link from "next/link";
import { Brand } from "@/components/brand";
import { githubRepoUrl } from "@/lib/release";
import styles from "./site-header.module.css";

export type HeaderPage = "download" | "guide" | "receive";

export function SiteHeader({ current }: { current?: HeaderPage }) {
  const page = (id: HeaderPage) => (current === id ? "page" : undefined);

  return (
    <header className={`${styles.header} pad`} role="banner">
      <Brand />
      <nav aria-label="Site">
        <Link href="/download/" aria-current={page("download")}>Download</Link>
        <Link href="/guide/" aria-current={page("guide")}>Guide</Link>
        <Link className={styles.wide} href="/receive/" aria-current={page("receive")}>Open an invitation</Link>
        <a className={styles.wide} href={githubRepoUrl}>GitHub</a>
      </nav>
    </header>
  );
}
