# VniDrop website

The product website for VniDrop, built with Next.js and exported as a static site.

## Local development

```bash
# From the repository root:
make run-docs
```

Open [http://localhost:3000](http://localhost:3000).

## Structure

- `app/globals.css` owns design tokens, resets, accessibility helpers, and shared primitives.
- Route-specific styles stay in colocated `page.module.css` files; they are not imported by the root layout.
- Shared modules under `components/` own matching `*.module.css` files.
- The guide and privacy page share `components/document-page.tsx` and
  `components/document-toc.tsx` for document layout, typography, and section navigation.
- `/guide/` covers installation, previews, transfers, saved devices, relay modes,
  troubleshooting, and the current native source builds.
- `/download/` separates the current public release from previews. A script in the root layout
  (`markPlatform` in `lib/platforms.ts`) marks the page with the visitor's platform before the
  first paint, and CSS leads with that platform. Every platform stays on the page, so it also
  works without JavaScript.
- `/receive/` helps someone who was sent an invitation file or a QR code.
- `/og.png` is rendered at build time from the brand lockup, the heading font, and a photo.
  Page metadata points at `/og.png?v=N` (`ogImageVersion` in `lib/release.ts`) so crawlers
  fetch a new URL when the image changes. Bump that version whenever you edit
  the Open Graph artwork.

### Home page motion

`components/home/transfer-motion.ts` draws the opening scene from one number, the moment of the
transfer. Scrolling moves it from 0 to 4.7, and whole numbers start the four steps. With reduced
motion, or in a very tall or very short window, the page does not scroll through the scene and the
step buttons jump between moments instead. Without JavaScript the headline and the steps remain and
the pictures are hidden. `route-motion.ts` runs the direct and relay diagram.

### Pictures and fonts

`images/` holds the pictures the pages import.

- App screens come from the real apps with sample names. Never add a capture that contains a real
  invitation code or anyone's own device names.
- A desktop window is transparent outside its own rounded corners, with no shadow of its own. The
  page adds the outline and the shadow.
- `market-*.jpg` are photos by Daderot from Wikimedia Commons (DSC07022, DSC07025 and DSC07026),
  released under CC0.
- Gabarito and Funnel Sans come from the `@fontsource` packages (SIL Open Font License 1.1) and
  are served from this site.

## Checks

```bash
make check-docs
```

The production build is written to `out/` and can be hosted by any static web server. Merging to
`master` checks the site but does not publish it, because its pages describe the released app. The
GitHub Pages workflow publishes when the normal release workflow publishes a release. To publish a
correction between releases, run **Actions → Docs website → Run workflow → master**. The release deployment runs after the GitHub Release exists so the download page can
fetch `release-manifest.json`. Its per-platform `downloads` index preserves older
versions when a release updates only selected platforms. Each download uses its
original tag and checksum file; legacy manifests remain supported.

Preview releases do not rebuild or deploy the website. The download page fetches
the latest 100 public releases from GitHub's REST API in the browser, then selects
the most recently published available download for each platform from
`preview-VERSION-N` prereleases. Checksums and the preview manifest are required;
Linux requires both DEB and RPM. A Windows-only preview retains the older previews
for other platforms. Links and checksums are pinned to each package's original tag.
No token is shipped to the browser and no visitor data is stored.

The preview section has loading, empty, and request-failure states. A timeout or
GitHub rate limit leaves normal release downloads usable and offers a retry plus
a link to GitHub, including older previews outside the recent-release window.
With JavaScript disabled, the GitHub preview link remains available.

`npm test` covers release-channel separation, complete preview selection, asset
URLs, malformed/incomplete metadata, and API failures. For browser verification,
open `/download/#preview` with an empty list, a complete preview response, and an
API error; check the fallback and retry at desktop and narrow mobile widths.

Keep current source requirements distinct from published binaries: a release
tag can predate the native Windows or Linux frontend even when master uses it.
`lib/platforms.ts` lists what the published release needs, and the preview section
lists what previews need. Update both when a release raises its requirements.

The canonical production origin defaults to `https://vnidrop.sudosy.fr`. Set
`NEXT_PUBLIC_SITE_URL` only when building for another origin so Open Graph and Twitter image URLs
resolve to that site.
