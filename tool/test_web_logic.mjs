import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

const require = createRequire(import.meta.url);
const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const perf = require(path.join(root, 'assets', 'web_assets', 'perf_logic.js'));

let passed = 0;
function test(name, fn) {
    fn();
    passed += 1;
    console.log(`ok ${passed} - ${name}`);
}

const GB = 1024 * 1024 * 1024;

test('estimatePerformanceProfile picks low for weak devices', () => {
    assert.equal(perf.estimatePerformanceProfile(4, 3), 'low');
    assert.equal(perf.estimatePerformanceProfile(4, 8), 'low');
});

test('estimatePerformanceProfile picks balanced for mid-range devices', () => {
    assert.equal(perf.estimatePerformanceProfile(8, 4), 'balanced');
    assert.equal(perf.estimatePerformanceProfile(6, 8), 'balanced');
});

test('estimatePerformanceProfile picks full for modern devices', () => {
    assert.equal(perf.estimatePerformanceProfile(8, 8), 'full');
    assert.equal(perf.estimatePerformanceProfile(8, 0), 'full');
});

test('native info detects S23+ class device as full', () => {
    assert.equal(perf.performanceTierFromInfo({
        totalMemBytes: 12 * GB,
        cores: 8,
        isLowRam: false,
    }, 4), 'full');
});

test('native info respects isLowRam and small memory', () => {
    assert.equal(perf.performanceTierFromInfo({
        totalMemBytes: 8 * GB,
        cores: 8,
        isLowRam: true,
    }, 8), 'low');
    assert.equal(perf.performanceTierFromInfo({
        totalMemBytes: 3 * GB,
        cores: 8,
        isLowRam: false,
    }, 8), 'low');
    assert.equal(perf.performanceTierFromInfo({
        totalMemBytes: 4 * GB,
        cores: 4,
        isLowRam: false,
    }, 8), 'low');
});

test('native info picks balanced for 4-6 GB phones', () => {
    assert.equal(perf.performanceTierFromInfo({
        totalMemBytes: 6 * GB,
        cores: 8,
        isLowRam: false,
    }, 8), 'balanced');
    assert.equal(perf.performanceTierFromInfo({
        totalMemBytes: 8 * GB,
        cores: 6,
        isLowRam: false,
    }, 8), 'balanced');
});

test('only manual performance profiles are applied', () => {
    assert.equal(perf.effectivePerformanceTier('full'), 'full');
    assert.equal(perf.effectivePerformanceTier('balanced'), 'balanced');
    assert.equal(perf.effectivePerformanceTier('low'), 'low');
    assert.equal(perf.effectivePerformanceTier('custom'), 'full');
    assert.equal(perf.effectivePerformanceTier('auto'), 'full');
});

test('performance profiles set exactly the documented effect flags', () => {
    assert.deepEqual(perf.profileForTier('full'), {
        glowEffect: true, holoEffect: true, gameEffects: true,
    });
    assert.deepEqual(perf.profileForTier('balanced'), {
        glowEffect: false, holoEffect: true, gameEffects: false,
    });
    assert.deepEqual(perf.profileForTier('low'), {
        glowEffect: false, holoEffect: false, gameEffects: false,
    });
});

test('automatic mode and adaptive monitoring are removed', () => {
    const html = fs.readFileSync(path.join(root, 'assets', 'web_assets', 'index.html'), 'utf8');
    const js = fs.readFileSync(path.join(root, 'assets', 'web_assets', 'app.js'), 'utf8');
    assert.ok(!html.includes('value="auto"'), 'automatic mode must not be offered');
    assert.ok(!js.includes('startPerformanceMonitor'), 'scroll performance monitor must be gone');
    assert.ok(!js.includes('downgradePerformanceAdaptive'), 'adaptive downgrade must be gone');
    assert.ok(js.includes('function scheduleAutomaticPriceRefresh'), 'price refresh scheduler missing');
    assert.ok(js.includes('AUTO_PRICE_REFRESH_INTERVAL_MS'), 'three-day price interval missing');
});

