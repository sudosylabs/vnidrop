import Image from "next/image";
import Link from "next/link";
import { Device, Screen } from "@/components/device";
import { Route } from "@/components/home/route";
import { TransferScene } from "@/components/home/transfer-scene";
import { SiteHeader } from "@/components/site-header";
import androidHome from "@/images/android-home.webp";
import iphoneSavedDevice from "@/images/iphone-saved-device.webp";
import macHome from "@/images/mac-home.webp";
import { platforms } from "@/lib/platforms";
import { channelName, githubRepoUrl, loadLatestRelease } from "@/lib/release";
import styles from "./page.module.css";

export default async function HomePage() {
  const release = await loadLatestRelease();

  return (
    <main>
      <TransferScene header={<SiteHeader />}>
        <p className="lead">
          VniDrop sends files and folders between phones and computers. They go from one device to the other, and no
          copy is left on a server.
        </p>
        <div className={styles.start}>
          <div className="actions">
            <Link className="btn" href="/download/">Get VniDrop</Link>
            <Link href="/receive/">Open an invitation</Link>
          </div>
          <p>Free and open source. {channelName(release.channel)} {release.version}.</p>
        </div>
      </TransferScene>

      <Route />

      <section className={`${styles.facts} pad`} aria-labelledby="facts-heading">
        <div className="inner">
          <h2 className="section-heading" id="facts-heading">What to expect</h2>
          <dl className="rows">
            <div><dt>Account</dt><dd>None. There is nothing to sign up for.</dd></div>
            <div><dt>Encryption</dt><dd>End to end on every connection, including through a relay.</dd></div>
            <div><dt>Analytics</dt><dd>None. A bug report is sent only when you submit one.</dd></div>
            <div>
              <dt>Being online</dt>
              <dd>Both devices have to be online. VniDrop has no inbox where files could wait.</dd>
            </div>
            <div>
              <dt>Source code</dt>
              <dd>Open, under the Apache 2.0 license. <a href={githubRepoUrl}>Read it on GitHub</a></dd>
            </div>
            <div><dt>Status</dt><dd>Beta. Details may still change between versions.</dd></div>
          </dl>
        </div>
      </section>

      <section className={`${styles.saved} pad`} aria-labelledby="saved-heading">
        <div className="inner">
          <Device model="iphone">
            <Screen>
              <Image
                src={iphoneSavedDevice}
                alt="A saved device called Pixel 9 in VniDrop on an iPhone, with a Send Files button."
                unoptimized
              />
            </Screen>
          </Device>
          <div>
            <h2 className="section-heading" id="saved-heading">Send to a saved device</h2>
            <p>
              After a transfer, you can both save the other device. Next time, pick it from your list and send. You
              don’t need a new invitation.
            </p>
            <p>The receiver still approves every transfer. You can forget or block a device at any time.</p>
          </div>
        </div>
      </section>

      <section className={`${styles.get} pad`} aria-labelledby="get-heading">
        <div className="inner">
          <div>
            <h2 className="section-heading" id="get-heading">Get VniDrop</h2>
            <p>Both devices need it. They don’t have to match.</p>
            <ul>
              {platforms.map((platform) => (
                <li key={platform.id}>
                  <Link href={`/download/#${platform.id}`}>
                    <b>{platform.name}</b>
                    <span>{platform.needs}</span>
                  </Link>
                </li>
              ))}
            </ul>
          </div>
          <div className={styles.pair}>
            <div className="window"><Image src={macHome} alt="VniDrop on a Mac" unoptimized /></div>
            <Device model="pixel">
              <Screen><Image src={androidHome} alt="VniDrop on an Android phone" unoptimized /></Screen>
            </Device>
          </div>
        </div>
      </section>
    </main>
  );
}
