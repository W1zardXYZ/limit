// Lays Limit's screen over a page that is already open, so the page stays as it was: scrolled, half written, paused.
// Loaded into guarded sites when their time ends, and always on YouTube, which also needs it for single videos.

globalThis.limitCover ??= (() => {
  const limit = new URL(chrome.runtime.getURL("")).origin;
  let host, frame, kind, waiting, media = [], fading;

  function show(query, as = "time") {
    // The end of the time matters more than a single video.
    if (kind === as || kind === "time") return;
    kind = as;
    quiet(as === "time" && !document.hidden ? 3500 : 0);
    // In the background only the sound stops. The evening falls when the user is back to see it.
    waiting = () => {
      if (document.hidden) return;
      removeEventListener("visibilitychange", waiting, true);
      open(query);
    };
    addEventListener("visibilitychange", waiting, true);
    waiting();
  }

  function open(query) {
    if (!host) build();
    const missing = setTimeout(() => {
      hide();
      chrome.runtime.sendMessage({ type: "coverFailed" });
    }, 4000);
    frame.ready = () => clearTimeout(missing);
    frame.src = chrome.runtime.getURL(`gate.html?over=1&${query}`);
  }

  function build() {
    host = document.createElement("limit-cover");
    const layer = document.createElement("div");
    // On top of everything, also of the page's own dialogs and full screen.
    layer.popover = "manual";
    layer.style.cssText = "position:fixed;inset:0;width:100vw;height:100dvh;max-width:none;max-height:none;margin:0;padding:0;border:0;background:none;overflow:hidden;outline:none";
    frame = document.createElement("iframe");
    // Without the same color scheme the browser would paint the frame white.
    frame.style.cssText = "display:block;width:100%;height:100%;border:0;background:none;color-scheme:dark";
    frame.title = "Limit";
    layer.append(frame);
    host.attachShadow({ mode: "closed" }).append(layer);
    document.documentElement.append(host);
    layer.showPopover();
    // The page underneath can't be clicked, typed into or reached with Tab.
    if (document.body) document.body.inert = true;
    document.activeElement?.blur();
  }

  /// With a kind, only that one.
  function hide(only) {
    if (!kind || (only && only !== kind)) return;
    removeEventListener("visibilitychange", waiting, true);
    host?.remove();
    host = kind = undefined;
    if (document.body) document.body.inert = false;
    clearInterval(fading);
    for (const { element, volume, wasPlaying } of media) {
      element.volume = volume;
      if (wasPlaying) element.play().catch(() => {});
    }
    media = [];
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
    if (data === "done") hide();
    if (data === "home") location.assign("/");
  });
  chrome.runtime.onMessage.addListener((message, _, reply) => {
    if (message.type !== "cover") return;
    show(`service=${message.service}`);
    reply(true);
  });
  return { show, hide };
})();