test('web app ships the shared performance module and security handlers', () => {
    const html = fs.readFileSync(path.join(root, 'assets', 'web_assets', 'index.html'), 'utf8');
    const js = fs.readFileSync(path.join(root, 'assets', 'web_assets', 'app.js'), 'utf8');
    const workflow = fs.readFileSync(path.join(root, '.github', 'workflows', 'release.yml'), 'utf8');
    assert.ok(html.indexOf('src="perf_logic.js"') < html.indexOf('src="app.js"'));
    for (const handler of [
        'handleSecurityState',
        'handlePinSetupResult',
        'handleAppLockResult',
        'handleAutoBackupResult',
        'handleGradingConfig',
    ]) {
        assert.ok(js.includes(`function ${handler}`), `missing ${handler}`);
    }
    assert.ok(!html.includes('app kľúčom'), 'old app-key backup copy must be gone');
    assert.ok(!workflow.includes('XIMILAR_API_TOKEN'), 'build must not embed Ximilar token');
});

function functionBody(source, name) {
    const start = source.indexOf(`function ${name}(`);
    assert.ok(start >= 0, `missing function ${name}`);
    const next = source.indexOf('\nfunction ', start + 10);
    return source.slice(start, next < 0 ? undefined : next);
}

test('full performance profile restores every effect and syncs the settings UI', () => {
    const js = fs.readFileSync(path.join(root, 'assets', 'web_assets', 'app.js'), 'utf8');
    const profileBody = functionBody(js, 'applyPerformanceProfile');
    assert.ok(profileBody.includes('syncSettingsUI()'), 'performance profile must refresh the switches');
    assert.ok(profileBody.includes('renderBinder(true)'), 'binder must re-render after a profile change');
    assert.ok(profileBody.includes('refreshOpenCardDetailIfNeeded()'), 'open card detail must refresh after an effect change');
    const setBody = functionBody(js, 'setPerformanceMode');
    assert.ok(setBody.includes('syncSettingsUI()'), 'setPerformanceMode must sync all settings switches');
    assert.deepEqual(perf.profileForTier('full'), {
        glowEffect: true, holoEffect: true, gameEffects: true,
    });
});

test('the notification bell lights up, rings once and asks for a chime', () => {
    const html = fs.readFileSync(path.join(root, 'assets', 'web_assets', 'index.html'), 'utf8');
    const js = fs.readFileSync(path.join(root, 'assets', 'web_assets', 'app.js'), 'utf8');
    assert.ok(html.includes('.notification-btn.has-unread'), 'lit bell style missing');
    assert.ok(html.includes('@keyframes bellRing'), 'bell ring animation missing');
    assert.ok(js.includes('function ringNotificationBell'), 'ring helper missing');
    assert.ok(js.includes("postMessage('notificationSound:')"), 'bell sound bridge message missing');
    assert.ok(js.includes("button.classList.toggle('has-unread', value > 0)"), 'unread bell state missing');
    const bellBody = functionBody(js, 'setUnreadNotifications');
    assert.ok(bellBody.includes('ringNotificationBell(button, isNew)'), 'bell must ring only for a new notification');
});

test('notification polling resumes immediately and plays a native chime', () => {
    const dart = fs.readFileSync(path.join(root, 'lib', 'main.dart'), 'utf8');
    const kotlin = fs.readFileSync(
        path.join(root, 'android', 'app', 'src', 'main', 'kotlin', 'sk', 'zdenoiva', 'raritio', 'MainActivity.kt'),
        'utf8',
    );
    const sfx = fs.readFileSync(path.join(root, 'lib', 'services', 'scan_sfx_service.dart'), 'utf8');
    assert.ok(dart.includes('_pollNotifications(notify: true)'), 'resume poll missing');
    assert.ok(dart.includes("message.startsWith('notificationSound:')"), 'notification sound bridge missing');
    assert.ok(sfx.includes('Future<void> playNotification()'), 'Dart notification chime missing');
    assert.ok(kotlin.includes('"playNotificationSfx"'), 'native notification chime channel missing');
    assert.ok(kotlin.includes('notificationSfxNotes()'), 'native bell notes missing');
});

