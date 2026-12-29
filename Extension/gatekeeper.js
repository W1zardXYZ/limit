import { chip, make, send } from "./shared.js";

const find = (selector) => document.querySelector(selector);
const personalities = ["gentle", "blunt", "playful", "witty", "encouraging", "reflective", "sceptical", "concise"];
const levels = ["Lenient", "Open to reason", "Balanced", "Firm", "Very firm"], longest = [60, 45, 30, 15, 10];
const examples = { ollama: "http://my-mac.local:11434", lmStudio: "http://my-mac.local:1234", custom: "https://ai.example.com/v1" };
let state, saveChange, attempt, model, prompt, offered = [];

/// The profile is one thing to the server, so every change is made to the newest one.
const change = (edit) => attempt(async () => {
  const { state: { gatekeeper } } = await send("state");
  await saveChange({ gatekeeper: { ...gatekeeper, ...edit(gatekeeper) } });
});

/// Not while the user is typing there.
const fill = (element, value) => { if (document.activeElement !== element) element.value = value; };

export function setUpGatekeeper(save, attempting) {
  [saveChange, attempt] = [save, attempting];
  find("#gatekeeper-name").onchange = ({ target }) => { const name = target.value.trim().slice(0, 24); if (name) change(() => ({ name })); else target.value = state.gatekeeper.name; };
  find("#personality").append(...personalities.map((name) => chip("personality", name, name[0].toUpperCase() + name.slice(1), false, "radio")));
  find("#personality").onchange = ({ target }) => change(() => ({ personality: target.value }));
  find("#strictness").oninput = ({ target }) => describeStrictness(Number(target.value));
  find("#strictness").onchange = ({ target }) => change(() => ({ strictness: Number(target.value) }));
  find("#instructions").onchange = ({ target }) => change(() => ({ instructions: target.value.trim().slice(0, 600) }));
  find("#note").onsubmit = (event) => {
    event.preventDefault();
    const { note } = event.target.elements, text = note.value.trim();
    if (text) attempt(async () => { await send("remember", { note: text }); await saveChange(); });
    note.value = "";
  };
  find("#prompt-text").onchange = ({ target }) => {
    const text = target.value.trim();
    // Kept only when it is different, so the original can still get better.
    change(() => ({ prompt: text && text !== prompt.standard ? text : null }));
  };
  find("#prompt-original").onclick = () => change(() => ({ prompt: null }));
  setUpModel();
  setUpChat();
}

/// An older server doesn't have one.
async function loadPrompt() {
  prompt = {};
  try { prompt = await send("prompt"); } catch { prompt = undefined; return; }
  find("#prompt-text").maxLength = prompt.longest;
  drawPrompt();
}

function drawPrompt() {
  find("#prompt").hidden = !prompt?.standard;
  if (!prompt?.standard) return;
  const { name, personality, strictness, prompt: own } = state.gatekeeper;
  fill(find("#prompt-text"), own || prompt.standard);
  find("#prompt-original").hidden = !own;
  const blanks = { name, personality: prompt.personality[personality], strictness: prompt.strictness[strictness - 1] };
  find("#prompt-blanks").replaceChildren(...Object.entries(blanks).flatMap(([blank, text]) => [make("dt", {}, `{${blank}}`), make("dd", {}, text)]));
}

const describeStrictness = (level) => {
  find("#strictness-text").textContent = `${levels[level - 1]}: passes up to ${longest[level - 1]} min`;
  find("#strictness").ariaValueText = levels[level - 1];
};

export function drawGatekeeper(latest) {
  state = latest;
  const { name, personality, strictness, instructions, memory } = state.gatekeeper;
  fill(find("#gatekeeper-name"), name);
  find(`#personality [value="${personality}"]`).checked = true;
  fill(find("#strictness"), strictness);
  describeStrictness(strictness);
  fill(find("#instructions"), instructions);
  find("#memory").replaceChildren(...memory.map((note) => make("li", {}, make("div", {}, note), make("button", { className: "plain", ariaLabel: `Forget ${note}`, onclick: () => change((now) => ({ memory: now.memory.filter((entry) => entry !== note) })) }, "Forget"))));
  if (!memory.length) find("#memory").append(make("li", { className: "muted" }, "Nothing remembered yet. You decide what stays."));
  find("#chat-title").textContent = `Talk to ${name}`;
  if (!model) loadModel();
  if (prompt) drawPrompt(); else loadPrompt();
}

// MARK: Model

const modelForm = () => find("#model");

async function loadModel() {
  model = {};
  try { model = await send("model"); } catch { model = undefined; modelForm().hidden = true; return; }
  modelForm().hidden = false;
  drawModel();
}

function drawModel() {
  const { elements } = modelForm(), { settings } = model;
  elements.place.value = settings.source === "onDevice" ? "onDevice" : settings.serverKind;
  elements.address.value = settings.address;
  elements.model.value = settings.model;
  elements.key.value = "";
  offered = [];
  showModel();
}

