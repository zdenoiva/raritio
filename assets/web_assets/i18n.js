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
  var SENTENCE_SPLIT_RE = /(?<=[.!?…])\s+(?=[A-ZÁÄČĎÉÍĹĽŇÓÔŔŠŤÚÝŽ„"'(\[])/;
  var COMPOSITE_SPLIT_RE = /(\s+[·+•]\s+|\s+\/\s+)/;
  var NO_COMPOSITE_SELECTOR = '.deck-summary-name,.binder-actions-name,.binder-card-name,.binder-name,.card-name,.search-result-name,.deck-picker-button,.binder-actions-name-row,input,textarea';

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
      var placeholderNums = [];
      var placeholderMatch;
      PLACEHOLDER_RE.lastIndex = 0;
      while ((placeholderMatch = PLACEHOLDER_RE.exec(key))) {
        placeholderNums.push(Number(placeholderMatch[1]));
      }
      if (placeholderNums.length) {
        patterns.push({ re: compilePattern(key), value: value, length: key.length, key: key, nums: placeholderNums });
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
      if (args[i] === undefined) continue;
      out = out.split('{' + i + '}').join(args[i]);
    }
    return out;
  }

  // Word fragments passed into {n} placeholders (e.g. "8 kariet" or
  // "plný výkon") are grammatically different per language. Only these known
  // grammar tokens are localized; user data / card names stay untouched.
  var GRAMMAR_ARGS = { 'karta': 1, 'karty': 1, 'kariet': 1, 'plný': 1, 'vyvážený': 1, 'úsporný': 1 };

  function localizeArg(lang, raw) {
    if (typeof raw !== 'string' || !GRAMMAR_ARGS[raw.trim()]) return raw;
    var catalog = catalogs[lang];
    if (!catalog) return raw;
    var exact = catalog.exact.get(raw.trim());
    return (typeof exact === 'string' && exact) ? exact : raw;
  }

  function renderValue(lang, value, args) {
    var localizedArgs = args.map(function (a) { return localizeArg(lang, a); });
    if (value && typeof value === 'object') {
      var countArg = null;
      for (var a = 0; a < args.length; a++) {
        if (args[a] !== undefined && args[a] !== '') { countArg = args[a]; break; }
      }
      var category = pluralCategory(lang, parseNumber(countArg));
      var template = value[category];
      if (template === undefined) template = value.other;
      if (template === undefined) template = value[Object.keys(value)[0]];
      return format(template === undefined ? '' : template, localizedArgs);
    }
    return format(value, localizedArgs);
  }

  function lookupString(text) {
    var hit = lookup(text);
    if (typeof hit === 'string' && hit !== '') return hit;
    if (hit && hit.value !== undefined) return renderValue(current, hit.value, hit.args);
    return null;
  }

  function formatMessage(key, args) {
    var values = Array.isArray(args) ? args : [];
    if (current === 'sk') return format(key, values.map(function (v) { return String(v); }));
    var catalog = catalogs[current];
    if (catalog) {
      for (var i = 0; i < catalog.patterns.length; i++) {
        var rule = catalog.patterns[i];
        if (rule.key === key) {
          return renderValue(current, rule.value, values.map(function (v) { return String(v); }));
        }
      }
      var exact = catalog.exact.get(key);
      if (typeof exact === 'string') return exact;
    }
    return format(key, values.map(function (v) { return String(v); }));
  }

  function lookup(core) {
    // null means "no translation": the original text must be kept. Never
    // return an empty string for a miss, otherwise untranslated labels (card
    // names, prices, icons, brand names…) would disappear.
    if (current === 'sk' || !core) return null;
    var catalog = catalogs[current];
    if (!catalog) return null;
    var exact = catalog.exact.get(core);
    if (exact !== undefined) return exact;
    for (var i = 0; i < catalog.patterns.length; i++) {
      var match = catalog.patterns[i].re.exec(core);
      if (!match) continue;
      var args = [];
      var nums = catalog.patterns[i].nums || [];
      for (var k = 1; k < match.length; k++) {
        var slot = nums.length >= k ? nums[k - 1] : k - 1;
        args[slot] = match[k] || '';
      }
      return { value: catalog.patterns[i].value, args: args };
    }
    return null;
  }

  function translateComposite(text) {
    if (!COMPOSITE_SPLIT_RE.test(text)) return null;
    var pieces = text.split(COMPOSITE_SPLIT_RE);
    var changed = false;
    var out = [];
    for (var i = 0; i < pieces.length; i++) {
      var piece = pieces[i];
      if (i % 2 === 1) {
        out.push(piece);
        continue;
      }
      var hit = lookupString(piece.trim());
      if (hit !== null) {
        out.push(hit);
        changed = true;
      } else {
        out.push(piece);
      }
    }
    return changed ? out.join('') : null;
  }

  function translateText(text, allowComposite) {
    if (!text || current === 'sk') return text;
    var lead = text.match(/^\s*/)[0];
    var trail = text.match(/\s*$/)[0];
    var core = text.slice(lead.length, text.length - trail.length);
    if (!core) return text;
    var cacheKey = current + '\u0000' + (allowComposite === false ? 'n' : 'y') + '\u0000' + text;
    var cached = cache.get(cacheKey);
    if (cached !== undefined) return cached;
    var result = text;
    var translated = lookupString(core);
    if (translated !== null) {
      result = lead + translated + trail;
    } else {
      // Wrapped multi-line HTML sentences: try collapsed whitespace.
      var collapsed = core.replace(/\s+/g, ' ').trim();
      if (collapsed !== core) translated = lookupString(collapsed);
      if (translated === null && allowComposite !== false) {
        // A text node can hold several sentences, e.g. around an inline link
        // or a <strong> fragment. Translate each sentence on its own.
        var parts = collapsed.split(SENTENCE_SPLIT_RE);
        if (parts.length > 1) {
          var changed = false;
          var out = [];
          for (var p = 0; p < parts.length; p++) {
            var piece = parts[p].trim();
            var pieceHit = lookupString(piece);
            if (pieceHit === null) pieceHit = translateComposite(piece);
            if (pieceHit !== null) {
              out.push(pieceHit);
              changed = true;
            } else {
              out.push(parts[p]);
            }
          }
          if (changed) translated = out.join(' ');
        } else {
          // Composed labels like "Casual 60 · Ramp · Black + Red · auto":
          // translate each part separated by ·, + or / on its own.
          translated = translateComposite(collapsed);
        }
      }
      if (translated !== null) result = lead + translated + trail;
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
    var parent = node.parentElement;
    var allowComposite = !(parent && parent.closest && parent.closest(NO_COMPOSITE_SELECTOR));
    var translated = translateText(original, allowComposite);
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
    var translated = translateText(originals[attr], false);
    if (translated !== value) el.setAttribute(attr, translated);
    if (!lasts) { lasts = {}; attrLast.set(el, lasts); }
    lasts[attr] = el.getAttribute(attr);
  }

  function reapplyAttr(el, attr) {
    var originals = attrOriginal.get(el);
    if (!originals || originals[attr] === undefined) return;
    var translated = translateText(originals[attr], false);
    if (el.getAttribute(attr) !== translated) el.setAttribute(attr, translated);
    var lasts = attrLast.get(el);
    if (!lasts) { lasts = {}; attrLast.set(el, lasts); }
    lasts[attr] = el.getAttribute(attr);
  }

  function reapplyTextNode(node) {
    var original = textOriginal.get(node);
    if (original === undefined) return;
    var parent = node.parentElement;
    var allowComposite = !(parent && parent.closest && parent.closest(NO_COMPOSITE_SELECTOR));
    var translated = translateText(original, allowComposite);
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
    format: formatMessage,
    translateTree: processTree,
    refresh: function () { if (document.body) processAll(document.body); }
  };
})();
