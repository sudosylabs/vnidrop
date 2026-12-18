# VniDrop brand assets

`mark.svg` is the canonical VniDrop mark: the cradle and the arriving file. Every
app icon, launcher icon and web icon is generated from it by `generate.cjs`.
Do not edit a generated file by hand; change the mark or the generator and
regenerate.

## Colours

| Name | Value | Use |
|---|---|---|
| Violet | `#6226D9` | The mark on light surfaces |
| Lilac | `#C5A8FF` | The mark on dark surfaces |
| Single-surface violet | `#8B5CF6` | Images that cannot follow the system appearance: the Windows ICO, plated tiles and installer logo, and `favicon.ico`. The only violet above 3:1 on both white and `#202020` |
| Light tile | `#FFFFFF` | App icon tile (Apple, Android, Linux, web) |
| Dark tile | `#303133` | Dark appearance tile (Apple, Android) |

The app icon is the mark on a tile where the platform expects one (Apple,
Android, GNOME, installable web app). Windows icons are unplated, following
Microsoft's guidance. Inside the apps only the bare mark appears, in violet or
lilac with the system appearance.

## Regenerating

From the repository root, with Node.js and Sharp 0.35.4 installed once outside
the tracked tree:

```bash
npm install --no-save --prefix build/windows/icon-tools sharp@0.35.4
NODE_PATH="$PWD/build/windows/icon-tools/node_modules" node assets/brand/generate.cjs
```

`windows/scripts/test-icons.ps1` checks the Windows images (colour per variant,
transparent gap below the file, padding, ICO frames); the native Windows build
runs it with `-Test`.

## Outputs

| Platform | Generated | Hand-authored, keep in step |
|---|---|---|
| Apple | `apple/VniDrop/Resources/AppIcon.icon/Assets/{Cradle,File}.svg` | `AppIcon.icon/icon.json` (tiles, fills, glass; edit in Icon Composer; the layers turn white for the Tinted appearance, which is built from luminance and would swallow dark violet), `apple/VniDrop/UI/Components/BrandMark.swift` (the mark as SwiftUI shapes) |
| Android | `androidApp/src/main/res/drawable{,-night}/ic_launcher_foreground.xml`, `values{,-night}/ic_launcher_background.xml`, `shared/.../composeResources/drawable/brand_mark.xml` | `mipmap-anydpi-v26/ic_launcher{,_round}.xml`; the in-app tint is `VniDropColors.brandMark` |
| Linux | `assets/linux/app-icon.svg`, `mark-light.svg`, `mark-dark.svg` | `linux/data/resources.xml` |
| Windows | `assets/windows/app-icon.{ico,png}`, `packaging/windows/Assets/*.png` | `VniDropMarkBrush` and the mark paths in `windows/VniDrop/Views/Settings/AboutPage.xaml` |
| Website | `docs/app/{icon.svg,favicon.ico,apple-icon.png}`, `docs/public/vnidrop-{any,maskable}-{192,512}.png` | `docs/public/brand-lockup.svg` (mark plus wordmark, lilac and near-white: the site is dark only, so it does not follow the system appearance) |
| Documents | `assets/brand/app-icon.png` (README) | |

Android's minimum SDK is 29, so the adaptive icon is the only launcher icon;
there are no legacy bitmaps.

## Checking a change

Look at the results where people see them, not only at 1024 px: 16 to 48 px on
light and dark taskbars, title bars and browser tabs; Android circle and
squircle masks and the themed (monochrome) icon; the Apple Default, Dark, Clear
and Tinted renditions (`ictool`, shipped with Icon Composer); the GNOME overview,
which is dark. The file and its gap must stay distinct at 16 px.

After renaming or removing Android launcher resources, build once with
`--no-build-cache`: a cached `mergeDebugResources` output has been seen to drop
the default `drawable/ic_launcher_foreground.xml` and leave only the night
variant, and the launcher then shows the generic Android icon in light mode.
`aapt2 dump resources` on the APK shows which variants were packaged.
