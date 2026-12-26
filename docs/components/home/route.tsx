"use client";

import Link from "next/link";
import { useEffect, useRef, useState } from "react";
import { Photo, samplePhotos } from "@/components/photo";
import { Segmented } from "@/components/segmented";
import { createRoute, type RoutePlayer } from "./route-motion";
import styles from "./route.module.css";

const file = samplePhotos[1];

export function Route() {
  const line = useRef<HTMLDivElement>(null);
  const player = useRef<RoutePlayer>(null);
  const [relay, setRelay] = useState(false);
  const chosen = useRef(false);

  useEffect(() => {
    const element = line.current;
    if (!element) return;
    const route = createRoute(element);
    player.current = route;
    // Plays once when it comes into view, unless someone has already chosen a route.
    const seen = new IntersectionObserver((entries) => {
      if (!entries.some((entry) => entry.isIntersecting)) return;
      seen.disconnect();
      if (!chosen.current) route.play(false);
    }, { threshold: 0.6 });
    seen.observe(element);
    return () => {
      seen.disconnect();
      route.stop();
      player.current = null;
    };
  }, []);

  function choose(index: number) {
    chosen.current = true;
    setRelay(index === 1);
    player.current?.play(index === 1);
  }

  return (
    <section className={`${styles.route} pad`} aria-labelledby="route-heading">
      <div className="inner">
        <h2 className="section-heading" id="route-heading">Directly, or through a relay</h2>
        <div className={styles.choice}>
          <Segmented label="Route" options={["Directly", "Through a relay"]} value={relay ? 1 : 0} onChange={choose} />
        </div>
        <div ref={line} className={styles.line} aria-hidden="true">
          <svg><path className={styles.trail} data-part="trail" /><path className={styles.done} data-part="done" /></svg>
          <div className={styles.end} data-part="end">
            <Photo photo={file} part="print" />
            <p>Your device</p>
          </div>
          <div className={styles.end} data-part="end">
            <div className={styles.slot} data-part="slot" />
            <Photo photo={file} part="print" />
            <p>Their device</p>
          </div>
          <span className={styles.relay} data-part="relay">Relay</span>
          <div className={styles.file} data-part="file">
            <Photo photo={file} part="moving" sealed="lock" />
          </div>
        </div>
        <div className={styles.text} aria-live="polite">
          {relay ? (
            <p key="relay">
              When there is no direct route, a relay passes the encrypted data on. It can’t read your files and
              doesn’t store them. <Link href="/privacy/#transfers">What a relay can see</Link>
            </p>
          ) : (
            <p key="direct">
              When the two devices can reach each other, files go directly, on the same network or across the internet.
              They are encrypted on the way.
            </p>
          )}
        </div>
      </div>
    </section>
  );
}
