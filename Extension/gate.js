import { ask, clock, make, send } from "./shared.js";
import { makeScene } from "./scene.js";
import { serviceFor } from "./sites.js";

const main = document.querySelector("main");
const parameters = new URLSearchParams(location.search), id = parameters.get("service");
/// Laid over an open page, instead of standing in for one that never opened.
const isOver = parameters.has("over") && parent !== window;
const target = location.hash.slice(1);
const videoSites = ["youtube", "twitch", "prime", "beacon", "netflix", "tiktok"];
let service, status, showing, scene, isLeaving = false;
document.documentElement.classList.toggle("over", isOver);

// MARK: Coming and going

/// The first screen paints the landscape, later ones only change its light.
function setScene(time, height, { isFar = false, isQuick = false } = {}) {
  if (!scene) {
    scene = makeScene(time);
    scene.rise(height, 0);
    if (isOver) scene.arrive(isQuick);
    main.style.setProperty("--wait", isOver ? (isQuick ? "0.4s" : "3s") : "0s");
    if (isOver) parent.postMessage("ready", "*");
  } else {
    main.style.setProperty("--wait", "0s");
    scene.time = time;
    scene.rise(height);
  }
  scene.distance = isFar ? "far" : null;
  scene.number = null;
  document.body.classList.toggle("on-light", time === "dawn" || time === "day");
}

function show(title, text, ...panel) {
  main.className = "";
  const lines = (...children) => children.filter(Boolean).map((child, order) => { child.style.setProperty("--order", order); return child; });
  const heading = make("h1", { tabIndex: -1 }, title), note = make("p", { hidden: !text }, text ?? "");
  heading.style.outline = "none";
  main.replaceChildren(make("header", { className: "enter" }, ...lines(heading, note)), make("div", { className: "panel enter" }, ...lines(...panel)));
  heading.focus({ preventScroll: true });
  return { heading, note, panel: main.lastChild };
}

const button = (label, onclick, className = "") => make("button", { className, onclick }, label);
const row = (...children) => make("div", { className: "row" }, ...children);
const pause = (milliseconds) => new Promise((resolve) => setTimeout(resolve, milliseconds));

/// Only back to the site this screen stands in front of, never to an address someone put in the link.
async function proceed() {
  if (isLeaving) return;
  isLeaving = true;
  if (!isOver) return location.replace(serviceFor(target, [service]) ? target : `https://${service.sites[0]}/`);
  main.classList.add("leaving");
  await scene?.lift();
  parent.postMessage("done", "*");
}

/// A friendly word, then the tab goes.
async function goodbye(title, text) {
  if (isLeaving) return;
  isLeaving = true;
  setScene("day", 1);
  main.style.setProperty("--wait", "0.5s");
  show(title, text);
  await pause(2200);
  if (!isOver && history.length > 2) history.go(-1); else ask("closeTab");
}

const closeTab = () => ask("closeTab");

async function load() {
  if (isLeaving) return;
  if (parameters.get("view") === "misfit") return misfit();
  const { status: latest, offline } = await ask("status");
  status = latest;
  service = status?.services.find((entry) => entry.id === id);
  if (!service) {
    if (isOver) return proceed();
    setScene("day", 1);
    return show("Nothing guards this site.", "The rule for it was removed.", button("Open it", () => location.replace(target), "primary"));
  }
  document.title = `${service.name} · Limit`;
  const hasTime = service.access === "open" && (!service.until || service.until > Date.now());
  if (hasTime) return proceed();
  if (offline) {
    showing = null;
    setScene("night", 0.6);
    return show("Limit can't be reached.", `${service.name} stays closed until your server answers.`, button("Try again", load, "primary"), button("Close the tab", closeTab, "plain"));
  }
  // The server's clock can be a moment behind.
  if (service.access === "open") return setTimeout(load, 1000);
  const next = service.access === "closed" ? "closed" : service.ended ? "ended" : "pause";
  if (next === showing) return;
  showing = next;
  if (next === "pause") return breathe();
  if (next === "ended") return timeIsUp();
  if (isOver) nowClosed(); else checkIn();
}

// MARK: Pause

function breathe() {
  setScene("dawn", 0, { isQuick: true });
  const { heading, panel } = show("Breathe in", null, button("I can wait", () => goodbye("Good call.", `${service.name} isn't going anywhere.`)));
  heading.ariaLive = "polite";

  // Four seconds in, six out. Time only passes while this page is in front.
  let elapsed = 0, last = performance.now(), wasIn;
  const timer = setInterval(() => {
    if (isLeaving) return clearInterval(timer);
    const now = performance.now();
    if (!document.hidden) elapsed += Math.min(now - last, 1000) / 1000;
    last = now;
    if (elapsed >= status.pauseSeconds) {
      clearInterval(timer);
      return choose();
    }
    const isIn = elapsed % 10 < 4;
    if (isIn !== wasIn) {
      wasIn = isIn;
      scene.rise(isIn ? 1 : 0, isIn ? 4 : 6);
      heading.textContent = isIn ? "Breathe in" : "Breathe out";
    }
    scene.number = Math.ceil(status.pauseSeconds - elapsed);
  }, 100);
}

