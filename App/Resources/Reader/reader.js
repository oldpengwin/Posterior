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

  // MARK: - Reading notes

  var noteAnchors = [];
  var noteLayer = null;
  var noteRenderFrame = null;
  var noteLayoutObserver = null;
  var noteObserversInstalled = false;

  function clampNumber(value, lower, upper) {
    return Math.min(Math.max(value, lower), upper);
  }

  function noteBody() {
    return document.querySelector(".post-body");
  }

  // Top-level article blocks are the stable position unit. The layer that
  // carries the marks is the only direct child that is not an article block.
  function noteBlocks() {
    var body = noteBody();
    if (!body) { return []; }
    return Array.prototype.slice.call(body.children).filter(function (element) {
      return element.getAttribute("data-posterior-note-layer") !== "true";
    });
  }

  function blockAtViewportLine(blocks, y) {
    var best = null;
    var bestDistance = Infinity;
    for (var index = 0; index < blocks.length; index += 1) {
      var rect = blocks[index].getBoundingClientRect();
      var distance = 0;
      if (y < rect.top) {
        distance = rect.top - y;
      } else if (y > rect.bottom) {
        distance = y - rect.bottom;
      }
      if (distance < bestDistance) {
        best = { block: blocks[index], rect: rect, index: index };
        bestDistance = distance;
      }
      if (distance === 0) { break; }
    }
    return best;
  }

  function textOffsetAtLine(block, rect, y) {
    var text = block.textContent || "";
    if (!text.length) { return 0; }

    var x = rect.left + Math.min(Math.max(12, rect.width * 0.08), 80);
    try {
      if (document.caretRangeFromPoint) {
        var range = document.caretRangeFromPoint(x, y);
        if (range && block.contains(range.startContainer)) {
          var prefix = document.createRange();
          prefix.selectNodeContents(block);
          prefix.setEnd(range.startContainer, range.startOffset);
          return clampNumber(prefix.toString().length, 0, text.length);
        }
      }
    } catch (error) {
      console.warn("LWReader: could not read the caret at the reading line", error);
    }

    var ratio = clampNumber((y - rect.top) / Math.max(rect.height, 1), 0, 1);
    return Math.round(text.length * ratio);
  }

  function noteSnippet(block, offset) {
    var text = block.textContent || "";
    var start = Math.max(0, offset - 60);
    var end = Math.min(text.length, offset + 120);
    return text.slice(start, end).replace(/\s+/g, " ").trim();
  }

  function currentScrollFraction() {
    var root = document.documentElement;
    var maximum = Math.max(1, root.scrollHeight - window.innerHeight);
    return clampNumber(window.scrollY / maximum, 0, 1);
  }

  window.posteriorCaptureReadingAnchor = function () {
    var body = noteBody();
    var blocks = noteBlocks();
    var fraction = currentScrollFraction();
    if (!body || !blocks.length) {
      return JSON.stringify({
        blockIndex: 0,
        characterOffset: 0,
        snippet: "",
        scrollFraction: fraction
      });
    }

    // The reading line sits above the visual centre, where the eye rests while
    // the thumb scrolls. It is a viewport position, not a document offset.
    var targetY = clampNumber(window.innerHeight * 0.36, 80, Math.max(80, window.innerHeight - 60));
    var candidate = blockAtViewportLine(blocks, targetY);
    if (!candidate) {
      return JSON.stringify({
        blockIndex: 0,
        characterOffset: 0,
        snippet: "",
        scrollFraction: fraction
      });
    }

    var offset = textOffsetAtLine(candidate.block, candidate.rect, targetY);
    return JSON.stringify({
      blockIndex: candidate.index,
      characterOffset: offset,
      snippet: noteSnippet(candidate.block, offset),
      scrollFraction: fraction
    });
  };

  function rectForCharacter(block, offset) {
    var text = block.textContent || "";
    if (!text.length) { return block.getBoundingClientRect(); }

    var target = clampNumber(Math.round(offset), 0, Math.max(0, text.length - 1));
    var walker = document.createTreeWalker(block, NodeFilter.SHOW_TEXT, null, false);
    var remaining = target;
    var node = null;
    while ((node = walker.nextNode())) {
      var length = (node.nodeValue || "").length;
      if (remaining < length) {
        var range = document.createRange();
        range.setStart(node, remaining);
        range.setEnd(node, Math.min(remaining + 1, length));
        var rect = range.getBoundingClientRect();
        if (rect && rect.height > 0) {
          return rect;
        }
        return block.getBoundingClientRect();
      }
      remaining -= length;
    }
    return block.getBoundingClientRect();
  }

  function clearNoteLayer() {
    if (noteLayer && noteLayer.parentNode) {
      noteLayer.parentNode.removeChild(noteLayer);
    }
    noteLayer = null;
  }

  function ensureNoteLayer() {
    var body = noteBody();
    if (!body) { return null; }
    if (noteLayer && noteLayer.isConnected) { return noteLayer; }

    var layer = document.createElement("div");
    layer.className = "posterior-note-layer";
    layer.setAttribute("data-posterior-note-layer", "true");
    layer.addEventListener("click", function (event) {
      var target = event.target;
      var button = target && target.closest ? target.closest(".posterior-note-tab") : null;
      if (!button) { return; }
      var entryID = button.getAttribute("data-entry-id");
      if (!entryID) { return; }
      event.preventDefault();
      event.stopPropagation();
      if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.posteriorNotes) {
        window.webkit.messageHandlers.posteriorNotes.postMessage(entryID);
      }
    });
    body.appendChild(layer);
    noteLayer = layer;
    return layer;
  }

  function renderNoteMarks() {
    noteRenderFrame = null;
    var body = noteBody();
    if (!body || !noteAnchors.length) {
      clearNoteLayer();
      return;
    }

    var layer = ensureNoteLayer();
    if (!layer) { return; }

    var blocks = noteBlocks();
    var bodyRect = body.getBoundingClientRect();
    var bodyHeight = Math.max(0, body.scrollHeight);
    var placements = [];

    noteAnchors.forEach(function (anchor) {
      var block = blocks[anchor.blockIndex] || null;
      var top = 0;
      var rect = null;
      if (block) {
        rect = rectForCharacter(block, anchor.characterOffset);
        top = rect.top - bodyRect.top;
      } else {
        // The article changed under the saved note. Scroll fraction is the
        // fallback position instead of dropping the marker.
        top = anchor.scrollFraction * bodyHeight;
      }
      placements.push({
        anchor: anchor,
        top: clampNumber(top - 7, 0, Math.max(0, bodyHeight - 28))
      });
    });

    placements.sort(function (left, right) {
      if (left.top !== right.top) { return left.top - right.top; }
      return left.anchor.order - right.anchor.order;
    });

    var lastTop = -Infinity;
    layer.textContent = "";
    placements.forEach(function (placement, index) {
      var top = placement.top;
      if (top < lastTop + 29) {
        top = lastTop + 29;
      }
      lastTop = top;

      var button = document.createElement("button");
      button.type = "button";
      button.className = "posterior-note-tab";
      button.style.top = Math.round(top) + "px";
      button.setAttribute("data-entry-id", placement.anchor.id);
      button.setAttribute(
        "aria-label",
        "Open note " + (placement.anchor.order + 1) + " at this position"
      );

      var number = document.createElement("span");
      number.className = "posterior-note-tab-number";
      number.textContent = String(placement.anchor.order + 1);
      button.appendChild(number);
      layer.appendChild(button);
    });
  }

  function scheduleNoteRender() {
    if (noteRenderFrame !== null) { return; }
    noteRenderFrame = window.requestAnimationFrame(renderNoteMarks);
  }

  function observeNoteLayout() {
    var body = noteBody();
    if (!body) { return; }
    if (!noteLayoutObserver && typeof window.ResizeObserver !== "undefined") {
      noteLayoutObserver = new window.ResizeObserver(function () {
        scheduleNoteRender();
      });
      noteLayoutObserver.observe(body);
    }
    if (noteObserversInstalled) { return; }
    noteObserversInstalled = true;
    window.addEventListener("resize", scheduleNoteRender, { passive: true });
    window.addEventListener("load", scheduleNoteRender, { once: true });
    if (document.fonts && document.fonts.ready) {
      document.fonts.ready.then(scheduleNoteRender);
    }
  }

  window.posteriorApplyNotes = function (payload) {
    var incoming = payload;
    if (typeof incoming === "string") {
      try {
        incoming = JSON.parse(incoming);
      } catch (error) {
        console.warn("LWReader: note marks payload was not valid JSON", error);
        incoming = [];
      }
    }
    if (!Array.isArray(incoming)) { incoming = []; }

    noteAnchors = incoming.map(function (item, index) {
      var anchor = item && item.anchor ? item.anchor : {};
      return {
        id: String(item && item.id ? item.id : ""),
        order: index,
        blockIndex: Math.max(0, Math.round(Number(anchor.blockIndex) || 0)),
        characterOffset: Math.max(0, Math.round(Number(anchor.characterOffset) || 0)),
        snippet: String(anchor.snippet || ""),
        scrollFraction: clampNumber(Number(anchor.scrollFraction) || 0, 0, 1)
      };
    }).filter(function (anchor) {
      return anchor.id.length > 0;
    });

    observeNoteLayout();
    scheduleNoteRender();
  };

  window.posteriorRefreshNoteMarks = function () {
    scheduleNoteRender();
  };

  // The focus band is native; this reports the actual rendered text-line boxes
  // (not a guessed font-size multiple) so Up/Down move to the next real line.
  window.posteriorFocusLines = function () {
    var body = document.querySelector(".post-body");
    if (!body) { return []; }
    var walker = document.createTreeWalker(body, NodeFilter.SHOW_TEXT, {
      acceptNode: function (node) {
        return node.textContent && node.textContent.trim().length
          ? NodeFilter.FILTER_ACCEPT
          : NodeFilter.FILTER_REJECT;
      }
    });
    var raw = [];
    while (walker.nextNode()) {
      var range = document.createRange();
      range.selectNodeContents(walker.currentNode);
      var rects = range.getClientRects();
      for (var i = 0; i < rects.length; i += 1) {
        var rect = rects[i];
        if (rect.width > 4 && rect.height > 4) {
          raw.push({ top: rect.top + window.scrollY, height: rect.height });
        }
      }
    }
    raw.sort(function (a, b) { return a.top - b.top; });
    var lines = [];
    for (var j = 0; j < raw.length; j += 1) {
      var last = lines[lines.length - 1];
      if (!last || Math.abs(last.top - raw[j].top) > 1) {
        lines.push(raw[j]);
      }
    }
    return lines;
  };

  // Headings already rendered in the article: the chapter quick-scroll uses
  // these directly rather than re-parsing the source.
  window.posteriorChapters = function () {
    var body = document.querySelector(".post-body");
    if (!body) { return []; }
    var headings = body.querySelectorAll("h1, h2, h3, h4, h5, h6");
    var max = Math.max(1, document.documentElement.scrollHeight - window.innerHeight);
    var out = [];
    for (var i = 0; i < headings.length; i += 1) {
      var el = headings[i];
      var title = (el.textContent || "").replace(/\s+/g, " ").trim();
      if (!title) { continue; }
      var top = el.getBoundingClientRect().top + window.scrollY;
      el.setAttribute("data-posterior-chapter", String(i));
      out.push({
        id: i,
        title: title,
        top: top,
        fraction: Math.min(1, Math.max(0, top / max))
      });
    }
    return out;
  };

  window.posteriorScrollToChapter = function (id) {
    var el = document.querySelector('[data-posterior-chapter="' + id + '"]');
    if (!el) { return; }
    var top = el.getBoundingClientRect().top + window.scrollY - 12;
    window.scrollTo({ top: top, behavior: "smooth" });
  };

  function boot() {
    renderMath(document.querySelector(".post-body"));
    renderMath(document.querySelector(".comments-body"));
    bindVoting();
    observeNoteLayout();
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", boot, { once: true });
  } else {
    boot();
  }
})();
