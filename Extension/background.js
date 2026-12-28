import { isOpen, networkRules, serviceFor } from "./sites.js";

// Kept in storage, because the browser stops this script whenever it is idle.
//   connection: { server, key }, status: the server's last answer, offline: why it can't be reached
const stored = (...keys) => chrome.storage.local.get(keys);
// Private windows run their own copy of this script, but share the storage.
const seenKey = chrome.extension?.inIncognitoContext ? "seenPrivately" : "seen";

async function request(path, body) {
  const { connection } = await stored("connection");
  if (!connection) throw new Error("Limit isn't connected yet.");
  let response;
  try {
    response = await fetch(`${connection.server}/api/${path}`, {
      method: body ? "POST" : "GET",
      headers: { Authorization: `Bearer ${connection.key}` },
      body: body && JSON.stringify(body),
      signal: AbortSignal.timeout(["checkin", "chat", "model/test"].includes(path) ? 90_000 : path === "model/find" ? 15_000 : 8_000),
    });
  } catch {
    throw Object.assign(new Error("Can't reach your Limit server."), { offline: true });
  }
  const answer = await response.json().catch(() => ({}));
  if (!response.ok) throw new Error(answer.error?.message ?? `The server answered with error ${response.status}.`);
  return answer;
}

/// Asks the server what is open. Without an answer the last known state stays in force, and open sites still close on time.
async function refresh() {
  const { connection } = await stored("connection");
  if (!connection) return;
  try {
    await adopt(await request("status"));
  } catch (error) {
    await chrome.storage.local.set({ offline: error.message });
    const { status } = await stored("status");
    if (status) await enforce(status);
  }
}

async function adopt(status) {
  const { status: old } = await stored("status");
  const ended = old?.services.find((service) => service.id === "youtube")?.until;
  await chrome.storage.local.set({ status, offline: null, ...(ended && { youtubeEnded: ended }) });
  await enforce(status);
}

async function enforce(status) {
  const old = await chrome.declarativeNetRequest.getDynamicRules(), addRules = [];
  // One address the browser can't take would otherwise keep all of them out. Those left out are still caught in `check`.
  for (const rule of networkRules(status).slice(0, 900)) {
    const { regexFilter: regex } = rule.condition;
    if (!chrome.declarativeNetRequest.isRegexSupported || (await chrome.declarativeNetRequest.isRegexSupported({ regex, requireCapturing: true })).isSupported) addRules.push(rule);
  }
  await chrome.declarativeNetRequest.updateDynamicRules({ removeRuleIds: old.map((rule) => rule.id), addRules });
  const next = Math.min(...status.services.map((service) => service.until ?? Infinity).filter((time) => time > Date.now()));
  if (next < Infinity) chrome.alarms.create("closing", { when: next + 200 });
  if (next < Infinity && next - Date.now() > lastMinute) chrome.alarms.create("soon", { when: next - lastMinute + 100 });
  for (const tab of await chrome.tabs.query({})) await check(tab, status);
}

const lastMinute = 60_000;

/// Puts Limit in front of a tab whose site isn't open. A page that is already there gets covered and stays as it was.
/// One that is just loading, which the network rules can miss when it comes from the browser's cache, makes way for the pause screen.
async function check(tab, status, isLoading = false) {
  const service = serviceFor(tab.url, status.services);
  if (!service) return;
  if (isOpen(service)) {
    if (service.until && service.until - Date.now() <= lastMinute && !tab.discarded && !isLoading) await tell(tab.id, { type: "soon", service: service.id, until: service.until });
    return;
  }
  if (service.id === "youtube" && await finishesSoon(tab.id, service)) return;
  // The browser has put this one to sleep. Waking it goes through the network rules.
  if (tab.discarded) return;
  if (!isLoading && await cover(tab.id, service)) return;
  await replace(tab, service);
}

const replace = (tab, service) => chrome.tabs.update(tab.id, { url: chrome.runtime.getURL(`gate.html?service=${service.id}`) + "#" + tab.url }).catch(() => {});

async function cover(tabId, service) {
  return await tell(tabId, { type: "cover", service: service.id }) === true;
}

/// Speaks to the page, and brings along the script that understands it where it isn't there yet.
async function tell(tabId, message) {
  try {
    await chrome.scripting.executeScript({ target: { tabId }, files: ["cover.js"], injectImmediately: true });
    return await chrome.tabs.sendMessage(tabId, message, { frameId: 0 });
  } catch { return false; }
}

/// A video that fitted when it started may run up to two minutes over, for a short break in between.
async function finishesSoon(tabId, service) {
  const { youtubeEnded } = await stored("youtubeEnded");
  const over = Date.now() - (youtubeEnded ?? 0);
  if (service.access === "closed" || over < 0 || over > 120_000) return false;
  const left = await chrome.tabs.sendMessage(tabId, { type: "timeLeftInVideo" }).catch(() => null);
  if (!left || left > 120) return false;
  chrome.alarms.create("closing", { when: Math.min(Date.now() + left * 1000, youtubeEnded + 121_000) });
  return true;
}

/// Reports time spent on guarded sites, in steps of at most a minute. One at a time, so no step counts twice.
let counting = Promise.resolve();
const countUsage = () => (counting = counting.then(countStep).catch(() => {}));