test('the splash gives cards enough time to load before it reveals the app', () => {
    const js = fs.readFileSync(path.join(root, 'assets', 'web_assets', 'app.js'), 'utf8');
    const dart = fs.readFileSync(path.join(root, 'lib', 'main.dart'), 'utf8');
    const screen = fs.readFileSync(
        path.join(root, 'lib', 'widgets', 'glass_splash_screen.dart'),
        'utf8',
    );
    assert.ok(js.includes('setTimeout(signalSplashBinderReady, 8000)'), 'image wait should be 8 s');
    assert.ok(dart.includes('Duration(milliseconds: 8500)'), 'Flutter fallback should wait 8.5 s');
    assert.ok(dart.includes('Duration(milliseconds: 900)'), 'splash minimum should be 0.9 s');
    assert.ok(js.includes("if (img.dataset.loaded === '1')") && js.includes('loadLazyCardImage(img);'), 'splash must wait for in-flight card images');
    assert.ok(screen.includes("ValueKey('splash-star-gold')"), 'gold sparkle missing');
    assert.ok(screen.includes("ValueKey('splash-star-light')"), 'light sparkle missing');
});

test('PriceCharting lookup is variant-aware and retries transient failures', () => {
    const js = fs.readFileSync(path.join(root, 'assets', 'web_assets', 'app.js'), 'utf8');
    const dart = fs.readFileSync(path.join(root, 'lib', 'main.dart'), 'utf8');
    const service = fs.readFileSync(path.join(root, 'lib', 'services', 'price_charting_service.dart'), 'utf8');
    assert.ok(js.includes('function priceChartingVariantForCard(') && js.includes('PRICE_CHARTING_RETRY_MS'), 'variant lookup/retry missing');
    assert.ok(js.includes('variant,') && js.includes("Number(card.priceChartingErrorAt)") && js.includes("String(card.priceChartingVariant || '') === variant"), 'variant request bookkeeping missing');
    assert.ok(dart.includes("data['variant']") && service.includes('variantNameCandidates(') && service.includes('buildVariantUrlCandidates('), 'variant-aware PriceCharting service missing');
    assert.ok(service.includes('drednaw-cracked-ice-39') || service.includes("'$name [$variantName]'"), 'variant product URL not built');
});

test('MTG foils use the holo effect, decks have a first-open intro and onboarding has audio toggles', () => {
    const js = fs.readFileSync(path.join(root, 'assets', 'web_assets', 'app.js'), 'utf8');
    const deck = fs.readFileSync(path.join(root, 'assets', 'web_assets', 'deck_builder.js'), 'utf8');
    const html = fs.readFileSync(path.join(root, 'assets', 'web_assets', 'index.html'), 'utf8');
    assert.ok(js.includes('Every MTG foil printing gets the same holo shimmer') && js.includes("if (foilFinish) return 'holo';"), 'MTG foil holo effect mapping missing');
    assert.ok(js.includes('deckIntroSeen: false') && js.includes('function onboardingToggleAudio('), 'new onboarding/deck defaults missing');
    assert.ok(js.includes("onboardingToggleAudio('appSounds'") && js.includes("onboardingToggleAudio('musicEnabled'"), 'onboarding audio toggles missing');
    assert.ok(js.includes('automaticky zostaviť decky na hranie') && js.includes('automatické hrateľné decky pre Pokémon aj MTG'), 'onboarding automatic deck mention missing');
    assert.ok(deck.includes('function maybeShowDeckIntro(') && deck.includes('function closeDeckIntro(') && deck.includes("if (next === 'decks') maybeShowDeckIntro();"), 'first-open deck intro hook missing');
    assert.ok(html.includes('id="deck-intro-modal"') && html.includes('Z kariet naskenovaných v zbierke vie Raritio'), 'deck intro modal markup missing');
    assert.ok(js.includes("closeIfOpen('deck-intro-modal', closeDeckIntro)") && js.includes("'deck-intro-modal', 'move-cards-modal'"), 'deck intro must close with back/closeAll');
});

