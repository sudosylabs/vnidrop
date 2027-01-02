import type { ReactNode } from "react";
import { SiteHeader, type HeaderPage } from "./site-header";
import { DocumentToc, type DocumentSection } from "./document-toc";
import styles from "./document-page.module.css";

/** A long page to read: a title, its contents, and sections with matching ids. */
export function DocumentPage({ title, lead, note, sections, current, children }: {
  title: string;
  lead: string;
  note?: string;
  sections: readonly DocumentSection[];
  current?: HeaderPage;
  children: ReactNode;
}) {
  return (
    <>
      <SiteHeader current={current} />
      <main id="main-content" tabIndex={-1}>
        <section className="page-title pad">
          <div className="inner">
            <h1>{title}</h1>
            <p className="lead">{lead}</p>
            {note ? <p className={styles.note}>{note}</p> : null}
          </div>
        </section>
        <div className="pad">
          <div className={`${styles.layout} inner`}>
            <DocumentToc sections={sections} />
            <article className={styles.article}>{children}</article>
          </div>
        </div>
      </main>
    </>
  );
}
