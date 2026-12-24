import { clamp01, easeInOut, mix, parts, put, reducedMotion, span } from "@/lib/motion";

/** The photo's height for its width. */
const RATIO = 0.77;
/** Seconds the relay takes to join or leave the line, and the file to cross. */
const BEND = 0.45;
const START = 0.25;
const CROSSING = 3.1;

export type RoutePlayer = { play: (relay: boolean) => void; stop: () => void };

/** One file crosses between two devices. With a relay, the line bends through it. */
export function createRoute(line: HTMLElement): RoutePlayer {
  const one = <T extends Element = HTMLElement>(name: string) => parts<T>(line, name, 1)[0];
  const ends = parts(line, "end", 2);
  const prints = parts(line, "print", 2);
  const slot = one("slot");
  const file = one("file");
  const filePhoto = parts(file, "moving", 1)[0];
  const seal = one("seal");
  const relay = one("relay");
  const trail = one<SVGPathElement>("trail");
  const done = one<SVGPathElement>("done");
  const still = window.matchMedia(reducedMotion);

  let bend = 0;
  let progress = 0;
  let frame = 0;

  function draw() {
    const narrow = window.innerWidth <= 800;
    const width = line.clientWidth;
    const end = narrow ? 128 : 248;
    const endHeight = end * RATIO;
    const size = narrow ? 84 : 124;
    const height = size * RATIO;
    const fromY = narrow ? 0 : 70;
    const toX = width - end;
    const toY = narrow ? 280 : 70;
    put(ends[0], 0, fromY);
    put(ends[1], toX, toY);
    [...prints, slot].forEach((element) => { element.style.height = `${endHeight}px`; });

    const inset = narrow ? 12 : 22;
    const a = [end + inset, fromY + endHeight / 2];
    const b = [toX - inset, toY + endHeight / 2];
    const middle = [width / 2, narrow ? (a[1] + b[1]) / 2 : a[1] - 104 * bend];
    const path = narrow
      ? `M${a}C${width - 20} ${a[1]} ${width - 20} ${middle[1]} ${middle}S${20} ${b[1]} ${b}`
      : `M${a}C${mix(a[0], middle[0], 0.5)} ${a[1]} ${mix(a[0], middle[0], 0.5)} ${middle[1]} ${middle}` +
        `S${mix(middle[0], b[0], 0.5)} ${b[1]} ${b}`;
    trail.setAttribute("d", path);
    done.setAttribute("d", path);
    const length = trail.getTotalLength();
    const along = easeInOut(span(progress, 0.14, 0.84));
    done.style.strokeDasharray = String(length);
    done.style.strokeDashoffset = String(length * (1 - along));
    done.style.opacity = along > 0 ? "1" : "0";
    relay.style.transform =
      `translate(${middle[0]}px,${middle[1]}px) translate(-50%,-50%) scale(${mix(0.6, 1, bend)})`;
    relay.style.opacity = String(bend);

    // The file lifts off the first photo, follows the line, and becomes the second.
    const point = trail.getPointAtLength(length * along);
    let { x, y } = point;
    let scale = 1;
    const leave = easeInOut(span(progress, 0.02, 0.16));
    const land = easeInOut(span(progress, 0.84, 0.98));
    if (progress < 0.16) {
      x = mix(end / 2, a[0], leave);
      y = mix(fromY + endHeight / 2, a[1], leave);
      scale = mix(end / size, 1, leave);
    } else if (progress > 0.84) {
      x = mix(b[0], toX + end / 2, land);
      y = mix(b[1], toY + endHeight / 2, land);
      scale = mix(1, end / size, land);
    }
    const arrived = progress >= 0.985;
    file.style.width = `${size}px`;
    file.style.height = `${height}px`;
    filePhoto.style.height = `${height}px`;
    put(file, x - size / 2, y - height / 2, scale, 0, progress > 0 && !arrived ? 1 : 0);
    seal.style.opacity = String(span(progress, 0.1, 0.18) * (1 - span(progress, 0.8, 0.9)));
    prints[1].style.opacity = arrived ? "1" : "0";
  }

  function play(viaRelay: boolean) {
    cancelAnimationFrame(frame);
    const from = bend;
    const to = viaRelay ? 1 : 0;
    if (still.matches) {
      bend = to;
      progress = 1;
      draw();
      return;
    }
    const began = performance.now();
    const step = (time: number) => {
      const seconds = (time - began) / 1000;
      bend = mix(from, to, easeInOut(clamp01(seconds / BEND)));
      progress = clamp01((seconds - START) / CROSSING);
      draw();
      if (progress < 1) frame = requestAnimationFrame(step);
    };
    frame = requestAnimationFrame(step);
  }

  const resized = new ResizeObserver(draw);
  resized.observe(line);
  if (still.matches) progress = 1;
  draw();

  return {
    play,
    stop() {
      cancelAnimationFrame(frame);
      resized.disconnect();
    },
  };
}
