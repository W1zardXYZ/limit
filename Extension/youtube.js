// Runs inside YouTube: no Shorts, and only videos that fit: into the time left, the chosen lengths and, if wanted, the subscriptions.

const cards = "ytd-rich-item-renderer, ytd-video-renderer, ytd-grid-video-renderer, ytd-compact-video-renderer, ytd-playlist-video-renderer, yt-lockup-view-model, ytm-video-with-context-renderer, ytm-compact-video-renderer, .ytp-ce-video, .ytp-videowall-still, .ytp-modern-videowall-still";
let video, until, accepted;

const secondsLeft = () => (until == null ? Infinity : (until - Date.now()) / 1000);
/// The longest video, in seconds, that may be shown now.
const longest = () => Math.min(video?.hidesWhatDoesNotFit ? secondsLeft() : Infinity, video?.longestMinutes ? video.longestMinutes * 60 : Infinity);

/// The shortest one, in seconds.
const shortest = () => video?.shortestSeconds ?? 0;

function adopt(status) {
  const service = status?.services.find((entry) => entry.id === "youtube");
  video = status?.video;
  // Closed means nothing new fits. A video that is already running may still finish.
  until = service && service.access !== "open" ? 0 : service?.until;
  document.documentElement.toggleAttribute("data-limit-no-shorts", Boolean(video?.hidesShorts));
  if (video?.onlySubscriptions) limitVideos.load(scan);
  scan();
}

/// "12:34" or "1:02:03" in seconds. Live streams and mixes have no length, so they never fit a longest one.
function length(card) {
  for (const badge of card.querySelectorAll("badge-shape, .ytBadgeShapeText, .yt-badge-shape__text, ytd-thumbnail-overlay-time-status-renderer, ytm-thumbnail-overlay-time-status-renderer, .ytp-ce-video-duration, .ytp-videowall-still-info-duration, .ytp-modern-videowall-still-info-duration")) {
    const match = badge.textContent.match(/(?:^|\s)(?:(\d+):)?(\d{1,2}):(\d{2})(?:\s|$)/);
    if (match) return Number(match[1] ?? 0) * 3600 + Number(match[2]) * 60 + Number(match[3]);
  }
  return Infinity;
}

function scan() {
  const limit = longest(), root = document.documentElement;
  if (limit === Infinity && !shortest() && !video?.onlySubscriptions) root.removeAttribute("data-limit-fit");
  else root.setAttribute("data-limit-fit", limit < Math.max(60, shortest()) ? "none" : "some");
  for (const card of document.querySelectorAll(cards)) card.toggleAttribute("data-limit-fits", fits(card, limit));
  leaveFeeds();
  checkPlayer();
}

function fits(card, limit) {
  const seconds = length(card);
  return (limit === Infinity || seconds <= limit) && seconds >= shortest() && (!video?.onlySubscriptions || limitVideos.includes(card));
}

/// Shorts, and with only subscriptions also the home page, which is made of suggestions.
function leaveFeeds() {
  if (video?.hidesShorts && /^\/shorts(\/|$)/.test(location.pathname)) location.replace("/");
  else if (video?.onlySubscriptions && location.pathname === "/") location.replace("/feed/subscriptions");
}

// MARK: The player

const videoID = () => (location.pathname === "/watch" ? new URLSearchParams(location.search).get("v") : location.pathname.match(/^\/(?:live|embed)\/([^/]+)/)?.[1]);
const player = () => document.querySelector("#movie_player video, video.html5-main-video");
const isAd = () => Boolean(document.querySelector("#movie_player.ad-showing"));
const remaining = (element) => (element.duration - element.currentTime) / (element.playbackRate || 1);

/// Judged once per video, as soon as its length is known. Afterwards it may finish.
function checkPlayer() {
  const id = videoID(), element = player(), limit = longest();
  if (!id || accepted === id || (limit === Infinity && !shortest() && !video?.onlySubscriptions)) return dismiss();
  const about = limitVideos.about(id, checkPlayer);
  if (video.onlySubscriptions && about?.isFollowed === false) return refuse("channel");
  // The player knows best, but during an ad it only knows the ad.
  const isReady = element?.duration > 0 && !isAd(), length = isReady ? element.duration : about?.seconds || NaN;
  if (Number.isNaN(length)) return;
  const seconds = Number.isFinite(length) ? Math.round(length) : 0;
  if ((isReady ? remaining(element) : length) > limit + 3) {
    const isCapped = video.longestMinutes && limit >= video.longestMinutes * 60;
    return refuse("long", { seconds, ...(isCapped ? { most: video.longestMinutes } : { left: Math.max(0, Math.round(limit / 60)) }) });
  }
  if (seconds && seconds < shortest()) return refuse("short", { seconds, least: shortest() });
  if (isReady && (about || !video.onlySubscriptions)) accepted = id;
  dismiss();
}

function refuse(why, details) {
  limitCover.show(new URLSearchParams({ service: "youtube", view: "misfit", why, ...details }), "video");
}

const dismiss = () => limitCover.hide("video");

// Capturing on the document sees every player, including ones YouTube swaps in later.
document.addEventListener("play", checkPlayer, true);
document.addEventListener("loadedmetadata", checkPlayer, true);
document.addEventListener("durationchange", checkPlayer, true);
document.addEventListener("ended", () => {
  // The next video should be a choice.
  if (!isAd()) document.querySelector('.ytp-autonav-toggle-button[aria-checked="true"]')?.click();
}, true);
document.addEventListener("yt-navigate-start", leaveFeeds);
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
