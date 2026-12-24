import Link from "next/link";
import { Brand } from "@/components/brand";
import { githubRepoUrl } from "@/lib/release";
import styles from "./site-footer.module.css";

export function SiteFooter() {
  return (
    <footer className={`${styles.footer} pad`}>
      <div className={`${styles.columns} inner`}>
        <div>
          <Brand />
          <p>
            Open source under the Apache 2.0 license.
            <br />
            In early development.
          </p>
        </div>
        <nav aria-label="Footer">
          <Link href="/download/">Download</Link>
          <Link href="/receive/">Open an invitation</Link>
          <Link href="/download/#preview">Previews</Link>
          <Link href="/privacy/">Privacy</Link>
          <Link href="/guide/">Guide</Link>
          <a href={githubRepoUrl}>Source on GitHub</a>
          <Link href="/guide/#help">Fix a problem</Link>
          <a href={`${githubRepoUrl}/blob/master/SECURITY.md`}>Report a security issue</a>
        </nav>
      </div>
    </footer>
  );
}
