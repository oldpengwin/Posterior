(function () {
  "use strict";

  function renderMath(root) {
    if (!root || typeof window.renderMathInElement !== "function") {
      return;
    }
    try {
      window.renderMathInElement(root, {
        delimiters: [
          { left: "$$", right: "$$", display: true },
          { left: "\\[", right: "\\]", display: true },
          { left: "\\(", right: "\\)", display: false },
          { left: "$", right: "$", display: false }
        ],
        throwOnError: false,
        strict: "ignore",
        ignoredTags: [
          "script", "noscript", "style", "textarea", "pre", "code", "option"
        ]
      });
    } catch (error) {
      // A malformed equation must never hide the prose around it. KaTeX has
      // already been asked not to throw; this boundary is deliberately loud
      // for the debug console instead of turning a renderer bug into silence.
      console.warn("LWReader: math rendering failed", error);
    }
  }

  function boot() {
    renderMath(document.querySelector(".post-body"));
    renderMath(document.querySelector(".comments-body"));
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", boot, { once: true });
  } else {
    boot();
  }
})();
