"use client";

import Image from "next/image";
import Link from "next/link";
import { useState } from "react";
import { Device, Screen } from "@/components/device";
import { SampleInvitationCode } from "@/components/sample-invitation";
import { Segmented } from "@/components/segmented";
import androidReceive from "@/images/android-receive.webp";
import macReceiveCheck from "@/images/mac-receive-check.webp";
import macReceive from "@/images/mac-receive.webp";
import styles from "./page.module.css";

function Scanner() {
  return (
    <div className={styles.camera} role="img" aria-label="An Android phone scanning the QR code with VniDrop">
      <div className={styles.code}><SampleInvitationCode /></div>
      <svg className={styles.corners} viewBox="0 0 100 100" aria-hidden="true">
        <path d="M3 22V9a6 6 0 0 1 6-6h13" />
        <path d="M78 3h13a6 6 0 0 1 6 6v13" />
        <path d="M97 78v13a6 6 0 0 1-6 6H78" />
        <path d="M22 97H9a6 6 0 0 1-6-6V78" />
      </svg>
    </div>
  );
}

/** The steps follow what the visitor was sent: a QR code or a .vnd file. */
export function OpenInvitation() {
  const [kind, setKind] = useState(0);
  const file = kind === 1;

  return (
    <>
      <section className="page-title pad">
        <div className="inner">
          <h1>Open an invitation</h1>
          <p className="lead">
            An invitation is a QR code or a small file ending in .vnd. The files are still on the sender’s device, and
            VniDrop brings them to yours.
          </p>
          <div className={styles.choice}>
            <Segmented
              label="What did you get?"
              options={["A QR code", "A .vnd file"]}
              value={kind}
              onChange={setKind}
            />
          </div>
        </div>
      </section>

      <section className={`${styles.steps} pad`} aria-label="Steps">
        <ol className="inner">
          <li>
            <h2>1. Get VniDrop</h2>
            <p>You both need the app. It doesn’t matter if one of you has a phone and the other a computer.</p>
            <p className="actions"><Link className="btn" href="/download/">Get VniDrop</Link></p>
          </li>
          <li>
            <h2>2. Open the invitation</h2>
            {file ? (
              <p>
                Open the file, or drop it on the VniDrop window on a computer. If it came in a chat app, save it to your
                device first.
              </p>
            ) : (
              <p>
                Open VniDrop on your phone or tablet, choose Receive, and scan the code there. Your phone’s own camera
                app can’t open it.
              </p>
            )}
            <figure>
              {file ? (
                <div className="window">
                  <Image src={macReceive} alt="The Receive screen on a Mac, with a place to drop the invitation file." unoptimized />
                </div>
              ) : (
                <Device model="pixel"><Scanner /></Device>
              )}
            </figure>
          </li>
          <li>
            <h2>3. Check it, then receive</h2>
            <p>
              VniDrop shows who is sending, how much there is and where it will be saved. Choose Receive if you know the
              sender.
            </p>
            <p>The sender then approves your device. Keep VniDrop open on both until the files have arrived.</p>
            <figure>
              {file ? (
                <div className="window">
                  <Image src={macReceiveCheck} alt="VniDrop on a Mac. Ana is sharing 3 items, saved to Downloads." unoptimized />
                </div>
              ) : (
                <Device model="pixel">
                  <Screen>
                    <Image src={androidReceive} alt="VniDrop on an Android phone. Ana wants to send 3 files, saved to Downloads." unoptimized />
                  </Screen>
                </Device>
              )}
            </figure>
          </li>
        </ol>
      </section>

      <section className={`${styles.help} pad`} aria-labelledby="help-heading">
        <div className="inner">
          <h2 id="help-heading">If it doesn’t work</h2>
          <dl className="rows">
            <div>
              <dt>The invitation no longer works</dt>
              <dd>The sender may have stopped sharing or changed their network settings. Ask for a new invitation.</dd>
            </div>
            <div>
              <dt>It stays on Connecting</dt>
              <dd>The sender’s device has to be on, online and running VniDrop.</dd>
            </div>
            <div>
              <dt>It is waiting for approval</dt>
              <dd>The sender has to approve your device. Let them know you’re waiting.</dd>
            </div>
            <div>
              <dt>Something else</dt>
              <dd><Link href="/guide/#help">Fix a problem</Link> in the guide covers network modes and saving files.</dd>
            </div>
          </dl>
        </div>
      </section>
    </>
  );
}
