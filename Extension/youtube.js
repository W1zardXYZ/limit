// Runs inside YouTube: no Shorts, and only videos that fit into the time left.

const cards = "ytd-rich-item-renderer, ytd-video-renderer, ytd-grid-video-renderer, ytd-compact-video-renderer, ytd-playlist-video-renderer, yt-lockup-view-model, ytm-video-with-context-renderer, ytm-compact-video-renderer, .ytp-ce-video, .ytp-videowall-still, .ytp-modern-videowall-still";
let video, until, accepted, notice;

const secondsLeft = () => (until == null ? Infinity : (until - Date.now()) / 1000);
/// The longest video, in seconds, that may be shown now.
const longest = () => Math.min(video?.hidesWhatDoesNotFit ? secondsLeft() : Infinity, video?.longestMinutes ? video.longestMinutes * 60 : Infinity);

function adopt(status) {
  const service = status?.services.find((entry) => entry.id === "youtube");
  video = status?.video;
  // Closed means nothing new fits. A video that is already running may still finish.
  until = service && service.access !== "open" ? 0 : service?.until;
  document.documentElement.toggleAttribute("data-limit-no-shorts", Boolean(video?.hidesShorts));
  scan();
}

/// "12:34" or "1:02:03" in seconds. Live streams and mixes have no length, so they never fit.
function length(card) {
  for (const badge of card.querySelectorAll("badge-shape, .ytBadgeShapeText, .yt-badge-shape__text, ytd-thumbnail-overlay-time-status-renderer, ytm-thumbnail-overlay-time-status-renderer, .ytp-ce-video-duration, .ytp-videowall-still-info-duration, .ytp-modern-videowall-still-info-duration")) {
    const match = badge.textContent.match(/(?:^|\s)(?:(\d+):)?(\d{1,2}):(\d{2})(?:\s|$)/);
    if (match) return Number(match[1] ?? 0) * 3600 + Number(match[2]) * 60 + Number(match[3]);
  }
  return Infinity;
}

function scan() {
  const limit = longest(), root = document.documentElement;
  if (limit === Infinity) root.removeAttribute("data-limit-fit");
  else root.setAttribute("data-limit-fit", limit < 60 ? "none" : "some");
  for (const card of document.querySelectorAll(cards)) card.toggleAttribute("data-limit-fits", limit === Infinity || length(card) <= limit);
  leaveShorts();
  checkPlayer();
}

function leaveShorts() {
  if (video?.hidesShorts && /^\/shorts(\/|$)/.test(location.pathname)) location.replace("https://www.youtube.com/");
}

// MARK: The player

const videoID = () => (location.pathname === "/watch" ? new URLSearchParams(location.search).get("v") : location.pathname.match(/^\/(?:live|embed)\/([^/]+)/)?.[1]);
const player = () => document.querySelector("#movie_player video, video.html5-main-video");
const isAd = () => Boolean(document.querySelector("#movie_player.ad-showing"));
const remaining = (element) => (element.duration - element.currentTime) / (element.playbackRate || 1);

/// Judged once per video, when its length is known. Afterwards it may finish.
function checkPlayer() {
  const id = videoID(), element = player(), limit = longest();
  if (!id || limit === Infinity) return dismiss();
  if (accepted === id) return dismiss();
  if (!element || isAd() || !(element.duration > 0)) return;
  if (remaining(element) <= limit + 3) { accepted = id; return dismiss(); }
  element.pause();
  refuse(element.duration, limit);
}

function refuse(duration, limit) {
  const minutes = (seconds) => Math.max(1, Math.round(seconds / 60));
  const text = Number.isFinite(duration) ? `This video is ${minutes(duration)} min long.` : "Live streams have no end.";
  const capped = video.longestMinutes && limit >= video.longestMinutes * 60;
  const why = capped ? `Your longest is ${video.longestMinutes} min.` : `You have ${minutes(limit)} min left.`;
  if (!notice) {
    notice = document.createElement("limit-notice");
    // The page's own styles reach this element, so everything visible is inside it.
    notice.style.cssText = "position: fixed !important; inset: 0 !important; z-index: 2147483647 !important; display: block !important;";
    const shadow = notice.attachShadow({ mode: "closed" });
    shadow.innerHTML = `<style>
      main { position: fixed; inset: 0; z-index: 2147483647; display: grid; place-items: center; background: #0f110f; color: #ede8da; font: 17px/1.5 system-ui; text-align: center; } main > div { max-width: 560px; padding: 20px; }
      h1 { font: 400 44px/1.1 ui-serif, "New York", Georgia, serif; margin: 0 0 12px; } p { margin: 0 0 28px; color: #a3a79c; }
      a { display: inline-block; background: #adbf9c; color: #10130f; font-weight: 600; border-radius: 99px; padding: 12px 24px; text-decoration: none; }
      a:focus-visible { outline: 2px solid #ede8da; outline-offset: 3px; }
    </style><main><div role="alertdialog" aria-labelledby="t"><h1 id="t">It doesn't fit</h1><p></p><a href="https://www.youtube.com/">Find something shorter</a></div></main>`;
    notice.text = shadow.querySelector("p");
    document.documentElement.append(notice);
    shadow.querySelector("a").focus();
  }
  notice.text.textContent = `${text} ${why}`;
}

function dismiss() {
  notice?.remove();
  notice = undefined;
}

// Capturing on the document sees every player, including ones YouTube swaps in later.
document.addEventListener("play", (event) => { if (notice) event.target.pause(); else checkPlayer(); }, true);
document.addEventListener("loadedmetadata", checkPlayer, true);
document.addEventListener("durationchange", checkPlayer, true);
document.addEventListener("ended", () => {
  // The next video should be a choice.
  if (!isAd()) document.querySelector('.ytp-autonav-toggle-button[aria-checked="true"]')?.click();
}, true);
document.addEventListener("yt-navigate-start", leaveShorts);
document.addEventListener("yt-navigate-finish", scan);

let queued = false;
new MutationObserver(() => {
  if (queued) return;
  queued = true;
  setTimeout(() => { queued = false; scan(); }, 150);
}).observe(document, { childList: true, subtree: true, characterData: true });
setInterval(scan, 5000);

chrome.runtime.onMessage.addListener((message, _, reply) => {
  if (message.type !== "timeLeftInVideo") return;
  const element = player();
  reply(element && !element.paused && accepted === videoID() ? remaining(element) : null);
});
chrome.storage.local.get("status").then(({ status }) => adopt(status));
chrome.storage.onChanged.addListener(({ status }) => { if (status) adopt(status.newValue); });