async function countStep() {
  const { status, [seenKey]: seen } = await stored("status", seenKey);
  const now = Date.now(), current = status && await siteInUse(status, seen?.service);
  // Covered pages stay open, so only an open site keeps counting. A video that runs over still plays.
  const goesOn = current && (isOpen(current) || (await chrome.tabs.query({ audible: true })).some((tab) => serviceFor(tab.url, [current])));
  await chrome.storage.local.set({ [seenKey]: goesOn ? { service: current.id, at: now } : null });
  if (!current || seen?.service !== current.id) return;
  const seconds = Math.min((now - seen.at) / 1000, 60);
  if (seconds > 1) await adopt(await request("usage", { service: current.id, seconds })).catch(() => {});
}

/// A site that was in use still counts at the moment its time runs out.
async function siteInUse(status, before) {
  const window = await chrome.windows.getLastFocused().catch(() => null);
  const [front] = window?.focused ? await chrome.tabs.query({ active: true, windowId: window.id }) : [];
  // Safari can't tell.
  const isIdle = chrome.idle ? (await chrome.idle.queryState(60)) !== "active" : false;
  // A video keeps counting while it plays, even in the background.
  const tabs = [...(front && (!isIdle || front.audible) ? [front] : []), ...await chrome.tabs.query({ audible: true })];
  return tabs.map((tab) => serviceFor(tab.url, status.services)).find((service) => service && (isOpen(service) || service.id === before));
}

// MARK: Events

chrome.alarms.create("tick", { periodInMinutes: 0.5 });
chrome.runtime.onInstalled.addListener(({ reason }) => {
  if (reason === "install") chrome.tabs.create({ url: "welcome.html" });
  refresh();
});
chrome.runtime.onStartup.addListener(refresh);
chrome.alarms.onAlarm.addListener(async ({ name }) => {
  await countUsage();
  await refresh();
});

chrome.webNavigation.onCommitted.addListener(async ({ frameId, tabId, url }) => {
  if (frameId !== 0) return;
  const { status } = await stored("status");
  if (!status) return;
  await check({ id: tabId, url }, status, true);
  if (serviceFor(url, status.services)) await countUsage();
});

// Some sites change their address without loading a page, and only part of a site may be guarded.
chrome.webNavigation.onHistoryStateUpdated.addListener(async ({ frameId, tabId, url }) => {
  if (frameId !== 0) return;
  const { status } = await stored("status");
  if (status && serviceFor(url, status.services)) await check({ id: tabId, url }, status);
});

const answers = {
  status: async () => {
    // A slow server doesn't leave the pause screen empty. When its answer changes something, the screen hears of it.
    await Promise.race([refresh(), new Promise((resolve) => setTimeout(resolve, 1500))]);
    return stored("status", "offline");
  },
  // The pause screen's and settings page's way to the server. The key never leaves this script and storage.
  request: async ({ path, body }) => {
    const answer = await request(path, body);
    const status = path === "checkin" ? answer.status : answer.services ? answer : null;
    if (status) await adopt(status);
    else if (path === "sync") await refresh();
    return answer;
  },
  /// A six-digit code is exchanged for a key first.
  connect: async ({ server, key, name }) => {
    const before = await stored("connection");
    if (/^\d{3}\s?\d{3}$/.test(key)) key = await pair(server, key, name);
    await chrome.storage.local.set({ connection: { server, key } });
    try {
      await adopt(await request("status"));
    } catch (error) {
      if (before.connection) await chrome.storage.local.set(before); else await chrome.storage.local.remove("connection");
      throw error;
    }
  },
  /// Whether a Limit server answers there.
  find: async ({ server }) => fetch(`${server}/health`, { signal: AbortSignal.timeout(2_500) }).then(async (response) => response.ok && (await response.text()) === "ok").catch(() => false),
  closeTab: async (_, tab) => {
    // Closing the only tab would close the window.
    if ((await chrome.tabs.query({ windowId: tab.windowId })).length === 1) await chrome.tabs.create({ windowId: tab.windowId });
    await chrome.tabs.remove(tab.id);
  },
};

async function pair(server, code, name) {
  let response;
  try {
    response = await fetch(`${server}/pair`, { method: "POST", body: JSON.stringify({ code, name }), signal: AbortSignal.timeout(8_000) });
  } catch { throw Object.assign(new Error("Can't reach your Limit server."), { offline: true }); }
  const answer = await response.json().catch(() => ({}));
  if (!response.ok) throw new Error(response.status === 404 ? "This server is too old for codes. Update it, or use a device key." : answer.error?.message ?? `The server answered with error ${response.status}.`);
  return answer.key;
}

chrome.runtime.onMessage.addListener((message, sender, reply) => {
  // The page didn't let Limit's screen in.
  if (message.type === "coverFailed" && sender.tab && sender.frameId === 0) {
    stored("status").then(({ status }) => {
      const service = status && serviceFor(sender.tab.url, status.services);
      if (service && !isOpen(service)) replace(sender.tab, service);
    });
    return false;
  }
  // Web pages' content scripts read storage. Only Limit's own pages may ask for more.
  if (!answers[message.type] || !sender.url?.startsWith(chrome.runtime.getURL(""))) return false;
  answers[message.type](message, sender.tab).then((value) => reply({ value }), (error) => reply({ error: error.message, offline: error.offline }));
  return true;
});
