// The landscape behind Limit's screens: dawn for a pause, dusk when time is up, night when a site is closed, day when all is well.

const cloud = '<svg class="cloud" viewBox="0 0 300 110"><path d="M40 110a38 38 0 0 1-3-76 62 62 0 0 1 113-13 48 48 0 0 1 78 25 33 33 0 0 1 32 64z"/></svg>';
const hills = [
  "M0 70C150 20 280 10 430 60S700 130 830 70 1080 0 1200 50V400H0z",
  "M0 40C130 90 250 120 420 70S690 0 860 60 1090 110 1200 40V400H0z",
  "M0 100C200 20 340 20 540 80S900 130 1200 30V400H0z",
];

/// Always the same stars, spread without a pattern.
const stars = Array.from({ length: 60 }, (_, index) => {
  const spread = (seed) => (Math.sin((index + 1) * seed) * 43758.5453 % 1 + 1) % 1;
  return `<circle cx="${(spread(12.9898) * 1000).toFixed()}" cy="${(spread(78.233) * 520).toFixed()}" r="${(0.7 + spread(39.425) * 1.3).toFixed(1)}" style="animation-delay:-${(spread(93.989) * 8).toFixed(1)}s"/>`;
}).join("");

export function makeScene(time, container = document.body) {
  const scene = document.createElement("div");
  scene.className = "scene";
  scene.dataset.time = time;
  scene.ariaHidden = "true";
  scene.innerHTML = `<div class="sky"></div><svg class="stars" viewBox="0 0 1000 540" preserveAspectRatio="xMidYMid slice">${stars}</svg>
    <div>${cloud.repeat(3)}</div><div class="orb"><b></b></div>
    <div class="hills">${hills.map((path) => `<svg class="hill" viewBox="0 0 1200 400" preserveAspectRatio="none"><path d="${path}"/></svg>`).join("")}</div>`;
  const orb = scene.querySelector(".orb"), number = scene.querySelector("b");
  container.prepend(scene);
  return {
    element: scene,
    set time(value) { scene.dataset.time = value; },
    set distance(value) { scene.classList.toggle("far", value === "far"); scene.classList.toggle("near", value === "near"); },
    set number(value) { number.textContent = value ?? ""; },
    /// Moves the sun: 0 is the horizon, 1 is high above it.
    rise(height, seconds = 2.4) {
      orb.style.setProperty("--pace", `${seconds}s`);
      orb.style.setProperty("--rise", height);
    },
    /// Covers the page underneath, slowly like an evening unless it has to be quick.
    arrive(isQuick) {
      scene.classList.add("arriving");
      scene.classList.toggle("quick", isQuick);
    },
    async lift() {
      scene.classList.remove("arriving");
      scene.classList.add("lifting");
      await Promise.all(scene.getAnimations().map((animation) => animation.finished)).catch(() => {});
    },
  };
}
