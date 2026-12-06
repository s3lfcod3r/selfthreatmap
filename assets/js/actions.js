// Ersatz für Inline-Handler (onclick="…"), damit die CSP ohne 'unsafe-inline' auskommt.
// Elemente tragen data-onclick / data-onchange / data-oninput mit einfachen Aufrufen wie
//   setTheme('red')   setFeedPage(3)   setLanguage(this.value)   event.stopPropagation();f()
// Erlaubt sind nur Aufrufe globaler Funktionen mit festen Argumenten — kein eval.
(function () {
  'use strict';
  var TYPES = ['click', 'change', 'input'];
  var SEL = TYPES.map(function (t) { return '[data-on' + t + ']'; }).join(',');

  // An sep trennen, aber nicht innerhalb von Anführungszeichen oder Klammern.
  function splitTop(src, sep) {
    var out = [], cur = '', quote = null, depth = 0;
    for (var i = 0; i < src.length; i++) {
      var c = src[i];
      if (quote) {
        cur += c;
        if (c === '\\' && i + 1 < src.length) { cur += src[++i]; continue; }
        if (c === quote) quote = null;
        continue;
      }
      if (c === "'" || c === '"') { quote = c; cur += c; continue; }
      if (c === '(') depth++;
      else if (c === ')') depth--;
      if (c === sep && depth === 0) { out.push(cur); cur = ''; continue; }
      cur += c;
    }
    out.push(cur);
    return out.map(function (s) { return s.trim(); }).filter(Boolean);
  }

  function parseArg(tok, el, ev) {
    if (/^'(?:[^'\\]|\\.)*'$/.test(tok) || /^"(?:[^"\\]|\\.)*"$/.test(tok)) {
      return tok.slice(1, -1).replace(/\\(.)/g, '$1');
    }
    if (/^-?\d+(\.\d+)?$/.test(tok)) return Number(tok);
    if (tok === 'event') return ev;
    if (tok === 'this') return el;
    if (tok === 'this.value') return el.value;
    if (tok === 'true') return true;
    if (tok === 'false') return false;
    if (tok === 'null') return null;
    throw new Error('Argument nicht erlaubt: ' + tok);
  }

  function run(code, el, ev) {
    splitTop(code, ';').forEach(function (stmt) {
      var m = /^([A-Za-z_$][\w$]*(?:\.[A-Za-z_$][\w$]*)?)\((.*)\)$/.exec(stmt);
      if (!m) { console.error('[actions] Anweisung nicht erlaubt:', stmt); return; }
      var name = m[1];
      if (name === 'event.stopPropagation') { ev.stopPropagation(); return; }
      if (name === 'event.preventDefault') { ev.preventDefault(); return; }
      var fn = name.indexOf('.') === -1 ? window[name] : null;
      if (typeof fn !== 'function') { console.error('[actions] Unbekannte Funktion:', name); return; }
      var args;
      try {
        args = splitTop(m[2], ',').map(function (t) { return parseArg(t, el, ev); });
      } catch (e) { console.error('[actions]', e.message, 'in', stmt); return; }
      fn.apply(el, args);
    });
  }

  function bind(el) {
    TYPES.forEach(function (type) {
      var attr = 'data-on' + type, flag = '__stmOn' + type;
      if (!el.hasAttribute(attr) || el[flag]) return;
      el[flag] = true;
      el.addEventListener(type, function (ev) {
        var code = el.getAttribute(attr);
        if (code) run(code, el, ev);
      });
    });
  }

  function scan(node) {
    if (!node || node.nodeType !== 1) return;
    bind(node);
    var list = node.querySelectorAll(SEL);
    for (var i = 0; i < list.length; i++) bind(list[i]);
  }

  new MutationObserver(function (muts) {
    muts.forEach(function (m) {
      if (m.type === 'attributes') bind(m.target);
      else m.addedNodes.forEach(scan);
    });
  }).observe(document.documentElement, {
    childList: true, subtree: true, attributes: true,
    attributeFilter: TYPES.map(function (t) { return 'data-on' + t; })
  });

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', function () { scan(document.documentElement); });
  } else {
    scan(document.documentElement);
  }
})();
