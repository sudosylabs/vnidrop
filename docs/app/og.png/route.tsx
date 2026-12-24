/* eslint-disable @next/next/no-img-element -- ImageResponse embeds local assets into the exported PNG. */
import { ImageResponse } from "next/og";
import { readFile } from "node:fs/promises";
import { join } from "node:path";
import type { CSSProperties, ReactNode } from "react";

export const dynamic = "force-static";

const ink = "#20102e";
const photoRatio = 0.77;

function Print({ left, top, width, turn, padding, children }: {
  left: number;
  top: number;
  width: number;
  turn: number;
  padding: number;
  children: ReactNode;
}) {
  const style: CSSProperties = {
    position: "absolute",
    left,
    top,
    width,
    height: Math.round(width * photoRatio),
    padding,
    display: "flex",
    borderRadius: 8,
    background: "#fff",
    boxShadow: "0 14px 22px -12px rgba(32, 16, 46, 0.34)",
    transform: `rotate(${turn}deg)`,
  };
  return <div style={style}>{children}</div>;
}

/** The home page's idea in one still: a photo crossing between two devices, sealed on the way. */
export async function GET() {
  const root = process.cwd();
  const [heading, lockup, photo] = await Promise.all([
    readFile(join(root, "node_modules/@fontsource/gabarito/files/gabarito-latin-600-normal.woff")),
    readFile(join(root, "public/brand-lockup.svg"), "utf8"),
    readFile(join(root, "images/market-vegetables.jpg")),
  ]);
  const svg = (source: string) => `data:image/svg+xml;base64,${Buffer.from(source).toString("base64")}`;
  const mark = lockup.match(/<g id="mark"[\s\S]*?<\/g>/)?.[0];
  if (!mark) throw new Error("The brand lockup has no mark");
  const photoSource = `data:image/jpeg;base64,${photo.toString("base64")}`;
  const picture = (
    <img src={photoSource} width={320} height={242} alt="" style={{ borderRadius: 4, objectFit: "cover" }} />
  );

  return new ImageResponse(
    <div style={{ width: "100%", height: "100%", display: "flex", background: "#e9dcff", color: ink }}>
      <img
        src={svg(lockup.replace(/fill="#(?:C5A8FF|F6F6F6)"/g, `fill="${ink}"`))}
        width={142}
        height={36}
        alt=""
        style={{ position: "absolute", left: 64, top: 48 }}
      />
      <div
        style={{
          position: "absolute",
          left: 60,
          top: 118,
          fontSize: 99,
          lineHeight: 1,
          letterSpacing: "-0.035em",
          whiteSpace: "nowrap",
        }}
      >
        From your device to theirs.
      </div>
      <svg width="1200" height="630" style={{ position: "absolute", left: 0, top: 0 }}>
        <path d="M380 430C470 330 730 330 820 430" fill="none" stroke="#A855F7" strokeWidth="7" />
      </svg>
      <Print left={68} top={292} width={340} turn={-4} padding={10}>{picture}</Print>
      <Print left={792} top={292} width={340} turn={4} padding={10}>{picture}</Print>
      <Print left={510} top={286} width={180} turn={0} padding={7}>
        <div
          style={{
            width: 166,
            height: 125,
            display: "flex",
            alignItems: "center",
            justifyContent: "center",
            borderRadius: 4,
            background: ink,
          }}
        >
          <img
            src={svg(`<svg xmlns="http://www.w3.org/2000/svg" viewBox="9 8 58 60">${mark}</svg>`)}
            width={57}
            height={59}
            alt=""
          />
        </div>
      </Print>
    </div>,
    { width: 1200, height: 630, fonts: [{ name: "Gabarito", data: heading, weight: 600, style: "normal" }] },
  );
}
