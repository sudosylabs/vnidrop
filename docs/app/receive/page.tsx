import type { Metadata } from "next";
import { SiteHeader } from "@/components/site-header";
import { OpenInvitation } from "./open-invitation";

export const metadata: Metadata = {
  title: "Open an invitation",
  description: "How to open a VniDrop invitation, a QR code or a .vnd file, and receive the files on your device.",
};

export default function ReceivePage() {
  return (
    <>
      <SiteHeader current="receive" />
      <main id="main-content" tabIndex={-1}>
        <OpenInvitation />
      </main>
    </>
  );
}