const fitting = (lengths) => {
  const left = service.minutesLeft ?? Infinity, some = lengths.filter((minutes) => minutes <= left);
  return some.length ? some : [Math.max(1, left)];
};

function lengthButtons(lengths, reason) {
  return row(...fitting(lengths).map((minutes) => button(`${minutes} min`, async ({ target: tapped }) => {
    tapped.disabled = true;
    try {
      await send("visit", { service: id, minutes, reason });
      proceed();
    } catch (error) {
      tapped.closest(".panel").append(make("p", { className: "error", role: "alert" }, error.message));
      tapped.disabled = false;
    }
  })));
}

function choose() {
  setScene("dawn", 0.75);
  const left = service.minutesLeft;
  show(`Still want ${service.name}?`, left == null ? "Then pick how long." : `You have ${left} min left today. Pick how long.`,
    lengthButtons([5, 10, 20, 30, 45, 60]), button("I can wait", () => goodbye("Good call.", `${service.name} isn't going anywhere.`), "primary"));
}

// MARK: Time is up

const duration = (minutes) => (minutes < 60 ? `${minutes} min` : `${Math.floor(minutes / 60)} h${minutes % 60 ? ` ${minutes % 60} min` : ""}`);

function timeIsUp() {
  setScene("dusk", 0.12);
  const { ended, minutesToday: today } = service;
  const ideas = [...(status.ideas?.length ? status.ideas : ["Stretch for a minute", "Get some water", "Step outside"])].sort(() => Math.random() - 0.5).slice(0, 3);
  show(ended === 1 ? "That was your minute." : `That's your ${ended} minutes.`, today > ended ? `${duration(today)} of ${service.name} today. How about something else?` : "Hope it was a good one. What's next?",
    row(...ideas.map((idea) => button(idea, () => goodbye("Enjoy it.", idea)))),
    button("Close the tab", closeTab, "primary"),
    button("I need a bit more", () => (status.extraTimeNeedsGatekeeper ? checkIn() : whatFor()), "plain"));
}

function whatFor() {
  setScene("dusk", 0.12);
  const unsure = "No idea, honestly";
  const reasons = [videoSites.includes(id) ? "Finish this video" : "Finish what I'm reading", "Look something up", "It's for work", unsure];
  const input = make("input", { maxLength: 100, placeholder: "Something else", ariaLabel: "Something else", autocomplete: "off" });
  const form = make("form", { className: "inline", onsubmit: (event) => { event.preventDefault(); if (input.value.trim()) howMuch(input.value.trim()); } }, input, make("button", {}, "Next"));
  show("What for?", "One honest answer, then you decide.", row(...reasons.map((reason) => button(reason, () => howMuch(reason, reason === unsure)))), form, button("Never mind", closeTab, "plain"));
}

function howMuch(reason, isUnsure = false) {
  setScene("dusk", 0.3);
  show(isUnsure ? "Then maybe that's enough?" : "How much more?", isUnsure ? "Happens to everyone. It'll still be here tomorrow." : reason,
    lengthButtons([5, 10, 15], reason), button("Close the tab", closeTab, "primary"));
}

/// A limit, schedule or session began while the page was open.
function nowClosed() {
  setScene("night", 0.55);
  const minutes = service.reason?.match(/limit of (\d+)/)?.[1], isSession = service.reason?.includes("focus session");
  show(minutes ? `That's your ${minutes} minutes for today.` : isSession ? "Time to focus." : `${service.name} is closed for now.`,
    minutes ? "Tomorrow there's more." : isSession ? `${service.name} is back when your session ends.` : "Your schedule says so.",
    button("Close the tab", closeTab, "primary"), button(`Ask ${status.gatekeeper}`, checkIn, "plain"));
}

// MARK: One video

/// The numbers come from the page's address, so nothing but numbers is taken from there.
function misfit() {
  setScene("dawn", 0.6, { isQuick: true });
  const number = (name) => Number(parameters.get(name)) || 0, seconds = number("seconds"), why = parameters.get("why");
  const length = seconds >= 90 ? `${Math.round(seconds / 60)} minutes` : `${Math.round(seconds)} seconds`, least = number("least");
  const [title, text] = {
    long: [seconds ? `This one's ${length} long.` : "This is a live stream.", number("most") ? `You skip anything over ${number("most")} min.` : `You have ${number("left")} min left.`],
    short: [`This one's only ${length}.`, `You skip anything under ${least % 60 ? `${least} seconds` : `${least / 60} min`}.`],
    channel: ["Not one of your subscriptions.", "You chose to see only channels you follow."],
  }[why] ?? ["This one doesn't fit.", null];
  show(title, text, button("Find another video", () => parent.postMessage("home", "*"), "primary"), button("Close the tab", closeTab, "plain"));
}

