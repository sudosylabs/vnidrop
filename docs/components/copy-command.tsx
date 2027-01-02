"use client";

import { useEffect, useRef, useState } from "react";
import styles from "./copy-command.module.css";

const labels = { idle: "Copy", copied: "Copied", manual: "Select it" } as const;

export function CopyCommand({ command }: { command: string }) {
  const [state, setState] = useState<keyof typeof labels>("idle");
  const code = useRef<HTMLElement>(null);

  useEffect(() => {
    if (state === "idle") return;
    const reset = window.setTimeout(() => setState("idle"), 2000);
    return () => window.clearTimeout(reset);
  }, [state]);

  async function copy() {
    try {
      await navigator.clipboard.writeText(command);
      setState("copied");
    } catch {
      // Clipboard access can be refused. Selecting the text leaves one step: the usual copy shortcut.
      if (code.current) window.getSelection()?.selectAllChildren(code.current);
      setState("manual");
    }
  }

  return (
    <div className={styles.command}>
      <code ref={code} tabIndex={0}>{command}</code>
      <button type="button" onClick={() => void copy()} aria-live="polite">
        <span key={state} className={state === "idle" ? undefined : styles.changed}>{labels[state]}</span>
      </button>
    </div>
  );
}
