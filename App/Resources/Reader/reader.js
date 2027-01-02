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

  function setVoteStatus(text) {
    var status = document.querySelector("#post-voting [data-vote-status]");
    if (!status) { return; }
    status.textContent = text || "";
    status.hidden = !text;
  }

  function bindVoting() {
    var root = document.getElementById("post-voting");
    if (!root || root.dataset.bound === "true") { return; }
    root.dataset.bound = "true";
    root.querySelectorAll("[data-posterior-vote]").forEach(function (button) {
      button.addEventListener("click", function () {
        if (root.dataset.busy === "true") { return; }
        if (root.dataset.signedIn !== "true") {
          setVoteStatus("Sign in to vote.");
          return;
        }
        var direction = button.getAttribute("data-posterior-vote");
        if (!direction) { return; }
        if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.posteriorVote) {
          window.webkit.messageHandlers.posteriorVote.postMessage(direction);
        }
      });
    });
  }

  window.posteriorApplyVote = function (score, direction, signedIn, busy) {
    var root = document.getElementById("post-voting");
    if (!root) { return; }
    root.dataset.signedIn = signedIn ? "true" : "false";
    root.dataset.busy = busy ? "true" : "false";
    var scoreElement = root.querySelector("[data-vote-score]");
    if (scoreElement) { scoreElement.textContent = score; }
    root.querySelectorAll("[data-posterior-vote]").forEach(function (button) {
      var active = button.getAttribute("data-posterior-vote") === direction;
      button.classList.toggle("is-active", active);
      button.setAttribute("aria-pressed", active ? "true" : "false");
      button.disabled = busy;
    });
    if (busy) {
      setVoteStatus("Saving vote…");
    } else if (!signedIn) {
      setVoteStatus("Sign in to vote.");
    } else {
      setVoteStatus("");
    }
  };

  function boot() {
    renderMath(document.querySelector(".post-body"));
    renderMath(document.querySelector(".comments-body"));
    bindVoting();
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", boot, { once: true });
  } else {
    boot();
  }
})();