// MARK: Check-in

function checkIn() {
  setScene("night", 0.5, { isFar: true });
  const messages = [], talk = make("div", { className: "talk" });
  talk.ariaLive = "polite";
  const input = make("textarea", { rows: 1, maxLength: 500, placeholder: `Reply to ${status.gatekeeper}`, ariaLabel: `Reply to ${status.gatekeeper}` });
  const submit = make("button", { className: "primary" }, "Send"), form = make("form", {}, input, submit);
  const emergency = make("section", { className: "emergency", hidden: true },
    make("h2", {}, "Real emergency?"), make("p", {}, "Opens everything on all your devices. No questions, but it ends your streak."),
    row(...[[30, "30 min"], [60, "1 hour"], [1440, "24 hours"]].map(([minutes, label]) => button(label, async () => { await send("emergency", { minutes }); proceed(); }))));

  main.className = "talking";
  main.replaceChildren(
    make("header", { className: "enter" }, make("h1", {}, service.access === "closed" ? `${service.name} is closed` : `More ${service.name}?`), make("p", {}, reasonText())),
    make("div", { className: "conversation enter" }, talk, form,
      row(button("Close the tab", closeTab), button("Emergency Pass", () => { emergency.hidden = !emergency.hidden; }, "plain")), emergency));

  const add = (role, text) => { const line = make("p", { className: role }, text); talk.append(line); line.scrollIntoView({ block: "end" }); return line; };
  add("assistant", "What do you need?");
  if (service.holdUntil > Date.now()) hold(talk, form, service.holdUntil); else input.focus();

  input.onkeydown = (event) => { if (event.key === "Enter" && !event.shiftKey && !event.isComposing) { event.preventDefault(); form.requestSubmit(); } };
  form.onsubmit = async (event) => {
    event.preventDefault();
    const text = input.value.trim();
    if (!text || submit.disabled) return;
    input.value = "";
    talk.querySelectorAll(".ticket, .error").forEach((element) => element.remove());
    add("user", text);
    messages.push({ role: "user", text });
    submit.disabled = true;
    const thinking = add("assistant", "…");
    try {
      const answer = await send("checkin", { service: id, messages });
      thinking.textContent = answer.reply;
      messages.push({ role: "assistant", text: answer.reply });
      if (answer.decision === "pass") pass(talk, answer.minutes);
      if (answer.decision === "hold") hold(talk, form, answer.status.services.find((entry) => entry.id === id)?.holdUntil);
    } catch (error) {
      thinking.className = "error";
      thinking.textContent = error.message;
      messages.pop();
      input.value = text;
    }
    submit.disabled = false;
    input.focus();
  };
}

function reasonText() {
  const reason = service.reason ?? "";
  if (reason.includes("focus session")) return `A focus session is running. Tell ${status.gatekeeper} if you need it anyway.`;
  if (reason.includes("limit")) return `Today's limit is used up. Tell ${status.gatekeeper} if you need more.`;
  if (service.access === "closed") return `Your schedule keeps it closed at this hour. Tell ${status.gatekeeper} if you need it anyway.`;
  return `Your ${service.ended ?? ""} minutes are over. Tell ${status.gatekeeper} what you need more for.`;
}

function pass(talk, minutes) {
  const start = button("Start", async () => {
    start.disabled = true;
    try { await send("pass", { service: id }); proceed(); } catch (error) { talk.append(make("p", { className: "error" }, error.message)); }
  });
  talk.append(make("div", { className: "ticket" }, make("div", {}, make("small", {}, "Pass"), make("b", {}, `${minutes} min`)), start));
  start.scrollIntoView({ block: "end" });
}

function hold(talk, form, until) {
  const time = make("b", {}, clock(until - Date.now()));
  const ticket = make("div", { className: "ticket hold" }, make("div", {}, make("small", {}, "Hold: not right now"), time));
  talk.append(ticket);
  form.hidden = true;
  const timer = setInterval(() => {
    time.textContent = clock(until - Date.now());
    if (until > Date.now()) return;
    clearInterval(timer);
    ticket.remove();
    form.hidden = false;
  }, 500);
}

// Another device may have opened it in the meantime.
chrome.storage.onChanged.addListener(({ status: change }) => {
  const latest = change?.newValue?.services.find((entry) => entry.id === id);
  if (service && latest?.access === "open" && latest.until > Date.now()) { service = latest; proceed(); }
});
load();
