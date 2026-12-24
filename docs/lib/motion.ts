/** Shared arithmetic for the moving parts. Every scene is a pure function of time, so it can pause, jump and be checked at any moment. */

export const clamp01 = (x: number) => Math.min(1, Math.max(0, x));
/** How far `t` has come from `from` to `to`, 0 to 1. */
export const span = (t: number, from: number, to: number) => clamp01((t - from) / (to - from));
export const mix = (a: number, b: number, k: number) => a + (b - a) * k;
/** A point on the quadratic curve from `a` to `c`, pulled toward `b`. */
export const curve = (a: number, b: number, c: number, k: number) =>
  (1 - k) * (1 - k) * a + 2 * (1 - k) * k * b + k * k * c;

export const easeInOut = (x: number) => (x < 0.5 ? 4 * x * x * x : 1 - Math.pow(-2 * x + 2, 3) / 2);
export const easeOut = (x: number) => 1 - Math.pow(1 - x, 3);
/** Overshoots a little before settling, like a print dropped on a table. */
export const settle = (x: number) => 1 + 2.2 * Math.pow(x - 1, 3) + 1.2 * Math.pow(x - 1, 2);

export function put(element: HTMLElement, x: number, y: number, scale = 1, rotate = 0, opacity?: number) {
  element.style.transform =
    `translate(${x.toFixed(2)}px,${y.toFixed(2)}px) rotate(${rotate.toFixed(2)}deg) scale(${scale.toFixed(4)})`;
  if (opacity !== undefined) element.style.opacity = opacity.toFixed(3);
}

export const reducedMotion = "(prefers-reduced-motion: reduce)";

/** Finds elements by the `data-part` they play. Throws when one is missing, so a markup change cannot silently stop a scene. */
export function parts<T extends Element = HTMLElement>(root: ParentNode, name: string, count: number): T[] {
  const found = [...root.querySelectorAll<T>(`[data-part="${name}"]`)];
  if (found.length !== count) throw new Error(`Expected ${count} "${name}" parts, found ${found.length}`);
  return found;
}