test('card images go through the 500 MB loopback cache and custom photos stay local', () => {
    const js = fs.readFileSync(path.join(root, 'assets', 'web_assets', 'app.js'), 'utf8');
    const html = fs.readFileSync(path.join(root, 'assets', 'web_assets', 'index.html'), 'utf8');
    const deck = fs.readFileSync(path.join(root, 'assets', 'web_assets', 'deck_builder.js'), 'utf8');
    const dart = fs.readFileSync(path.join(root, 'lib', 'main.dart'), 'utf8');
    const service = fs.readFileSync(
        path.join(root, 'lib', 'services', 'card_image_cache_service.dart'),
        'utf8',
    );
    const manifest = fs.readFileSync(
        path.join(root, 'android', 'app', 'src', 'main', 'AndroidManifest.xml'),
        'utf8',
    );
    const network = fs.readFileSync(
        path.join(root, 'android', 'app', 'src', 'main', 'res', 'xml', 'network_security_config.xml'),
        'utf8',
    );
    assert.ok(service.includes('500 * 1024 * 1024'), 'image cache limit must be 500 MB');
    assert.ok(service.includes('InternetAddress.loopbackIPv4'), 'image server must bind loopback only');
    assert.ok(service.includes("response.headers.set(HttpHeaders.cacheControlHeader, 'no-store')"), 'responses must not double-cache');
    assert.ok(service.includes('_constantTimeEquals'), 'token check missing');
    assert.ok(dart.includes('CardImageCacheService()'), 'image cache service not wired');
    assert.ok(dart.includes('setImageCacheBase('), 'cache base URL must reach the web app');
    assert.ok(dart.includes('_imageCache.restorePhotosFromBackup(envelope[\'photos\'])'), 'backup photos must be restored');
    assert.ok(js.includes('function setImageCacheBase('), 'JS cache base setter missing');
    assert.ok(js.includes('function handleCardImageError('), 'JS image fallback helper missing');
    assert.ok(js.includes("raritio-custom://"), 'custom photo scheme missing');
    assert.ok(js.includes("postMessage('getImageCacheStats:')"), 'stats request missing');
    assert.ok(js.includes("postMessage('clearImageCache:')"), 'clear cache request missing');
    assert.ok(html.includes('id="image-cache-status"') && html.includes('id="clear-image-cache-btn"'), 'settings section missing');
    assert.ok(html.includes("img-src 'self' data: https: http://127.0.0.1:*"), 'CSP must allow loopback images');
    assert.ok(!js.includes('onerror="this.onerror=null;this.src=FALLBACK_IMAGE'), 'old image onerror leftover');
    assert.ok(deck.includes('handleCardImageError(this)'), 'deck thumbnails must use the fallback helper');
    assert.ok(js.includes('(imageUri.startsWith(\'data:\') || imageUri.startsWith(\'raritio-custom://\')) ? \'\' : imageUri'), 'custom photos must never be shared');
    assert.ok(manifest.includes('android:networkSecurityConfig="@xml/network_security_config"'), 'network security config missing');
    assert.ok(network.includes('<base-config cleartextTrafficPermitted="false" />'), 'cleartext must stay disabled globally');
    assert.ok(network.includes('127.0.0.1') && network.includes('cleartextTrafficPermitted="true"'), 'loopback exception missing');
});

