import type { Metadata } from "next";
import Link from "next/link";
import { SiteHeader } from "@/components/site-header";
import styles from "./not-found.module.css";

export const metadata: Metadata = { title: "Page not found" };

export default function NotFound() {
  return (
    <>
      <SiteHeader />
      <main id="main-content" tabIndex={-1} className={styles.lost}>
        <section className="page-title pad">
          <div className="inner">
            <h1>Page not found</h1>
            <p className="lead">
              The address may be mistyped, or the page may have moved. Go to the <Link href="/">start page</Link>,{" "}
              <Link href="/download/">get VniDrop</Link> or <Link href="/receive/">open an invitation</Link>.
            </p>
          </div>
        </section>
      </main>
    </>
  );
}
