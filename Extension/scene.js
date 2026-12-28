// The landscape behind Limit's screens: dawn for a pause, dusk when time is up, night when a site is closed, day when all is well.
// Drawn once in fixed proportions. A narrow window shows less of it, never a squeezed one. The apps draw the same shapes, see Look/Scenery.swift.

const clouds = [
  ["0 0 320 110", "M44 110C10 110 0 88 10 70 18 56 34 50 48 54 50 26 74 8 102 14 118 -6 156 -4 172 20 190 10 214 18 220 40 242 32 264 44 266 64 292 62 314 74 312 92 311 104 300 110 284 110Z"],
  ["0 0 240 70", "M30 70C6 70 -2 50 12 40 22 32 34 34 42 38 50 14 82 8 98 26 116 14 142 20 148 38 170 30 192 38 196 52 216 50 234 56 230 64 228 69 220 70 210 70Z"],
  ["0 0 280 84", "M26 84C4 84 -4 66 10 54 20 46 32 48 40 52 46 34 66 28 82 36 92 8 134 0 154 22 164 32 166 40 166 46 184 36 208 40 214 56 238 52 262 60 258 74 256 82 246 84 232 84Z"],
];

/// In a box of 3000 by 600. The sun rises behind the dip in the middle.
const hills = [
  "M0 250C120 236 210 196 320 160 410 131 470 128 540 160 640 206 720 176 830 128 900 98 962 104 1040 158 1140 228 1270 292 1450 300 1620 307 1730 262 1850 204 1950 156 2010 160 2090 192 2180 228 2250 170 2370 112 2470 64 2560 78 2650 128 2760 190 2880 196 3000 176V600H0Z",
  "M0 392C260 352 480 330 760 336 1010 341 1180 384 1390 380 1660 375 1840 268 2110 222 2360 180 2610 190 3000 262V600H0Z",
  "M0 190C330 176 620 214 900 262 1180 310 1380 312 1640 300 1990 284 2300 330 2560 340 2760 347 2890 336 3000 320V600H0Z",
];

const pine = (x, y, size) => `<path d="M${x} ${y - size}c${size * 0.1} ${size * 0.3} ${size * 0.2} ${size * 0.45} ${size * 0.32} ${size * 0.62}q${size * 0.04} ${size * 0.14}-${size * 0.12} ${size * 0.14}h-${size * 0.12}v${size * 0.3}h-${size * 0.16}v-${size * 0.3}h-${size * 0.12}q-${size * 0.16} 0-${size * 0.12}-${size * 0.14}c${size * 0.12}-${size * 0.17} ${size * 0.22}-${size * 0.32} ${size * 0.32}-${size * 0.62}z"/>`;
const round = (x, y, size) => `<circle cx="${x}" cy="${y - size * 0.62}" r="${size * 0.38}"/><rect x="${x - size * 0.045}" y="${y - size * 0.4}" width="${size * 0.09}" height="${size * 0.46}" rx="${size * 0.04}"/>`;
/// Where the ground is at that spot, by eye.
const trees = [
  "",
  pine(330, 346, 62) + pine(372, 344, 46) + round(1010, 350, 50) + round(1052, 356, 36) + pine(1890, 286, 60) + pine(1932, 274, 44) + pine(1968, 262, 54) + round(2590, 196, 54),
  pine(660, 224, 92) + pine(728, 238, 66) + round(1205, 304, 78) + round(1262, 308, 54) + pine(2190, 318, 84) + pine(2250, 324, 60) + round(2700, 344, 80),
];

/// Always the same stars, spread without a pattern.
const stars = Array.from({ length: 60 }, (_, index) => {
  const spread = (seed) => (Math.sin((index + 1) * seed) * 43758.5453 % 1 + 1) % 1;
  return `<circle cx="${(spread(12.9898) * 1000).toFixed()}" cy="${(spread(78.233) * 520).toFixed()}" r="${(0.7 + spread(39.425) * 1.3).toFixed(1)}" style="animation-delay:-${(spread(93.989) * 8).toFixed(1)}s"/>`;
}).join("");

let count = 0;