test('app and website are localized into English, German and Czech', () => {
    const html = fs.readFileSync(path.join(root, 'assets', 'web_assets', 'index.html'), 'utf8');
    const js = fs.readFileSync(path.join(root, 'assets', 'web_assets', 'app.js'), 'utf8');
    const i18n = fs.readFileSync(path.join(root, 'assets', 'web_assets', 'i18n.js'), 'utf8');
    const music = fs.readFileSync(path.join(root, 'assets', 'web_assets', 'music.js'), 'utf8');
    const main = fs.readFileSync(path.join(root, 'lib', 'main.dart'), 'utf8');
    assert.ok(html.indexOf('src="i18n_catalog.js"') > 0 && html.indexOf('src="i18n_catalog.js"') < html.indexOf('src="i18n.js"'));
    assert.ok(html.indexOf('src="i18n.js"') < html.indexOf('src="app.js"'), 'i18n must load before app.js');
    assert.ok(html.includes('id="language-select"'), 'language select missing');
    for (const lang of ['sk', 'en', 'de', 'cs']) {
        assert.ok(html.includes(`<option value="${lang}">`), `missing language option ${lang}`);
    }
    for (const marker of ['function setAppLanguage(', 'function setNativeLanguage(', 'function resolveDeviceLanguage(', 'const SUPPORTED_LANGUAGES']) {
        assert.ok(js.includes(marker), `missing ${marker}`);
    }
    assert.ok(i18n.includes('window.RaritioI18n'), 'web i18n runtime missing');
    assert.ok(i18n.includes('MutationObserver'), 'web i18n must follow DOM updates');
    assert.ok(main.includes("message.startsWith('setAppLanguage:')"), 'native language bridge missing');
    assert.ok(main.includes('resolveInitialLanguage('), 'startup language resolution missing');
    assert.ok(main.includes('loadTranslations()'), 'translations not loaded at startup');
    assert.ok(i18n.includes('function lookupString('), 'i18n lookup helper missing');
    assert.ok(!i18n.includes("if (typeof hit === 'string') result = lead + hit + trail;"), 'untranslated strings must never be blanked');
    assert.ok(i18n.includes('SENTENCE_SPLIT_RE'), 'sentence-level translation fallback missing');
    assert.ok(i18n.includes('function formatMessage('), 'runtime format helper missing');
    assert.ok(i18n.includes('function translateComposite('), 'composed label translation fallback missing');
    assert.ok(html.indexOf('src="music.js"') > 0 && html.indexOf('src="music.js"') < html.indexOf('src="app.js"'), 'music module must load before app.js');
    assert.ok(html.includes('data-setting="musicEnabled"') && html.includes('data-setting="musicVolume"'), 'music settings controls missing');
    assert.ok(!html.includes('border-radius: 44% 44% 5px 5px'), 'Stone card images must keep normal square corners');
    assert.ok(/\.modal-header \.close-btn\s*\{[^}]*align-self:\s*flex-start/.test(html), 'modal close buttons must align to the header top');
    for (const theme of ['classic', 'poke', 'magic', 'stone', 'glass']) {
        assert.ok(fs.existsSync(path.join(root, 'assets', 'web_assets', 'audio', `${theme}.ogg`)), `missing music loop ${theme}.ogg`);
    }
    assert.ok(music.includes('window.RaritioMusic') && music.includes('setAppPaused') && music.includes('getState'), 'music player module incomplete');
    assert.ok(music.includes('createBufferSource') && music.includes('source.loop = true'), 'gapless Web Audio loop missing');
    assert.ok(music.includes('AudioContext') && music.includes('decodeAudioData'), 'Web Audio engine missing');
    assert.ok(html.includes("connect-src 'self' http://127.0.0.1:*") && html.includes("media-src 'self' http://127.0.0.1:*"), 'CSP must allow local audio');
    assert.ok(js.includes('RaritioMusic.setBase('), 'music must receive the local server base URL');
    const cacheService = fs.readFileSync(path.join(root, 'lib', 'services', 'card_image_cache_service.dart'), 'utf8');
    assert.ok(cacheService.includes('_serveAudio(') && cacheService.includes("'audio/ogg'") && cacheService.includes('rootBundle.load'), 'loopback audio endpoint missing');
    assert.ok(js.includes('function syncAppMusic(') && js.includes('function setMusicVolume(') && js.includes('musicVolume: 0.20'), 'music settings wiring missing');
    assert.ok(js.includes('LEGACY_DEFAULT_MUSIC_VOLUMES = [0.35, 0.25]') && js.includes('DEFAULT_SETTINGS.musicVolume'), 'legacy default music volume migration missing');
    assert.ok(!js.includes('musicVolume: 0.25') && !js.includes('musicVolume ?? 0.25') && !js.includes('musicVolume: 0.35') && !js.includes('musicVolume ?? 0.35'), 'old music volume default left behind');
    assert.ok(html.includes('data-setting="musicVolume" min="0" max="100" step="1" value="20"'), 'music volume slider default must be 20 %');
    assert.ok(html.includes('<span id="music-volume-value" class="setting-range-value">20 %</span>'), 'music volume label default must be 20 %');
    assert.ok(main.includes('_pushAppPausedToWeb') && main.includes('setAppPaused('), 'music pause bridge missing');
    assert.ok(main.includes('setMediaPlaybackRequiresUserGesture(false)') && main.includes('AndroidWebViewController'), 'WebView must allow music to autostart on launch');
    assert.ok(music.includes('volume: 0.20'), 'music player default volume must be 20 %');
    // Music and sounds: app sounds toggle lives in the renamed section and its description names the notification chime.
    const musicTitleAt = html.indexOf('<div class="settings-section-title">Hudba a zvuky</div>');
    const nextSectionAt = html.indexOf('<div class="settings-section-title">', musicTitleAt + 10);
    const musicSectionHtml = musicTitleAt >= 0 && nextSectionAt > musicTitleAt ? html.slice(musicTitleAt, nextSectionAt) : '';
    assert.ok(musicSectionHtml.includes('data-setting="musicEnabled"') && musicSectionHtml.includes('data-setting="appSounds"'), 'app sounds toggle must live under Music and sounds');
    assert.ok(html.includes('zvonček pri novej správe') && !html.includes('Vypnutím stlmíš aj zvonček upozornení.'), 'app sounds description must mention the chime without the removed mute sentence');
    assert.ok(js.includes("state.settings.appSounds !== false") && main.includes('if (!_appSounds) return;'), 'notification chime must respect the app sounds toggle');
    // Performance mode description must not be a label that opens the native picker.
    assert.ok(/<div class="settings-section-title">Výkon<\/div>\s*<div class="setting-row setting-row-select" style="display:block;">[\s\S]*?<select id="performance-mode-select"/.test(html), 'performance select must not be wrapped in a label');
    assert.ok(html.includes('.setting-row.setting-row-select .setting-copy {') && html.includes('pointer-events: none;'), 'select row descriptions must not be clickable');
    assert.ok(/<div class="setting-row setting-row-select" style="display:block;">\s*<select id="language-select"/.test(html), 'language row description must not be clickable');
    assert.ok(!/<label class="setting-row"[^>]*>\s*<span class="setting-copy">\s*<strong>Režim výkonu<\/strong>/.test(html), 'performance row label must not open the native picker');
    // Native Android music engine: gapless AudioTrack loop without audio focus takeover.
    assert.ok(music.includes('setNativeBackend') && music.includes('prepareNativeBackend') && music.includes('musicConfigure:'), 'native music bridge missing in music.js');
    assert.ok(main.includes('prepareNativeBackend') && main.includes('setNativeBackend') && main.includes('configureMusic') && main.includes('setMusicPaused'), 'native music bridge missing in main.dart');
    assert.ok(js.includes('if (!stateHydrated) return;') && js.includes('pre-hydration default state'), 'WebView must stay silent before hydrateState');
    const mainActivity = fs.readFileSync(path.join(root, 'android', 'app', 'src', 'main', 'kotlin', 'sk', 'zdenoiva', 'raritio', 'MainActivity.kt'), 'utf8');
    assert.ok(mainActivity.includes('configureMusic') && mainActivity.includes('MODE_STREAM') && mainActivity.includes('writerLoop'), 'native streaming AudioTrack engine missing');
    assert.ok(!mainActivity.includes('setLoopPoints'), 'static AudioTrack loop should be replaced by streaming');
    assert.ok(!mainActivity.includes('requestAudioFocus'), 'app music must not request audio focus');
    assert.ok(main.includes('nativeMusicFailed') && music.includes('function nativeFailed()') && mainActivity.includes('reportFailure()'), 'native music failure fallback missing');
    // Splash must wait for already-started (in-flight) card images.
    assert.ok(js.includes("if (img.dataset.loaded === '1')") && js.includes('setTimeout(signalSplashBinderReady, 8000)'), 'splash preload must wait for in-flight images');
    assert.ok(main.includes('const Duration(milliseconds: 8500)'), 'splash image fallback must allow slower loading');
    const splash = fs.readFileSync(path.join(root, 'lib', 'widgets', 'glass_splash_screen.dart'), 'utf8');
    assert.ok(splash.includes('_SplashWordmark') && !splash.includes('_WaveWordmark'), 'splash wordmark must be static');
    assert.ok(i18n.includes('NO_COMPOSITE_SELECTOR'), 'user-entered names must not be partially translated');
    assert.ok(html.includes('<div class="settings-section-title">Jazyk aplikácie</div>'), 'language section title missing');
    assert.ok(!html.includes('<strong>Jazyk aplikácie</strong>'), 'old language row label must be removed');
    assert.ok(!html.includes('Pri prvom spustení sa vyberie podľa jazyka telefónu.'), 'old language description must be removed');
    assert.ok(/<div class="setting-row[^"]*"[^>]*>\s*<select id="language-select"/.test(html), 'language select must not be wrapped in a label');
    assert.ok(html.includes('<div class="settings-section-title">Hudba a zvuky</div>'), 'music section title must be Hudba a zvuky');
    assert.ok(!html.includes('<div class="settings-section-title">Hudba</div>'), 'old Hudba section title left behind');
    assert.ok(js.includes('runtimeFormat('), 'performance info must use the localized formatter');
    assert.ok(html.includes('class="close-icon"'), 'close buttons must use the centered SVG icon');
    assert.ok((html.match(/class="close-icon"/g) || []).length >= 20, 'all modal close buttons need the centered icon');
    assert.ok(!/class="close-btn"[^>]*>\s*[✕×]\s*<\/button>/.test(html), 'old off-center close glyph left behind');
    assert.ok(js.includes('function rulesTranslationLanguage('), 'rules translation target helper missing');
    assert.ok(js.includes("target !== 'en'"), 'English UI must hide the translation button');
    assert.ok(!js.includes("target: 'sk'"), 'translation target must follow the app language');
    assert.ok(/#performance-mode-select-trigger,\s*#language-select-trigger\s*\{/.test(html), 'language picker must share the settings select style');
    const catalogs = ['en', 'de', 'cs'].map((lang) =>
        JSON.parse(fs.readFileSync(path.join(root, 'assets', 'i18n', `${lang}.json`), 'utf8')),
    );
    for (const catalog of catalogs) {
        assert.ok(Object.keys(catalog).length > 950, 'catalog unexpectedly small');
        assert.equal(catalog['Nastavenia'] !== undefined, true);
        assert.equal(catalog['Celá zbierka'] !== undefined, true);
        assert.equal(catalog['Exportovať CSV'] !== undefined, true);
        assert.equal(catalog['Zistené zariadenie: {0}. Odporúčaný profil: {1}.'] !== undefined, true);
        assert.equal(catalog['Uložiť'] !== undefined, true);
    }
    assert.equal(catalogs[0]['Uložiť'], 'Save');
    assert.equal(catalogs[1]['Uložiť'], 'Speichern');
    assert.equal(catalogs[2]['Uložiť'], 'Uložit');
    assert.equal(catalogs[0]['evolvuje z {0}'], 'evolves from {0}');
    assert.equal(catalogs[1]['evolvuje z {0}'], 'entwickelt sich aus {0}');
    assert.equal(catalogs[2]['Preložiť do češtiny'], 'Přeložit do češtiny');
    assert.equal(catalogs[1]['Preložiť do nemčiny'], 'Ins Deutsche übersetzen');
    assert.equal(catalogs[0]['Hudba'], 'Music');
    assert.equal(catalogs[1]['Hudba v pozadí'], 'Hintergrundmusik');
    assert.equal(catalogs[2]['Hlasitosť hudby'], 'Hlasitost hudby');
    assert.equal(catalogs[0]['Hudba a zvuky'], 'Music and sounds');
    assert.equal(catalogs[1]['Hudba a zvuky'], 'Musik und Töne');
    assert.equal(catalogs[2]['Hudba a zvuky'], 'Hudba a zvuky');
    assert.ok(catalogs.every((catalog) => catalog['Zvuky aplikácie'] !== undefined), 'app sounds label translation missing');
    for (const marker of ['landov', 'hodnota', 'navrhnuté automatikou', 'Bez typu', 'Hudba', 'Hudba v pozadí', 'Hlasitosť hudby']) {
        assert.equal(catalogs[0][marker] !== undefined, true, `missing deck label ${marker}`);
    }
    const rootPage = fs.readFileSync(path.join(root, 'docs', 'index.html'), 'utf8');
    assert.ok(rootPage.includes('class="lang-switch"'), 'root page language switch missing');
    assert.ok(rootPage.includes('window.SITE_T'), 'root page SITE strings missing');
    for (const lang of ['en', 'de', 'cs']) {
        const pagePath = path.join(root, 'docs', lang, 'index.html');
        assert.ok(fs.existsSync(pagePath), `docs/${lang}/index.html missing`);
        const page = fs.readFileSync(pagePath, 'utf8');
        assert.ok(page.includes(`<html lang="${lang}">`), `wrong html lang on ${lang}`);
        assert.ok(page.includes('class="lang-switch"'), `language switch missing on ${lang}`);
        assert.ok(page.includes('<script>window.SITE_T = '), `SITE_T missing on ${lang}`);
        assert.ok(page.includes('src="../hero-binder.jpg"'), `relative hero path wrong on ${lang}`);
        assert.ok(page.includes('href="../icon.png"'), `relative icon path wrong on ${lang}`);
    }
});

console.log(`\n${passed} web logic checks passed.`);
