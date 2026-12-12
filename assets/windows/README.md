# Windows app icons

`app-icon.svg` is the source for the executable, window, installer and MSIX
artwork: the VniDrop mark on the plum tile used on every platform.
`foreground.svg` is the transparent mark for the unplated taskbar and Start
variants. Keep the gap below the arriving file open in both.

Regenerate the PNGs and multi-size ICO from the repository root with Node.js and
Sharp 0.35.4:

```powershell
npm install --no-save --prefix build/windows/icon-tools sharp@0.35.4
$env:NODE_PATH = "$PWD/build/windows/icon-tools/node_modules"
node assets/windows/generate-icons.cjs
pwsh windows/scripts/test-icons.ps1
```

The generator renders the plated tile for the default artwork and package
scales (100%, 200% and 400%). Unplated variants use lilac `#C5A8FF` on dark
shells and deep violet `#6226D9` on light shells. The native build runs the
icon regression checks with `-Test`.

After changing the artwork, inspect 16–48px icons on light and dark backgrounds,
then check a rebuilt app's taskbar, title bar, Start and Explorer icons. Keep
small details and the file distinct.

See Microsoft's [Windows app icon construction guidance](https://learn.microsoft.com/windows/apps/design/iconography/app-icon-construction).
