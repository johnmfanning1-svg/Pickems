(function () {
  var STORAGE_KEY = "pickems-site-theme";

  function prefersDark() {
    return window.matchMedia("(prefers-color-scheme: dark)").matches;
  }

  function systemTheme() {
    return prefersDark() ? "dark" : "light";
  }

  function readStored() {
    try {
      var v = localStorage.getItem(STORAGE_KEY);
      return v === "light" || v === "dark" ? v : null;
    } catch (e) {
      return null;
    }
  }

  function writeStored(theme) {
    try {
      localStorage.setItem(STORAGE_KEY, theme);
    } catch (e) { /* ignore */ }
  }

  function clearStored() {
    try {
      localStorage.removeItem(STORAGE_KEY);
    } catch (e) { /* ignore */ }
  }

  function applyTheme(theme) {
    document.documentElement.setAttribute("data-theme", theme);
    var buttons = document.querySelectorAll("[data-theme-toggle]");
    buttons.forEach(function (btn) {
      var mode = btn.getAttribute("data-theme-toggle");
      btn.setAttribute("aria-pressed", mode === theme ? "true" : "false");
    });
  }

  function effectiveTheme() {
    return readStored() || systemTheme();
  }

  function bindToggle(root) {
    root.addEventListener("click", function (event) {
      var btn = event.target.closest("[data-theme-toggle]");
      if (!btn || !root.contains(btn)) return;
      var choice = btn.getAttribute("data-theme-toggle");
      if (choice !== "light" && choice !== "dark") return;
      writeStored(choice);
      applyTheme(choice);
    });
  }

  function init() {
    applyTheme(effectiveTheme());
    document.querySelectorAll(".site-theme-toggle").forEach(bindToggle);

    window.matchMedia("(prefers-color-scheme: dark)").addEventListener("change", function () {
      if (readStored()) return;
      applyTheme(systemTheme());
    });
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", init);
  } else {
    init();
  }

  window.PickemsSiteTheme = {
    applyTheme: applyTheme,
    clearStored: clearStored,
  };
})();