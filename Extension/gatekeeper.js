import { chip, make, send } from "./shared.js";

const find = (selector) => document.querySelector(selector);
const personalities = ["gentle", "blunt", "playful", "witty", "encouraging", "reflective", "sceptical", "concise"];
const levels = ["Lenient", "Open to reason", "Balanced", "Firm", "Very firm"], longest = [60, 45, 30, 15, 10];
const examples = { ollama: "http://my-mac.local:11434", lmStudio: "http://my-mac.local:1234", custom: "https://ai.example.com/v1" };
let state, saveChange, attempt, model;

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
  setUpModel();
  setUpChat();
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
  elements.source.value = settings.source;
  elements.kind.value = settings.serverKind;
  elements.address.value = settings.address;
  elements.model.value = settings.model;
  elements.key.value = "";
  showModel();
}

function showModel() {
  const { elements } = modelForm(), isBuiltIn = elements.source.value === "onDevice";
  find("#model-server").hidden = isBuiltIn;
  find("#find-models").hidden = isBuiltIn;
  find("#model-note").textContent = isBuiltIn ? model.builtInProblem ?? "Uses Apple Intelligence on the computer with your Limit server. Your messages stay there." : "Your messages, instructions and memory go to this server and nowhere else.";
  elements.address.placeholder = examples[elements.kind.value];
  elements.key.placeholder = model.hasKey ? "Saved. Type to replace it." : "If it needs one";
  find("#forget-key").hidden = isBuiltIn || !model.hasKey;
}

function setUpModel() {
  const { elements } = modelForm(), result = find("#model-result");
  // A key is only sent along when one was typed. Otherwise the server keeps the one it has.
  const edit = () => ({ settings: { source: elements.source.value, serverKind: elements.kind.value, address: elements.address.value.trim(), model: elements.model.value.trim() }, ...(elements.key.value.trim() && { key: elements.key.value.trim() }) });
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
  modelForm().onsubmit = (event) => event.preventDefault();
  // Leaves the buttons alone: the click that ended the typing may be on one of them.
  modelForm().onchange = () => store().then(() => { result.textContent = ""; }, (error) => { [result.className, result.textContent] = ["error", error.message]; });
  find("#forget-key").onclick = () => run(async () => { await store({ ...edit(), key: "" }); return "The key is gone."; });
  find("#find-models").onclick = () => run(async () => {
    const { models } = await send("model/find", edit());
    find("#models").replaceChildren(...models.map((value) => make("option", { value })));
    if (models.length === 1) elements.model.value = models[0];
    await store();
    return models.length ? `Found ${models.length === 1 ? models[0] : `${models.length} models. Choose one below.`}` : "Connected, but there are no models yet.";
  });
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