function showModel() {
  const { elements } = modelForm(), place = elements.place.value, isBuiltIn = place === "onDevice", isOpenRouter = place === "openRouter", typed = elements.model.value.trim();
  find("#model-server").hidden = isBuiltIn;
  find("#find-models").hidden = isBuiltIn;
  find("#model-address").hidden = isOpenRouter;
  find("#model-cost").hidden = !isOpenRouter;
  find("#model-note").textContent = isBuiltIn ? model.builtInProblem ?? "Runs on the computer with your Limit server. Your messages stay there."
    : isOpenRouter ? "Your messages, instructions and memory go from your Limit server to OpenRouter and the company that runs the model. Free models may keep them."
    : "Your messages, instructions and memory go to this server and nowhere else.";
  elements.address.placeholder = examples[place] ?? "";
  elements.key.placeholder = model.hasKey ? "Saved. Type to replace it." : isOpenRouter ? "" : "If it needs one";
  find("#forget-key").hidden = isBuiltIn || !model.hasKey;
  // What was found can be picked. Anything else can still be typed.
  find("#model-pick").hidden = !offered.length;
  elements.pick.replaceChildren(...offered.map((name) => make("option", { value: name }, name)), make("option", { value: "" }, "Another one"));
  elements.pick.value = offered.includes(typed) ? typed : "";
  find("#model-typed").hidden = elements.pick.value !== "";
}

function setUpModel() {
  const { elements } = modelForm(), result = find("#model-result");
  const edit = () => {
    const place = elements.place.value, key = elements.key.value.trim();
    return {
      settings: { source: place === "onDevice" ? "onDevice" : "server", serverKind: place === "onDevice" ? model.settings.serverKind : place, address: elements.address.value.trim(), model: elements.model.value.trim() },
      // Only sent along when one was typed. Otherwise the server keeps the one it has.
      ...(key && { key }),
    };
  };
  const store = async (what = edit()) => {
    model = await send("model", what);
    // Something may have been typed in the meantime.
    if (elements.key.value.trim() === (what.key ?? "")) elements.key.value = "";
    showModel();
  };
  const run = async (work) => {
    const buttons = modelForm().querySelectorAll("button");
    buttons.forEach((button) => { button.disabled = true; });
    [result.className, result.textContent] = ["muted", "One moment…"];
    try { result.textContent = await work(); } catch (error) { [result.className, result.textContent] = ["error", error.message]; }
    buttons.forEach((button) => { button.disabled = false; });
  };
  const look = () => run(async () => {
    const place = elements.place.value, { models } = await send("model/find", edit());
    if (elements.place.value !== place) return "";
    offered = models;
    if (models.length === 1) elements.model.value = models[0];
    await store();
    return models.length ? `Found ${models.length === 1 ? models[0] : `${models.length} models.`}` : "Connected, but there are no models yet.";
  });
  modelForm().onsubmit = (event) => event.preventDefault();
  // Leaves the buttons alone: the click that ended the typing may be on one of them.
  modelForm().onchange = async ({ target }) => {
    const { place, pick } = elements, isNewPlace = target.name === "place";
    if (isNewPlace) {
      offered = [];
      if (place.value !== "onDevice" && place.value !== model.settings.serverKind) elements.model.value = "";
    }
    if (target === pick) {
      elements.model.value = pick.value;
      if (!pick.value) { find("#model-typed").hidden = false; elements.model.focus(); return; }
    }
    try {
      await store();
      result.textContent = "";
      // Its list is public, so there is something to choose from at once.
      if (isNewPlace && place.value === "openRouter") await look();
    } catch (error) { [result.className, result.textContent] = ["error", error.message]; }
  };
  find("#forget-key").onclick = () => run(async () => { await store({ ...edit(), key: "" }); return "The key is gone."; });
  find("#find-models").onclick = look;
  find("#test-model").onclick = () => run(async () => {
    await store();
    const { reply, decision, minutes } = await send("model/test", {});
    return `“${reply}” (${decision === "pass" ? `Pass, ${minutes} min` : decision === "hold" ? "Hold" : "Asks back"})`;
  });
}

// MARK: Chat

function setUpChat() {
  const messages = [], talk = find("#talk"), form = find("#chat"), { text } = form.elements, submit = form.querySelector("button");
  const add = (role, words) => { const line = make("p", { className: role }, words); talk.append(line); line.scrollIntoView({ block: "nearest" }); return line; };
  add("assistant", "What's on your mind?");
  text.onkeydown = (event) => { if (event.key === "Enter" && !event.shiftKey && !event.isComposing) { event.preventDefault(); form.requestSubmit(); } };
  form.onsubmit = async (event) => {
    event.preventDefault();
    const words = text.value.trim();
    if (!words || submit.disabled) return;
    talk.querySelectorAll(".error").forEach((line) => line.remove());
    text.value = "";
    const mine = add("user", words), answer = add("assistant", "…");
    messages.push({ role: "user", text: words });
    submit.disabled = true;
    try {
      const { reply } = await send("chat", { messages });
      answer.textContent = reply;
      messages.push({ role: "assistant", text: reply });
    } catch (error) {
      [answer.className, answer.textContent] = ["error", error.message];
      mine.remove();
      messages.pop();
      text.value = words;
    }
    submit.disabled = false;
    text.focus();
  };
}
