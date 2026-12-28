import { isOpen, networkRules, serviceFor } from "./sites.js";

// Kept in storage, because the browser stops this script whenever it is idle.
//   connection: { server, key }, status: the server's last answer, offline: why it can't be reached
const stored = (...keys) => chrome.storage.local.get(keys);

async function request(path, body) {
  const { connection } = await stored("connection");
  if (!connection) throw new Error("Limit isn't connected yet.");
  let response;
  try {
    response = await fetch(`${connection.server}/api/${path}`, {
      method: body ? "POST" : "GET",
      headers: { Authorization: `Bearer ${connection.key}` },
      body: body && JSON.stringify(body),
      signal: AbortSignal.timeout(path === "checkin" ? 90_000 : 8_000),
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
  const old = await chrome.declarativeNetRequest.getDynamicRules();
  await chrome.declarativeNetRequest.updateDynamicRules({ removeRuleIds: old.map((rule) => rule.id), addRules: networkRules(status) });
  const next = Math.min(...status.services.map((service) => service.until ?? Infinity).filter((time) => time > Date.now()));
  if (next < Infinity) chrome.alarms.create("closing", { when: next + 200 });
  for (const tab of await chrome.tabs.query({})) await check(tab, status);
}

/// Sends a tab to the pause screen if its site isn't open. Catches what the network rules can't see,
/// such as pages from the browser's cache.
async function check(tab, status) {
  const service = serviceFor(tab.url, status.services);
  if (!service || isOpen(service)) return;
  if (service.id === "youtube" && await finishesSoon(tab.id, service)) return;
  await chrome.tabs.update(tab.id, { url: chrome.runtime.getURL(`gate.html?service=${service.id}`) + "#" + tab.url }).catch(() => {});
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
  const { status, seen } = await stored("status", "seen");
  const now = Date.now(), current = status && await siteInUse(status, seen?.service);
  await chrome.storage.local.set({ seen: current ? { service: current.id, at: now } : null });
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
  if (reason === "install") chrome.runtime.openOptionsPage();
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
  await check({ id: tabId, url }, status);
  if (serviceFor(url, status.services)) await countUsage();
});

const answers = {
  status: async () => {
    await refresh();
    return stored("status", "offline");
  },
  // The pause screen's and settings page's way to the server. The key never leaves this script and storage.
  request: async ({ path, body }) => {
    const answer = await request(path, body);
    const status = path === "checkin" ? answer.status : answer.services ? answer : null;
    if (status) await adopt(status);
    else if (body) await refresh();
    return answer;
  },
  connect: async ({ server, key }) => {
    const before = await stored("connection");
    await chrome.storage.local.set({ connection: { server, key } });
    try {
      await adopt(await request("status"));
    } catch (error) {
      if (before.connection) await chrome.storage.local.set(before); else await chrome.storage.local.remove("connection");
      throw error;
    }
  },
};

chrome.runtime.onMessage.addListener((message, sender, reply) => {
  // Web pages' content scripts read storage. Only Limit's own pages may ask for more.
  if (!answers[message.type] || !sender.url?.startsWith(chrome.runtime.getURL(""))) return false;
  answers[message.type](message).then((value) => reply({ value }), (error) => reply({ error: error.message, offline: error.offline }));
  return true;
});
