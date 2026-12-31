/*
 * Raritio runtime translation layer for the WebView UI.
 *
 * The web templates keep their Slovak source strings. This file translates the
 * rendered DOM (text nodes and a few attributes) into the selected language
 * and keeps watching for new nodes, so dynamically rendered modals, toasts and
 * dialogs are covered too. Exact strings and {0}, {1} patterns are looked up in
 * window.RARITIO_I18N (generated from assets/i18n/*.json).
 */
(function () {
  'use strict';

  var SUPPORTED = ['sk', 'en', 'de', 'cs'];
  var FALLBACK = 'en';
  var TEXT_ATTRS = ['placeholder', 'title', 'aria-label', 'alt'];
  var SKIP_TAGS = { SCRIPT: 1, STYLE: 1, NOSCRIPT: 1, TEXTAREA: 1 };
  var PLACEHOLDER_RE = /\{(\d+)\}/g;

  var catalogSource = window.RARITIO_I18N || {};
  var catalogs = {};
  var current = 'sk';
  var cache = new Map();
  var observer = null;
  var scheduled = false;
  var pendingNodes = new Set();
  var pendingAttrs = [];
  var textOriginal = new WeakMap();
  var textLast = new WeakMap();
  var attrOriginal = new WeakMap();
  var attrLast = new WeakMap();

  function normalizeCode(code) {
    var value = String(code || '').trim().toLowerCase().split(/[-_]/)[0];
    return SUPPORTED.indexOf(value) >= 0 ? value : '';
  }

  function escapeRegex(value) {
    return value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  }

  function compilePattern(key) {
    var parts = [];
    var last = 0;
    var match;
    PLACEHOLDER_RE.lastIndex = 0;
    while ((match = PLACEHOLDER_RE.exec(key))) {
      parts.push(escapeRegex(key.slice(last, match.index)));
      parts.push('([\\s\\S]+?)');
      last = PLACEHOLDER_RE.lastIndex;
    }
    parts.push(escapeRegex(key.slice(last)));
    return new RegExp('^' + parts.join('') + '$');
  }

  function buildCatalog(raw) {
    var exact = new Map();
    var patterns = [];
    if (!raw || typeof raw !== 'object') return { exact: exact, patterns: patterns };
    Object.keys(raw).forEach(function (key) {
      var value = raw[key];
      if (typeof value !== 'string' && (!value || typeof value !== 'object')) return;
      PLACEHOLDER_RE.lastIndex = 0;
      if (PLACEHOLDER_RE.test(key)) {
        patterns.push({ re: compilePattern(key), value: value, length: key.length });
      } else if (typeof value === 'string') {
        exact.set(key, value);
      }
    });
    patterns.sort(function (a, b) { return b.length - a.length; });
    return { exact: exact, patterns: patterns };
  }

  Object.keys(catalogSource).forEach(function (lang) {
    var code = normalizeCode(lang);
    if (code && code !== 'sk') catalogs[code] = buildCatalog(catalogSource[lang]);
  });

  function pluralCategory(lang, num) {
    if (num === null || isNaN(num)) return 'other';
    var isInt = Math.abs(num - Math.round(num)) < 1e-9;
    if (lang === 'cs' || lang === 'sk') {
      if (isInt && num === 1) return 'one';
      if (isInt && num >= 2 && num <= 4) return 'few';
      return 'other';
    }
    return num === 1 ? 'one' : 'other';
  }

  function parseNumber(value) {
    if (value === undefined || value === null) return null;
    var text = String(value).replace(/[\s\u00a0]/g, '').replace(',', '.');
    var num = Number(text);
    return isFinite(num) ? num : null;
  }

  function format(template, args) {
    var out = String(template);
    for (var i = 0; i < args.length; i++) {
      out = out.split('{' + i + '}').join(args[i]);
    }
    return out;
  }

  function renderValue(lang, value, args) {
    if (value && typeof value === 'object') {
      var category = pluralCategory(lang, parseNumber(args.length ? args[0] : null));
      var template = value[category];
      if (template === undefined) template = value.other;
      if (template === undefined) template = value[Object.keys(value)[0]];
      return format(template === undefined ? '' : template, args);
    }
    return format(value, args);
  }

  function lookup(core) {
    if (current === 'sk' || !core) return '';
    var catalog = catalogs[current];
    if (!catalog) return '';
    var exact = catalog.exact.get(core);
    if (exact !== undefined) return exact;
    for (var i = 0; i < catalog.patterns.length; i++) {
      var match = catalog.patterns[i].re.exec(core);
      if (!match) continue;
      var args = [];
      for (var k = 1; k < match.length; k++) args.push(match[k] || '');
      return { value: catalog.patterns[i].value, args: args };
    }
    return '';
  }

  function translateText(text) {
    if (!text || current === 'sk') return text;
    var lead = text.match(/^\s*/)[0];
    var trail = text.match(/\s*$/)[0];
    var core = text.slice(lead.length, text.length - trail.length);
    if (!core) return text;
    var cacheKey = current + '\u0000' + core;
    var cached = cache.get(cacheKey);
    if (cached !== undefined) return cached;
    var hit = lookup(core);
    var result = text;
    if (typeof hit === 'string') {
      result = lead + hit + trail;
    } else if (hit && hit.value !== undefined) {
      result = lead + renderValue(current, hit.value, hit.args) + trail;
    } else {
      // Wrapped multi-line HTML sentences: try collapsed whitespace.
      var collapsed = core.replace(/\s+/g, ' ').trim();
      if (collapsed !== core) {
        var collapsedHit = lookup(collapsed);
        if (typeof collapsedHit === 'string') result = lead + collapsedHit + trail;
        else if (collapsedHit && collapsedHit.value !== undefined) {
          result = lead + renderValue(current, collapsedHit.value, collapsedHit.args) + trail;
        }
      }
    }
    if (cache.size > 6000) cache.clear();
    cache.set(cacheKey, result);
    return result;
  }

  function processTextNode(node) {
    var value = node.nodeValue;
    if (!value) return;
    var last = textLast.get(node);
    if (last === value) return;
    var original = textOriginal.get(node);
    if (original === undefined || last !== value) {
      original = value;
      textOriginal.set(node, original);
    }
    var translated = translateText(original);
    if (translated !== value) node.nodeValue = translated;
    textLast.set(node, node.nodeValue);
  }

  function processAttr(el, attr) {
    if (!el || !el.getAttribute || !el.hasAttribute(attr)) return;
    var value = el.getAttribute(attr);
    var lasts = attrLast.get(el);
    var last = lasts ? lasts[attr] : undefined;
    if (last === value) return;
    var originals = attrOriginal.get(el);
    if (!originals) { originals = {}; attrOriginal.set(el, originals); }
    if (originals[attr] === undefined || last !== value) originals[attr] = value;
    var translated = translateText(originals[attr]);
    if (translated !== value) el.setAttribute(attr, translated);
    if (!lasts) { lasts = {}; attrLast.set(el, lasts); }
    lasts[attr] = el.getAttribute(attr);
  }

  function reapplyAttr(el, attr) {
    var originals = attrOriginal.get(el);
    if (!originals || originals[attr] === undefined) return;
    var translated = translateText(originals[attr]);
    if (el.getAttribute(attr) !== translated) el.setAttribute(attr, translated);
    var lasts = attrLast.get(el);
    if (!lasts) { lasts = {}; attrLast.set(el, lasts); }
    lasts[attr] = el.getAttribute(attr);
  }

  function reapplyTextNode(node) {
    var original = textOriginal.get(node);
    if (original === undefined) return;
    var translated = translateText(original);
    if (node.nodeValue !== translated) node.nodeValue = translated;
    textLast.set(node, node.nodeValue);
  }

  function processTree(root) {
    if (!root) return;
    if (root.nodeType === 3) { processTextNode(root); return; }
    if (root.nodeType !== 1 && root.nodeType !== 9 && root.nodeType !== 11) return;
    var stack = [root];
    while (stack.length) {
      var el = stack.pop();
      if (el.nodeType === 1) {
        if (SKIP_TAGS[el.tagName]) continue;
        for (var a = 0; a < TEXT_ATTRS.length; a++) {
          if (el.hasAttribute(TEXT_ATTRS[a])) processAttr(el, TEXT_ATTRS[a]);
        }
      }
      var child = el.firstChild;
      while (child) {
        if (child.nodeType === 3) processTextNode(child);
        else if (child.nodeType === 1) stack.push(child);
        child = child.nextSibling;
      }
    }
  }

  function processAll(root) {
    if (!root) return;
    var stack = [root];
    while (stack.length) {
      var el = stack.pop();
      if (el.nodeType === 1) {
        if (SKIP_TAGS[el.tagName]) continue;
        for (var a = 0; a < TEXT_ATTRS.length; a++) {
          if (el.hasAttribute(TEXT_ATTRS[a])) {
            if (attrOriginal.get(el) && attrOriginal.get(el)[TEXT_ATTRS[a]] !== undefined) {
              reapplyAttr(el, TEXT_ATTRS[a]);
            } else {
              processAttr(el, TEXT_ATTRS[a]);
            }
          }
        }
      }
      var child = el.firstChild;
      while (child) {
        if (child.nodeType === 3) {
          if (textOriginal.has(child)) reapplyTextNode(child);
          else processTextNode(child);
        } else if (child.nodeType === 1) stack.push(child);
        child = child.nextSibling;
      }
    }
  }

  function flush() {
    scheduled = false;
    var nodes = Array.from(pendingNodes);
    pendingNodes.clear();
    var attrs = pendingAttrs;
    pendingAttrs = [];
    attrs.forEach(function (item) { processAttr(item.el, item.attr); });
    nodes.forEach(function (node) {
      if (node.nodeType === 3) processTextNode(node);
      else processTree(node);
    });
  }

  function schedule() {
    if (scheduled) return;
    scheduled = true;
    Promise.resolve().then(flush);
  }

  function queueNode(node) {
    if (!node) return;
    pendingNodes.add(node);
    schedule();
  }

  function queueAttr(el, attr) {
    if (!el || !attr) return;
    pendingAttrs.push({ el: el, attr: attr });
    schedule();
  }

  function ensureObserver() {
    if (observer || typeof MutationObserver === 'undefined' || !document.body) return;
    observer = new MutationObserver(function (records) {
      for (var i = 0; i < records.length; i++) {
        var rec = records[i];
        if (rec.type === 'childList') {
          for (var j = 0; j < rec.addedNodes.length; j++) pendingNodes.add(rec.addedNodes[j]);
          if (rec.addedNodes.length) schedule();
        } else if (rec.type === 'characterData') {
          pendingNodes.add(rec.target);
          schedule();
        } else if (rec.type === 'attributes') {
          pendingAttrs.push({ el: rec.target, attr: rec.attributeName });
          schedule();
        }
      }
    });
    observer.observe(document.body, {
      childList: true,
      subtree: true,
      characterData: true,
      attributes: true,
      attributeFilter: TEXT_ATTRS
    });
  }

  function setLanguage(lang) {
    var code = normalizeCode(lang) || FALLBACK;
    current = code;
    if (document.documentElement) document.documentElement.lang = code;
    if (!document.body) {
      if (document.addEventListener) {
        document.addEventListener('DOMContentLoaded', function () {
          ensureObserver();
          processTree(document.body);
        }, { once: true });
      }
      return;
    }
    ensureObserver();
    processAll(document.body);
  }

  function install() {
    ensureObserver();
    if (document.body) processTree(document.body);
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', install, { once: true });
  } else {
    install();
  }

  window.RaritioI18n = {
    supported: SUPPORTED.slice(),
    fallback: FALLBACK,
    normalizeCode: normalizeCode,
    getLanguage: function () { return current; },
    setLanguage: setLanguage,
    t: translateText,
    translateTree: processTree,
    refresh: function () { if (document.body) processAll(document.body); }
  };
})();
