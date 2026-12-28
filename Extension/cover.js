// Lays Limit's screen over a page that is already open, so the page stays as it was: scrolled, half written, paused.
// The last minute already hints at it: a small sun goes down, then the page loses its colors, and at the end it turns into the evening.
// Loaded into guarded sites when their time ends, and always on YouTube, which also needs it for single videos.

globalThis.limitCover ??= (() => {
  const mine = " · Limit";
  const limit = new URL(chrome.runtime.getURL("")).origin, isCalm = matchMedia("(prefers-reduced-motion: reduce)").matches;
  const clear = { backdropFilter: "blur(0px) saturate(1) brightness(1)", opacity: 0 }, faded = { backdropFilter: "blur(0px) saturate(0.35) brightness(0.82)", opacity: 0.55 },
    gone = { backdropFilter: "blur(22px) saturate(0.25) brightness(0.6)", opacity: 1 };
  let host, layer, veil, tint, note, frame, kind, waiting, media = [], fading, title, marking, ending;

  /// After the extension was reloaded or updated, scripts of the old one live on in open pages, but nothing in them works.
  const isAlive = () => Boolean(chrome.runtime?.id);
  document.querySelectorAll("limit-cover").forEach((old) => old.remove());
  if (document.title.endsWith(mine)) document.title = document.title.slice(0, -mine.length);

  // MARK: The last minute

  /// The page can still be used. Everything here lets clicks through.
  function soon(service, until) {
    if (kind || ending?.until === until) return;
    calm(0);
    build(false);
    const label = document.createElement("span"), sky = document.createElement("i"), sun = document.createElement("i");
    note = document.createElement("div");
    note.role = "status";
    note.style.cssText = "position:absolute;top:18px;left:50%;translate:-50% 0;display:flex;align-items:center;gap:10px;padding:8px 18px 8px 9px;border-radius:99px;background:#17242be8;color:#fbf3e2;font:700 15px/1.3 ui-rounded,'SF Pro Rounded',system-ui,sans-serif;font-variant-numeric:tabular-nums;box-shadow:0 6px 24px #0004";
    sky.style.cssText = "position:relative;overflow:hidden;width:30px;height:30px;border-radius:50%;background:linear-gradient(#7fc4cf,#f6d9a4 60%,#1d5650 60%)";
    sun.style.cssText = "position:absolute;left:8px;top:3px;width:14px;height:14px;border-radius:50%;background:#ffd15c;clip-path:inset(0 0 0 0)";
    sky.append(sun);
    note.append(sky, label);
    layer.append(note);
    if (!isCalm) note.animate({ opacity: [0, 1], transform: ["translateY(-20px)", "none"] }, { duration: 900, easing: "ease-out" });
    const step = () => {
      if (!isAlive()) return calm(0);
      const left = Math.max(0, Math.ceil((until - Date.now()) / 1000)), depth = 14 * (1 - Math.min(left, 60) / 60);
      // Said once by screen readers, counted for the eyes only.
      label.textContent = left > 50 ? "1 minute left" : left > 0 ? `${left} s left` : "Finish this one";
      sun.style.top = `${3 + depth}px`;
      sun.style.clipPath = `inset(0 0 ${Math.max(0, depth - 0.5)}px 0)`;
      if (left <= 50) note.role = "presentation";
      if (left <= 30 && !ending.isFading) {
        ending.isFading = true;
        fade(faded, left * 1000);
      }
    };
    ending = { service, until, timer: setInterval(step, 500) };
    step();
  }

  /// There is more time after all.
  function calm(milliseconds = 1200) {
    if (!ending || kind) return;
    clearInterval(ending.timer);
    ending = undefined;
    const old = host;
    fade(clear, milliseconds).then(() => old.remove());
    note.animate({ opacity: 0 }, { duration: milliseconds, fill: "forwards" });
    host = undefined;
  }

  // Time can be added or given back on any device.
  chrome.storage.onChanged.addListener(({ status }) => {
    const service = ending && status?.newValue?.services.find((entry) => entry.id === ending.service);
    if (ending && status && (!service || (service.access === "open" && (service.until ?? Infinity) > Date.now() + 62_000))) calm();
  });

  // MARK: The cover

  function show(query, as = "time") {
    // The end of the time matters more than a single video.
    if (kind === as || kind === "time") return;
    kind = as;
    clearInterval(ending?.timer);
    ending = undefined;
    mark();
    quiet(as === "time" && !document.hidden ? 4500 : 0);
    // In the background only the sound stops. The evening falls when the user is back to see it.
    waiting = () => {
      if (document.hidden) return;
      removeEventListener("visibilitychange", waiting, true);
      open(query);
    };
    addEventListener("visibilitychange", waiting, true);
    waiting();
  }

  /// Limit on the Mac covers guarded tabs itself, unless the title says that this one is taken care of.
  function mark() {
    const set = () => {
      if (!isAlive()) return hide();
      if (frame && document.body) document.body.inert = true;
      if (document.title.endsWith(mine)) return;
      title = document.title;
      document.title += mine;
    };
    clearInterval(marking);
    marking = setInterval(set, 1000);
    set();
  }

  function open(query) {
    if (!host) build(true); else layer.style.pointerEvents = "auto";
    note?.animate({ opacity: 0 }, { duration: 600, fill: "forwards" });
    // The page underneath can't be clicked, typed into or reached with Tab.
    if (document.body) document.body.inert = true;
    document.activeElement?.blur();
    const isSlow = kind === "time" && !isCalm, darkened = fade(gone, isSlow ? 3200 : 500);
    frame = document.createElement("iframe");
    // Without the same color scheme the browser would paint the frame white.
    frame.style.cssText = "position:absolute;inset:0;width:100%;height:100%;border:0;background:none;color-scheme:dark;opacity:0";
    frame.title = "Limit";
    const current = frame, before = layer.querySelectorAll("iframe"), missing = setTimeout(() => {
      hide();
      chrome.runtime.sendMessage({ type: "coverFailed" });
    }, 5000);
    frame.ready = async () => {
      clearTimeout(missing);
      // The landscape shows through before the page is quite gone.
      await new Promise((resolve) => setTimeout(resolve, isSlow ? 1700 : 100));
      if (frame !== current) return;
      await current.animate({ opacity: [0, 1] }, { duration: isSlow ? 2600 : 600, easing: "ease-in-out", fill: "forwards" }).finished;
      await darkened;
      before.forEach((element) => element.remove());
      if (frame === current) veil.style.visibility = tint.style.visibility = "hidden";
    };
    frame.src = chrome.runtime.getURL(`gate.html?over=1&${query}`);
    layer.append(frame);
  }

  function build(isSolid) {
    host = document.createElement("limit-cover");
    layer = document.createElement("div");
    // On top of everything, also of the page's own dialogs and full screen.
    layer.popover = "manual";
    layer.style.cssText = `position:fixed;inset:0;width:100vw;height:100dvh;max-width:none;max-height:none;margin:0;padding:0;border:0;background:none;overflow:hidden;outline:none;pointer-events:${isSolid ? "auto" : "none"}`;
    veil = document.createElement("div");
    tint = document.createElement("div");
    veil.style.cssText = tint.style.cssText = "position:absolute;inset:0";
    tint.style.background = "linear-gradient(#252a5cb0,#9d4d7c80 55%,#ff9a6675)";
    tint.style.opacity = 0;
    layer.append(veil, tint);
    host.attachShadow({ mode: "closed" }).append(layer);
    document.documentElement.append(host);
    layer.showPopover();
  }

  /// Takes the colors out of the page, from however it looks now.
  function fade({ backdropFilter, opacity }, milliseconds) {
    const from = [getComputedStyle(veil).backdropFilter, getComputedStyle(tint).opacity], options = { duration: milliseconds, easing: "ease-in-out", fill: "forwards" };
    const start = from[0] && from[0] !== "none" ? from[0] : clear.backdropFilter;
    tint.animate({ opacity: [from[1], opacity] }, options);
    return veil.animate({ backdropFilter: [start, backdropFilter] }, options).finished;
  }

  /// With a kind, only that one. Slowly gives the page back when it was the user's choice.
  async function hide(only, isSlow = false) {
    if (!kind || (only && only !== kind)) return;
    removeEventListener("visibilitychange", waiting, true);
    clearInterval(marking);
    clearInterval(fading);
    if (document.title.endsWith(mine)) document.title = title;
    const [oldHost, oldFrame, oldNote, players] = [host, frame, note, media], milliseconds = isSlow && !isCalm ? 1800 : 0;
    if (oldHost) {
      layer.style.pointerEvents = "none";
      veil.style.visibility = tint.style.visibility = "visible";
      oldNote?.remove();
      const back = fade(clear, milliseconds);
      oldFrame?.animate({ opacity: 0 }, { duration: milliseconds * 0.7, easing: "ease-in-out", fill: "forwards" });
      back.then(() => oldHost.remove());
    }
    host = frame = note = kind = undefined;
    media = [];
    if (document.body) document.body.inert = false;
    for (const { element, volume, wasPlaying } of players) {
      if (!wasPlaying) { element.volume = volume; continue; }
      const start = performance.now();
      if (milliseconds) element.volume = 0;
      element.play().catch(() => {});
      const louder = setInterval(() => {
        const share = milliseconds ? Math.min(1, (performance.now() - start) / milliseconds) : 1;
        if (kind) return clearInterval(louder);
        element.volume = volume * share;
        if (share === 1) clearInterval(louder);
      }, 50);
    }
  }

  /// Turns sound down, then pauses.
  function quiet(milliseconds) {
    media = [...document.querySelectorAll("video, audio")].map((element) => ({ element, volume: element.volume, wasPlaying: !element.paused }));
    const start = performance.now();
    clearInterval(fading);
    const step = () => {
      const left = milliseconds ? Math.max(0, 1 - (performance.now() - start) / milliseconds) : 0;
      for (const { element, volume } of media) if (left > 0) element.volume = volume * left; else element.pause();
      if (left > 0) return;
      clearInterval(fading);
      fading = undefined;
      if (document.fullscreenElement) document.exitFullscreen().catch(() => {});
      if (document.pictureInPictureElement) document.exitPictureInPicture().catch(() => {});
    };
    fading = setInterval(step, 50);
    step();
  }

  // The next video in a playlist would start by itself.
  document.addEventListener("play", (event) => { if (kind && !fading) event.target.pause(); }, true);

  addEventListener("message", ({ source, origin, data }) => {
    if (!frame || source !== frame.contentWindow || origin !== limit) return;
    if (data === "ready") frame.ready();
    if (data === "done") hide(null, true);
    if (data === "home") location.assign("/");
  });
  chrome.runtime.onMessage.addListener((message, _, reply) => {
    if (message.type === "soon") soon(message.service, message.until);
    if (message.type !== "cover") return;
    show(`service=${message.service}`);
    reply(true);
  });
  return { show, hide };
})();
