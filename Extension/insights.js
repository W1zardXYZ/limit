import { make } from "./shared.js";

/// Swift counts seconds from 2001.
export const fromSwift = (seconds) => new Date((seconds + 978307200) * 1000), toSwift = (date) => date / 1000 - 978307200;
export const startOfDay = (date) => new Date(date.getFullYear(), date.getMonth(), date.getDate());
export const addDays = (date, days) => new Date(date.getFullYear(), date.getMonth(), date.getDate() + days);
export const duration = (seconds) => {
  const minutes = Math.floor(seconds / 60);
  return minutes < 60 ? `${minutes}m` : `${Math.floor(minutes / 60)}h${minutes % 60 ? ` ${minutes % 60}m` : ""}`;
};

// MARK: Counting. The same as in Shared/Gate.swift and Screens/InsightsView.swift.

/// Seconds spent in guarded apps between two moments. An app nobody closed counts ten minutes at most.
export function usage(state, from, to, now = new Date(), apps) {
  const [start, end] = [toSwift(from), toSwift(to)];
  return state.usage.reduce((total, span) => {
    if (apps && !apps.includes(span.appID)) return total;
    return total + Math.max(0, Math.min(span.end ?? Math.min(toSwift(now), span.start + 600), end) - Math.max(span.start, start));
  }, 0);
}

/// Share of today's limits already used, `null` without one.
export function limitProgress(state, now = new Date()) {
  let used = 0, allowed = 0;
  for (const { kind, apps, days } of state.rules) {
    if (!kind.limit || !apps.length || !days.includes(now.getDay() + 1)) continue;
    const ids = apps.map((app) => app.id), budget = kind.limit.minutes * 60;
    for (const group of kind.limit.shared ? [ids] : ids.map((id) => [id])) {
      allowed += budget;
      used += Math.min(budget, usage(state, startOfDay(now), addDays(now, 1), now, group));
    }
  }
  return allowed ? used / allowed : null;
}

/// A day without an Emergency Pass or an abandoned session.
export function isKept(state, day) {
  const isThatDay = (seconds) => startOfDay(fromSwift(seconds)).getTime() === startOfDay(day).getTime();
  return !state.passes.some((pass) => pass.appID == null && isThatDay(pass.start)) && !state.pastSessions.some((session) => !session.completed && isThatDay(session.endedAt ?? session.start));
}

export function streak(state, now = new Date()) {
  const first = startOfDay(fromSwift(state.firstUse));
  let count = 0;
  for (let day = startOfDay(now); day >= first && isKept(state, day); day = addDays(day, -1)) count += 1;
  return count;
}

const firstWeekday = () => (new Intl.Locale(navigator.language).getWeekInfo?.().firstDay ?? 1) % 7;

/// The week, month or year `offset` steps from the one with `now`.
export function interval(range, offset, now = new Date()) {
  if (range === "year") return [new Date(now.getFullYear() + offset, 0, 1), new Date(now.getFullYear() + offset + 1, 0, 1)];
  if (range === "month") return [new Date(now.getFullYear(), now.getMonth() + offset, 1), new Date(now.getFullYear(), now.getMonth() + offset + 1, 1)];
  const start = addDays(now, -((now.getDay() - firstWeekday() + 7) % 7) + offset * 7);
  return [start, addDays(start, 7)];
}

/// Averages per day so far, so an unfinished week compares fairly.
export function comparison(state, range, offset, now = new Date()) {
  const first = fromSwift(state.firstUse), before = interval(range, offset - 1, now);
  if (before[1] <= first) return `No earlier ${range} to compare`;
  const perDay = ([from, to]) => usage(state, from, to, now) / Math.max(1, Math.ceil((Math.min(to, now) - Math.max(from, startOfDay(first))) / 86_400_000));
  const change = perDay(interval(range, offset, now)) - perDay(before);
  return Math.abs(change) < 60 ? `About the same per day as the ${range} before` : `${duration(Math.abs(change))} ${change < 0 ? "less" : "more"} per day than the ${range} before`;
}

// MARK: Drawing

const show = { range: "week", offset: 0 };
let latest;
const find = (selector) => document.querySelector(selector);

