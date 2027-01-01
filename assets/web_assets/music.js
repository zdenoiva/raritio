/*
 * Raritio background music player.
 *
 * Each visual theme has its own original ambient/orchestral loop. The player
 * follows the selected theme and the Music toggle/volume in Settings. In the
 * Android app the loops are handed to a native AudioTrack engine that loops
 * gaplessly without requesting audio focus, so podcasts and other apps keep
 * playing alongside Raritio. In a plain browser preview the same player uses
 * Web Audio (AudioBufferSourceNode.loop = true) and falls back to a looping
 * <audio> element when needed.
 *
 * Playback pauses while the app is in the background or behind the native
 * app lock, and resumes when it is safe to do so.
 */
(function () {
  'use strict';

  var TRACKS = {
    classic: 'classic.ogg',
    poke: 'poke.ogg',
    magic: 'magic.ogg',
    stone: 'stone.ogg',
    glass: 'glass.ogg'
  };
  var VOLUME_SCALE = 0.9;
  var FADE_MS = 500;

  var config = { enabled: true, volume: 0.20, theme: 'classic' };
  var pausedByApp = false;
  var audioBase = '';
  var gestureArmed = false;
  var nativeBackend = false;
  var nativeArmed = false;

  // ---- Web Audio (gapless loop) -------------------------------------------
  var ctx = null;
  var masterGain = null;
  var currentSource = null;
  var bufferPromises = {};
  var loadToken = 0;
  var webAudioFailed = false;
  var configured = false;

  // ---- HTMLAudioElement fallback -------------------------------------------
  var htmlActive = null;
  var htmlFadeTimers = new WeakMap();

  function clamp(value, min, max) {
    return Math.min(max, Math.max(min, value));
  }

  function normalizeTheme(theme) {
    var value = String(theme || '').trim();
    return Object.prototype.hasOwnProperty.call(TRACKS, value) ? value : 'classic';
  }

  function shouldPlay() {
    return config.enabled && !pausedByApp && !(typeof document !== 'undefined' && document.hidden);
  }

  function targetVolume() {
    return clamp(config.volume, 0, 1) * VOLUME_SCALE;
  }

  function sendNativeConfigure() {
    if (!nativeBackend || !nativeArmed || !window.flutterBridge || typeof window.flutterBridge.postMessage !== 'function') return;
    try {
      window.flutterBridge.postMessage('musicConfigure:' + JSON.stringify({
        enabled: config.enabled,
        volume: targetVolume(),
        theme: config.theme
      }));
    } catch (_) {}
  }

  function prepareNativeBackend() {
    nativeBackend = true;
    nativeArmed = false;
    loadToken++;
    stopWebSource(0);
    stopHtmlAudio(0);
    if (ctx) pauseWebAudio();
  }

  function setNativeBackend() {
    if (nativeArmed) return;
    prepareNativeBackend();
    nativeArmed = true;
    // Flutter calls this right after hydrateState(), so the saved theme and
    // volume are already in config here; the pre-hydration default never plays.
    sendNativeConfigure();
  }

  function nativeFailed() {
    if (!nativeBackend) return;
    nativeBackend = false;
    nativeArmed = false;
    // Native AudioTrack/decoder unavailable: fall back to the WebView engine.
    configure({ enabled: config.enabled, volume: config.volume, theme: config.theme });
  }

  function trackUrl(theme) {
    var file = TRACKS[theme] || TRACKS.classic;
    return audioBase ? audioBase + '/audio/' + file : 'audio/' + file;
  }

  function shouldUseWebAudio() {
    return !webAudioFailed && !!audioBase && typeof window.fetch === 'function' &&
      !!(window.AudioContext || window.webkitAudioContext);
  }

  function armGestureUnlock() {
    if (gestureArmed || typeof document === 'undefined') return;
    gestureArmed = true;
    var events = ['pointerdown', 'touchstart', 'touchend', 'mousedown', 'click', 'keydown'];
    function unlock() {
      gestureArmed = false;
      events.forEach(function (name) {
        document.removeEventListener(name, unlock, true);
      });
      unlockAudioAfterGesture();
    }
    events.forEach(function (name) {
      document.addEventListener(name, unlock, { capture: true, passive: true });
    });
  }

  function unlockAudioAfterGesture() {
    if (!shouldPlay() || !config.enabled) return;
    if (shouldUseWebAudio()) {
      var context = ensureContext();
      if (!context) return;
      resumeContext();
      if (!currentSource || currentSource.theme !== config.theme) {
        startWebAudio(config.theme, 350);
      }
    } else {
      startHtmlAudio(config.theme, 350);
    }
  }

  // ---- Web Audio engine ----------------------------------------------------
  function ensureContext() {
    if (ctx) return ctx;
    var Ctor = window.AudioContext || window.webkitAudioContext;
    if (!Ctor) return null;
    try {
      ctx = new Ctor();
      masterGain = ctx.createGain();
      masterGain.gain.value = targetVolume();
      masterGain.connect(ctx.destination);
    } catch (_) {
      ctx = null;
      masterGain = null;
    }
    return ctx;
  }

  function setMasterVolume(smooth) {
    if (!ctx || !masterGain) return;
    var value = targetVolume();
    try {
      if (smooth && ctx.state === 'running') {
        masterGain.gain.setTargetAtTime(value, ctx.currentTime, 0.03);
      } else {
        masterGain.gain.value = value;
      }
    } catch (_) {}
  }

  function resumeContext() {
    if (!ctx) return;
    try {
      var promise = ctx.resume();
      if (promise && typeof promise.then === 'function') {
        promise.then(function () {
          if (ctx && ctx.state === 'running') setMasterVolume(false);
        }).catch(function () { armGestureUnlock(); });
      }
      if (ctx.state !== 'running') armGestureUnlock();
    } catch (_) {
      armGestureUnlock();
    }
  }

  function pauseWebAudio() {
    if (!ctx) return;
    try {
      if (ctx.state === 'running') {
        var promise = ctx.suspend();
        if (promise && typeof promise.catch === 'function') promise.catch(function () {});
      }
    } catch (_) {}
  }

  function loadBuffer(theme) {
    if (bufferPromises[theme]) return bufferPromises[theme];
    var context = ensureContext();
    if (!context) return Promise.reject(new Error('no-audio-context'));
    var url = trackUrl(theme);
    var promise = fetch(url, { cache: 'no-store' }).then(function (response) {
      if (!response.ok) throw new Error('http-' + response.status);
      return response.arrayBuffer();
    }).then(function (array) {
      return new Promise(function (resolve, reject) {
        try {
          context.decodeAudioData(array, resolve, reject);
        } catch (error) {
          reject(error);
        }
      });
    });
    bufferPromises[theme] = promise;
    promise.catch(function () { delete bufferPromises[theme]; });
    return promise;
  }

  function stopWebSource(fadeMs) {
    var old = currentSource;
    if (!old) return;
    currentSource = null;
    if (!ctx) return;
    try {
      var now = ctx.currentTime;
      if (fadeMs && old.gain && old.gain.gain) {
        old.gain.gain.cancelScheduledValues(now);
        old.gain.gain.setValueAtTime(old.gain.gain.value, now);
        old.gain.gain.linearRampToValueAtTime(0, now + fadeMs / 1000);
        old.source.stop(now + fadeMs / 1000 + 0.03);
      } else {
        old.source.stop(now);
      }
    } catch (_) {}
  }

  function playWebSource(theme, buffer, fadeMs) {
    var context = ensureContext();
    if (!context || !masterGain) return;
    // Crossfade out the previous loop quickly; the new one starts at sample 0
    // and loops via AudioBufferSourceNode.loop, so there is no restart gap.
    stopWebSource(fadeMs ? 260 : 0);
    var source = context.createBufferSource();
    source.buffer = buffer;
    source.loop = true;
    source.loopStart = 0;
    source.loopEnd = buffer.duration;
    var gain = context.createGain();
    var now = context.currentTime;
    try {
      gain.gain.setValueAtTime(fadeMs ? 0 : 1, now);
      if (fadeMs) gain.gain.linearRampToValueAtTime(1, now + fadeMs / 1000);
    } catch (_) {
      gain.gain.value = 1;
    }
    source.connect(gain);
    gain.connect(masterGain);
    try {
      source.start(0);
    } catch (_) {}
    currentSource = { source: source, gain: gain, theme: theme };
  }

  function startWebAudio(theme, fadeMs) {
    if (!shouldPlay()) return;
    var context = ensureContext();
    if (!context) {
      webAudioFailed = true;
      startHtmlAudio(theme, fadeMs);
      return;
    }
    var token = ++loadToken;
    loadBuffer(theme).then(function (buffer) {
      if (token !== loadToken) return;
      if (!config.enabled || config.theme !== theme) return;
      if (pausedByApp || (typeof document !== 'undefined' && document.hidden)) return;
      playWebSource(theme, buffer, fadeMs);
      resumeContext();
    }).catch(function () {
      if (config.theme !== theme || !config.enabled) return;
      // Local loopback server unavailable: keep sound working via <audio>.
      webAudioFailed = true;
      currentSource = null;
      if (shouldPlay()) startHtmlAudio(theme, fadeMs);
    });
  }

  // ---- HTMLAudioElement fallback -------------------------------------------
  function clearHtmlFade(audio) {
    var timer = htmlFadeTimers.get(audio);
    if (timer) {
      clearInterval(timer);
      htmlFadeTimers.delete(audio);
    }
  }

  function fadeHtml(audio, target, ms, done) {
    if (!audio) return;
    clearHtmlFade(audio);
    var end = clamp(target, 0, 1);
    if (!ms || ms <= 0) {
      try { audio.volume = end; } catch (_) {}
      if (typeof done === 'function') done();
      return;
    }
    var start = audio.volume;
    var started = Date.now();
    var timer = setInterval(function () {
      var t = Math.min(1, (Date.now() - started) / ms);
      try { audio.volume = clamp(start + (end - start) * t, 0, 1); } catch (_) {}
      if (t >= 1) {
        clearInterval(timer);
        htmlFadeTimers.delete(audio);
        if (typeof done === 'function') done();
      }
    }, 30);
    htmlFadeTimers.set(audio, timer);
  }

  function ensureHtmlAudio(theme) {
    if (htmlActive && htmlActive._raritioTheme === theme) return htmlActive;
    if (htmlActive) {
      var old = htmlActive;
      htmlActive = null;
      fadeHtml(old, 0, 320, function () {
        try { old.pause(); } catch (_) {}
      });
    }
    var audio = new Audio();
    audio._raritioTheme = theme;
    audio.loop = true;
    audio.preload = 'auto';
    audio.playsInline = true;
    audio.volume = 0;
    audio.addEventListener('error', function () {});
    audio.src = trackUrl(theme);
    htmlActive = audio;
    return audio;
  }

  function startHtmlAudio(theme, fadeMs) {
    if (!shouldPlay()) return;
    var audio = ensureHtmlAudio(theme);
    if (fadeMs) {
      fadeHtml(audio, targetVolume(), fadeMs);
    } else {
      clearHtmlFade(audio);
      try { audio.volume = targetVolume(); } catch (_) {}
    }
    try {
      var promise = audio.play();
      if (promise && typeof promise.then === 'function') {
        promise.catch(function () { armGestureUnlock(); });
      }
    } catch (_) {
      armGestureUnlock();
    }
  }

  function pauseHtmlAudio() {
    if (!htmlActive) return;
    clearHtmlFade(htmlActive);
    try { htmlActive.pause(); } catch (_) {}
  }

  function stopHtmlAudio(fadeMs) {
    var audio = htmlActive;
    htmlActive = null;
    if (!audio) return;
    clearHtmlFade(audio);
    if (fadeMs) {
      fadeHtml(audio, 0, fadeMs, function () {
        try { audio.pause(); } catch (_) {}
      });
    } else {
      try { audio.pause(); } catch (_) {}
    }
  }

  // ---- Public control -------------------------------------------------------
  function configure(options) {
    options = options || {};
    configured = true;
    var nextEnabled = options.enabled !== undefined ? !!options.enabled : config.enabled;
    var parsedVolume = Number(options.volume);
    var nextVolume = Number.isFinite(parsedVolume) ? clamp(parsedVolume, 0, 1) : config.volume;
    var nextTheme = normalizeTheme(options.theme !== undefined ? options.theme : config.theme);
    var useWeb = shouldUseWebAudio();
    var activeTheme = useWeb
      ? (currentSource ? currentSource.theme : null)
      : (htmlActive ? htmlActive._raritioTheme : null);
    var themeChanged = nextTheme !== activeTheme;

    config.enabled = nextEnabled;
    config.volume = nextVolume;
    config.theme = nextTheme;

    if (nativeBackend) {
      sendNativeConfigure();
      return;
    }

    if (!config.enabled) {
      loadToken++;
      stopWebSource(0);
      stopHtmlAudio(200);
      pauseWebAudio();
      return;
    }

    if (useWeb) {
      stopHtmlAudio(0);
      if (themeChanged) {
        if (shouldPlay()) {
          startWebAudio(nextTheme, FADE_MS);
        } else {
          loadToken++;
          stopWebSource(0);
        }
      } else if (shouldPlay()) {
        setMasterVolume(true);
        resumeContext();
        if (!currentSource) startWebAudio(nextTheme, FADE_MS);
      } else {
        pauseWebAudio();
      }
      return;
    }

    stopWebSource(0);
    if (themeChanged) {
      if (shouldPlay()) startHtmlAudio(nextTheme, FADE_MS);
      else stopHtmlAudio(0);
    } else if (shouldPlay()) {
      startHtmlAudio(nextTheme, 180);
    } else {
      pauseHtmlAudio();
    }
  }

  function setPaused(paused) {
    pausedByApp = !!paused;
    if (nativeBackend) return;
    if (pausedByApp) {
      if (shouldUseWebAudio()) pauseWebAudio();
      else pauseHtmlAudio();
      return;
    }
    if (!config.enabled || !shouldPlay()) return;
    if (shouldUseWebAudio()) {
      ensureContext();
      if (!currentSource || currentSource.theme !== config.theme) {
        startWebAudio(config.theme, FADE_MS);
      } else {
        resumeContext();
      }
    } else {
      startHtmlAudio(config.theme, htmlActive ? 180 : FADE_MS);
    }
  }

  function setBase(base) {
    if (nativeBackend) return;
    var next = String(base || '').trim().replace(/\/+$/, '');
    if (next === audioBase) return;
    audioBase = next;
    if (!next) return;
    if (!webAudioFailed && (window.AudioContext || window.webkitAudioContext)) {
      // Restart through Web Audio as soon as the local server is known.
      stopHtmlAudio(0);
      loadToken++;
      stopWebSource(0);
      if (configured && config.enabled && shouldPlay()) startWebAudio(config.theme, 0);
    }
  }

  if (typeof document !== 'undefined') {
    document.addEventListener('visibilitychange', function () {
      if (nativeBackend) return;
      if (document.hidden) {
        if (shouldUseWebAudio()) pauseWebAudio();
        else pauseHtmlAudio();
      } else if (shouldPlay()) {
        if (shouldUseWebAudio()) {
          resumeContext();
          if (!currentSource) startWebAudio(config.theme, FADE_MS);
        } else {
          startHtmlAudio(config.theme, FADE_MS);
        }
      }
    });
  }

  // In the Android app the Flutter channel already exists when this script
  // runs. Keep the WebView silent from the first configure() (no competing
  // HTML/Web Audio stream, no audio-focus request) and wait until Flutter arms
  // the hydrated settings through setNativeBackend().
  if (window.flutterBridge && typeof window.flutterBridge.postMessage === 'function') {
    nativeBackend = true;
  }

  window.RaritioMusic = {
    configure: configure,
    setPaused: setPaused,
    setBase: setBase,
    prepareNativeBackend: prepareNativeBackend,
    setNativeBackend: setNativeBackend,
    nativeFailed: nativeFailed,
    getState: function () {
      if (nativeBackend) {
        return {
          enabled: config.enabled,
          volume: config.volume,
          theme: config.theme,
          pausedByApp: pausedByApp,
          shouldPlay: shouldPlay(),
          engine: 'native',
          activeTheme: config.enabled ? config.theme : null,
          paused: !config.enabled || pausedByApp || !shouldPlay(),
          loop: true,
          contextState: 'native',
          volumeNow: targetVolume(),
          src: 'native:' + config.theme
        };
      }
      var web = shouldUseWebAudio();
      var activeTheme = web
        ? (currentSource ? currentSource.theme : null)
        : (htmlActive ? htmlActive._raritioTheme : null);
      var paused = web
        ? (!currentSource || !ctx || ctx.state !== 'running')
        : (!htmlActive || htmlActive.paused);
      return {
        enabled: config.enabled,
        volume: config.volume,
        theme: config.theme,
        pausedByApp: pausedByApp,
        shouldPlay: shouldPlay(),
        engine: web ? 'webaudio' : 'html',
        activeTheme: activeTheme,
        paused: paused,
        loop: web ? (currentSource ? currentSource.source.loop === true : null) : (htmlActive ? htmlActive.loop === true : null),
        contextState: ctx ? ctx.state : null,
        volumeNow: web
          ? (masterGain ? masterGain.gain.value : 0)
          : (htmlActive ? htmlActive.volume : 0),
        src: activeTheme ? trackUrl(activeTheme) : ''
      };
    }
  };

  // Called from Flutter when the app is backgrounded or locked behind the PIN.
  window.setAppPaused = function (paused) {
    setPaused(paused);
  };
})();
