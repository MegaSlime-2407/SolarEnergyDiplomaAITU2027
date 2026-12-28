// Four screens. The address keeps the screen name, so Back and page reload work.

const SCREENS = ["data", "balance", "plan", "error"];

function openScreen(name) {
  if (window.location.hash === `#${name}`) showScreen();
  else window.location.hash = name;
}

function showScreen() {
  const requested = window.location.hash.slice(1);
  const name = SCREENS.includes(requested) ? requested : "data";
  SCREENS.forEach((screen) => {
    document.getElementById(`screen-${screen}`).hidden = screen !== name;
  });
  document.querySelectorAll(".menu a").forEach((link) => {
    if (link.hash === `#${name}`) link.setAttribute("aria-current", "page");
    else link.removeAttribute("aria-current");
  });
  updateTitle();
  window.scrollTo(0, 0);
}

function updateTitle() {
  document.title = `${document.querySelector("main > section:not([hidden]) h1").textContent} — SolarBalance`;
}

window.addEventListener("hashchange", showScreen);
document.addEventListener("languagechange", updateTitle);
showScreen();
