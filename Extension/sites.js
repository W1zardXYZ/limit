// Which service an address belongs to, and the network rules that keep it closed.

// Needed to sign in to Google, or not a distraction.
const exempt = ["accounts.youtube.com", "music.youtube.com", "studio.youtube.com"];

const escape = (text) => text.replace(/[.*+?^${}()|[\]\\/]/g, "\\$&");

function pattern(site) {
  const [domain, ...path] = site.split("/");
  const start = `^https?://([^/?#]+\\.)?${escape(domain)}(:[0-9]+)?`;
  return path.length ? `${start}/([^?#]*/)?${escape(path.join("/"))}.*` : `${start}([/?#].*)?$`;
}

export function serviceFor(url, services) {
  if (!/^https?:/.test(url ?? "") || exempt.includes(new URL(url).hostname)) return undefined;
  return services.find((service) => service.sites.some((site) => new RegExp(pattern(site), "i").test(url)));
}

export function isOpen(service, now = Date.now()) {
  return service.access === "open" && (service.until == null || service.until > now);
}

/// What people type or paste, as a domain with an optional path. `null` if it isn't an address. The server does the same.
export function siteFrom(typed) {
  try {
    const url = new URL(typed.includes("://") ? typed.trim() : `https://${typed.trim()}`), host = url.hostname.toLowerCase().replace(/^www\./, ""), path = url.pathname.replace(/^\/+|\/+$/g, "");
    if (!/^https?:$/.test(url.protocol) || !/^[a-z0-9-]+(\.[a-z0-9-]+)+$/.test(host)) return null;
    const site = path ? `${host}/${path}` : host;
    return site.length <= 200 ? site : null;
  } catch { return null; }
}

export function networkRules(status) {
  const rules = status.services.filter((service) => !isOpen(service)).flatMap((service) =>
    service.sites.map((site) => ({
      priority: 2,
      condition: { regexFilter: pattern(site), excludedRequestDomains: exempt, resourceTypes: ["main_frame"] },
      action: { type: "redirect", redirect: { regexSubstitution: chrome.runtime.getURL(`gate.html?service=${service.id}`) + "#\\0" } },
    })));
  if (status.video.hidesShorts) {
    rules.push({
      priority: 1,
      condition: { regexFilter: "^https?://([^/?#]+\\.)?youtube\\.com/shorts(/.*)?$", resourceTypes: ["main_frame"] },
      action: { type: "redirect", redirect: { url: "https://www.youtube.com/" } },
    });
  }
  return rules.map((rule, index) => ({ id: index + 1, ...rule }));
}
