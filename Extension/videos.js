// What Limit knows about YouTube videos: which channels the user follows, and how long a video is. YouTube hands over only the
// first part of the subscriptions, so the rest is learned from the subscriptions page and from videos as they are opened.
// Kept on this browser, never sent to the Limit server.

globalThis.limitVideos ??= (() => {
  /// Channels by address ("/@name") and by name, because some lists show only one of the two.
  let known = new Set(), listedAt = 0, isLoaded = false, onChange = () => {}, timer;
  const videos = new Map();
  const simple = (text) => decodeURIComponent(text).trim().toLowerCase();
  const address = (link) => link?.match(/^(?:https?:\/\/(?:www\.|m\.)?youtube\.com)?(\/(?:@|channel\/|c\/|user\/)[^/?#]+)/)?.[1];

  const save = () => chrome.storage.local.set({ subscriptions: { at: listedAt, channels: [...known] } });

  function learn(...channels) {
    const fresh = channels.filter(Boolean).map(simple).filter((channel) => channel && !known.has(channel));
    if (!fresh.length) return;
    fresh.forEach((channel) => known.add(channel));
    // Many can come at once, one per video on the page.
    clearTimeout(timer);
    timer = setTimeout(() => { save(); onChange(); }, 200);
  }

  function* find(value, key) {
    if (!value || typeof value !== "object") return;
    if (value[key]) yield value[key];
    for (const child of Object.values(value)) yield* find(child, key);
  }

  async function load(changed) {
    onChange = changed;
    if (isLoaded) return;
    isLoaded = true;
    const { subscriptions } = await chrome.storage.local.get("subscriptions");
    known = new Set(subscriptions?.channels);
    listedAt = subscriptions?.at ?? 0;
    onChange();
    if (Date.now() - listedAt < 12 * 3600_000) return;
    try {
      const page = await (await fetch("/feed/channels")).text();
      const data = JSON.parse(page.match(/ytInitialData\s*=\s*(\{.+?\});\s*<\/script>/s)[1]);
      const channels = [...find(data, "channelRenderer")];
      if (!channels.length) return;
      listedAt = Date.now();
      learn(...channels.flatMap(({ title, navigationEndpoint: { browseEndpoint } = {} }) => [title?.simpleText, browseEndpoint?.canonicalBaseUrl, browseEndpoint?.browseId && `/channel/${browseEndpoint.browseId}`]));
    } catch {} // Signed out, or YouTube changed the page. What was learned before still counts.
  }

  function channelsOf(card) {
    const links = [...card.querySelectorAll('a[href^="/@"], a[href^="/channel/"], a[href^="/c/"], a[href^="/user/"]')].map((link) => address(link.getAttribute("href")));
    const name = card.querySelector("ytd-channel-name #text, .ytContentMetadataViewModelMetadataRow, .yt-content-metadata-view-model__metadata-row, .ytmBadgeAndBylineRendererItemByline")?.textContent;
    return links.length ? links : [name];
  }

  function includes(card) {
    if (location.pathname === "/feed/subscriptions") {
      learn(...channelsOf(card).filter((channel) => channel?.startsWith("/")));
      return true;
    }
    // On a channel's own page the videos don't repeat whose they are.
    const page = address(location.pathname);
    return (page ? [page] : channelsOf(card)).some((channel) => channel && known.has(simple(channel)));
  }

  /// What YouTube's page says about a video: whether its channel is followed, and its length in seconds, 0 for live streams.
  /// Known before an ad ends. `undefined` until YouTube has answered.
  function about(id, changed) {
    if (!videos.has(id)) {
      videos.set(id, undefined);
      fetch(`/watch?v=${encodeURIComponent(id)}`).then((response) => response.text()).then((page) => {
        const owner = address(page.match(/"ownerProfileUrl":"([^"]+)"/)?.[1]);
        const state = page.match(/"subscribed":(true|false)/)?.[1];
        if (state === "true") learn(owner);
        // Known, but no longer followed.
        if (state === "false" && owner && known.delete(simple(owner))) save();
        videos.set(id, { isFollowed: state ? state === "true" : !owner || known.has(simple(owner)), seconds: Number(page.match(/"lengthSeconds":"(\d+)"/)?.[1]) || 0 });
      }).catch(() => videos.set(id, { isFollowed: true, seconds: 0 })).finally(changed);
    }
    return videos.get(id);
  }

  return { load, includes, about };
})();