/// - view: "breath" is all sun, "ground" has room for words and answers on the hill, "near" even more, "talk" steps back, "banner" is a strip.
export function makeScene(time, container = document.body, view = "ground") {
  const scene = document.createElement("div"), id = `limit-${(count += 1)}`;
  scene.className = "scene";
  Object.assign(scene.dataset, { time, view });
  scene.ariaHidden = "true";
  scene.innerHTML = `<div class="sky"></div><svg class="stars" viewBox="0 0 1000 540" preserveAspectRatio="xMidYMid slice">${stars}</svg>
    <div class="glow"></div>
    <div class="clouds">${clouds.map(([box, path]) => `<svg viewBox="${box}"><path d="${path}"/></svg>`).join("")}</div>
    <div class="sun"><i class="halo"></i><i class="halo"></i><i class="halo"></i><i class="orb"></i></div>
    <div class="hills">${hills.map((path, index) => `<div class="hill"><svg viewBox="0 0 3000 600"><defs><linearGradient id="${id}-${index}" x1="0" y1="0" x2="0" y2="1"><stop class="lit" offset="0.15"/><stop class="base" offset="0.85"/></linearGradient></defs><g class="trees">${trees[index]}</g><path d="${path}" fill="url(#${id}-${index})"/></svg></div>`).join("")}</div>
    <div class="words"><b></b><small></small></div>`;
  const parts = (selector) => [...scene.querySelectorAll(selector)], [sun] = parts(".sun"), [word] = parts(".words b"), [note] = parts(".words small");
  let breathing = [];
  container.prepend(scene);
  scene.animate({ opacity: [0, 1] }, { duration: 1000, easing: "ease-out" });

  function say(element, text) {
    if (element.textContent === text) return;
    const isFirst = !element.textContent;
    const enter = () => { element.textContent = text; element.animate({ opacity: [0, 1] }, { duration: 500, easing: "ease-out" }); };
    if (isFirst || !text) return enter();
    element.animate({ opacity: [1, 0] }, { duration: 260, easing: "ease-in", fill: "forwards" }).finished.then((fade) => { enter(); fade.cancel(); });
  }

  return {
    element: scene,
    set time(value) { scene.dataset.time = value; },
    set view(value) { scene.dataset.view = value; },
    /// How long the light takes to change.
    set pace(seconds) { scene.style.setProperty("--pace", `${seconds}s`); },
    /// Moves the sun: 0 is setting behind the hills, 1 is high above them.
    rise(height) { sun.style.setProperty("--rise", height); },
    say(text, small = "") { say(word, text); say(note, small); },
    /// Everything breathes together: the sun fills the screen and empties again, its light and the hills follow a little later.
    breathe(cycle, inhale) {
      const isCalm = matchMedia("(prefers-reduced-motion: reduce)").matches, easing = "cubic-bezier(0.42, 0, 0.4, 1)";
      const run = (element, property, low, high, delay = 0) => element.animate(
        [{ [property]: low, easing }, { [property]: high, offset: inhale / cycle, easing }, { [property]: low }],
        { duration: cycle * 1000, delay, iterations: Infinity, fill: "backwards" });
      breathing = [run(scene.querySelector(".glow"), "opacity", 0.1, 1)];
      if (isCalm) return;
      breathing.push(run(scene.querySelector(".orb"), "scale", 0.56, 1), run(scene.querySelector(".hills"), "translate", "0 2.5cqh", "0 -1.5cqh", 200));
      // The rings leave the sun one after the other while breathing in.
      parts(".halo").forEach((halo, index) => breathing.push(run(halo, "scale", 0.58, 1.28 + index * 0.27, 130 * (index + 1))));
    },
    /// Time stands still while nobody looks.
    set isPaused(value) { for (const animation of breathing) if (value) animation.pause(); else animation.play(); },
    /// From wherever the breath is, back into the landscape without a jump.
    exhale() {
      const old = breathing.map((animation) => {
        const element = animation.effect.target, property = ["scale", "opacity", "translate"].find((name) => animation.effect.getKeyframes()[0][name] != null);
        return { animation, element, property, now: getComputedStyle(element)[property] };
      });
      breathing = [];
      for (const { animation, element, property, now } of old) {
        element.style.transition = "none";
        element.style[property] = now;
        animation.cancel();
      }
      scene.getBoundingClientRect();
      for (const { element, property } of old) { element.style.transition = ""; element.style[property] = ""; }
    },
  };
}
