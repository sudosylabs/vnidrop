import { clamp01, curve, easeInOut, easeOut, mix, parts, put, reducedMotion, settle, span } from "@/lib/motion";

/** Scrolling moves the transfer from 0 to END. Whole numbers start the four steps. */
const END = 4.7;
const stepStarts = [0, 1, 2, 3, END];
/** Where a click on each step lands: the moment that explains it best. */
const stepTargets = [0.98, 1.9, 2.9, END];
const PHOTO_RATIO = 0.77;
/** The phone body, and the height it needs for its width. */
const PHONE_WIDTH = 434;
const PHONE_RATIO = 2.0876;
/** When each capture after the first replaces the one before it. */
const senderScreens = [0.86, 1, 2.02, 2.86, 4.4];
const receiverScreens = [1.8, 1.98, 3.04, 4.3];

/**
 * The page is the transfer: the headline splits into two sides, and scrolling carries the pictures across.
 * Without motion, or in a window too tall to scroll through or too short to show the scene, the steps jump between moments instead.
 */
export function startTransfer(track: HTMLElement): () => void {
  const one = (name: string) => parts(track, name, 1)[0];
  const scene = one("scene");
  const titles = parts(track, "title", 2);
  const intro = one("intro");
  const stage = one("stage");
  const footer = one("steps");
  const originals = parts(track, "original", 3);
  const copies = parts(track, "copy", 3);
  const seals = copies.map((copy) => parts(copy, "seal", 1)[0]);
  const invitation = one("invitation");
  const request = one("request");
  const phones = parts(track, "phone", 2);
  const screens = [parts(phones[0], "screen", 6), parts(phones[1], "screen", 5)];
  const trail = parts<SVGPathElement>(track, "trail", 1)[0];
  const buttons = parts<HTMLButtonElement>(track, "step", 4);
  const bars = parts(track, "bar", 4);

  const noScroll = window.matchMedia(`${reducedMotion}, (min-height: 2200px), (max-height: 520px)`);
  const still = window.matchMedia(reducedMotion);
  const abort = new AbortController();
  const { signal } = abort;

  let now = 0;
  let goal = 0;
  let entrance = 1;
  let frame = 0;
  let entranceFrame = 0;

  const scrolled = () =>
    clamp01(-track.getBoundingClientRect().top / Math.max(1, track.offsetHeight - scene.offsetHeight)) * END;

  function draw() {
    const narrow = window.innerWidth <= 800;
    const width = scene.clientWidth;
    const margin = intro.parentElement!.getBoundingClientRect().left - scene.getBoundingClientRect().left;
    const floor = footer.offsetTop;
    const apart = easeInOut(span(now, 0.08, 0.92));
    const top = narrow ? 136 : 156;

    // The phones stand behind the steps at first, then rise to be seen whole.
    const phoneWidth = narrow
      ? Math.min(172, (width - 2 * margin - 10) / 2)
      : Math.min((floor - top - 10) / PHONE_RATIO, width * 0.2);
    const unit = phoneWidth / PHONE_WIDTH;
    const phoneHeight = phoneWidth * PHONE_RATIO;
    scene.style.setProperty("--phone", `${phoneWidth}px`);
    const introEnd = intro.offsetTop + intro.offsetHeight;
    const centers = [
      mix(margin + phoneWidth / 2, narrow ? margin + phoneWidth / 2 : width * 0.235, apart),
      mix(width - margin - phoneWidth / 2, narrow ? width - margin - phoneWidth / 2 : width * 0.765, apart),
    ];
    const phoneTop = mix(
      narrow ? introEnd + 24 : intro.offsetTop + 34,
      narrow ? top + Math.max(0, (floor - top - phoneHeight) * 0.35) : top,
      apart,
    );
    phones.forEach((phone, side) => {
      phone.style.width = `${phoneWidth}px`;
      put(phone, centers[side] - phoneWidth / 2, phoneTop + (1 - easeOut(entrance)) * 70);
    });
    [senderScreens, receiverScreens].forEach((times, side) =>
      times.forEach((time, i) => {
        screens[side][i + 1].style.opacity = String(span(now, time, time + 0.1));
      }),
    );
    /** A point on a phone, given in the phone's own points. */
    const on = (side: number, x: number, y: number) =>
      [centers[side] - phoneWidth / 2 + x * unit, phoneTop + y * unit] as const;

    const placePhoto = (photo: HTMLElement, x: number, y: number, size: number, scale: number, turn: number, opacity: number) => {
      const height = size * PHOTO_RATIO;
      photo.style.width = `${size}px`;
      photo.style.height = `${height}px`;
      put(photo, x - size / 2, y - height / 2, scale, turn, opacity);
    };

    // The headline becomes the names of the two sides.
    titles.forEach((title, side) => {
      // On a phone the halves start on two lines, so they shrink and part before they share one.
      const across = narrow ? easeInOut(span(now, 0.04, 0.5)) : apart;
      const down = narrow ? easeInOut(span(now, 0.36, 0.92)) : apart;
      put(
        title,
        (centers[side] - phoneWidth / 2 - title.offsetLeft) * across,
        ((narrow ? phoneTop - 38 : 98) - title.offsetTop) * down,
        mix(1, narrow ? 0.46 : 0.4, across),
      );
    });
    const gone = span(now, 0.02, 0.32);
    intro.style.opacity = String(1 - gone);
    intro.style.transform = `translateY(${-30 * gone}px)`;
    intro.style.visibility = gone === 1 ? "hidden" : "visible";

    // The pictures go into the first phone and become rows in its list.
    const room = floor - introEnd;
    const size = narrow
      ? Math.min(128, room * 0.5)
      : Math.max(90, Math.min(230, (width - 2 * margin - 2 * phoneWidth - 60) / 2.75, (room - 44) / PHOTO_RATIO));
    const pileY = narrow ? introEnd + 16 + (room - 16) * 0.56 : introEnd + room * 0.52;
    originals.forEach((photo, i) => {
      const k = easeInOut(span(now, 0.1 + i * 0.09, 0.74 + i * 0.09));
      const drop = entrance < 1 ? settle(span(entrance, 0.1 + i * 0.14, 0.7 + i * 0.1)) : 1;
      const row = on(0, 63, 227 + i * 70.3);
      placePhoto(
        photo,
        mix(width / 2 + (i - 1) * size * (narrow ? 0.62 : 0.88), row[0], k),
        mix(pileY + (i === 1 ? 8 : -6), row[1], k) - Math.sin(k * Math.PI) * (narrow ? 20 : 46) + (1 - drop) * 80,
        size,
        mix(1, (30 * unit) / size, k) * mix(0.9, 1, drop),
        mix([-5, 3, -3][i] * (2 - drop), 0, k),
        clamp01(drop * 1.6) * (1 - span(now, 0.9, 0.98)),
      );
    });

    // The invitation leaves the first phone and is read by the second.
    {
      const k = easeInOut(span(now, 1.16, 1.76));
      const size = narrow ? 132 : 210;
      const from = on(0, 217, 302);
      const to = on(1, 217, 300);
      const small = (221 * unit) / size;
      const lift = Math.sin(k * Math.PI);
      invitation.style.width = `${size}px`;
      put(
        invitation,
        mix(from[0], to[0], k) - size / 2,
        mix(from[1], to[1], k) + lift * (narrow ? 60 : -20) - invitation.offsetHeight / 2,
        small + (1 - small) * lift,
        0,
        span(now, 1.1, 1.18) * (1 - span(now, 1.72, 1.84)),
      );
    }

    // The request comes out of the first phone so it can be read, and goes back once it is approved.
    {
      const k = easeInOut(span(now, 2.14, 2.5)) * (1 - easeInOut(span(now, 2.8, 3.04)));
      const size = narrow ? 270 : 350;
      const height = size * 0.4717;
      const from = on(0, 217, 467);
      request.style.width = `${size}px`;
      request.style.height = `${height}px`;
      request.style.borderRadius = `${size * 0.115}px`;
      put(
        request,
        mix(from[0], width / 2, k) - size / 2,
        mix(from[1], phoneTop + phoneHeight * (narrow ? 0.66 : 0.5), k) - height / 2,
        mix((318 * unit) / size, 1, k),
        0,
        span(now, 2.12, 2.14) * (1 - span(now, 3.02, 3.04)),
      );
    }

    // Copies cross, sealed on the way, and land on the second phone.
    const from = on(0, 217, 560);
    const to = on(1, 217, 560);
    const via = [width / 2, narrow ? phoneTop + phoneHeight * 1.02 : phoneTop - phoneHeight * 0.12];
    const copySize = narrow ? 120 : 200;
    const landing = [[-104, -50, -7], [96, -20, 6], [-6, 96, -2]];
    let lead = 0;
    copies.forEach((copy, i) => {
      const start = 3.08 + i * 0.3;
      const k = easeInOut(span(now, start, start + 0.95));
      const land = easeInOut(span(k, 0.6, 1));
      lead = Math.max(lead, k);
      placePhoto(
        copy,
        curve(from[0], via[0], to[0], k) + landing[i][0] * unit * land,
        curve(from[1], via[1], to[1], k) + landing[i][1] * unit * land,
        copySize,
        mix(0.35, (264 * unit) / copySize, k) + Math.sin(k * Math.PI) * (narrow ? 0.1 : 0.12),
        landing[i][2] * k,
        span(k, 0, 0.06),
      );
      seals[i].style.opacity = String(span(k, 0.02, 0.12) * (1 - span(k, 0.8, 0.95)));
    });
    // The line is the curve up to the leading copy, so it always ends under it.
    trail.setAttribute(
      "d",
      `M${from}Q${mix(from[0], via[0], lead)} ${mix(from[1], via[1], lead)} ` +
        `${curve(from[0], via[0], to[0], lead)} ${curve(from[1], via[1], to[1], lead)}`,
    );
    trail.style.opacity = String(lead > 0 ? 1 - span(now, 4.3, 4.65) : 0);

    buttons.forEach((button, i) => {
      bars[i].style.transform = `scaleX(${span(now, stepStarts[i], stepStarts[i + 1])})`;
      const current = now >= stepStarts[i] && (now < stepStarts[i + 1] || i === buttons.length - 1);
      button.setAttribute("aria-current", current ? "step" : "false");
    });
  }

  let last = 0;
  // Follows the scroll position closely rather than exactly, which smooths a mouse wheel's jumps.
  function follow(time: number) {
    frame = 0;
    const elapsed = Math.min(0.25, Math.max(0.008, (time - last) / 1000));
    last = time;
    const left = goal - now;
    now = Math.abs(left) < 0.002 ? goal : now + left * (1 - Math.exp(-9 * elapsed));
    draw();
    if (now !== goal) frame = requestAnimationFrame(follow);
  }

  function aim() {
    if (noScroll.matches) return;
    goal = scrolled();
    if (!frame && goal !== now) {
      last = performance.now() - 16;
      frame = requestAnimationFrame(follow);
    }
  }

  function goTo(step: number) {
    const target = stepTargets[step];
    if (!noScroll.matches) {
      const distance = (target / END) * (track.offsetHeight - scene.offsetHeight);
      window.scrollTo({ top: window.scrollY + track.getBoundingClientRect().top + distance, behavior: "smooth" });
      return;
    }
    cancelAnimationFrame(frame);
    frame = 0;
    if (still.matches) {
      now = goal = target;
      draw();
      return;
    }
    const from = now;
    const began = performance.now();
    const duration = Math.max(0.5, Math.abs(target - from) * 1.1) * 1000;
    const travel = (time: number) => {
      const k = clamp01((time - began) / duration);
      now = goal = mix(from, target, k);
      draw();
      frame = k < 1 ? requestAnimationFrame(travel) : 0;
    };
    frame = requestAnimationFrame(travel);
  }

  buttons.forEach((button, i) => button.addEventListener("click", () => goTo(i), { signal }));
  window.addEventListener("scroll", aim, { passive: true, signal });
  noScroll.addEventListener("change", () => {
    if (!noScroll.matches) now = goal = scrolled();
    draw();
  }, { signal });
  // Also runs when the fonts arrive, because the headline and lead change height.
  const resized = new ResizeObserver(() => {
    draw();
    aim();
  });
  resized.observe(scene);
  resized.observe(intro);

  function open() {
    if (signal.aborted) return;
    if (!noScroll.matches) now = goal = scrolled();
    if (!still.matches && now < 0.05) {
      entrance = 0;
      const began = performance.now() + 60;
      const enter = (time: number) => {
        entrance = clamp01((time - began) / 950);
        draw();
        if (entrance < 1) entranceFrame = requestAnimationFrame(enter);
      };
      entranceFrame = requestAnimationFrame(enter);
    }
    draw();
    stage.dataset.ready = "";
  }

  draw();
  // The entrance waits for the pictures it shows, so no empty frames drop in. A slow connection still gets the scene.
  const first = [...originals, screens[0][0], screens[1][0]].flatMap((part) => [...part.querySelectorAll("img")]);
  void Promise.race([
    Promise.allSettled(first.map((image) => image.decode())),
    new Promise((resolve) => window.setTimeout(resolve, 2500)),
  ]).then(open);

  return () => {
    abort.abort();
    resized.disconnect();
    cancelAnimationFrame(frame);
    cancelAnimationFrame(entranceFrame);
  };
}
