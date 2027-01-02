"use client";

import { useEffect, useRef, useState } from "react";
import styles from "./document-page.module.css";

export type DocumentSection = readonly [id: string, label: string];

/** Contents beside the text on a wide page, and a list that opens above it on a narrow one. */
export function DocumentToc({ sections }: { sections: readonly DocumentSection[] }) {
  const [activeId, setActiveId] = useState(sections[0]?.[0] ?? "");
  const list = useRef<HTMLOListElement>(null);
  const marker = useRef<HTMLSpanElement>(null);
  const menu = useRef<HTMLDetailsElement>(null);

  useEffect(() => {
    const elements = sections
      .map(([id]) => document.getElementById(id))
      .filter((section): section is HTMLElement => section !== null);
    if (elements.length === 0) return;

    let frame = 0;
    const update = () => {
      frame = 0;
      const readingLine = Math.min(window.innerHeight * 0.34, 240);
      const reached = elements.filter((section) => section.getBoundingClientRect().top <= readingLine);
      const atEnd = window.scrollY + window.innerHeight >= document.documentElement.scrollHeight - 2;
      setActiveId((atEnd ? elements.at(-1)! : (reached.at(-1) ?? elements[0])).id);
    };
    const schedule = () => {
      frame ||= requestAnimationFrame(update);
    };

    schedule();
    window.addEventListener("scroll", schedule, { passive: true });
    window.addEventListener("resize", schedule);
    return () => {
      cancelAnimationFrame(frame);
      window.removeEventListener("scroll", schedule);
      window.removeEventListener("resize", schedule);
    };
  }, [sections]);

  useEffect(() => {
    const current = list.current?.querySelector<HTMLElement>("[aria-current]");
    if (current && marker.current) marker.current.style.transform = `translateY(${current.offsetTop}px)`;
  }, [activeId]);

  const links = (mark: boolean) => sections.map(([id, label]) => (
    <li key={id}>
      <a
        href={`#${id}`}
        aria-current={mark && activeId === id ? "location" : undefined}
        onClick={() => { if (menu.current) menu.current.open = false; }}
      >
        {label}
      </a>
    </li>
  ));

  return (
    <div className={styles.contents}>
      <nav aria-label="On this page">
        <ol ref={list}>{links(true)}</ol>
        <span ref={marker} className={styles.marker} />
      </nav>
      <details ref={menu}>
        <summary>
          On this page
          <svg width="18" height="18" viewBox="0 0 16 16" aria-hidden="true">
            <path d="M3 6l5 5 5-5" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" />
          </svg>
        </summary>
        <ol>{links(false)}</ol>
      </details>
    </div>
  );
}
