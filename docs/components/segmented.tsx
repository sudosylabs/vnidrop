"use client";

import { useEffect, useRef } from "react";
import styles from "./segmented.module.css";

/** A small set of choices whose marker slides to the chosen one. */
export function Segmented({ label, options, value, onChange }: {
  label: string;
  options: readonly string[];
  value: number;
  onChange: (index: number) => void;
}) {
  const group = useRef<HTMLDivElement>(null);
  const marker = useRef<HTMLSpanElement>(null);

  useEffect(() => {
    const root = group.current;
    const mark = marker.current;
    if (!root || !mark) return;
    const place = () => {
      const chosen = root.querySelectorAll("button")[value];
      mark.style.width = `${chosen.offsetWidth}px`;
      mark.style.transform = `translateX(${chosen.offsetLeft}px)`;
    };
    place();
    // Labels change width when the font arrives or the text is enlarged.
    const watch = new ResizeObserver(place);
    watch.observe(root);
    return () => watch.disconnect();
  }, [value]);

  return (
    <div ref={group} className={styles.group} role="group" aria-label={label}>
      <span ref={marker} className={styles.marker} />
      {options.map((option, index) => (
        <button key={option} type="button" aria-pressed={index === value} onClick={() => onChange(index)}>
          {option}
        </button>
      ))}
    </div>
  );
}
