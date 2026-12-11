(function () {
  "use strict";

  function stripDecorations(input) {
    var t = String(input).trim();
    t = t.replace(/^[-*+•·]\s+/, "");
    t = t.replace(/^\d+[.)、]\s*/, "");
    for (var i = 0; i < 4; i++) {
      var before = t;
      t = t.replace(/^\(\((.*)\)\)$/, "$1");
      t = t.replace(/^\(\[(.*)\]\)$/, "$1");
      t = t.replace(/^\[\((.*)\)\]$/, "$1");
      t = t.replace(/^\[\[(.*)\]\]$/, "$1");
      t = t.replace(/^\{\{(.*)\}\}$/, "$1");
      t = t.replace(/^\[(.*)\]$/, "$1");
      t = t.replace(/^\((.*)\)$/, "$1");
      if (t === before) break;
    }
    t = t.replace(/[()\[\]{}]/g, " ");
    t = t.replace(/[-_=~*]{2,}/g, " ");
    t = t.replace(/[▲▼◀▶←→↑↓⇒⇐•·^|]/g, " ");
    t = t.replace(/\s+/g, " ").trim();
    var withoutRoot = t.replace(/^root\b[\s:：\-]*/i, "").trim();
    if (withoutRoot) t = withoutRoot;
    if (t.length > 40) t = t.slice(0, 40) + "…";
    return t;
  }

  function escapeLabel(text) {
    return String(text).replace(/["\\`;]/g, " ").replace(/\s+/g, " ").trim();
  }

  function isMindmap(src) {
    var lines = String(src).replace(/\r/g, "").split("\n");
    for (var i = 0; i < lines.length; i++) {
      var t = lines[i].trim();
      if (!t) continue;
      return /^mindmap$/i.test(t);
    }
    return false;
  }

  function mindmapToFlowchart(src, limit) {
    limit = limit || 30;
    var lines = String(src).replace(/\r/g, "").split("\n");
    var nodes = [];
    var stack = [];
    for (var i = 0; i < lines.length; i++) {
      var raw = lines[i].replace(/\t/g, "    ");
      var trimmed = raw.trim();
      if (!trimmed) continue;
      if (/^mindmap$/i.test(trimmed)) continue;
      if (/^%%/.test(trimmed)) continue;
      var indent = raw.length - raw.replace(/^\s+/, "").length;
      var text = stripDecorations(trimmed);
      if (!text) continue;
      while (stack.length > 0 && stack[stack.length - 1].indent >= indent) stack.pop();
      var id = "n" + nodes.length;
      var parent = stack.length > 0 ? stack[stack.length - 1].id : null;
      nodes.push({ id: id, text: text, parent: parent });
      stack.push({ indent: indent, id: id });
      if (nodes.length >= limit) {
        nodes.push({ id: "nmore", text: "…", parent: nodes[nodes.length - 1].id });
        break;
      }
    }
    if (nodes.length === 0) return null;
    var out = ["graph TB"];
    for (var k = 0; k < nodes.length; k++) {
      var label = escapeLabel(nodes[k].text);
      if (!label) continue;
      out.push("  " + nodes[k].id + '["' + label + '"]');
      if (nodes[k].parent) out.push("  " + nodes[k].parent + " --> " + nodes[k].id);
    }
    return out.join("\n");
  }

  if (typeof module !== "undefined" && module.exports) {
    module.exports = { stripDecorations: stripDecorations, mindmapToFlowchart: mindmapToFlowchart, isMindmap: isMindmap };
    return;
  }

  function escapeHTML(value) {
    return String(value).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
  }

  function report(message) {
    try { window.webkit.messageHandlers.dslog.postMessage({ level: "error", message: String(message) }); } catch (error) {}
  }

  function showFallback(message, detail) {
    document.body.innerHTML = '<div id="stage"><div class="note">这张图没画出来</div>' +
      '<div class="detail">' + escapeHTML(message) + '</div>' +
      '<pre class="code"></pre></div>';
    var code = document.querySelector(".code");
    if (code) code.textContent = detail;
    document.documentElement.classList.add("done");
    report(message);
  }

  function fitToWidth() {
    var stage = document.getElementById("stage");
    if (!stage) return;
    var svg = stage.querySelector("svg");
    if (!svg) return;
    var box = svg.viewBox && svg.viewBox.baseVal;
    var available = stage.clientWidth - 24;
    if (!box || !box.width || available <= 0) return;
    var scale = available / box.width;
    svg.setAttribute("width", available);
    svg.setAttribute("height", Math.max(1, box.height * scale));
    svg.style.maxWidth = "100%";
    svg.style.height = "auto";
  }

  function paint(svgText) {
    var stage = document.getElementById("stage");
    if (!stage) return;
    stage.innerHTML = svgText;
    var svg = stage.querySelector("svg");
    if (svg) {
      svg.removeAttribute("height");
      svg.style.maxWidth = "";
    }
  }

  function boot() {
    window.DS_BOOTED = true;
    try {
      mermaid.initialize({
        startOnLoad: false,
        securityLevel: "loose",
        theme: "base",
        fontFamily: '-apple-system, "PingFang SC", "Helvetica Neue", sans-serif',
        themeVariables: window.DS_THEME || {},
        flowchart: {
          htmlLabels: true,
          curve: "basis",
          nodeSpacing: 34,
          rankSpacing: 48,
          padding: 10,
          useMaxWidth: true
        },
        mindmap: { padding: 12 }
      });
    } catch (error) {
      showFallback(error && error.message ? error.message : String(error), window.DS_SOURCE || "");
      return;
    }

    var source = window.DS_SOURCE || "";
    var code = source;
    if (isMindmap(source)) {
      var converted = mindmapToFlowchart(source, 30);
      if (converted) code = converted;
    }

    mermaid.render("ds-diagram", code).then(function (result) {
      paint(result.svg);
      if (window.DS_FIT !== false) fitToWidth();
      document.documentElement.classList.add("done");
    }).catch(function (error) {
      var leftovers = document.querySelectorAll('body > svg, body > div[id^="d"]');
      for (var i = 0; i < leftovers.length; i++) leftovers[i].remove();
      showFallback(error && error.message ? error.message : String(error), source);
    });
  }

  window.addEventListener("resize", function () {
    if (window.DS_FIT !== false) fitToWidth();
  });

  if (window.mermaid) {
    boot();
  } else {
    var tries = 0;
    var timer = setInterval(function () {
      tries += 1;
      if (window.mermaid) { clearInterval(timer); boot(); }
      else if (tries > 120) { clearInterval(timer); showFallback("渲染组件未加载", window.DS_SOURCE || ""); }
    }, 100);
  }
})();
