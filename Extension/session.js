import { clock, make } from "./shared.js";
import { fromSwift, toSwift } from "./insights.js";

// The same as `SessionPlan` and `FocusSession` in Shared/Model.swift.
const phases = (plan) => (plan.breakMinutes ? Array.from({ length: plan.rounds * 2 - 1 }, (_, index) => ({ isBreak: index % 2 === 1, length: (index % 2 ? plan.breakMinutes : plan.focusMinutes) * 60 })) : [{ isBreak: false, length: plan.focusMinutes * 60 }]);
const total = (plan) => phases(plan).reduce((sum, phase) => sum + phase.length, 0);
export const elapsed = (session, now = toSwift(Date.now())) => Math.max(0, (session.pausedAt ?? now) - session.start - session.pausedTotal);
export function phaseOf(session, now = toSwift(Date.now())) {
  let left = elapsed(session, now);
  for (const [index, phase] of phases(session.plan).entries()) {
    if (left < phase.length) return { ...phase, index, remaining: phase.length - left };
    left -= phase.length;
  }
  return null;
}

const find = (selector) => document.querySelector(selector), form = () => find("#plan");
const id = () => crypto.randomUUID();
let state, save;

const start = (plan) => save({ session: { running: { _0: { id: id(), plan, start: toSwift(Date.now()), pausedTotal: 0, completed: false } } } });

export function setUpSession(saver) {
  save = saver;
  const { elements } = form(), isPomodoro = () => elements.style.value === "pomodoro";
  const plan = () => ({
    id: id(), name: elements.name.value.trim() || "Focus", focusMinutes: Number(elements.focus.value), breakMinutes: isPomodoro() ? Number(elements.break.value) : 0, rounds: isPomodoro() ? Number(elements.rounds.value) : 1,
    appIDs: [...form().querySelectorAll('[name="closes"]:checked')].map((input) => input.value),
  });
  const showStyle = () => { find("#pomodoro").hidden = !isPomodoro(); find("#pomodoro").querySelectorAll("input").forEach((input) => { input.disabled = !isPomodoro(); }); };
  form().onchange = showStyle;
  showStyle();
  form().onsubmit = (event) => { event.preventDefault(); start(plan()); };
  find("#save-plan").onclick = () => {
    if (!form().reportValidity()) return;
    if (!elements.name.value.trim()) return elements.name.focus();
    save({ presets: { saved: [plan()] } });
    elements.name.value = "";
  };
  find("#focus").onsubmit = (event) => {
    event.preventDefault();
    start({ id: id(), name: "Focus", focusMinutes: Number(event.target.elements.minutes.value), breakMinutes: 0, rounds: 1, appIDs: guarded().map((app) => app.id) });
  };
  find("#pause-session").onclick = () => {
    const { pausedAt, ...session } = state.session, now = toSwift(Date.now());
    save({ session: { running: { _0: pausedAt == null ? { ...session, pausedAt: now } : { ...session, pausedTotal: session.pausedTotal + now - pausedAt } } } });
  };
  find("#end-session").onclick = () => { find("#end-really").hidden = false; };
  find("#end-no").onclick = () => { find("#end-really").hidden = true; };
  find("#end-yes").onclick = () => {
    find("#end-really").hidden = true;
    save({ session: { none: {} }, pastSessions: { saved: [{ ...state.session, endedAt: toSwift(Date.now()) }] } });
  };
}

const guarded = () => [...new Map(state.rules.flatMap((rule) => rule.apps).map((app) => [app.id, app])).values()];

export function drawSession(latest) {
  const known = state && guarded().map((app) => app.id).join();
  state = latest;
  const apps = guarded(), isRunning = Boolean(state.session);
  find("#focus").hidden = isRunning || !apps.length;
  find("#running").hidden = !isRunning;
  find("#no-session").hidden = isRunning;
  find("#presets").replaceChildren(...state.presets.map((plan) => make("li", {},
    make("div", {}, plan.name, make("small", {}, plan.breakMinutes ? `${plan.rounds} × ${plan.focusMinutes} min` : `${plan.focusMinutes} min`)),
    make("div", { className: "actions" }, make("button", { onclick: () => start(plan) }, "Start"), make("button", { className: "plain", ariaLabel: `Remove ${plan.name}`, onclick: () => save({ presets: { removed: [plan.id] } }) }, "Remove")))));
  // Only when there are other ones, or it would undo what was just ticked.
  if (known !== apps.map((app) => app.id).join()) {
    find("#closes").replaceChildren(...apps.map((app) => make("label", {}, make("input", { type: "checkbox", name: "closes", value: app.id, checked: true }), make("span", {}, app.name))));
    if (!apps.length) find("#closes").append(make("p", { className: "muted" }, "Add a rule under Limits first."));
  }
  tickSession();
}

/// Once a second.
export function tickSession() {
  const session = state?.session;
  if (!session) { find("#session").hidden = true; return; }
  const phase = phaseOf(session), isPaused = session.pausedAt != null, left = clock((phase?.remaining ?? 0) * 1000);
  const ends = fromSwift(toSwift(Date.now()) + Math.max(0, total(session.plan) - elapsed(session))).toLocaleTimeString(undefined, { hour: "2-digit", minute: "2-digit" });
  const { plan } = session;
  find("#session").hidden = false;
  find("#session").textContent = isPaused ? `${plan.name} is paused. Everything in it stays closed.` : `${plan.name} is running until ${ends}.`;
  find("#session-name").textContent = plan.name;
  find("#session-left").textContent = left;
  find("#session-note").textContent = isPaused ? "Paused. Apps and sites stay closed." : [phase?.isBreak ? "Break, everything is open." : plan.breakMinutes && phase ? `Round ${phase.index / 2 + 1} of ${plan.rounds}.` : "", `Ends at ${ends}.`].filter(Boolean).join(" ");
  find("#pause-session").textContent = isPaused ? "Resume" : "Pause";
}