export function drawInsights(state = latest) {
  if (!state) return;
  latest = state;
  const now = new Date(), { range, offset } = show, [from, to] = interval(range, offset, now);
  find("#total").textContent = duration(usage(state, from, to, now));
  find("#comparison").textContent = comparison(state, range, offset, now);
  const day = (date) => date.toLocaleDateString(undefined, { day: "numeric", month: "short" });
  find("#span").textContent = range === "week" ? `${day(from)} – ${day(addDays(to, -1))}` : from.toLocaleDateString(undefined, range === "month" ? { month: "long", year: "numeric" } : { year: "numeric" });
  find("#earlier").disabled = from <= fromSwift(state.firstUse);
  find("#later").disabled = to > now;
  drawBars(state, from, to, now);

  const within = (seconds) => { const date = fromSwift(seconds); return date >= from && date < to; };
  const checks = state.checkIns.filter((entry) => within(entry.date)), holds = checks.filter((entry) => entry.outcome.hold).length;
  const sessions = state.pastSessions.filter((session) => session.completed && within(session.start)).length;
  find("#counts").replaceChildren(...[["Check-ins", checks.length], ["Passes", checks.length - holds], ["Holds", holds], ["Sessions", sessions]].map(([label, value]) => make("div", {}, make("dt", {}, label), make("dd", {}, String(value)))));
  find("#checkins").replaceChildren(...checks.slice(-20).reverse().map((entry) => make("li", {}, make("div", {}, entry.appName, make("small", {}, entry.reason)),
    entry.outcome.hold ? make("span", { className: "state closed" }, "Hold") : make("span", { className: "state open" }, `Pass, ${entry.outcome.pass.minutes}m`))));
  find("#checkins-title").hidden = !checks.length;
}

function drawBars(state, from, to, now) {
  const { range } = show, bars = [];
  for (let start = from; start < to;) {
    const end = range === "year" ? new Date(start.getFullYear(), start.getMonth() + 1, 1) : addDays(start, 1);
    bars.push({ start, end, seconds: usage(state, start, end, now) });
    start = end;
  }
  // Round steps, so the lines stand at numbers people think in.
  const most = Math.max(...bars.map((bar) => bar.seconds), 1), step = [900, 1800, 3600, 7200, 14400, 36000, 72000, 144000, 360000].find((size) => most / size <= 4) ?? 720000, top = Math.ceil(most / step) * step;
  const lines = Array.from({ length: Math.round(top / step) + 1 }, (_, index) => index * step);
  const name = (date) => date.toLocaleDateString(undefined, range === "year" ? { month: "long" } : { weekday: "long", day: "numeric", month: "long" });
  const hint = "Choose a bar for details", detail = find("#detail");
  const describe = (text) => { detail.textContent = text; };
  describe(hint);
  const label = (bar, index) => (range === "week" ? bar.start.toLocaleDateString(undefined, { weekday: "short" }) : range === "year" ? bar.start.toLocaleDateString(undefined, { month: "narrow" }) : index % 7 === 0 ? String(index + 1) : "");
  find("#bars").replaceChildren(
    make("div", { className: "lines", ariaHidden: "true" }, ...lines.map((seconds) => { const line = make("span", {}, seconds ? duration(seconds) : "0"); line.style.bottom = `${(seconds / top) * 100}%`; return line; })),
    ...bars.map((bar, index) => {
      const text = `${name(bar.start)}: ${duration(bar.seconds)}`, fill = make("i"), element = make("button", { type: "button", ariaLabel: text, className: now >= bar.start && now < bar.end ? "now" : "" }, fill, make("span", { ariaHidden: "true" }, label(bar, index)));
      fill.style.height = `${(bar.seconds / top) * 100}%`;
      element.onpointerenter = element.onfocus = element.onclick = () => describe(text);
      element.onpointerleave = element.onblur = () => describe(hint);
      return element;
    }));
}

export function setUpInsights() {
  for (const input of document.querySelectorAll('[name="range"]')) input.onchange = () => { Object.assign(show, { range: input.value, offset: 0 }); drawInsights(); };
  find("#earlier").onclick = () => { show.offset -= 1; drawInsights(); };
  find("#later").onclick = () => { show.offset += 1; drawInsights(); };
}
