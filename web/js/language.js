// Interface language. Russian is the default, the choice is kept in this browser.

const LANGUAGE_KEY = "solar-balance-language";
let language = "ru";

const tr = (russian, english) => (language === "en" ? english : russian);

function savedLanguage() {
  try {
    return localStorage.getItem(LANGUAGE_KEY) === "en" ? "en" : "ru";
  } catch (error) {
    return "ru";
  }
}

function applyLanguage(name) {
  language = name;
  document.documentElement.lang = name;
  document.querySelectorAll("[data-en]").forEach((element) => {
    element.dataset.ru ??= element.textContent;
    element.textContent = element.dataset[name];
  });
  document.querySelectorAll("[data-label-en]").forEach((element) => {
    element.dataset.labelRu ??= element.getAttribute("aria-label");
    element.setAttribute("aria-label", tr(element.dataset.labelRu, element.dataset.labelEn));
  });
  document.querySelectorAll("[data-language]").forEach((button) => {
    button.setAttribute("aria-pressed", String(button.dataset.language === name));
  });
}

document.querySelectorAll("[data-language]").forEach((button) => {
  button.addEventListener("click", () => {
    applyLanguage(button.dataset.language);
    try {
      localStorage.setItem(LANGUAGE_KEY, language);
    } catch (error) {
      // The choice then lasts until the page is reloaded.
    }
    document.dispatchEvent(new Event("languagechange"));
  });
});

applyLanguage(savedLanguage());
