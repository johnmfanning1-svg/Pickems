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

  function applyTheme(theme) {
    document.documentElement.setAttribute("data-theme", theme);
    var buttons = document.querySelectorAll("[data-theme-toggle]");
    buttons.forEach(function (btn) {
      var mode = btn.getAttribute("data-theme-toggle");
      btn.setAttribute("aria-pressed", mode === theme ? "true" : "false");
    });
    applyPromoVideo(theme);
  }

  function effectiveTheme() {
    return readStored() || systemTheme();
  }

  function reduceMotion() {
    return window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  }

  function applyPromoVideo(theme) {
    var video = document.querySelector("video.promo");
    if (!video) return;
    var src = video.getAttribute(theme === "dark" ? "data-src-dark" : "data-src-light");
    var poster = video.getAttribute(theme === "dark" ? "data-poster-dark" : "data-poster-light");
    if (!src) return;
    if (poster) video.setAttribute("poster", poster);
    if (video.getAttribute("src") !== src) {
      video.setAttribute("src", src);
      video.load();
    }
    if (reduceMotion()) {
      video.removeAttribute("autoplay");
      video.pause();
      return;
    }
    video.setAttribute("autoplay", "");
    var playPromise = video.play();
    if (playPromise && typeof playPromise.catch === "function") {
      playPromise.catch(function () { /* poster stays visible */ });
    }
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
  };
})();