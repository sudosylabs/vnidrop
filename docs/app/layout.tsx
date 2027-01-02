import type { Metadata, Viewport } from "next";
import localFont from "next/font/local";
import type { ReactNode } from "react";
import { SiteFooter } from "@/components/site-footer";
import { markPlatform } from "@/lib/platforms";
import { ogImagePath } from "@/lib/release";
import "./globals.css";

const configuredSiteUrl = process.env.NEXT_PUBLIC_SITE_URL ?? "https://vnidrop.sudosy.fr";

const gabarito = localFont({
  src: [
    { path: "../node_modules/@fontsource/gabarito/files/gabarito-latin-600-normal.woff2", weight: "600" },
  ],
  display: "swap",
  variable: "--font-gabarito",
});

const funnelSans = localFont({
  src: [
    { path: "../node_modules/@fontsource/funnel-sans/files/funnel-sans-latin-400-normal.woff2", weight: "400" },
    { path: "../node_modules/@fontsource/funnel-sans/files/funnel-sans-latin-500-normal.woff2", weight: "500" },
    { path: "../node_modules/@fontsource/funnel-sans/files/funnel-sans-latin-600-normal.woff2", weight: "600" },
  ],
  display: "swap",
  variable: "--font-funnel",
});

const metadataBase = new URL(
  configuredSiteUrl.startsWith("http") ? configuredSiteUrl : `https://${configuredSiteUrl}`,
);

const title = "VniDrop · Send files from your device to theirs";
const description =
  "VniDrop sends files and folders between Windows, Mac, Linux, iPhone, iPad and Android. They go from one device to the other, and no copy is left on a server.";

export const metadata: Metadata = {
  metadataBase,
  title: {
    default: title,
    template: "%s · VniDrop",
  },
  description,
  applicationName: "VniDrop",
  manifest: "/site.webmanifest",
  keywords: [
    "peer-to-peer file transfer",
    "encrypted file sharing",
    "cross-platform file transfer",
    "open source",
  ],
  openGraph: {
    type: "website",
    siteName: "VniDrop",
    title,
    description,
    images: [
      {
        url: ogImagePath(),
        width: 1200,
        height: 630,
        alt: "From your device to theirs. A photo crossing from one side to the other, sealed on the way.",
      },
    ],
  },
  twitter: {
    card: "summary_large_image",
    title,
    description,
    images: [
      {
        url: ogImagePath(),
        alt: "From your device to theirs. A photo crossing from one side to the other, sealed on the way.",
      },
    ],
  },
};

export const viewport: Viewport = {
  width: "device-width",
  initialScale: 1,
  colorScheme: "light",
  themeColor: "#ffffff",
};

export default function RootLayout({ children }: Readonly<{ children: ReactNode }>) {
  return (
    // The script below marks this element before React starts, so its attributes may differ.
    <html lang="en" className={`${gabarito.variable} ${funnelSans.variable}`} suppressHydrationWarning>
      <body>
        <script dangerouslySetInnerHTML={{ __html: markPlatform }} />
        <a className="skip-link" href="#main-content">
          Skip to content
        </a>
        {children}
        <SiteFooter />
      </body>
    </html>
  );
}
