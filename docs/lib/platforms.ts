/** The visitor's platform, and the id of its section on the download page. */
export type PlatformId = "windows" | "macos" | "linux" | "ios" | "android";

/**
 * What the published release needs. These belong to the public downloads, not to the source on
 * master, so change them together with the release that raises them.
 */
export const platforms: readonly { id: PlatformId; name: string; needs: string }[] = [
  { id: "windows", name: "Windows", needs: "Windows 10 version 2004 or later" },
  { id: "macos", name: "Mac", needs: "macOS 15 or later" },
  { id: "linux", name: "Linux", needs: "Ubuntu 24.04 or later, or Fedora 43" },
  { id: "ios", name: "iPhone and iPad", needs: "iOS or iPadOS 18.2 or later" },
  { id: "android", name: "Android", needs: "Android 7 or later" },
];

/**
 * Runs before the first paint and marks the page with the visitor's platform, so the download page
 * can lead with it without moving anything afterward. An unknown platform leaves no mark. An iPad
 * calls itself a Mac, and only its touch screen tells them apart.
 */
export const markPlatform = `(function(){var u=navigator.userAgent;var p=/Android/.test(u)?"android":/iPhone|iPad|iPod/.test(u)||/Macintosh/.test(u)&&navigator.maxTouchPoints>1?"ios":/Macintosh/.test(u)?"macos":/Windows NT/.test(u)?"windows":/Linux/.test(u)&&!/CrOS/.test(u)?"linux":"";if(p)document.documentElement.dataset.platform=p})()`;
