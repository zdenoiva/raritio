/*
 * Raritio background music player.
 *
 * Each visual theme has its own original ambient/orchestral loop. Playback
 * follows the selected theme and the Music toggle/volume in Settings. The
 * player pauses while the app is in the background or behind the native app
 * lock, and resumes when it is safe to do so.
 */
(function () {
  'use strict';

  var TRACKS = {
    classic: 'audio/classic.ogg',
    poke: 'audio/poke.ogg',
    magic: 'audio/magic.ogg',
    stone: 'audio/stone.ogg',
    glass: 'audio/glass.ogg'
  };
  var VOLUME_SCALE = 0.9;
  var FADE_MS = 500;

  var config = { enabled: true, volume: 0.35, theme: 'classic' };
  var pausedByApp = false;
  var active = null;
  var fadeTimers = new WeakMap();
  var gestureArmed = false;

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

  function clearFade(audio) {
    var timer = fadeTimers.get(audio);
    if (timer) {
      clearInterval(timer);
      fadeTimers.delete(audio);
    }
  }

  function fadeTo(audio, target, ms, done) {
    if (!audio) return;
    clearFade(audio);
    var end = clamp(target, 0, 1);
    if (!ms || ms <= 0) {
      try { audio.volume = end; } catch (_) {}
      if (typeof done === 'function') done();
      return;
    }
    var startVol = audio.volume;
    var started = Date.now();
    var timer = setInterval(function () {
      var t = Math.min(1, (Date.now() - started) / ms);
      try { audio.volume = clamp(startVol + (end - startVol) * t, 0, 1); } catch (_) {}
      if (t >= 1) {
        clearInterval(timer);
        fadeTimers.delete(audio);
        if (typeof done === 'function') done();
      }
    }, 30);
    fadeTimers.set(audio, timer);
  }

  function armGestureUnlock() {
    if (gestureArmed || typeof document === 'undefined') return;
    gestureArmed = true;
    var events = ['pointerdown', 'touchstart', 'mousedown', 'keydown'];
    function unlock() {
      gestureArmed = false;
      events.forEach(function (name) {
        document.removeEventListener(name, unlock, true);
      });
      if (shouldPlay()) {
        if (!active) selectTrack(config.theme);
        else startPlayback(active, 350);
      }
    }
    events.forEach(function (name) {
      document.addEventListener(name, unlock, { capture: true, passive: true });
    });
  }

  function startPlayback(audio, fadeMs) {
    if (!audio || !shouldPlay()) return;
    if (fadeMs) {
      try { audio.volume = 0; } catch (_) {}
      fadeTo(audio, targetVolume(), fadeMs);
    } else {
      clearFade(audio);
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

  function pauseActive() {
    if (!active) return;
    clearFade(active);
    try { active.pause(); } catch (_) {}
  }

  function retireAudio(audio) {
    if (!audio) return;
    fadeTo(audio, 0, 420, function () {
      try { audio.pause(); } catch (_) {}
    });
  }

  function selectTrack(theme) {
    theme = normalizeTheme(theme);
    if (active && active._raritioTheme === theme) return active;
    if (active) retireAudio(active);
    var audio = new Audio();
    audio._raritioTheme = theme;
    audio.loop = true;
    audio.preload = 'auto';
    audio.playsInline = true;
    audio.volume = 0;
    audio.addEventListener('error', function () {
      // Missing preview asset in a browser harness: stay silent, never throw.
    });
    audio.src = TRACKS[theme];
    active = audio;
    if (shouldPlay()) startPlayback(audio, FADE_MS);
    return audio;
  }

  function configure(options) {
    options = options || {};
    var nextEnabled = options.enabled !== undefined ? !!options.enabled : config.enabled;
    var parsedVolume = Number(options.volume);
    var nextVolume = Number.isFinite(parsedVolume) ? clamp(parsedVolume, 0, 1) : config.volume;
    var nextTheme = normalizeTheme(options.theme !== undefined ? options.theme : config.theme);
    config.enabled = nextEnabled;
    config.volume = nextVolume;
    config.theme = nextTheme;

    if (!config.enabled) {
      pauseActive();
      return;
    }
    if (!active || active._raritioTheme !== config.theme) {
      selectTrack(config.theme);
      return;
    }
    if (shouldPlay()) {
      if (active.paused || active.ended) startPlayback(active, FADE_MS);
      else fadeTo(active, targetVolume(), 180);
    } else {
      pauseActive();
    }
  }

  function setPaused(paused) {
    pausedByApp = !!paused;
    if (pausedByApp) {
      pauseActive();
      return;
    }
    if (!shouldPlay()) return;
    if (!active) {
      selectTrack(config.theme);
    } else if (active.paused || active.ended) {
      startPlayback(active, FADE_MS);
    } else {
      fadeTo(active, targetVolume(), 180);
    }
  }

  if (typeof document !== 'undefined') {
    document.addEventListener('visibilitychange', function () {
      if (document.hidden) {
        pauseActive();
      } else if (shouldPlay()) {
        if (!active) selectTrack(config.theme);
        else if (active.paused || active.ended) startPlayback(active, FADE_MS);
      }
    });
  }

  window.RaritioMusic = {
    configure: configure,
    setPaused: setPaused,
    getState: function () {
      return {
        enabled: config.enabled,
        volume: config.volume,
        theme: config.theme,
        pausedByApp: pausedByApp,
        shouldPlay: shouldPlay(),
        activeTheme: active ? active._raritioTheme : null,
        paused: active ? active.paused : true,
        volumeNow: active ? active.volume : 0,
        src: active ? active.src : ''
      };
    }
  };

  // Called from Flutter when the app is backgrounded or locked behind the PIN.
  window.setAppPaused = function (paused) {
    setPaused(paused);
  };
})();
