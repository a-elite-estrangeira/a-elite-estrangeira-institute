try{
(function () {
  var themeStorageKey = "zeit-theme";
  var media = window.matchMedia("(prefers-color-scheme: light)");

  function resolvedTheme(theme) {
    return theme === "system" ? (media.matches ? "light" : "dark") : theme;
  }

  function syncThemeControls(theme) {
    document.querySelectorAll('.theme-switcher_root__DrzBE input[type="radio"]').forEach(function (input) {
      input.checked = input.value === theme;
    });
  }

  function applyTheme(theme, persist) {
    var selectedTheme = theme === "light" || theme === "dark" ? theme : "system";
    var resolved = resolvedTheme(selectedTheme);
    var root = document.documentElement;

    root.classList.add("theme-switching-instant");
    root.classList.remove("light-theme", "dark-theme", "light", "dark");
    root.classList.add(resolved === "light" ? "light-theme" : "dark-theme");
    root.classList.add(resolved);
    root.style.colorScheme = resolved;
    root.style.backgroundColor = resolved === "light" ? "rgb(255, 255, 255)" : "rgb(0, 0, 0)";

    if (persist !== false) {
      try {
        localStorage.setItem(themeStorageKey, selectedTheme);
        localStorage.setItem("site-theme", selectedTheme);
        document.cookie = "site-theme=" + resolved + "; path=/; max-age=31536000; samesite=lax";
      } catch (error) {}
    }

    syncThemeControls(selectedTheme);
    window.requestAnimationFrame(function () {
      window.requestAnimationFrame(function () {
        root.classList.remove("theme-switching-instant");
      });
    });
  }

  function customizeCourseList() {
    var heading = Array.from(document.querySelectorAll("main h2")).find(function (element) {
      return element.textContent.trim() === "Cursos";
    });
    var courseColumn = heading && heading.parentElement && heading.parentElement.nextElementSibling;

    if (!courseColumn) {
      return;
    }

    Array.from(courseColumn.querySelectorAll(":scope > a")).forEach(function (course, index) {
      if (index > 0) {
        course.remove();
      }
    });
  }

  function init() {
    var savedTheme = "dark";

    try {
      savedTheme = localStorage.getItem(themeStorageKey) || (localStorage.getItem("site-theme") || localStorage.getItem("elite-academy-theme")) || "dark";
    } catch (error) {}

    customizeCourseList();
    applyTheme(savedTheme, false);

    document.addEventListener("change", function (event) {
      var input = event.target;

      if (input.matches('.theme-switcher_root__DrzBE input[type="radio"]')) {
        applyTheme(input.value, true);
      }
    });

    media.addEventListener("change", function () {
      var selectedTheme = "dark";

      try {
        selectedTheme = localStorage.getItem(themeStorageKey) || (localStorage.getItem("site-theme") || localStorage.getItem("elite-academy-theme")) || "dark";
      } catch (error) {}

      if (selectedTheme === "system") {
        applyTheme("system", false);
      }
    });
  }

  var style = document.createElement("style");
  style.textContent =
    "html.theme-switching-instant,html.theme-switching-instant *,html.theme-switching-instant *::before,html.theme-switching-instant *::after{" +
    "transition:none!important;animation:none!important;animation-duration:0s!important;" +
    "}" +
    "html.light-theme .navigation-menu_menuSubLink__jde_U:hover .navigation-menu_icon__xsndA{" +
    "background:#7a1116!important;" +
    "}" +
    "html.light-theme .navigation-menu_menuSubLink__jde_U:hover .navigation-menu_menuItemText__l6KEM{" +
    "--text-color:#7a1116!important;color:#7a1116!important;" +
    "}";
  document.head.appendChild(style);
  window.setSiteTheme = applyTheme;

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", init);
  } else {
    init();
  }
})();


}catch(e){console.error('SiteTheme',e)}
});
;
document.addEventListener('DOMContentLoaded',function(){
