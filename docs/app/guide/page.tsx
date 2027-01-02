import type { Metadata } from "next";
import Link from "next/link";
import { DocumentPage } from "@/components/document-page";
import { githubRepoUrl } from "@/lib/release";

export const metadata: Metadata = {
  title: "Guide",
  description: "How to install VniDrop, send and receive files, save devices, and fix connection problems.",
};

const sections = [
  ["install", "Install"],
  ["transfer", "Send"],
  ["receive", "Receive"],
  ["saved-devices", "Saved devices"],
  ["network", "Network settings"],
  ["help", "Fix a problem"],
  ["previews", "Previews"],
  ["source", "Build from source"],
] as const;

export default function GuidePage() {
  return (
    <DocumentPage
      current="guide"
      title="Guide"
      lead="How to install VniDrop, send and receive, and what to do when two devices can’t connect."
      sections={sections}
    >
      <section id="install">
        <h2>Install</h2>
        <p>Both devices need VniDrop. Get it from the <Link href="/download/">download page</Link>.</p>
        <dl>
          <div>
            <dt>Windows</dt>
            <dd>
              Use the Microsoft Store, or run the installer. The installer is not signed, so Windows may show
              a SmartScreen warning. Check its checksum first.
            </dd>
          </div>
          <div>
            <dt>Mac</dt>
            <dd>
              Use the App Store, or open the disk image and drag VniDrop into Applications. Homebrew works
              too.
            </dd>
          </div>
          <div>
            <dt>Linux</dt>
            <dd>
              Install the package with <code>sudo apt install ./filename.deb</code> or <code>sudo dnf install
              ./filename.rpm</code>, so that its dependencies are installed too.
            </dd>
          </div>
          <div>
            <dt>iPhone and iPad</dt>
            <dd>Use the App Store.</dd>
          </div>
          <div>
            <dt>Android</dt>
            <dd>
              Open the APK and allow your browser or file manager to install it when Android asks. You can
              turn that permission off afterward.
            </dd>
          </div>
        </dl>
      </section>
      <section id="transfer">
        <h2>Send</h2>
        <ol>
          <li>Open VniDrop and choose files or a folder.</li>
          <li>
            Decide who can receive. <strong>Ask me first</strong> is the default: you approve each device.{" "}
            <strong>Anyone with the invitation</strong> skips that step, so don’t use it for private files.
          </li>
          <li>Create the invitation. Show its QR code, or save the .vnd file and send it any way you like.</li>
          <li>Approve the device when it asks.</li>
          <li>
            Keep both devices online until the transfer finishes. Then stop sharing, and the invitation no
            longer works.
          </li>
        </ol>
        <p>An invitation works like a key. Give it only to the people you want to share with.</p>
      </section>
      <section id="receive">
        <h2>Receive</h2>
        <p>
          Scan the QR code with VniDrop on a phone or tablet, or open the .vnd file on any device. Check the
          sender and choose where to save, then receive. Android saves to Downloads unless you pick another
          folder.
        </p>
        <p>VniDrop never silently replaces a file that is already there.</p>
        <p><Link href="/receive/">Opening an invitation, step by step</Link></p>
      </section>
      <section id="saved-devices">
        <h2>Saved devices</h2>
        <p>
          After a completed transfer, both devices can agree to remember each other. Next time, choose the
          saved device and send. There is no invitation to make, but the receiver still approves each
          transfer.
        </p>
        <p>
          Both devices have to be online. There is no account, inbox or server that holds files for a device
          that is off.
        </p>
        <p>
          A saved device is one installation of the app. If you clear its data or reinstall it, save it again.
          You can forget or block a saved device on your side at any time.
        </p>
      </section>
      <section id="network">
        <h2>Network settings</h2>
        <p>
          Most people can leave this on Automatic. VniDrop tries a direct connection first and uses a relay if
          there is no direct route. A relay forwards encrypted data and keeps no copy of the files.
        </p>
        <dl>
          <div>
            <dt>Automatic</dt>
            <dd>
              The default. It uses the public relays and discovery run by Iroh, the open source networking
              library VniDrop is built on, with direct connections whenever possible.{" "}
              <a href="https://docs.iroh.computer/">Iroh documentation</a>
            </dd>
          </div>
          <div>
            <dt>Strict custom</dt>
            <dd>
              Only your own HTTPS relays and direct connections. VniDrop won’t start its connection if none of
              your relays can be reached.
            </dd>
          </div>
          <div>
            <dt>Custom with direct fallback</dt>
            <dd>Your own relays first. If they are unavailable, direct connections only.</dd>
          </div>
          <div>
            <dt>Local only</dt>
            <dd>
              No relays and no public discovery. Connections are direct, but this does not guarantee that they
              stay on your local network.
            </dd>
          </div>
        </dl>
        <p>The last three never use public relays or public discovery. Use matching settings on both devices.</p>
        <p>
          Stop all transfers before you change this setting. VniDrop tests the new one and goes back to the
          old one if it can’t connect. Afterward, make new invitations.
        </p>
        <p>
          Limits, certificates and sign-in for your own relay are in the{" "}
          <a href={`${githubRepoUrl}/blob/master/README.md#custom-relay-servers`}>relay setup reference</a>.
        </p>
      </section>
      <section id="help">
        <h2>Fix a problem</h2>
        <dl>
          <div>
            <dt>The other device can’t connect</dt>
            <dd>
              Keep VniDrop open on both devices and check that you are still sharing. Compare the network
              settings. With Local only, the devices need a direct route to each other. After a network
              change, make a new invitation.
            </dd>
          </div>
          <div>
            <dt>A transfer is waiting</dt>
            <dd>
              With an invitation, the sender has to approve. From a saved device, the receiver has to. Turn on
              notifications to see requests while you use another app.
            </dd>
          </div>
          <div>
            <dt>Files can’t be saved</dt>
            <dd>
              Check the free space, then choose a folder you can write to. On Android, pick your folder again
              if its permission was removed.
            </dd>
          </div>
          <div>
            <dt>Linux can’t open the credential store</dt>
            <dd>VniDrop needs a running, unlocked Secret Service such as GNOME Keyring for saved devices.</dd>
          </div>
        </dl>
        <h3>Report a bug</h3>
        <p>
          Choose Report a bug in the app. Say what you did, what you expected, and which versions both devices
          run. For a preview, include its number. Your contact details and recent logs are optional.
        </p>
        <p>
          Reports leave out file contents, invitations and file paths, so don’t type those in yourself.{" "}
          <Link href="/privacy/#bug-reports">What a report contains</Link>
        </p>
        <p>
          You can also <a href={`${githubRepoUrl}/issues`}>open an issue on GitHub</a>. Report security
          problems <a href={`${githubRepoUrl}/blob/master/SECURITY.md`}>privately</a>.
        </p>
      </section>
      <section id="previews">
        <h2>Previews</h2>
        <p>
          Previews let you try changes early. They skip the app stores. Mac previews are still signed and
          notarized. Find them on the <Link href="/download/#preview">download page</Link>.
        </p>
        <ul>
          <li>
            <strong>On Android</strong>, a preview is a separate app with its own history, settings and saved
            devices. Install a newer preview over the old one to keep them.
          </li>
          <li>
            <strong>On a computer</strong>, a preview replaces the app you downloaded and uses the same data.
            Close VniDrop before you switch. Two previews of the same version may need a reinstall.
          </li>
        </ul>
        <p>
          Previews don’t update themselves. A newer build may change stored data, so going back to an older
          version may not work with it.
        </p>
      </section>
      <section id="source">
        <h2>Build from source</h2>
        <p>
          Install what the platform guide lists, then run these from the root of the repository. The source
          may be ahead of the published downloads.
        </p>
        <dl>
          <div>
            <dt><a href={`${githubRepoUrl}/blob/master/windows/README.md`}>Windows</a></dt>
            <dd>
              <code>pwsh windows/scripts/build.ps1 -Test -Run</code><br /><span className="soft">C# and WinUI
              3. Needs PowerShell, .NET, the Windows SDK, Rust and Bun.</span>
            </dd>
          </div>
          <div>
            <dt><a href={`${githubRepoUrl}/blob/master/apple/README.md`}>Mac, iPhone and iPad</a></dt>
            <dd>
              <code>make open-apple APPLE_CODE_SIGNING=YES</code><br /><span className="soft">SwiftUI. Needs
              Xcode. Set up Local.xcconfig first.</span>
            </dd>
          </div>
          <div>
            <dt><a href={`${githubRepoUrl}/blob/master/linux/README.md`}>Linux</a></dt>
            <dd>
              <code>make run-linux</code><br /><span className="soft">Rust, GTK 4 and libadwaita. Needs an
              unlocked Secret Service.</span>
            </dd>
          </div>
          <div>
            <dt><a href={`${githubRepoUrl}/blob/master/CONTRIBUTING.md`}>Android</a></dt>
            <dd>
              <code>make build-android</code><br /><span className="soft">Kotlin and Compose. Needs a JDK, the
              Android SDK and NDK, Rust and Bun.</span>
            </dd>
          </div>
        </dl>
        <p>
          To contribute, start with{" "}
          <a href={`${githubRepoUrl}/blob/master/CONTRIBUTING.md`}>CONTRIBUTING.md</a>.
        </p>
      </section>
    </DocumentPage>
  );
}
