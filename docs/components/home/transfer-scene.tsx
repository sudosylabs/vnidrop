"use client";

import Image, { type StaticImageData } from "next/image";
import { useEffect, useRef, type ReactNode } from "react";
import { Device, Screen } from "@/components/device";
import { Photo, samplePhotos } from "@/components/photo";
import { SampleInvitationCode } from "@/components/sample-invitation";
import approveRequest from "@/images/approve-request.webp";
import receiver1 from "@/images/hero-receiver-1.webp";
import receiver2 from "@/images/hero-receiver-2.webp";
import receiver3 from "@/images/hero-receiver-3.webp";
import receiver4 from "@/images/hero-receiver-4.webp";
import receiver5 from "@/images/hero-receiver-5.webp";
import sender1 from "@/images/hero-sender-1.webp";
import sender2 from "@/images/hero-sender-2.webp";
import sender3 from "@/images/hero-sender-3.webp";
import sender4 from "@/images/hero-sender-4.webp";
import sender5 from "@/images/hero-sender-5.webp";
import sender6 from "@/images/hero-sender-6.webp";
import { startTransfer } from "./transfer-motion";
import { transferSteps } from "./transfer-steps";
import styles from "./transfer-scene.module.css";

/** Each capture with the color at its top edge, which continues behind the status bar. */
type Capture = readonly [image: StaticImageData, ground: string];

const sender: readonly Capture[] = [
  [sender1, "#F2F2F7"], [sender2, "#C2C2C6"], [sender3, "#C2C2C6"],
  [sender4, "#9B9B9E"], [sender5, "#C2C2C6"], [sender6, "#F2F2F7"],
];
const receiver: readonly Capture[] = [
  [receiver1, "#F2F2F7"], [receiver2, "#C2C2C6"], [receiver3, "#C2C2C6"],
  [receiver4, "#C2C2C6"], [receiver5, "#F2F2F7"],
];

function Phone({ captures }: { captures: readonly Capture[] }) {
  return (
    <div className={styles.phone} data-part="phone">
      <Device model="iphone">
        {captures.map(([image, ground]) => (
          <Screen key={image.src} ground={ground}>
            <Image src={image} alt="" loading="eager" unoptimized />
          </Screen>
        ))}
      </Device>
    </div>
  );
}

export function TransferScene({ header, children }: { header: ReactNode; children: ReactNode }) {
  const track = useRef<HTMLElement>(null);

  useEffect(() => (track.current ? startTransfer(track.current) : undefined), []);

  return (
    <section ref={track} className={styles.track}>
      <div className={styles.scene} data-part="scene">
        {header}
        <div className={`${styles.top} pad`} id="main-content" tabIndex={-1}>
          <div className="inner">
            <h1>
              <span data-part="title">From your device</span> <span data-part="title">to theirs.</span>
            </h1>
            <div className={styles.intro} data-part="intro">{children}</div>
          </div>
        </div>

        {/* The steps below say in words what this shows. */}
        <div className={styles.stage} data-part="stage" aria-hidden="true">
          <svg className={styles.trail}><path data-part="trail" /></svg>
          <Phone captures={sender} />
          <Phone captures={receiver} />
          {samplePhotos.map((photo) => <Photo key={photo.src} photo={photo} part="original" />)}
          <div className={styles.invitation} data-part="invitation">
            <SampleInvitationCode />
            <b>3-files.vnd</b>
          </div>
          <div className={styles.request} data-part="request">
            <Image src={approveRequest} alt="" loading="eager" unoptimized />
          </div>
          {samplePhotos.map((photo) => <Photo key={photo.src} photo={photo} part="copy" sealed="mark" />)}
        </div>

        <div className={`${styles.footer} pad`} data-part="steps">
          <ol className={`${styles.steps} inner`}>
            {transferSteps.map((step, i) => (
              <li key={step.title}>
                <button type="button" data-part="step" aria-current={i === 0 ? "step" : "false"}>
                  <span className={styles.bar}><i data-part="bar" /></span>
                  <b>{i + 1}. {step.title}</b>
                  <span className={styles.text}>{step.text}</span>
                </button>
              </li>
            ))}
          </ol>
        </div>
      </div>
      <noscript>
        <style>{`.${styles.track}{height:auto}.${styles.stage}{display:none}.${styles.text}{opacity:1!important}`}</style>
      </noscript>
    </section>
  );
}
