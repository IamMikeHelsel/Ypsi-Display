"use strict";

const scene = document.querySelector(".landscape");
const panel = document.querySelector(".panel");
const brightness = document.querySelector("#light");
const warmth = document.querySelector("#warm");
const resolution = document.querySelector("#size");
const setups = document.querySelector(".presets");
const confirmation = document.querySelector(".confirm");
const statusMessage = panel.querySelector('[role="status"]');
const keep = document.querySelector("#keep");
const revert = document.querySelector("#revert");
const examples = {
  day: [90, 20, 2560],
  focus: [100, 0, 3200],
  evening: [58, 78, 1920],
};

let original = null;
let timer;
let deadline;
let returnFocus;
let current = [...examples.day];

function paint() {
  const [light, warm, width] = current;
  brightness.value = light;
  warmth.value = warm;
  resolution.value = width;
  for (const range of [brightness, warmth]) {
    const percent = (range.valueAsNumber - range.min) * 100 / (range.max - range.min);
    range.style.setProperty("--pct", percent + "%");
    range.setAttribute("aria-valuetext", range.value + "%");
    range.previousElementSibling.value = range.value + "%";
  }
  document.querySelector("#details").textContent = resolution.selectedOptions[0].text + " · 60 Hz";
  scene.style.setProperty("--light", 0.16 + light * 0.009);
  scene.style.setProperty("--warm", warm * 0.008);
  scene.style.setProperty("--zoom", ({1920: 1.18, 2560: 1.035, 3200: 1})[width]);
  for (const button of setups.querySelectorAll("button")) {
    const active = examples[button.dataset.setup].every((v, i) => current[i] === v);
    button.setAttribute("aria-pressed", String(active));
  }
  confirmation.hidden = !original;
  setups.hidden = !!original;
}

function finish(accepted, message) {
  const restoreFocus = confirmation.contains(document.activeElement);
  if (original && !accepted) current = original;
  clearInterval(timer);
  original = null;
  paint();
  statusMessage.textContent = message;
  if (restoreFocus) returnFocus.focus({preventScroll: true});
}

function tick() {
  if (!original) return;
  const remaining = Math.ceil((deadline - Date.now()) / 1000);
  if (remaining <= 0) finish(false, "Time’s up. Previous settings restored.");
  else confirmation.querySelector("b").textContent = remaining;
}

function preview(values, source) {
  if (values.every((v, i) => current[i] === v)) {
    statusMessage.textContent = "Already using these settings.";
    return;
  }
  if (!original) {
    original = current;
    returnFocus = source;
  }
  current = values;
  clearInterval(timer);
  deadline = Date.now() + 15000;
  tick();
  timer = setInterval(tick, 200);
  paint();
  statusMessage.textContent = "Previewing display settings for 15 seconds. Choose Keep or Revert.";
  if (setups.contains(source)) keep.focus({preventScroll: true});
}

for (const range of [brightness, warmth]) {
  range.addEventListener("input", () => {
    current = [brightness.valueAsNumber, warmth.valueAsNumber, current[2]];
    paint();
  });
}
resolution.addEventListener("change", () => {
  preview([current[0], current[1], Number(resolution.value)], resolution);
});
for (const button of setups.querySelectorAll("button")) {
  button.addEventListener("click", () => preview([...examples[button.dataset.setup]], button));
}
keep.addEventListener("click", () => finish(true, "Demo settings kept."));
revert.addEventListener("click", () => finish(false, "Previous settings restored."));
panel.addEventListener("reset", event => {
  event.preventDefault();
  current = [...examples.day];
  finish(true, "Demo reset.");
});
panel.addEventListener("keydown", event => {
  if (original && event.key === "Escape") finish(false, "Previous settings restored.");
});
document.addEventListener("visibilitychange", tick);
paint();
panel.hidden = false;
document.querySelector("#demo-note").hidden = false;

// The commands stay selectable when scripting or clipboard access is unavailable.
if (navigator.clipboard?.writeText) {
  for (const block of document.querySelectorAll(".commands")) {
    const button = block.querySelector("button");
    const code = block.querySelector("code");
    const status = block.querySelector('[role="status"]');
    const label = button.textContent;
    let reset;
    button.hidden = false;
    button.addEventListener("click", async () => {
      clearTimeout(reset);
      try {
        await navigator.clipboard.writeText(code.textContent);
        button.textContent = "Copied";
        status.classList.add("sr-only");
        status.textContent = "Commands copied.";
        reset = setTimeout(() => {
          button.textContent = label;
          status.textContent = "";
        }, 2500);
      } catch {
        button.textContent = label;
        window.getSelection()?.selectAllChildren(code);
        status.classList.remove("sr-only");
        status.textContent = "Clipboard access was blocked. Copy the selected commands with ⌘C or the Copy menu.";
      }
    });
  }
}
