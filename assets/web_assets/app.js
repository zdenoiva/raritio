// --- State Management ---
const DEFAULT_BINDER_NAME = 'Môj balík';
const BINDER_SORT_MODES = ['custom', 'name', 'rarity', 'price_desc', 'price_asc', 'recent', 'set', 'grading'];
const BINDER_SORT_OPTIONS = [
    { value: 'custom', label: 'Vlastné', icon: '≡', description: 'Presne tak, ako si karty uložil.' },
    { value: 'name', label: 'Abecedne', icon: 'A', description: 'Podľa názvu karty od A po Z.' },
    { value: 'rarity', label: 'Podľa rarity', icon: '✦', description: 'Najvzácnejšie karty hore.' },
    { value: 'price_desc', label: 'Cena ↓', icon: '$↓', description: 'Najdrahšie karty hore.' },
    { value: 'price_asc', label: 'Cena ↑', icon: '$↑', description: 'Najlacnejšie karty hore.' },
    { value: 'recent', label: 'Najnovšie', icon: '◷', description: 'Naposledy pridané karty hore.' },
    { value: 'grading', label: 'Grading ↓', icon: 'G', description: 'Najvyššie ohodnotené karty hore.' },
    { value: 'set', label: 'Podľa edície', icon: '▤', description: 'Edícia a číslo karty.' }
];

// Older builds shipped 35 % and later 25 % music volume as the default.
const LEGACY_DEFAULT_MUSIC_VOLUMES = [0.35, 0.25];

const DEFAULT_SETTINGS = {
    rarityFrames: true,
    gameBadges: true,
    foilBadges: true,
    glowEffect: true,
    holoEffect: true,
    gameEffects: true,
    appSounds: true,
    musicEnabled: true,
    musicVolume: 0.20,
    priceCharting: true,
    autoBackup: true,
    glowThreshold: 20,
    deckMaxCardPrice: 0,
    theme: 'classic',
    language: '',
    performanceMode: 'full',
    performanceChosen: false,
    onboardingCompleted: true,
    deckIntroSeen: false
};

const SUPPORTED_LANGUAGES = ['sk', 'en', 'de', 'cs'];

function normalizeLanguageCode(code) {
    const value = String(code || '').trim().toLowerCase().split(/[-_]/)[0];
    return SUPPORTED_LANGUAGES.includes(value) ? value : '';
}

// The phone's language arrives from Flutter; browser language is only a
// fallback for previews/tests. Unsupported languages fall back to English.
function resolveDeviceLanguage() {
    const native = normalizeLanguageCode(window.__raritioNativeLanguage);
    if (native) return native;
    const candidates = [];
    if (Array.isArray(navigator.languages)) candidates.push(...navigator.languages);
    if (navigator.language) candidates.push(navigator.language);
    for (const candidate of candidates) {
        const code = normalizeLanguageCode(candidate);
        if (code) return code;
    }
    return 'en';
}

function setNativeLanguage(lang) {
    window.__raritioNativeLanguage = normalizeLanguageCode(lang);
}

function syncLanguageUI() {
    const select = document.getElementById('language-select');
    if (!select) return;
    const active = normalizeLanguageCode(state.settings && state.settings.language) || resolveDeviceLanguage();
    select.value = active;
}

function applyAppLanguage(code) {
    const value = normalizeLanguageCode(code) || 'en';
    if (window.RaritioI18n) window.RaritioI18n.setLanguage(value);
    syncLanguageUI();
    // Custom select triggers copy the option labels; refresh them after the
    // DOM translation so they show the text in the new language.
    if (typeof refreshThemedSelects === 'function') refreshThemedSelects();
    // The detected-performance summary is built from language-dependent
    // fragments, so rebuild it for the newly selected language too.
    if (typeof syncPerformanceSettingsUI === 'function') syncPerformanceSettingsUI();
    // Rebuild the card-description toolbar so its translate button follows
    // the newly selected language (hidden in English, target language otherwise).
    if (typeof refreshOpenCardRulesIfNeeded === 'function') refreshOpenCardRulesIfNeeded();
}

function setAppLanguage(code) {
    const value = normalizeLanguageCode(code) || 'en';
    state.settings.language = value;
    applyAppLanguage(value);
    if (window.flutterBridge) {
        try { window.flutterBridge.postMessage('setAppLanguage:' + value); } catch (_) {}
    }
    if (stateHydrated) saveState();
}

const THEMES = [
    { id: 'classic', label: 'Klasika', hint: 'Súčasný vzhľad', colors: ['#0a0a0c', '#16161a', '#3b82f6'] },
    { id: 'poke', label: 'Poke', hint: 'Trainer energia', colors: ['#0b1220', '#e3350d', '#ffcb05'] },
    { id: 'magic', label: 'Magic', hint: 'MTG card back', colors: ['#061724', '#c9a227', '#2dd4bf'] },
    { id: 'stone', label: 'Stone', hint: 'Hearthstone rám', colors: ['#16120f', '#c9a227', '#7c4a1c'] },
    { id: 'glass', label: 'Glass', hint: 'Priesvitný sklenený vzhľad', colors: ['#0a0e15', '#7dd3fc', '#c084fc'] },
];

function createDefaultState() {
    return {
        binders: [
            {
                id: 'binder_1',
                name: DEFAULT_BINDER_NAME,
                cards: [],
                priceHistory: [],
                sortMode: 'custom'
            }
        ],
        currentBinderId: 'binder_1',
        decks: [],
        currentDeckId: '',
        collectionHistory: [],
        settings: { ...DEFAULT_SETTINGS }
    };
}

let state = createDefaultState();
let libraryView = 'collection';
state.searchResults = [];
state.sharedBinders = [];
state.binderLikes = {};

const FALLBACK_IMAGE = "data:image/svg+xml;charset=UTF-8,%3Csvg xmlns='http://www.w3.org/2000/svg' width='150' height='210' viewBox='0 0 150 210'%3E%3Crect width='150' height='210' fill='%231e1e24'/%3E%3Ctext x='50%25' y='50%25' dominant-baseline='middle' text-anchor='middle' fill='%2394a3b8' font-family='sans-serif' font-size='12'%3ENo Image%3C/text%3E%3C/svg%3E";

// Where to return when the card modal is closed ('search' or null for binder)
let cardModalReturnTo = null;
// Card currently shown in the preview modal
let previewCardId = null;
let previewCardKey = '';
let isScanning = false;
let searchFromScan = false;
let scanGame = 'all';
let stateHydrated = false;
let saveTimer = null;
let lastPriceRefresh = 0;
let priceRefreshSilent = false;
let priceRefreshInFlight = false;
let priceRefreshPendingUI = false;
let priceRefreshSafetyTimer = null;
let priceSpinTimer = null;
let dataBusy = false;
let editingBinderId = null;
let binderActionsId = null;
let searchRequestId = 0;
let overviewBinderId = null;
let reorderMode = false;
let binderFilterQuery = '';
let binderFilterPanelOpen = false;
let binderFilterRenderTimer = null;
const BINDER_FILTER_KEYS = ['game', 'kind', 'set', 'rarity', 'finish', 'language'];
const binderFilters = { game: '', kind: '', set: '', rarity: '', finish: '', language: '' };
let themedSelectState = null;
let sharedSyncTimer = null;
let cardNodes = new Map();
let valueSnapshotTimer = null;
let autoBackupRequested = false;
let autoBackupRetryTimer = null;
let autoBackupFailureCount = 0;
let securityState = { hasPin: false, appLockEnabled: false, backupKeyReady: false };
let securityStateReceived = false;
let pendingAutoBackupEnable = false;
let pendingBackupAfterPin = false;
let pendingAppLockEnable = false;
let binderExportBusy = false;
let binderExportStatusTimer = null;
const PRICE_LOGIC_VERSION = '2';
const AUTO_PRICE_REFRESH_INTERVAL_MS = 3 * 24 * 60 * 60 * 1000;
const AUTO_PRICE_REFRESH_STORAGE_KEY = 'raritio_last_auto_price_refresh';
const BINDER_INITIAL_RENDER_COUNT = 72;
const BINDER_APPEND_CHUNK_SIZE = 96;
const priceChartingRequests = new Set();
let autoPriceRefreshTimer = null;
let binderRenderToken = 0;
let binderRenderAppendHandle = null;
let sharedSummariesRefreshTimer = null;
let pendingBinderRenderAfterPicker = false;
let pickerWarmupTimer = null;
let pickerSweepTimer = null;
let holoTiltBound = false;
let holoTiltFrame = null;
let holoTiltBase = { beta: null, gamma: null, quat: null };
let holoLastOrientation = { beta: 0, gamma: 0, known: false, at: 0 };
let holoCalibrating = false;
let holoTiltTarget = { rx: 0, ry: 0, mx: 50, my: 50 };
let holoTiltCurrent = { rx: 0, ry: 0, mx: 50, my: 50 };
let binderScrollTimer = null;
let lastBinderLikesAt = {};
let lastScanTargetName = null;
let lastBinderLikesSignature = {};
let finishOptionsCardId = null;
let finishOptionsCardKey = '';
let deleteRevealKey = '';
let cardSelectionMode = false;
const selectedCardKeys = new Set();
let selectionTransferMode = '';
let removeCopiesTarget = null;
let removeCopiesCount = 1;
let suppressCardClick = false;
let suppressClickTimer = null;
let gradingConfigured = false;
let pendingGradingSetupCardId = '';
let onboardingActive = false;
let onboardingStep = 1;
let onboardingBusy = false;
let onboardingError = '';
let onboardingNickname = '';
let onboardingCountry = 'SK';
let onboardingDiscoverable = true;
let onboardingProfile = null;
let onboardingBinderFlow = false;
let onboardingAddDemo = false;
let onboardingPerformanceMode = '';
let onboardingPerformanceTouched = false;
let onboardingAppLockWanted = false;
let detectedPerformance = { tier: 'full', totalMemGb: 0, cores: 0, lowRam: false, sdkInt: 0, source: 'estimate' };
let performanceInfoResolved = false;
let performanceDetectTimer = null;
// --- Helpers ---
function getCurrentBinder() {
    return state.binders.find(b => b.id === state.currentBinderId);
}

function escapeHtml(value) {
    return String(value ?? '').replace(/[&<>"']/g, char => ({
        '&': '&amp;',
        '<': '&lt;',
        '>': '&gt;',
        '"': '&quot;',
        "'": '&#39;'
    }[char]));
}

// Safe JS argument for an inline HTML handler: JSON-escaped JS string literal
// which is then HTML-entity escaped for the attribute value. Plain escapeHtml()
// is NOT enough inside onclick="fn('...')" because the HTML parser decodes
// entities before compiling the handler, so a quote would break out of the string.
function jsString(value) {
    const json = JSON.stringify(String(value ?? ''))
        .replace(/\u2028/g, '\\u2028')
        .replace(/\u2029/g, '\\u2029');
    return escapeHtml(json);
}

const LANGUAGE_META = {
    en: { flag: '🇬🇧', label: 'Angličtina' },
    ja: { flag: '🇯🇵', label: 'Japončina' },
    'zh-cn': { flag: '🇨🇳', label: 'Čínština (zjednodušená)' },
    'zh-tw': { flag: '🇹🇼', label: 'Čínština (tradičná)' },
    ko: { flag: '🇰🇷', label: 'Kórejčina' }
};

function normalizeLanguage(value) {
    const lang = String(value || 'en').trim().toLowerCase().replace(/_/g, '-');
    if (!lang || lang === 'auto') return 'en';
    if (lang.startsWith('en')) return 'en';
    if (lang.startsWith('ja')) return 'ja';
    if (lang.startsWith('zh-hant') || lang === 'zh-tw') return 'zh-tw';
    if (lang.startsWith('zh')) return 'zh-cn';
    if (lang.startsWith('ko')) return 'ko';
    return lang;
}

function languageMeta(value) {
    const key = normalizeLanguage(value);
    return LANGUAGE_META[key] || { flag: '🌐', label: 'Neznámy jazyk' };
}

function languageFlag(value) {
    return languageMeta(value).flag;
}

function languageLabel(value) {
    return languageMeta(value).label;
}

function detectLanguage(text) {
    const value = String(text || '');
    if (/[\u3040-\u30ff]/.test(value)) return 'ja';
    if (/[\uac00-\ud7a3\u1100-\u11ff\u3130-\u318f]/.test(value)) return 'ko';
    if (/[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff]/.test(value)) return 'zh-cn';
    return 'en';
}

let imageCacheBase = '';

// The loopback image server only proxies these card CDNs.
const CACHEABLE_IMAGE_HOSTS = new Set([
    'images.pokemontcg.io',
    'product-images.tcgplayer.com',
    'assets.tcgdex.net',
    'cards.scryfall.io',
    'images.scryfall.io',
]);

// Called by Flutter as soon as the local image store is listening.
function setImageCacheBase(base) {
    imageCacheBase = String(base || '').trim().replace(/\/+$/, '');
    if (window.RaritioMusic && typeof window.RaritioMusic.setBase === 'function') {
        window.RaritioMusic.setBase(imageCacheBase);
    }
}

function isCacheableCardImageUrl(value) {
    if (!imageCacheBase) return false;
    try {
        const url = new URL(value);
        return url.protocol === 'https:' &&
            CACHEABLE_IMAGE_HOSTS.has(url.hostname.toLowerCase());
    } catch (_) {
        return false;
    }
}

function encodeCacheImageUrl(value) {
    const bytes = new TextEncoder().encode(value);
    let binary = '';
    bytes.forEach(byte => { binary += String.fromCharCode(byte); });
    return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function decodeCacheImageUrl(encoded) {
    try {
        const base64 = String(encoded || '').replace(/-/g, '+').replace(/_/g, '/');
        const padded = base64 + '='.repeat((4 - (base64.length % 4)) % 4);
        const binary = atob(padded);
        const bytes = Uint8Array.from(binary, ch => ch.charCodeAt(0));
        return new TextDecoder().decode(bytes);
    } catch (_) {
        return '';
    }
}

function cachedCardImageUrl(value) {
    if (!imageCacheBase || !isCacheableCardImageUrl(value)) return '';
    return `${imageCacheBase}/remote/${encodeCacheImageUrl(value)}`;
}

function imageSource(uri) {
    const value = String(uri || '').trim();
    if (value.startsWith('raritio-custom://')) {
        const id = value.slice('raritio-custom://'.length);
        if (!imageCacheBase || !/^[a-f0-9]{16,64}$/.test(id)) return FALLBACK_IMAGE;
        return escapeHtml(`${imageCacheBase}/photo/${id}`);
    }
    if (value.startsWith('http://') ||
        value.startsWith('https://') ||
        value.startsWith('data:image/')) {
        return escapeHtml(cachedCardImageUrl(value) || value);
    }
    return FALLBACK_IMAGE;
}

// Local cache first, then the original CDN URL, then the placeholder. Cards
// keep working even when the local image store is unavailable.
function handleCardImageError(img) {
    if (!img) return;
    const src = img.getAttribute('src') || '';
    if (imageCacheBase &&
        src.startsWith(`${imageCacheBase}/remote/`) &&
        img.dataset.cacheRetry !== '1') {
        const encoded = src.slice(`${imageCacheBase}/remote/`.length).split(/[?#]/)[0];
        const remote = decodeCacheImageUrl(encoded);
        if (remote) {
            img.dataset.cacheRetry = '1';
            img.src = remote;
            return;
        }
    }
    if (img.dataset.fallbackApplied !== '1') {
        img.dataset.fallbackApplied = '1';
        img.onerror = null;
        img.src = FALLBACK_IMAGE;
    }
    if (img.classList.contains('detail-image-main')) {
        img.classList.add('loaded');
        if (typeof showReloadImageButton === 'function') showReloadImageButton();
    }
}

function safeExternalUrl(value) {
    try {
        const url = new URL(String(value || ''), window.location.href);
        return url.protocol === 'https:' ? url.href : '';
    } catch (_) {
        return '';
    }
}

function normalizeRarity(value) {
    const text = String(value || '').trim();
    if (!text || /^(none|unknown|n\/a)$/i.test(text)) return 'Neznáma';
    return text;
}

function normalizeSettings(raw) {
    const safe = raw && typeof raw === 'object' ? raw : {};
    const settings = { ...DEFAULT_SETTINGS };
    let legacyAutoPerformance = false;
    Object.keys(DEFAULT_SETTINGS).forEach(key => {
        if (key === 'glowThreshold') {
            const value = Number(safe[key]);
            if (Number.isFinite(value) && value > 0) settings[key] = value;
        } else if (key === 'deckMaxCardPrice') {
            const value = Number(safe[key]);
            if (Number.isFinite(value) && value >= 0) settings[key] = value;
        } else if (key === 'musicVolume') {
            const value = Number(safe[key]);
            if (Number.isFinite(value)) {
                const clamped = Math.min(1, Math.max(0, value));
                // Move untouched legacy defaults (35 % / 25 %) to the new 20 %
                // default, while preserving every custom volume.
                settings.musicVolume = LEGACY_DEFAULT_MUSIC_VOLUMES.some(v => Math.abs(clamped - v) < 1e-9)
                    ? DEFAULT_SETTINGS.musicVolume
                    : clamped;
            }
        } else if (key === 'theme') {
            const value = String(safe[key] || '');
            if (THEMES.some(theme => theme.id === value)) settings.theme = value;
        } else if (key === 'language') {
            settings.language = normalizeLanguageCode(safe[key]);
        } else if (key === 'performanceMode') {
            const value = String(safe[key] || '');
            if (value === 'auto') {
                // Legacy 0.9.x/1.0.0 automatic mode: resolve once to the
                // device-recommended tier, never switch automatically again.
                legacyAutoPerformance = true;
                settings.performanceMode = 'full';
            } else if (['full', 'balanced', 'low', 'custom'].includes(value)) {
                settings.performanceMode = value;
            }
        } else if (typeof safe[key] === 'boolean') {
            settings[key] = safe[key];
        }
    });
    if (legacyAutoPerformance) settings.performanceChosen = false;
    return settings;
}

function normalizeHistory(value) {
    if (!Array.isArray(value)) return [];
    return value
        .filter(point => point && point.date && Number.isFinite(Number(point.price)) && point.source !== 'pricecharting')
        .map(point => ({
            date: String(point.date).slice(0, 10),
            price: Number(point.price),
            source: point.source === 'cardmarket' ? 'cardmarket' : 'local'
        }))
        .filter(point => point.price > 0)
        .sort((a, b) => a.date.localeCompare(b.date))
        .slice(-60);
}

function variantKeyOf(card) {
    if (!card) return 'normal';
    const game = String(card.game || 'pokemon').toLowerCase();
    const finish = normalizeFinish(card.finish) || primaryFinish(card);
    // MTG finishes (normal / foil / etched) are already unique, so they key
    // both old saved cards and new Scryfall variants the same way.
    if (game === 'mtg') return finish || 'normal';
    const explicit = String(card.variantId || '').trim();
    if (explicit) return explicit;
    return finish || 'normal';
}

function cardEntryKey(card) {
    return `${card && card.game || 'pokemon'}:${normalizeLanguage(card && card.language)}:${card && card.id}:${variantKeyOf(card)}`;
}

// A binder slot is one card + one variant. The same card in normal, holo,
// reverse or a stamped reverse (Poké Ball / Master Ball) is a separate slot.
function cardKey(card) {
    return cardEntryKey(card);
}

function cardQuantity(card) {
    const value = Math.floor(Number(card && card.quantity));
    return Number.isFinite(value) && value > 0 ? value : 1;
}

function binderCardCount(binder) {
    if (!binder || !Array.isArray(binder.cards)) return 0;
    return binder.cards.reduce((sum, card) => sum + cardQuantity(card), 0);
}

function binderTotalValue(binder) {
    if (!binder || !Array.isArray(binder.cards)) return 0;
    return binder.cards.reduce(
        (sum, card) => sum + cardEurValue(card) * cardQuantity(card),
        0
    );
}

function cardMatchesVariant(card, variantId, finish) {
    const wantedId = String(variantId || '').trim();
    const wantedFinish = normalizeFinish(finish);
    const cardFinish = normalizeFinish(card.finish || primaryFinish(card)) || 'normal';
    if (wantedId) {
        if (String(card.variantId || '') === wantedId) return true;
        if (!card.variantId && wantedFinish && cardFinish === wantedFinish) {
            return true;
        }
        return false;
    }
    if (wantedFinish) {
        return cardFinish === wantedFinish;
    }
    return true;
}

function cardNodesFor(cardId, entryKey = '') {
    const result = [];
    cardNodes.forEach((nodes, key) => {
        if (entryKey) {
            if (key === entryKey) result.push(...nodes);
        } else if (key === cardId || key.startsWith(`${cardId}:`)) {
            result.push(...nodes);
        }
    });
    return result;
}

function gameLabel(game) {
    return String(game || '').toLowerCase() === 'mtg' ? 'MTG' : 'Pokémon';
}

function gameClass(game) {
    return String(game || '').toLowerCase() === 'mtg' ? 'mtg' : 'pokemon';
}

function gameIdentityKey(game) {
    const raw = String(game || '').toLowerCase();
    if (raw === 'mix') return 'mix';
    if (raw === 'mtg') return 'mtg';
    if (raw === 'pokemon') return 'pokemon';
    return '';
}

// Inline SVG + text so the game is readable even without colour.
function gameBadgeIconSvg(game) {
    if (gameIdentityKey(game) === 'mtg') {
        return '<svg viewBox="0 0 24 24" width="11" height="11" aria-hidden="true" focusable="false"><path fill="currentColor" d="M12 1.8 3.4 9.1l3 12.1h11.2l3-12.1L12 1.8Zm0 3.1 4.9 4.1-2 7.9h-5.8l-2-7.9L12 4.9Z"/></svg>';
    }
    return '<svg viewBox="0 0 24 24" width="11" height="11" aria-hidden="true" focusable="false"><path fill="currentColor" d="M13.4 1.6 4.2 14.1h5.6L8 22.4l9.8-13.2h-5.7l1.3-7.6Z"/></svg>';
}

function gameBadgeHtml(game, extraClass = '') {
    const key = gameIdentityKey(game) || 'pokemon';
    const label = key === 'mtg' ? 'MTG' : 'POKÉMON';
    return `<span class="game-badge game-badge-${key} ${extraClass}" title="${key === 'mtg' ? 'Magic: The Gathering' : 'Pokémon TCG'}"><span class="game-badge-icon">${gameBadgeIconSvg(key)}</span>${label}</span>`;
}

function gameIdentityTagHtml(game) {
    const key = gameIdentityKey(game);
    if (key === 'mix') {
        return '<span class="game-badge game-badge-mix game-identity" title="Zmiešaný balík: Pokémon + MTG"><span class="game-badge-icon mix-stripe"><i></i><i></i></span>MIX</span>';
    }
    if (!key) return '';
    return gameBadgeHtml(key, 'game-identity');
}

function cardsGameMix(cards) {
    let pokemon = false;
    let mtg = false;
    for (const card of Array.isArray(cards) ? cards : []) {
        if (!card) continue;
        const raw = String(card.game || 'pokemon').toLowerCase();
        if (raw === 'mtg') mtg = true;
        else pokemon = true;
        if (pokemon && mtg) return 'mix';
    }
    if (pokemon && mtg) return 'mix';
    if (pokemon) return 'pokemon';
    if (mtg) return 'mtg';
    return '';
}

function isMtgCard(card) {
    return String(card && card.game || '').toLowerCase() === 'mtg';
}

function rarityColor(rarity) {
    const value = String(rarity || '').toLowerCase();
    if (/secret|rainbow|hyper/.test(value)) return '#f472b6';
    if (/special illustration|illustration rare|alt art/.test(value)) return '#a78bfa';
    if (/ultra|gold|vmax|vstar|ex\b|gx\b/.test(value)) return '#f59e0b';
    if (/holo|foil/.test(value)) return '#8b5cf6';
    if (/promo/.test(value)) return '#ec4899';
    if (/rare/.test(value)) return '#3b82f6';
    if (/uncommon/.test(value)) return '#22c55e';
    if (/common/.test(value)) return '#94a3b8';
    return '#64748b';
}

function rarityKey(rarity) {
    const value = String(rarity || '').toLowerCase();
    if (/secret|rainbow|hyper/.test(value)) return 'secret';
    if (/special illustration|illustration rare|alt art/.test(value)) return 'illustration';
    if (/mythic/.test(value)) return 'mythic';
    if (/legendary/.test(value)) return 'legendary';
    if (/epic/.test(value)) return 'epic';
    if (/ultra|gold|vmax|vstar|ex\b|gx\b/.test(value)) return 'ultra';
    if (/holo|foil/.test(value)) return 'holo';
    if (/promo/.test(value)) return 'promo';
    if (/rare/.test(value)) return 'rare';
    if (/uncommon/.test(value)) return 'uncommon';
    if (/common/.test(value)) return 'common';
    return 'unknown';
}

const FINISH_ALIASES = {
    nonfoil: 'normal',
    holofoil: 'holo',
    'holo foil': 'holo',
    'reverse holofoil': 'reverse',
    'reverse holo': 'reverse',
    'reverse-holo': 'reverse',
    texture: 'textured',
    'textured foil': 'textured',
    'cosmos holo': 'cosmos',
    'cosmos foil': 'cosmos',
    'rainbow rare': 'rainbow',
    rainbowrare: 'rainbow',
    'rainbow foil': 'rainbow',
    'gold card': 'gold',
    goldcard: 'gold',
    'gold foil': 'gold',
    'first edition': 'firstEdition',
    '1st edition': 'firstEdition',
    firstedition: 'firstEdition',
    '1stedition': 'firstEdition'
};

function normalizeFinish(value) {
    const finish = String(value || '').toLowerCase().trim();
    if (!finish) return '';
    return FINISH_ALIASES[finish] || finish;
}

function finishList(card) {
    const raw = Array.isArray(card.finishes) ? card.finishes : [];
    const list = raw.map(normalizeFinish).filter(Boolean);
    const explicit = normalizeFinish(card.finish);
    if (list.length === 0 && explicit) list.push(explicit);
    if (list.length === 0 && card.foil) list.push('holo');
    return Array.from(new Set(list));
}

function primaryFinish(card) {
    const explicit = normalizeFinish(card && card.finish);
    if (explicit) return explicit;
    const list = finishList(card);
    for (const preferred of ['rainbow', 'gold', 'cosmos', 'textured', 'etched', 'holo', 'foil', 'normal', 'reverse', 'firstEdition']) {
        if (list.includes(preferred)) return preferred;
    }
    return '';
}

function finishLabel(card) {
    const finish = primaryFinish(card);
    const variant = String(card && card.variantLabel || '').trim();
    if ((!finish || finish === 'normal') && (!variant || variant === 'Normal')) {
        return '';
    }
    if (variant && variant !== 'Normal') return variant;
    const labels = {
        firstEdition: '1st Edition',
        reverse: 'Reverse Holo',
        holo: 'Holo',
        foil: 'Foil',
        cosmos: 'Cosmos',
        textured: 'Texture',
        rainbow: 'Rainbow',
        gold: 'Gold',
        etched: 'Etched'
    };
    return labels[finish] || finish.charAt(0).toUpperCase() + finish.slice(1);
}

const FINISH_LABELS = {
    normal: 'Normal',
    firstEdition: '1st Edition',
    reverse: 'Reverse Holo',
    holo: 'Holo',
    foil: 'Foil',
    cosmos: 'Cosmos',
    textured: 'Texture',
    rainbow: 'Rainbow',
    gold: 'Gold',
    etched: 'Etched'
};

function finishLabelValue(finish) {
    const value = normalizeFinish(finish) || 'normal';
    return FINISH_LABELS[value] || value.charAt(0).toUpperCase() + value.slice(1);
}

function cardVariantLabel(card) {
    if (card && card.variantLabel) return String(card.variantLabel);
    return finishLabel(card) || 'Normal';
}

function renderFinishCard(card) {
    return `
        <button class="detail-card detail-card-action" onclick="showFinishOptions(${jsString(card.id)}, ${jsString(cardEntryKey(card))})">
            <span class="detail-card-label">Prevedenie</span>
            <span class="detail-card-value">${escapeHtml(cardVariantLabel(card))}</span>
            <span class="detail-card-chevron" aria-hidden="true">⌄</span>
        </button>
    `;
}

function cardFinishOptions(card) {
    if (Array.isArray(card.variants) && card.variants.length > 0) {
        return card.variants;
    }
    const finishes = Array.isArray(card.finishes) && card.finishes.length > 0
        ? card.finishes
        : [primaryFinish(card) || 'normal'];
    return Array.from(new Set(finishes)).map(finish => ({
        id: '',
        finish: normalizeFinish(finish) || 'normal',
        label: finishLabelValue(finish),
        price: 0,
        priceSource: '',
        priceCurrency: card.priceCurrency || 'USD',
        preservePrice: true
    }));
}

function showFinishOptions(cardId, entryKey = '') {
    const binder = getCurrentBinder();
    const isSearchPreview = cardModalReturnTo === 'search' && previewCardId === cardId;
    let card = null;
    if (isSearchPreview) {
        card = (state.searchResults || []).find(item => item.id === cardId && (!entryKey || cardEntryKey(item) === entryKey)) ||
            (state.searchResults || []).find(item => item.id === cardId);
    }
    if (!card && binder && entryKey) {
        card = binder.cards.find(item => cardEntryKey(item) === entryKey);
    }
    if (!card) card = findCardForImage(cardId);
    if (!card) return;
    finishOptionsCardId = cardId;
    finishOptionsCardKey = entryKey || cardEntryKey(card);
    const options = cardFinishOptions(card);
    const list = document.getElementById('finish-options-list');
    if (!list) return;

    if (options.length === 0) {
        list.innerHTML = '<p class="settings-note">Pre túto kartu nie je dostupné iné prevedenie.</p>';
    } else {
        const activeId = card.variantId || '';
        const activeFinish = primaryFinish(card) || 'normal';
        list.innerHTML = options.map(variant => {
            const active = activeId
                ? variant.id === activeId
                : variant.finish === activeFinish;
            const price = Number(variant.price) > 0
                ? formatEur(toEur(variant.price, variant.priceCurrency))
                : 'Cena nie je dostupná';
            const source = variant.priceSource
                ? ` · ${variant.priceSource === 'cardmarket' ? 'Cardmarket' : 'TCGPlayer'}`
                : '';
            return `
                <button class="finish-option ${active ? 'active' : ''}"
                        onclick="selectCardVariant(${jsString(cardId)}, ${jsString(variant.id || '')}, ${jsString(variant.finish)}, ${jsString(finishOptionsCardKey)})">
                    <span class="finish-option-copy">
                        <strong>${escapeHtml(variant.label)}</strong>
                        <small>${price}${source}</small>
                    </span>
                    <span class="finish-option-check">${active ? '✓' : ''}</span>
                </button>
            `;
        }).join('');
    }
    document.getElementById('finish-options-modal').classList.add('active');
}

function closeFinishOptions(event) {
    if (event && event.target !== event.currentTarget) return;
    const modal = document.getElementById('finish-options-modal');
    if (modal) modal.classList.remove('active');
    finishOptionsCardId = null;
    finishOptionsCardKey = '';
}

function selectCardVariant(cardId, variantId, fallbackFinish = '', entryKey = '') {
    const binder = getCurrentBinder();
    const key = entryKey || finishOptionsCardKey;
    const isSearchPreview = cardModalReturnTo === 'search' && previewCardId === cardId;

    let card = null;
    let binderIndex = -1;
    if (!isSearchPreview && binder) {
        if (key) {
            binderIndex = binder.cards.findIndex(item => cardEntryKey(item) === key);
        }
        if (binderIndex < 0) binderIndex = binder.cards.findIndex(item => item.id === cardId);
        if (binderIndex >= 0) card = binder.cards[binderIndex];
    }

    if (!card) {
        const searchCard =
            (state.searchResults || []).find(item => item.id === cardId && (!key || cardEntryKey(item) === key)) ||
            (state.searchResults || []).find(item => item.id === cardId);
        if (!searchCard) return;
        const variant = (searchCard.variants || []).find(item => item.id === variantId) ||
            (fallbackFinish ? {
                id: variantId || '',
                finish: fallbackFinish,
                label: finishLabelValue(fallbackFinish),
                price: 0,
                priceSource: '',
                priceCurrency: searchCard.priceCurrency || 'USD',
                preservePrice: true
            } : null);
        if (!variant) return;
        applyVariantToCard(searchCard, variant);
        handleSearchResults(state.searchResults);
        const updated = state.searchResults.find(item => item.id === cardId) || searchCard;
        previewCardKey = cardEntryKey(updated);
        if (previewCardId === cardId && cardModalReturnTo === 'search') {
            renderPreview(updated);
        }
        closeFinishOptions();
        return;
    }

    const variant = (card.variants || []).find(item => item.id === variantId) ||
        (fallbackFinish ? {
            id: variantId || '',
            finish: fallbackFinish,
            label: finishLabelValue(fallbackFinish),
            price: 0,
            priceSource: '',
            priceCurrency: card.priceCurrency || 'USD'
        } : null);
    if (!variant) return;
    applyVariantToCard(card, variant);

    // Changing to a variant that is already in this binder merges the copies
    // instead of creating two identical slots.
    const newKey = cardEntryKey(card);
    const duplicateIndex = binder.cards.findIndex(
        (other, i) => i !== binderIndex && cardEntryKey(other) === newKey
    );
    let activeKey = newKey;
    if (duplicateIndex >= 0) {
        const duplicate = binder.cards[duplicateIndex];
        duplicate.quantity = cardQuantity(duplicate) + cardQuantity(card);
        duplicate.lastUpdated = new Date().toISOString();
        binder.cards.splice(binderIndex, 1);
        activeKey = cardEntryKey(duplicate);
    }

    saveState();
    cleanupOrphanData();
    renderBinderSelector();
    renderBinder();
    if (document.getElementById('binder-modal').classList.contains('active')) {
        renderBinderPicker();
    }
    closeFinishOptions();
    if (previewCardId === cardId) {
        showCardDetails(cardId, true, activeKey);
    }
}

function applyVariantToCard(card, variant) {
    card.finish = variant.finish;
    card.finishes = [variant.finish];
    card.variantId = variant.id || '';
    card.variantLabel = variant.label || finishLabelValue(variant.finish);
    card.foil = variant.finish !== 'normal' && variant.finish !== 'firstEdition';

    // All finishes share the same artwork. TCGplayer variant product images
    // can point at a different card (e.g. Cracked Ice Alolan Ninetales showed
    // a Lycanroc), so keep the canonical TCGdex image whenever one exists.
    const variants = Array.isArray(card.variants) ? card.variants : [];
    const isCanonicalImage = value => /assets\.tcgdex\.net\//i.test(String(value || ''));
    let sharedImage = isCanonicalImage(card.imageUri) ? String(card.imageUri) : '';
    if (!sharedImage) {
        const canonical = variants.find(item => item && isCanonicalImage(item.image));
        if (canonical) sharedImage = String(canonical.image);
    }
    if (sharedImage) {
        card.imageUri = sharedImage;
    } else if (variant.image) {
        card.imageUri = variant.image;
    }

    let priceValue = Number(variant.price) > 0 ? Number(variant.price) : 0;
    let priceSource = priceValue > 0 ? (variant.priceSource || '') : '';
    let priceCurrency = priceValue > 0 ? (variant.priceCurrency || '') : '';
    if (priceValue <= 0) {
        // Special foils often have no separate price in the catalogue; fall
        // back to the base printing's price instead of showing "unknown".
        const fallback = variants.find(item =>
            item &&
            item !== variant &&
            Number(item.price) > 0 &&
            ['normal', 'reverse', 'holo'].includes(String(item.finish || '').toLowerCase())
        );
        if (fallback) {
            priceValue = Number(fallback.price);
            priceSource = fallback.priceSource || '';
            priceCurrency = fallback.priceCurrency || '';
        }
    }
    if (priceValue > 0) {
        card.currentPrice = priceValue;
        card.price = priceValue;
        card.priceSource = priceSource || 'cardmarket';
        card.priceCurrency = priceCurrency || card.priceCurrency || 'EUR';
    } else if (!variant.preservePrice) {
        card.currentPrice = 0;
        card.price = 0;
        card.priceSource = '';
    }
    if (Array.isArray(variant.priceHistory)) {
        card.priceHistory = variant.priceHistory;
    }
}

let usdEurRate = (() => {
    try {
        const saved = Number(localStorage.getItem('raritio_usd_eur_rate'));
        if (Number.isFinite(saved) && saved > 0.5 && saved < 2) return saved;
    } catch (_) {}
    return 0.92;
})();

const EUR_FORMATTER = new Intl.NumberFormat('sk-SK', {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2
});

function formatEur(value) {
    return `${EUR_FORMATTER.format(Number(value) || 0)}\u00a0€`;
}

function formatEurGrouped(value, digits) {
    const fixed = Number(value).toFixed(digits).replace('.', ',');
    const parts = fixed.split(',');
    const grouped = parts[0].replace(/\B(?=(\d{3})+(?!\d))/g, '\u00a0');
    return parts.length > 1 ? `${grouped},${parts[1]}` : grouped;
}

/// Card-tile price: exact below 100 000 €, compact above so huge prices never
/// break the tile layout. The exact amount stays available in title/detail.
function formatEurCompact(value) {
    const amount = Number(value) || 0;
    if (!Number.isFinite(amount) || amount <= 0) return formatEur(0);
    if (amount >= 1000000) {
        const millions = amount / 1000000;
        const digits = millions >= 100 ? 0 : millions >= 10 ? 1 : 2;
        return `${formatEurGrouped(millions, digits)}\u00a0mil.\u00a0€`;
    }
    if (amount >= 100000) {
        const thousands = amount / 1000;
        const digits = thousands >= 100 ? 0 : 1;
        return `${formatEurGrouped(thousands, digits)}\u00a0tis.\u00a0€`;
    }
    return formatEur(amount);
}

function cardCurrency(card) {
    const declared = String((card && card.priceCurrency) || '').toUpperCase();
    if (declared === 'EUR' || declared === 'USD') return declared;
    const source = String((card && (card.priceSource || card.source)) || '').toLowerCase();
    if (source === 'scryfall' || source === 'tcgplayer' || source === 'pricecharting') {
        return 'USD';
    }
    return 'EUR';
}

function toEur(value, currency) {
    const amount = Number(value) || 0;
    if (String(currency || '').toUpperCase() !== 'USD') return amount;
    return amount * (usdEurRate > 0 ? usdEurRate : 0.92);
}

function cardEurValue(card, value = card ? card.currentPrice : 0) {
    return toEur(value, cardCurrency(card));
}

function setUsdEurRate(rate) {
    const parsed = Number(rate);
    if (!Number.isFinite(parsed) || parsed <= 0.5 || parsed >= 2) return;
    const changed = Math.abs(parsed - usdEurRate) > 0.0001;
    usdEurRate = parsed;
    try {
        localStorage.setItem('raritio_usd_eur_rate', String(parsed));
    } catch (_) {}
    if (changed && stateHydrated) {
        renderBinder(true);
        updateBinderTotal();
        renderBinderPicker();
    }
}

function requestExchangeRate() {
    if (!window.flutterBridge) return;
    try {
        window.flutterBridge.postMessage('requestExchangeRate:');
    } catch (_) {}
}

function formatCardPrice(card, value = card ? card.currentPrice : 0) {
    return formatEur(cardEurValue(card, value));
}
function formatCardTilePrice(card, value = card ? card.currentPrice : 0) {
    return formatEurCompact(cardEurValue(card, value));
}
function finishClass(finish) {
    return String(finish || '')
        .toLowerCase()
        .replace(/[^a-z0-9]+/g, '-')
        .replace(/^-+|-+$/g, '');
}

function isHighValue(card) {
    return cardEurValue(card) >= Number(state.settings.glowThreshold || 20);
}

function cardDetailEffect(card) {
    if (!card) return '';
    const finish = normalizeFinish(primaryFinish(card));
    const variantId = String(card.variantId || '');
    const variants = Array.isArray(card.variants) ? card.variants : [];
    const activeVariant = variants.find(item => item && String(item.id || '') === variantId) || null;
    const parts = [
        card.variantLabel,
        card.variantId,
        card.treatment,
        card.borderColor,
        card.scryfallFrame,
        card.type,
        card.foil,
        activeVariant && activeVariant.label,
        activeVariant && activeVariant.foil,
        activeVariant && activeVariant.type,
        ...(Array.isArray(card.promoTypes) ? card.promoTypes : []),
        ...(Array.isArray(card.frameEffects) ? card.frameEffects : []),
        ...(Array.isArray(card.stamps) ? card.stamps : []),
        ...(activeVariant && Array.isArray(activeVariant.stamp) ? activeVariant.stamp : [])
    ];
    const text = parts
        .filter(value => value !== null && value !== undefined && value !== '')
        .map(value => String(value))
        .join(' ')
        .toLowerCase()
        .replace(/_+/g, ' ');

    if (isMtgCard(card)) {
        const foilFinish = card.foil === true ||
            finish === 'foil' ||
            finish === 'holo' ||
            finish === 'glossy' ||
            finish === 'etched' ||
            /foil|etched/.test(text);
        // Every MTG foil printing gets the same holo shimmer as Pokémon holo
        // cards, including retro-frame, full-art and borderless foils.
        if (foilFinish) return 'holo';
        if (/gilded/.test(text)) return 'gilded';
        if (/surge/.test(text) || finish === 'surge') return 'surge';
        if (/borderless/.test(text) || card.borderless === true) return 'borderless';
        if (/showcase/.test(text)) return 'showcase';
        if (/extended[ -]?art/.test(text)) return 'extended';
        if (/retro/.test(text) || String(card.scryfallFrame || '') === '1997') return 'retro';
        const fullArt = /full[ -]?art/.test(text) || card.fullArt === true;
        if (fullArt) return 'borderless';
        return '';
    }

    if (/master[ -]?ball/.test(text)) return 'masterball';
    if (/pok[eé][ -]?ball/.test(text)) return 'pokeball';
    if (/cracked[ -]?ice/.test(text)) return 'crackedice';
    if (finish === 'cosmos' || /cosmos|galaxy|sparkl/.test(text)) return 'cosmos';
    if (finish === 'textured' || /textured|texture/.test(text)) return 'textured';
    if (finish === 'rainbow' || /rainbow/.test(text)) return 'rainbow';
    if (finish === 'gold' || /gold[ -]?(card|foil)/.test(text)) return 'gold';
    if (finish === 'etched' || /etched/.test(text)) return 'etched';
    if (finish === 'reverse') return 'reverse';
    if (finish === 'holo' || finish === 'foil') return 'holo';
    if (finish && finish !== 'normal' && finish !== 'firstedition') return 'holo';
    return '';
}

function cardHasHolo(card) {
    return Boolean(cardDetailEffect(card));
}

// --- Persistence ---
function serializableState() {
    return {
        binders: state.binders,
        currentBinderId: state.currentBinderId,
        decks: state.decks || [],
        currentDeckId: state.currentDeckId || '',
        collectionHistory: state.collectionHistory || [],
        settings: state.settings || { ...DEFAULT_SETTINGS }
    };
}

function saveState() {
    if (!stateHydrated || !window.flutterBridge) return;
    try {
        window.flutterBridge.postMessage('saveState:' + JSON.stringify(serializableState()));
        scheduleSharedSync();
    } catch (e) {
        console.error('saveState failed', e);
    }
}

function saveStateDebounced() {
    clearTimeout(saveTimer);
    saveTimer = setTimeout(saveState, 400);
}

function sharedBinderSnapshot(binder) {
    return {
        binderId: binder.id,
        name: binder.name,
        updatedAt: new Date().toISOString(),
        cards: binder.cards.map(card => {
            const imageUri = String(card.imageUri || '');
            return {
                id: String(card.id || ''),
                name: String(card.name || ''),
                set: String(card.set || ''),
                setId: String(card.setId || ''),
                game: String(card.game || 'pokemon'),
                language: normalizeLanguage(card.language),
                currentPrice: Number(card.currentPrice) || 0,
                priceEur: cardEurValue(card),
                priceCurrency: cardCurrency(card),
                rarity: String(card.rarity || ''),
                imageUri: (imageUri.startsWith('data:') || imageUri.startsWith('raritio-custom://')) ? '' : imageUri,
                finish: String(card.finish || ''),
                finishes: Array.isArray(card.finishes) ? card.finishes : [],
                variantId: String(card.variantId || ''),
                variantLabel: String(card.variantLabel || ''),
                quantity: cardQuantity(card),
                number: String(card.number || ''),
                artist: String(card.artist || ''),
                addedAt: String(card.addedAt || '')
            };
        })
    };
}

function scheduleSharedSync() {
    if (!stateHydrated || !window.flutterBridge) return;
    if (!state.binders.some(binder => binder.sharedId)) return;
    clearTimeout(sharedSyncTimer);
    sharedSyncTimer = setTimeout(syncSharedBinders, 1500);
}

function syncSharedBinders() {
    if (!stateHydrated || !window.flutterBridge) return;
    const binders = state.binders
        .filter(binder => binder.sharedId)
        .map(binder => ({
            id: binder.sharedId,
            localId: binder.id,
            name: binder.name,
            snapshot: sharedBinderSnapshot(binder),
            cardCount: binderCardCount(binder),
            totalValue: binderTotalValue(binder)
        }));
    if (binders.length === 0) return;
    try {
        window.flutterBridge.postMessage('sharedSync:' + JSON.stringify({ binders }));
    } catch (e) {
        console.error('sharedSync failed', e);
    }
}

function openShared() {
    if (!window.flutterBridge) {
        showErrorToast('Bridge nie je dostupný.');
        return;
    }
    updateNav('nav-shared');
    window.flutterBridge.postMessage('openShared:');
}

let notificationBannerTimer = null;
let notificationBannerAction = null;

function handleIncomingNotification(message, transferToken = '') {
    const banner = document.getElementById('notification-banner');
    const text = String(message || 'Máš nové upozornenie.');
    const token = String(transferToken || '').trim();
    notificationBannerAction = token ? { type: 'receive', token } : null;
    if (!banner) {
        showToast(text);
        return;
    }
    const label = banner.querySelector('.notification-banner-text');
    if (label) label.innerText = text;
    banner.style.transform = 'translateX(-50%) translateY(0)';
    clearTimeout(notificationBannerTimer);
    notificationBannerTimer = setTimeout(() => {
        banner.style.transform = 'translateX(-50%) translateY(-160%)';
        notificationBannerAction = null;
    }, 8000);
}

function openNotificationBanner() {
    const banner = document.getElementById('notification-banner');
    if (banner) banner.style.transform = 'translateX(-50%) translateY(-160%)';
    const action = notificationBannerAction;
    notificationBannerAction = null;
    if (action && action.type === 'receive' && action.token && window.flutterBridge) {
        closeAllModals();
        window.flutterBridge.postMessage('openReceiveBinder:' + JSON.stringify({ token: action.token }));
        return;
    }
    openShared();
}

let lastUnreadNotificationCount = null;
let bellRingTimer = null;

function ringNotificationBell(button, withSound) {
    if (!button) return;
    button.classList.remove('ringing');
    // Restart the one-shot animation when two notifications arrive quickly.
    void button.offsetWidth;
    button.classList.add('ringing');
    clearTimeout(bellRingTimer);
    bellRingTimer = setTimeout(() => button.classList.remove('ringing'), 1150);
    if (withSound && state.settings.appSounds !== false && window.flutterBridge) {
        try { window.flutterBridge.postMessage('notificationSound:'); } catch (_) {}
    }
}

// Called by Flutter whenever the unread notification count changes. The bell
// stays lit for as long as anything is unread and rings briefly when a new
// notification arrives while the app is open.
function setUnreadNotifications(count) {
    const badge = document.getElementById('notifications-badge');
    const button = document.getElementById('notifications-btn');
    const value = Math.max(0, Math.floor(Number(count) || 0));
    const previous = lastUnreadNotificationCount;
    lastUnreadNotificationCount = value;
    if (badge) {
        badge.textContent = value > 99 ? '99+' : String(value);
        badge.classList.toggle('hidden', value <= 0);
    }
    if (button) {
        button.classList.toggle('has-unread', value > 0);
        const label = value > 0 ? `Upozornenia (${value} neprečítané)` : 'Upozornenia';
        button.title = label;
        button.setAttribute('aria-label', label);
        const isNew = previous !== null && value > previous;
        if (value > 0 && (previous === null || isNew)) {
            ringNotificationBell(button, isNew);
        }
    }
}

function openNotifications() {
    if (!window.flutterBridge) {
        showErrorToast('Bridge nie je dostupný.');
        return;
    }
    window.flutterBridge.postMessage('openNotifications:');
}

function shareBinderFromActions() {
    const binder = state.binders.find(item => item.id === binderActionsId);
    if (!binder) return;
    if (!window.flutterBridge) {
        showErrorToast('Bridge nie je dostupný.');
        return;
    }
    const snapshot = sharedBinderSnapshot(binder);
    window.flutterBridge.postMessage('shareBinder:' + JSON.stringify({
        localId: binder.id,
        sharedId: binder.sharedId || '',
        token: binder.sharedToken || '',
        name: binder.name,
        snapshot,
        cardCount: binderCardCount(binder),
        totalValue: binderTotalValue(binder)
    }));
}

function transferBinderSnapshot(binder) {
    const cards = (binder && Array.isArray(binder.cards) ? binder.cards : []).map(card => {
        let copy;
        try {
            copy = JSON.parse(JSON.stringify(card));
        } catch (_) {
            copy = { ...card };
        }
        copy.quantity = Math.max(1, Math.floor(Number(copy.quantity) || 1));
        copy.priceHistory = [];
        if (Array.isArray(copy.variants)) {
            copy.variants = copy.variants.map(variant => ({
                ...variant,
                priceHistory: []
            }));
        }
        // Do not send local (inline or stored) custom photos through the
        // transfer table - the receiver cannot access them.
        const copyImageUri = String(copy.imageUri || '');
        if (copyImageUri.startsWith('data:') || copyImageUri.startsWith('raritio-custom://')) {
            copy.imageUri = '';
            copy.customImage = false;
        }
        if (copy.grading && typeof copy.grading === 'object') {
            const gradingCopy = { ...copy.grading };
            delete gradingCopy.photo;
            delete gradingCopy.frontPhoto;
            delete gradingCopy.backPhoto;
            delete gradingCopy.preview;
            copy.grading = gradingCopy;
        }
        return copy;
    });
    return {
        name: String(binder && binder.name || 'Balík'),
        savedAt: new Date().toISOString(),
        cards
    };
}

function sendBinderFromActions() {
    const binder = state.binders.find(item => item.id === binderActionsId);
    if (!binder) return;
    if (!window.flutterBridge) {
        showErrorToast('Bridge nie je dostupný.');
        return;
    }
    const snapshot = transferBinderSnapshot(binder);
    window.flutterBridge.postMessage('sendBinder:' + JSON.stringify({
        localId: binder.id,
        name: binder.name,
        snapshot,
        cardCount: binderCardCount(binder),
        totalValue: binderTotalValue(binder)
    }));
    closeBinderActions();
}

function binderExportFileName(name, extension) {
    const ascii = String(name || 'balik')
        .normalize('NFD')
        .replace(/[\u0300-\u036f]/g, '')
        .replace(/[^a-zA-Z0-9._-]+/g, '-')
        .replace(/^-+|-+$/g, '')
        .slice(0, 60) || 'balik';
    const now = new Date();
    const date = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}-${String(now.getDate()).padStart(2, '0')}`;
    return `raritio-${ascii}-${date}.${extension}`;
}

function binderExportCardRows(binder) {
    if (!binder || !Array.isArray(binder.cards)) return [];
    // Exports always follow the same order as the binder grid in the app.
    const ordered = sortedBinderCards(binder.cards, binder.sortMode || 'custom');
    return ordered.map((card, index) => {
        const rawUnit = cardEurValue(card);
        const unitPrice = rawUnit > 0 ? rawUnit : 0;
        const quantity = cardQuantity(card);
        const grade = gradingGrade(card);
        return {
            order: index + 1,
            card,
            name: String(card.name || ''),
            game: gameLabel(card.game),
            gameKey: gameClass(card.game),
            set: String(card.set || ''),
            setId: String(card.setId || ''),
            number: String(card.number || ''),
            language: languageLabel(card.language),
            languageCode: normalizeLanguage(card.language),
            rarity: String(card.rarity || ''),
            finish: cardVariantLabel(card) || finishLabel(card) || 'Normal',
            quantity,
            unitPriceEur: unitPrice,
            totalPriceEur: unitPrice * quantity,
            priceSource: unitPrice > 0 ? priceSourceLabel(card) : '',
            grading: grade > 0 ? `G ${formatGrade(grade)}` : ''
        };
    });
}

function csvCell(value) {
    const text = String(value ?? '').replace(/\r?\n/g, ' ').trim();
    return /[";\r\n]/.test(text) ? `"${text.replace(/"/g, '""')}"` : text;
}

function csvDecimal(value) {
    const number = Number(value) || 0;
    return number.toFixed(2).replace('.', ',');
}

function buildBinderCsv(binder) {
    const rows = binderExportCardRows(binder);
    const header = [
        'Poradie', 'Karta', 'Hra', 'Edícia', 'Kód edície', 'Číslo', 'Jazyk', 'Rarita',
        'Prevedenie', 'Kusy', 'Cena za kus (EUR)', 'Celková cena (EUR)', 'Zdroj ceny', 'Grading'
    ];
    const lines = [header.map(csvCell).join(';')];
    rows.forEach(row => {
        lines.push([
            row.order, row.name, row.game, row.set, row.setId, row.number, row.language,
            row.rarity, row.finish, row.quantity, csvDecimal(row.unitPriceEur),
            csvDecimal(row.totalPriceEur), row.priceSource, row.grading
        ].map(csvCell).join(';'));
    });
    // UTF-8 BOM + CRLF so Slovak diacritics open correctly in Excel.
    return '\uFEFF' + lines.join('\r\n') + '\r\n';
}

function pdfImageUrl(uri) {
    const value = String(uri || '').trim();
    if (!value || value.startsWith('data:')) return '';
    if (!/^https?:\/\//i.test(value)) return '';
    let thumb = thumbnailImageUrl(value);
    // TCGdex serves the same low thumbnail as JPEG, which the PDF embeds directly.
    if (/assets\.tcgdex\.net/i.test(thumb)) {
        if (/\/(low|high)\.(webp|png|jpg)(\?.*)?$/i.test(thumb)) {
            thumb = thumb.replace(/\/(low|high)\.(webp|png|jpg)(\?.*)?$/i, '/low.jpg$3');
        } else {
            thumb = `${thumb.replace(/\/+$/, '')}/low.jpg`;
        }
    }
    return thumb;
}

function buildBinderPdfPayload(binder) {
    const rows = binderExportCardRows(binder);
    const cards = rows.map(row => {
        const uri = String(row.card.imageUri || '').trim();
        const isData = /^data:image\//i.test(uri);
        return {
            order: row.order,
            name: row.name,
            game: row.game,
            set: row.set,
            number: row.number,
            language: row.language,
            rarity: row.rarity,
            finish: row.finish,
            quantity: row.quantity,
            unitPriceEur: row.unitPriceEur,
            totalPriceEur: row.totalPriceEur,
            priceSource: row.priceSource,
            imageUrl: isData ? '' : pdfImageUrl(uri),
            imageData: isData ? uri : ''
        };
    });
    return {
        name: String(binder.name || 'Balík'),
        fileName: binderExportFileName(binder.name, 'pdf'),
        exportedAt: new Date().toISOString(),
        currency: 'EUR',
        cardCount: rows.reduce((sum, row) => sum + row.quantity, 0),
        entryCount: rows.length,
        totalValueEur: rows.reduce((sum, row) => sum + row.totalPriceEur, 0),
        cards
    };
}

function setBinderExportBusy(busy) {
    binderExportBusy = !!busy;
    document.querySelectorAll('[data-binder-export]').forEach(button => {
        button.disabled = binderExportBusy;
        button.style.opacity = binderExportBusy ? '0.55' : '';
    });
}

function showBinderExportStatus(text, { error = false, autoHide = false } = {}) {
    const node = document.getElementById('binder-export-status');
    if (!node) return;
    if (binderExportStatusTimer) {
        clearTimeout(binderExportStatusTimer);
        binderExportStatusTimer = null;
    }
    const message = String(text || '').trim();
    node.textContent = message;
    node.classList.toggle('hidden', !message);
    node.classList.toggle('error', !!error);
    if (message && autoHide) {
        binderExportStatusTimer = setTimeout(() => {
            binderExportStatusTimer = null;
            node.classList.add('hidden');
        }, 5000);
    }
}

function beginBinderExport() {
    if (!window.flutterBridge) {
        showErrorToast('Bridge nie je dostupný.');
        return null;
    }
    const binder = state.binders.find(item => item.id === binderActionsId);
    if (!binder) return null;
    if (!Array.isArray(binder.cards) || binder.cards.length === 0) {
        showErrorToast('Balík je prázdny.');
        return null;
    }
    return binder;
}

function exportBinderCsv() {
    if (binderExportBusy) {
        showToast('Export už prebieha...');
        return;
    }
    const binder = beginBinderExport();
    if (!binder) return;
    setBinderExportBusy(true);
    showBinderExportStatus('Pripravujem CSV...');
    try {
        const csv = buildBinderCsv(binder);
        window.flutterBridge.postMessage('exportBinderCsv:' + JSON.stringify({
            name: binder.name,
            fileName: binderExportFileName(binder.name, 'csv'),
            csv
        }));
    } catch (e) {
        setBinderExportBusy(false);
        showBinderExportStatus('CSV sa nepodarilo pripraviť.', { error: true });
        showErrorToast('CSV sa nepodarilo pripraviť.');
    }
}

function exportBinderPdf() {
    if (binderExportBusy) {
        showToast('Export už prebieha...');
        return;
    }
    const binder = beginBinderExport();
    if (!binder) return;
    setBinderExportBusy(true);
    showBinderExportStatus('Pripravujem PDF… 0 %');
    try {
        const payload = buildBinderPdfPayload(binder);
        window.flutterBridge.postMessage('exportBinderPdf:' + JSON.stringify(payload));
    } catch (e) {
        setBinderExportBusy(false);
        showBinderExportStatus('PDF sa nepodarilo pripraviť.', { error: true });
        showErrorToast('PDF sa nepodarilo pripraviť.');
    }
}

function updateBinderExportProgress(message) {
    if (!binderExportBusy) return;
    showBinderExportStatus(String(message || 'Pripravujem PDF…'));
}

function binderExportFinished(ok, message) {
    setBinderExportBusy(false);
    const text = String(message || (ok ? 'Export je pripravený.' : 'Export sa nepodaril.'));
    showBinderExportStatus(text, { error: !ok, autoHide: ok });
    if (ok) showToast(text);
    else showErrorToast(text);
}

function openReceiveBinder() {
    if (!window.flutterBridge) {
        showErrorToast('Bridge nie je dostupný.');
        return;
    }
    closeBinderPicker();
    window.flutterBridge.postMessage('openReceiveBinder:' + JSON.stringify({}));
}

function receiveTransferredBinder(payload) {
    try {
        if (!payload || typeof payload !== 'object') return '';
        const data = typeof payload === 'string' ? JSON.parse(payload) : payload;
        const snapshot = data && data.snapshot && typeof data.snapshot === 'object'
            ? data.snapshot
            : (data && typeof data === 'object' ? data : {});
        const rawCards = Array.isArray(snapshot.cards) ? snapshot.cards : [];
        const now = new Date().toISOString();
        const cards = rawCards
            .filter(card => card && typeof card === 'object' && card.id)
            .map((card, index) => {
                const normalized = normalizeCard({
                    ...card,
                    game: card.game || snapshot.game || 'pokemon',
                    quantity: Math.max(1, Math.floor(Number(card.quantity) || 1)),
                    priceHistory: [],
                    variants: Array.isArray(card.variants)
                        ? card.variants.map(variant => ({ ...variant, priceHistory: [] }))
                        : [],
                    addedAt: card.addedAt || now
                });
                normalized.priceHistory = [];
                normalized.addedAt = normalized.addedAt || now;
                normalized.lastUpdated = normalized.lastUpdated || now;
                return normalized;
            });
        const baseName = String(data.name || snapshot.name || 'Prijatý balík').trim() || 'Prijatý balík';
        const names = new Set((state.binders || []).map(binder => String(binder.name || '').toLowerCase()));
        let name = baseName;
        let suffix = 2;
        while (names.has(name.toLowerCase())) {
            name = `${baseName} (${suffix})`;
            suffix += 1;
        }
        const binder = {
            id: 'binder_' + Date.now() + '_recv',
            name,
            cards,
            priceHistory: [],
            sortMode: 'custom'
        };
        if (!Array.isArray(state.binders)) state.binders = [];
        state.binders.push(binder);
        state.currentBinderId = binder.id;
        libraryView = 'collection';
        reorderMode = false;
        closeAllModals();
        try {
            if (typeof updateCollectionViewTabs === 'function') updateCollectionViewTabs();
        } catch (_) {}
        saveState();
        renderBinderSelector();
        renderBinder();
        updateNav('nav-binder');
        try { window.scrollTo(0, 0); } catch (_) {}
        showToast(`Balík ${name} pridaný medzi tvoje balíky.`);
        return binder.id;
    } catch (e) {
        console.error('receiveTransferredBinder failed', e);
        return '';
    }
}

function handleShareBinderResult(result) {
    if (!result || !result.localId) return;
    const binder = state.binders.find(item => item.id === result.localId);
    if (!binder) return;
    binder.sharedId = String(result.id || '');
    binder.sharedToken = String(result.token || '');
    saveState();
    renderBinderSelector();
    renderBinder();
    requestBinderLikes(true);
    if (document.getElementById('binder-modal').classList.contains('active')) {
        renderBinderPicker();
    }
    showToast('Balík je zdieľaný.');
}

function handleSharedStopped(sharedId) {
    if (!sharedId) return;
    let changed = false;
    state.binders.forEach(binder => {
        if (binder.sharedId === sharedId) {
            binder.sharedId = '';
            binder.sharedToken = '';
            changed = true;
        }
    });
    if (!changed) return;
    delete state.binderLikes[sharedId];
    delete lastBinderLikesAt[sharedId];
    saveState();
    renderBinderSelector();
    renderBinder();
    if (document.getElementById('binder-modal').classList.contains('active')) {
        renderBinderPicker();
    }
}

function handleSharedError(message) {
    showErrorToast(String(message || 'Zdieľanie zlyhalo.'));
}

function requestBinderLikes(force = false) {
    const binder = getCurrentBinder();
    if (!binder || !binder.sharedId || !window.flutterBridge) return;
    const now = Date.now();
    if (!force && now - (lastBinderLikesAt[binder.sharedId] || 0) < 15000) return;
    lastBinderLikesAt[binder.sharedId] = now;
    try {
        window.flutterBridge.postMessage('sharedLikes:' + JSON.stringify({
            id: binder.sharedId
        }));
    } catch (_) {}
}

function handleBinderLikes(sharedId, likes) {
    if (!sharedId) return;
    const normalized = likes && typeof likes === 'object' ? likes : {};
    const signature = JSON.stringify(normalized);
    if (lastBinderLikesSignature[sharedId] === signature) return;
    lastBinderLikesSignature[sharedId] = signature;
    state.binderLikes[sharedId] = normalized;
    const binder = getCurrentBinder();
    if (binder && binder.sharedId === sharedId) renderBinder();
}

function refreshSharedBinderSummaries() {
    if (!window.flutterBridge) return;
    try {
        window.flutterBridge.postMessage('refreshSharedBinders:');
    } catch (_) {}
}

function scheduleSharedBinderSummariesRefresh(delay = 240) {
    if (sharedSummariesRefreshTimer) clearTimeout(sharedSummariesRefreshTimer);
    sharedSummariesRefreshTimer = setTimeout(() => {
        sharedSummariesRefreshTimer = null;
        refreshSharedBinderSummaries();
    }, delay);
}

function handleSharedBinderSummaries(list) {
    state.sharedBinders = Array.isArray(list) ? list : [];
    const modal = document.getElementById('binder-modal');
    if (modal && modal.classList.contains('active')) {
        renderSharedBinderPicker();
    } else {
        schedulePickerWarmup(120);
    }
}

function openSharedBinderFromPicker(sharedId) {
    if (!window.flutterBridge) {
        showErrorToast('Bridge nie je dostupný.');
        return;
    }
    closeBinderPicker();
    window.flutterBridge.postMessage('openSharedBinder:' + JSON.stringify({
        id: String(sharedId || '')
    }));
}

// Pause game-effect animations while the WebView is hidden/backgrounded.
document.addEventListener('visibilitychange', () => {
    document.body.classList.toggle('app-hidden', document.hidden === true);
});

function setBinderLoading(visible) {
    const loading = document.getElementById('binder-loading');
    if (loading) loading.classList.toggle('hidden', !visible);
}

let splashBinderReadyPosted = false;

function signalSplashBinderReady() {
    if (splashBinderReadyPosted) return;
    splashBinderReadyPosted = true;
    if (!window.flutterBridge) return;
    try { window.flutterBridge.postMessage('binderReady:'); } catch (_) {}
}

// Called by Flutter while the splash is still covering the WebView. It loads
// the thumbnails of the currently visible binder cards first, then releases
// the splash, so the opening binder screen does not fill in image by image.
function prepareSplashContent() {
    splashBinderReadyPosted = false;
    if (!stateHydrated || onboardingActive || libraryView === 'decks') {
        setTimeout(signalSplashBinderReady, 30);
        return;
    }
    const images = Array.from(document.querySelectorAll('#card-grid img.lazy-card-img'));
    if (images.length === 0) {
        setTimeout(signalSplashBinderReady, 30);
        return;
    }
    const viewportHeight = window.innerHeight || 800;
    const pending = new Set(images.filter(img => {
        const rect = img.getBoundingClientRect();
        return rect.top < viewportHeight + 480 && rect.bottom > -140;
    }));
    if (pending.size === 0) {
        setTimeout(signalSplashBinderReady, 30);
        return;
    }
    const finished = img => {
        if (!pending.delete(img)) return;
        if (pending.size === 0) {
            clearTimeout(splashImageTimeout);
            signalSplashBinderReady();
        }
    };
    // The splash is held until the visible cards are loaded, but never
    // longer than this. Slower connections get more time so cards do not
    // pop in one by one after the splash is gone.
    const splashImageTimeout = setTimeout(signalSplashBinderReady, 8000);
    pending.forEach(img => {
        // The IntersectionObserver may already have started this image before
        // the splash preload runs. loadLazyCardImage() removes data-src, so an
        // in-flight image has data-loaded="1", no data-src and complete=false:
        // wait for its load/error event instead of counting it as finished.
        if (img.dataset.loaded === '1') {
            if (img.complete) {
                finished(img);
                return;
            }
            img.addEventListener('load', () => finished(img), { once: true });
            img.addEventListener('error', () => finished(img), { once: true });
            if (img.complete) finished(img);
            return;
        }
        if (!img.dataset.src) {
            finished(img);
            return;
        }
        img.addEventListener('load', () => finished(img), { once: true });
        img.addEventListener('error', () => finished(img), { once: true });
        loadLazyCardImage(img);
        if (img.complete) finished(img);
    });
    if (pending.size === 0) {
        clearTimeout(splashImageTimeout);
        signalSplashBinderReady();
    }
}

function updateScrollTopButton() {
    const button = document.getElementById('scroll-top-btn');
    if (!button) return;
    const threshold = Math.max(420, (window.innerHeight || 800) * 0.75);
    const show = stateHydrated &&
        libraryView !== 'decks' &&
        !document.body.classList.contains('onboarding-open') &&
        window.scrollY > threshold;
    button.classList.toggle('visible', show);
    button.setAttribute('aria-hidden', show ? 'false' : 'true');
}

function scrollToTop() {
    const reduce = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    try {
        window.scrollTo({ top: 0, behavior: reduce ? 'auto' : 'smooth' });
    } catch (_) {
        window.scrollTo(0, 0);
    }
    updateScrollTopButton();
}

// Mark active binder scrolling so expensive per-card animations pause and
// scrolling stays smooth even with many cards.
window.addEventListener('scroll', () => {
    updateScrollTopButton();
    if (!document.body.classList.contains('is-scrolling')) {
        document.body.classList.add('is-scrolling');
    }
    if (binderScrollTimer) clearTimeout(binderScrollTimer);
    binderScrollTimer = setTimeout(() => {
        document.body.classList.remove('is-scrolling');
        binderScrollTimer = null;
    }, 140);
}, { passive: true });

function normalizeCard(card) {
    const price = Number(card.currentPrice ?? card.price ?? 0);
    let finishes = Array.isArray(card.finishes)
        ? card.finishes.map(finish => normalizeFinish(finish)).filter(Boolean)
        : [];
    const variants = Array.isArray(card.variants)
        ? card.variants
            .filter(variant => variant && variant.finish)
            .map(variant => ({
                id: String(variant.id || variant.variantId || ''),
                finish: normalizeFinish(variant.finish),
                label: String(variant.label || finishLabelValue(variant.finish)),
                price: Number(variant.price) || 0,
                priceSource: String(variant.priceSource || ''),
                priceCurrency: String(variant.priceCurrency || 'EUR'),
                image: String(variant.image || ''),
                type: String(variant.type || ''),
                foil: String(variant.foil || ''),
                stamp: Array.isArray(variant.stamp) ? variant.stamp.map(String) : [],
                priceHistory: normalizeHistory(variant.priceHistory)
            }))
        : [];
    if (finishes.length === 0) {
        finishes = variants.map(variant => variant.finish).filter(Boolean);
    }
    const normalizedHistory = normalizeHistory(card.priceHistory);
    // Older versions could store a PriceCharting fallback (for example 80 EUR)
    // next to a real Cardmarket price (for example 2 EUR). Drop obvious
    // outliers so the chart does not look like a crash.
    const priceHistory = Number.isFinite(price) && price > 0
        ? normalizedHistory.filter(point =>
            point.price <= price * 20 && point.price >= price * 0.05)
        : normalizedHistory;
    let normalizedFinish = normalizeFinish(card.finish);
    const normalizedVariantId = String(card.variantId || '');
    let normalizedVariantLabel = String(card.variantLabel || '');
    const activeVariant = variants.find(variant => variant.id && variant.id === normalizedVariantId);
    if (activeVariant) {
        if (!normalizedFinish) normalizedFinish = activeVariant.finish;
        if (!normalizedVariantLabel) normalizedVariantLabel = activeVariant.label;
    }
    if (normalizedFinish && !finishes.includes(normalizedFinish)) {
        finishes.unshift(normalizedFinish);
    }
    return {
        ...card,
        id: String(card.id || ''),
        name: String(card.name || ''),
        set: String(card.set || ''),
        game: String(card.game || 'pokemon'),
        language: normalizeLanguage(card.language),
        currentPrice: Number.isFinite(price) ? price : 0,
        imageUri: String(card.imageUri || ''),
        rarity: normalizeRarity(card.rarity),
        foil: normalizedFinish
            ? normalizedFinish !== 'normal' && normalizedFinish !== 'firstEdition'
            : finishes.some(finish => finish !== 'normal' && finish !== 'firstEdition'),
        finish: normalizedFinish,
        finishes,
        variantId: normalizedVariantId,
        variantLabel: normalizedVariantLabel,
        variants,
        number: String(card.number || ''),
        artist: String(card.artist || ''),
        addedAt: String(card.addedAt || ''),
        customImage: card.customImage === true || card.customImage === 'true',
        virtual: card.virtual === true || card.virtual === 'true',
        deckRole: String(card.deckRole || ''),
        isCommander: card.isCommander === true || card.isCommander === 'true',
        lastUpdated: String(card.lastUpdated || ''),
        source: String(card.source || 'tcgdex'),
        priceSource: String(card.priceSource || card.source || ''),
        priceCurrency: String(card.priceCurrency || 'USD'),
        priceChartingUrl: safeExternalUrl(card.priceChartingUrl),
        priceChartingUpdated: String(card.priceChartingUpdated || ''),
        priceChartingFull: card.priceChartingFull === true,
        priceChartingError: card.priceChartingError === true,
        priceChartingErrorAt: Number(card.priceChartingErrorAt) || 0,
        priceChartingVariant: String(card.priceChartingVariant || ''),
        gradePrices: Array.isArray(card.gradePrices)
            ? card.gradePrices
                .filter(grade => grade && grade.label && Number.isFinite(Number(grade.price)))
                .map(grade => ({
                    label: String(grade.label),
                    price: Number(grade.price)
                }))
            : [],
        priceHistory: normalizeHistory(card.priceHistory),
        quantity: Math.max(1, Math.floor(Number(card.quantity) || 1))
    };
}

function normalizeState(raw) {
    if (!raw || typeof raw !== 'object') return createDefaultState();

    const rawBinders = Array.isArray(raw.binders) ? raw.binders : [];
    const now = Date.now();
    const binders = rawBinders.map((binder, index) => {
        const safeBinder = binder && typeof binder === 'object' ? binder : {};
        const cards = Array.isArray(safeBinder.cards) ? safeBinder.cards : [];
        const validCards = cards.filter(card => card && card.id);
        return {
            id: String(safeBinder.id || `binder_${index + 1}`),
            name: String(safeBinder.name || `Balík ${index + 1}`),
            cards: validCards.map((card, cardIndex) => {
                const normalized = normalizeCard(card);
                if (!normalized.addedAt) {
                    // Older saved cards had no timestamp. Keep their current
                    // order as the "newest last" fallback.
                    normalized.addedAt = new Date(
                        now - (validCards.length - cardIndex) * 1000
                    ).toISOString();
                }
                return normalized;
            }),
            priceHistory: normalizeHistory(safeBinder.priceHistory),
            sortMode: BINDER_SORT_MODES.includes(safeBinder.sortMode)
                ? safeBinder.sortMode
                : 'custom',
            sharedId: String(safeBinder.sharedId || ''),
            sharedToken: String(safeBinder.sharedToken || '')
        };
    });

    if (binders.length === 0) {
        binders.push({
            id: 'binder_1',
            name: DEFAULT_BINDER_NAME,
            cards: [],
            priceHistory: [],
            sortMode: 'custom'
        });
    }

    let currentBinderId = raw.currentBinderId;
    if (!binders.some(binder => binder.id === currentBinderId)) {
        currentBinderId = binders[0].id;
    }

    const normalizedDecks = typeof normalizeDecks === 'function'
        ? normalizeDecks(raw.decks, raw.currentDeckId)
        : { decks: [], currentDeckId: '' };

    return {
        binders,
        currentBinderId,
        decks: normalizedDecks.decks,
        currentDeckId: normalizedDecks.currentDeckId,
        collectionHistory: normalizeHistory(raw.collectionHistory),
        settings: normalizeSettings(raw.settings)
    };
}

function hydrateState(raw, restored = false, firstRun = false) {
    state = normalizeState(raw);
    if (firstRun) {
        state.settings.theme = 'glass';
        state.settings.onboardingCompleted = false;
    }
    if (restored) state.settings.onboardingCompleted = true;
    state.searchResults = [];
    state.sharedBinders = [];
    state.binderLikes = {};
    lastBinderLikesAt = {};
    lastBinderLikesSignature = {};
    libraryView = 'collection';
    previewCardId = null;
    cardModalReturnTo = null;
    dataBusy = false;
    stateHydrated = true;
    lastUnreadNotificationCount = null;

    // First launch follows the phone's language (sent by Flutter before
    // hydration); an unsupported phone language ends up as English.
    const language = normalizeLanguageCode(state.settings.language) || resolveDeviceLanguage();
    state.settings.language = language;
    applyAppLanguage(language);

    applySettings();
    ensureValueHistory();
    closeAllModals();
    renderBinderSelector();
    renderBinder();
    updateNav('nav-binder');

    // Persist the default state on first launch as well.
    saveState();
    applyInitialPerformanceIfNeeded();
    syncPerformanceSettingsUI();

    const repriceHolo = priceLogicNeedsRefresh();
    scheduleAutomaticPriceRefresh({ repriceHolo });
    if (restored) showToast('Dáta boli obnovené.');
    if (!restored && (firstRun || state.settings.onboardingCompleted === false)) {
        setTimeout(startOnboarding, 80);
    }
}

function requestAutomaticBackup() {
    if (autoBackupRequested) return;
    if (!stateHydrated || !window.flutterBridge) return;
    if (!securityState.hasPin || !state.settings.autoBackup) return;
    autoBackupRequested = true;
    try {
        window.flutterBridge.postMessage('autoBackup:' + JSON.stringify(serializableState()));
    } catch (_) {
        autoBackupRequested = false;
    }
}

function handleAutoBackupResult(result) {
    const data = result && typeof result === 'object' ? result : {};
    if (data.success) {
        autoBackupRequested = true;
        autoBackupFailureCount = 0;
        if (autoBackupRetryTimer) {
            clearTimeout(autoBackupRetryTimer);
            autoBackupRetryTimer = null;
        }
        return;
    }
    // Do not remember a failed day: native only writes the daily marker after
    // the backup file was saved, so a retry can still succeed.
    autoBackupRequested = false;
    if (autoBackupFailureCount < 2) {
        autoBackupFailureCount += 1;
        if (autoBackupRetryTimer) clearTimeout(autoBackupRetryTimer);
        autoBackupRetryTimer = setTimeout(() => {
            autoBackupRetryTimer = null;
            requestAutomaticBackup();
        }, 60000);
    }
}

function requestSecurityState() {
    if (window.flutterBridge) {
        try { window.flutterBridge.postMessage('requestSecurityState:'); } catch (_) {}
    }
}

function startPinSetup(enableAppLock = false) {
    if (!window.flutterBridge) {
        showErrorToast('Bridge nie je dostupný.');
        return;
    }
    window.flutterBridge.postMessage('setupPin:' + JSON.stringify({
        enableAppLock: !!enableAppLock
    }));
}

function handleSecurityState(data) {
    const next = data && typeof data === 'object' ? data : {};
    const previous = securityState;
    securityState = {
        hasPin: !!next.hasPin,
        appLockEnabled: !!next.appLockEnabled,
        backupKeyReady: !!next.backupKeyReady
    };
    securityStateReceived = true;

    if (!securityState.hasPin && stateHydrated && state.settings.autoBackup) {
        const wasCompleted = state.settings.onboardingCompleted !== false;
        state.settings.autoBackup = false;
        pendingAutoBackupEnable = false;
        saveState();
        if (wasCompleted && !onboardingActive) {
            showToast('Automatické zálohy sú pozastavené. Nastav PIN v Nastaveniach.');
        }
    }
    if (!securityState.appLockEnabled) {
        pendingAppLockEnable = false;
    }

    syncSettingsUI();
    if (onboardingActive && onboardingStep === 5) renderOnboarding();

    if (securityState.hasPin && state.settings.autoBackup) {
        requestAutomaticBackup();
    }
    if (pendingBackupAfterPin && securityState.hasPin) {
        pendingBackupAfterPin = false;
        backupData();
    }
    if (!securityState.hasPin && previous.hasPin && state.settings.autoBackup) {
        requestSecurityState();
    }
}

function syncSecurityUI() {
    const pinStatus = document.getElementById('security-pin-status');
    if (pinStatus) {
        pinStatus.innerText = securityState.hasPin
            ? (securityState.appLockEnabled
                ? 'PIN je nastavený. Ochrana aplikácie je zapnutá.'
                : 'PIN je nastavený.')
            : 'PIN nie je nastavený. Bez PINu sa automatické zálohy nespustia.';
    }
    const setupBtn = document.getElementById('btn-setup-pin');
    if (setupBtn) setupBtn.classList.toggle('hidden', securityState.hasPin);
    const changeBtn = document.getElementById('btn-change-pin');
    if (changeBtn) changeBtn.classList.toggle('hidden', !securityState.hasPin);
    const lock = document.getElementById('app-lock-switch');
    if (lock) lock.checked = securityState.appLockEnabled;
    const warning = document.getElementById('backup-pin-warning');
    if (warning) warning.classList.toggle('hidden', securityState.hasPin);
    const auto = document.querySelector('[data-setting="autoBackup"]');
    if (auto) auto.checked = !!securityState.hasPin && !!state.settings.autoBackup;
    const note = document.getElementById('backup-pin-note');
    if (note) {
        note.innerText = securityState.hasPin
            ? 'Záloha je šifrovaná AES-256-GCM kľúčom odvodeným z tvojho PINu. Obsahuje všetky balíky, nastavenia, účet, Ximilar token a ochranu aplikácie. Obnovíš ju aj na inom zariadení po zadaní PINu.'
            : 'Záloha je šifrovaná PINom. PIN zatiaľ nie je nastavený, preto sa zálohy nedajú vytvárať ani automaticky spúšťať.';
    }
}

function handlePinSetupResult(result) {
    const data = result && typeof result === 'object' ? result : {};
    if (data.success) {
        if (onboardingActive && onboardingStep === 5) {
            state.settings.autoBackup = true;
            saveStateDebounced();
        }
        if (pendingAutoBackupEnable) {
            pendingAutoBackupEnable = false;
            state.settings.autoBackup = true;
            saveState();
            requestAutomaticBackup();
        }
        if (pendingAppLockEnable && securityState.appLockEnabled) {
            pendingAppLockEnable = false;
        }
        if (onboardingAppLockWanted && securityState.hasPin && !securityState.appLockEnabled) {
            onboardingAppLockWanted = false;
        }
        showToast('PIN je nastavený.');
        syncSettingsUI();
        if (onboardingActive && onboardingStep === 5) renderOnboarding();
        if (pendingBackupAfterPin) {
            pendingBackupAfterPin = false;
            backupData();
        }
        return;
    }
    pendingAutoBackupEnable = false;
    pendingAppLockEnable = false;
    pendingBackupAfterPin = false;
    if (data.message) showErrorToast(data.message);
    if (onboardingActive && onboardingStep === 5) onboardingAppLockWanted = false;
    syncSettingsUI();
    if (onboardingActive && onboardingStep === 5) renderOnboarding();
}

function handleAppLockResult(result) {
    const data = result && typeof result === 'object' ? result : {};
    pendingAppLockEnable = false;
    if (data.success) {
        showToast(data.enabled
            ? 'Ochrana aplikácie je zapnutá. PIN budeš potrebovať po ďalšom spustení alebo návrate do appky.'
            : 'Ochrana aplikácie je vypnutá.');
    } else if (data.message) {
        showErrorToast(data.message);
    }
    syncSettingsUI();
    if (onboardingActive && onboardingStep === 5) renderOnboarding();
}

function handleChangePinResult(result) {
    const data = result && typeof result === 'object' ? result : {};
    if (data.success) {
        showToast('PIN bol zmenený. Vytváram novú zálohu s novým PINom.');
        if (securityState.hasPin && !dataBusy) backupData();
    } else if (data.message) {
        showErrorToast(data.message);
    }
}

function toggleAppLock(checked) {
    if (!window.flutterBridge) return;
    if (!checked) {
        window.flutterBridge.postMessage('setAppLock:' + JSON.stringify({ enabled: false }));
        return;
    }
    if (!securityState.hasPin) {
        pendingAppLockEnable = true;
        startPinSetup(true);
        return;
    }
    pendingAppLockEnable = true;
    window.flutterBridge.postMessage('setAppLock:' + JSON.stringify({ enabled: true }));
}

function onboardingToggleAppLock(checked) {
    if (securityState.hasPin) {
        toggleAppLock(checked);
        return;
    }
    onboardingAppLockWanted = !!checked;
    renderOnboarding();
}

function changePin() {
    if (!window.flutterBridge || !securityState.hasPin) return;
    window.flutterBridge.postMessage('changePin:');
}

function setupBackupPin() {
    startPinSetup(false);
}

function estimatePerformanceProfile() {
    const cores = Number(navigator.hardwareConcurrency) || 0;
    const memory = Number(navigator.deviceMemory) || 0;
    if (window.RaritioPerf) {
        return window.RaritioPerf.estimatePerformanceProfile(cores, memory);
    }
    if ((memory > 0 && memory <= 3) || (cores > 0 && cores <= 4)) return 'low';
    if ((memory > 0 && memory <= 6) || (cores > 0 && cores < 8)) return 'balanced';
    return 'full';
}

function performanceTierFromInfo(info) {
    const fallbackCores = Number(navigator.hardwareConcurrency) || 0;
    if (window.RaritioPerf) {
        return window.RaritioPerf.performanceTierFromInfo(info, fallbackCores);
    }
    const totalMem = Number(info && info.totalMemBytes) || 0;
    const memGb = totalMem > 0 ? totalMem / (1024 * 1024 * 1024) : 0;
    const cores = Number(info && info.cores) || fallbackCores;
    const lowRam = !!(info && info.isLowRam);
    if (lowRam || (memGb > 0 && memGb <= 3.5) || (cores > 0 && cores <= 4 && memGb > 0 && memGb <= 4.5)) {
        return 'low';
    }
    if ((memGb > 0 && memGb < 6.5) || (cores > 0 && cores < 8)) return 'balanced';
    return 'full';
}

detectedPerformance.tier = estimatePerformanceProfile();

function currentPerformanceTier() {
    const mode = (state.settings && state.settings.performanceMode) || 'full';
    if (mode === 'low' || mode === 'balanced') return mode;
    return 'full';
}

function performanceTierLabel(tier) {
    if (tier === 'low') return 'úsporný';
    if (tier === 'balanced') return 'vyvážený';
    return 'plný';
}

function applyPerformanceProfile(mode, { markChosen = false, persist = true } = {}) {
    if (!['full', 'balanced', 'low'].includes(mode)) mode = 'full';
    state.settings.performanceMode = mode;
    if (markChosen) state.settings.performanceChosen = true;
    const profile = window.RaritioPerf
        ? window.RaritioPerf.profileForTier(mode)
        : (mode === 'full'
            ? { glowEffect: true, holoEffect: true, gameEffects: true }
            : mode === 'balanced'
                ? { glowEffect: false, holoEffect: true, gameEffects: false }
                : { glowEffect: false, holoEffect: false, gameEffects: false });
    state.settings.glowEffect = profile.glowEffect;
    state.settings.holoEffect = profile.holoEffect;
    state.settings.gameEffects = profile.gameEffects;
    applySettings();
    if (persist && stateHydrated && window.flutterBridge) saveState();
    if (stateHydrated) {
        // Keep every effect switch in Nastavenia in sync with the profile.
        // Switching back to "Plný výkon" has to light them all up again.
        syncSettingsUI();
        renderBinder(true);
        if (document.getElementById('overview-modal')?.classList.contains('active')) {
            renderOverview();
        }
        refreshOpenCardDetailIfNeeded();
    }
}

function runtimeFormat(key, ...args) {
    const i18n = window.RaritioI18n;
    if (i18n && typeof i18n.format === 'function') return i18n.format(key, args);
    return key;
}

function syncPerformanceSettingsUI() {
    const select = document.getElementById('performance-mode-select');
    const mode = (state.settings && state.settings.performanceMode) || 'full';
    if (select) select.value = ['full', 'balanced', 'low', 'custom'].includes(mode) ? mode : 'full';
    const info = document.getElementById('performance-detected');
    if (!info) return;
    const tier = detectedPerformance.tier;
    const tierLabel = runtimeFormat(performanceTierLabel(tier));
    const performancePhrase = tier === 'low' ? 'úsporný výkon' : (tier === 'balanced' ? 'vyvážený výkon' : 'plný výkon');
    const detailParts = [runtimeFormat(performancePhrase)];
    if (detectedPerformance.totalMemGb > 0) {
        detailParts.push(detectedPerformance.totalMemGb.toLocaleString('sk-SK', { maximumFractionDigits: 1 }) + ' GB RAM');
    }
    if (detectedPerformance.cores > 0) {
        detailParts.push(runtimeFormat('{0} jadier', detectedPerformance.cores));
    }
    info.innerText = runtimeFormat('Zistené zariadenie: {0}. Odporúčaný profil: {1}.', detailParts.join(' • '), tierLabel);
}

function setPerformanceMode(mode) {
    if (!['full', 'balanced', 'low'].includes(mode)) return;
    applyPerformanceProfile(mode, { markChosen: true, persist: true });
    syncSettingsUI();
}

function applyInitialPerformanceIfNeeded() {
    if (!stateHydrated || onboardingActive || !performanceInfoResolved) return;
    if (state.settings.performanceChosen) return;
    if (state.settings.onboardingCompleted === false) return;
    applyPerformanceProfile(detectedPerformance.tier, { markChosen: true, persist: true });
    syncPerformanceSettingsUI();
}

function requestDevicePerformance() {
    if (window.flutterBridge) {
        try { window.flutterBridge.postMessage('getDevicePerformance:'); } catch (_) {}
        if (performanceDetectTimer) clearTimeout(performanceDetectTimer);
        performanceDetectTimer = setTimeout(() => {
            performanceDetectTimer = null;
            if (!performanceInfoResolved) {
                performanceInfoResolved = true;
                applyInitialPerformanceIfNeeded();
            }
        }, 1500);
    } else {
        performanceInfoResolved = true;
        applyInitialPerformanceIfNeeded();
    }
}

function setDevicePerformance(info) {
    if (performanceDetectTimer) {
        clearTimeout(performanceDetectTimer);
        performanceDetectTimer = null;
    }
    performanceInfoResolved = true;
    const data = info && typeof info === 'object' ? info : {};
    const totalMemBytes = Number(data.totalMemBytes) || 0;
    const cores = Number(data.cores) || Number(navigator.hardwareConcurrency) || 0;
    const lowRam = data.isLowRam === true || data.isLowRam === 'true';
    const tier = performanceTierFromInfo({
        totalMemBytes,
        cores,
        isLowRam: lowRam
    });
    detectedPerformance = {
        tier,
        totalMemGb: totalMemBytes > 0 ? totalMemBytes / (1024 * 1024 * 1024) : 0,
        cores,
        lowRam,
        sdkInt: Number(data.sdkInt) || 0,
        source: 'native'
    };
    if (onboardingActive && !onboardingPerformanceTouched) {
        onboardingPerformanceMode = tier;
        if (onboardingStep === 4) renderOnboarding();
    }
    syncPerformanceSettingsUI();
    applyInitialPerformanceIfNeeded();
}

function applySettings() {
    const settings = state.settings || DEFAULT_SETTINGS;
    const gameEffects = settings.gameEffects !== false;
    document.body.classList.toggle('hide-rarity', !settings.rarityFrames);
    document.body.classList.toggle('hide-game-badges', !settings.gameBadges);
    document.body.classList.toggle('hide-foil-badges', !settings.foilBadges);
    document.body.classList.toggle('hide-glow', !settings.glowEffect);
    document.body.classList.toggle('hide-holo', !settings.holoEffect);
    document.body.classList.toggle('game-effects', gameEffects);
    document.body.classList.toggle('hide-game-effects', !gameEffects);
    const perfTier = currentPerformanceTier();
    document.body.classList.toggle('perf-balanced', perfTier === 'balanced');
    document.body.classList.toggle('perf-low', perfTier === 'low');
    if (window.flutterBridge) {
        try {
            window.flutterBridge.postMessage('setGameEffects:' + JSON.stringify({
                enabled: gameEffects,
                sounds: settings.appSounds !== false,
                glowEffect: settings.glowEffect !== false,
                glowThreshold: Number(settings.glowThreshold) || 20
            }));
        } catch (_) {}
    }
    applyTheme(settings.theme || 'classic');
}

function syncAppMusic() {
    // Never start WebView audio from the pre-hydration default state: Flutter
    // arms the native gapless engine after hydrateState() with the real theme.
    if (!stateHydrated) return;
    const settings = state.settings || DEFAULT_SETTINGS;
    if (!window.RaritioMusic) return;
    window.RaritioMusic.configure({
        enabled: settings.musicEnabled !== false,
        volume: Math.min(1, Math.max(0, Number(settings.musicVolume ?? 0.20))),
        theme: settings.theme || 'classic'
    });
}

function applyTheme(theme) {
    const value = THEMES.some(item => item.id === theme) ? theme : 'classic';
    document.body.dataset.theme = value;
    renderThemePicker();
    syncAppMusic();
    if (window.flutterBridge) {
        try {
            window.flutterBridge.postMessage('setAppTheme:' + JSON.stringify({ theme: value }));
            window.flutterBridge.postMessage('trackTheme:' + JSON.stringify({ theme: value }));
        } catch (_) {}
    }
}

function setTheme(theme) {
    if (!THEMES.some(item => item.id === theme)) return;
    state.settings.theme = theme;
    saveState();
    applyTheme(theme);
}

function renderThemePicker() {
    const container = document.getElementById('theme-picker');
    if (!container) return;
    const selected = state.settings.theme || 'classic';
    container.innerHTML = THEMES.map(theme => `
        <button type="button" class="theme-option ${theme.id === selected ? 'active' : ''}"
                onclick="setTheme('${theme.id}')" aria-pressed="${theme.id === selected}">
            <span class="theme-option-preview" style="background:linear-gradient(135deg,${theme.colors[0]},${theme.colors[1]} 55%,${theme.colors[2]})"></span>
            <span class="theme-option-copy">
                <strong>${theme.label}</strong>
                <small>${theme.hint}</small>
            </span>
        </button>
    `).join('');
}

// --- Rendering ---
function cardTileHtml(card, options = {}) {
    const price = Number(card.currentPrice) || 0;
    const color = rarityColor(card.rarity);
    const rarity = rarityKey(card.rarity);
    const finishKey = primaryFinish(card);
    const finish = finishLabel(card);
    const glow = state.settings.glowEffect && isHighValue(card);
    const game = gameLabel(card.game);
    const gameClassValue = gameClass(card.game);
    const reorder = options.reorder === true;
    const index = Number(options.index) || 0;
    const total = Number(options.total) || 0;
    const cardId = escapeHtml(card.id);
    const entryKeyRaw = cardEntryKey(card);
    const entryKey = escapeHtml(entryKeyRaw);
    const quantity = cardQuantity(card);
    const selectedInMode = cardSelectionMode && selectedCardKeys.has(entryKeyRaw);
    const binder = getCurrentBinder();
    const binderLike = binder && binder.sharedId
        ? (state.binderLikes[binder.sharedId] || {})[card.id]
        : null;
    const gradingValue = gradingGrade(card);
    const gradingBusy = card.grading && card.grading.status === 'processing';
    const gradingPrice = gradingValue > 0 ? gradingPriceForCard(card) : null;
    const rawPriceText = formatCardTilePrice(card, price);
    const rawPriceExact = formatCardPrice(card, price);
    const rawPriceClass = rawPriceText.length > 14
        ? ' price-xlong'
        : rawPriceText.length > 11 ? ' price-long' : '';
    const gradingPriceText = gradingPrice ? `G ${formatEurCompact(gradingPrice.value)}` : '';
    const gradingPriceExact = gradingPrice
        ? `Overený grading G ${formatGrade(gradingValue)}: ${formatEur(gradingPrice.value)}`
        : '';

    return `
        <div class="card-item rarity-${rarity} ${glow ? 'glow' : ''} game-${gameClassValue} ${card.virtual ? 'is-virtual' : ''} ${reorder ? 'reorder-mode' : ''} ${selectedInMode ? 'selected' : ''}"
             data-card-id="${cardId}"
             data-card-key="${entryKey}"
             style="--rarity-color:${color}"
             title="${escapeHtml(card.rarity || '')}">
            <span class="card-select-check" aria-hidden="true">✓</span>
            <div class="card-badges">
                <div class="card-badges-left">
                    ${state.settings.gameBadges ? `<span class="badge-game ${gameClassValue}"><span class="badge-game-icon" aria-hidden="true">${gameBadgeIconSvg(gameClassValue)}</span>${game}</span>` : ''}
                    ${quantity > 1 ? `<span class="badge-quantity" title="Počet kusov" style="background:rgba(0,0,0,0.78);color:#fff;border:1px solid rgba(255,255,255,0.35);border-radius:999px;padding:2px 7px;font-size:11px;font-weight:800;line-height:1.2;">×${quantity}</span>` : ''}
                    ${card.customImage ? '<span class="badge-custom">Custom</span>' : ''}
                    ${card.virtual ? '<span class="badge-virtual" title="Virtuálna karta – fyzicky ju nevlastníš">Virtuálna</span>' : ''}
                    ${card.deckRole ? `<span class="badge-deck-role" title="Rola v decku">${escapeHtml(deckRoleLabel(card.deckRole))}</span>` : ''}
                    ${card.isCommander ? '<span class="badge-commander" title="Commander decku">Commander</span>' : ''}
                    ${gradingValue > 0 ? `<span class="badge-graded" title="Ohodnotená karta">G ${formatGrade(gradingValue)}</span>` : (gradingBusy ? '<span class="badge-graded processing" title="Hodnotenie prebieha">G…</span>' : '')}
                </div>
                ${state.settings.foilBadges && finish ? `<span class="badge-foil finish-${finishClass(finishKey)}"><span class="badge-spark">✦</span>${escapeHtml(finish)}</span>` : ''}
            </div>
            <button type="button" class="card-trash-btn"
                    title="Odobrať karty" aria-label="Odobrať karty"
                    onclick="event.stopPropagation(); openRemoveDialog(${jsString(card.id)}, ${jsString(cardEntryKey(card))})"
                    ontouchstart="event.stopPropagation()">
                <svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                    <path d="M3 6h18"/><path d="M8 6V4h8v2"/><path d="M19 6l-1 14H6L5 6"/><path d="M10 11v6M14 11v6"/>
                </svg>
            </button>
            <div class="card-image-wrap">
                <img class="card-thumb lazy-card-img" loading="lazy" decoding="async" referrerpolicy="no-referrer"
                     src="${FALLBACK_IMAGE}"
                     data-src="${thumbnailImageSource(card.imageUri)}"
                     data-detail-src="${imageSource(card.imageUri)}"
                     alt="${escapeHtml(card.name || '')}"
                     onerror="handleCardImageError(this)">
                ${binderLike && Number(binderLike.count) > 0 ? `
                    <div class="card-like-badge" title="Lajky od kamošov">
                        <span>♥</span>${Number(binderLike.count) || 0}
                    </div>
                ` : ''}
            </div>
            <div class="card-info">
                <div class="card-name">${escapeHtml(card.name)}</div>
                <div class="card-set">${escapeHtml(card.set)}</div>
                <div class="card-price-area">
                    <div class="card-footer">
                        <div class="card-price${rawPriceClass}" data-price-for="${cardId}" title="${escapeHtml(rawPriceExact)}">${escapeHtml(rawPriceText)}</div>
                        <span class="card-flag" title="${escapeHtml(languageLabel(card.language))}">${languageFlag(card.language)}</span>
                    </div>
                    ${gradingPrice ? `<div class="card-grading-row"><span class="card-grading-price" title="${escapeHtml(gradingPriceExact)}">${escapeHtml(gradingPriceText)}</span></div>` : ''}
                </div>
            </div>
            ${reorder ? `
                <div class="card-reorder">
                    <button onclick="event.stopPropagation();moveCardInBinder(${jsString(card.id)}, -1)"
                            ${index <= 0 ? 'disabled' : ''}
                            title="Posunúť vyššie" aria-label="Posunúť vyššie">↑</button>
                    <button onclick="event.stopPropagation();moveCardInBinder(${jsString(card.id)}, 1)"
                            ${index >= total - 1 ? 'disabled' : ''}
                            title="Posunúť nižšie" aria-label="Posunúť nižšie">↓</button>
                </div>
            ` : ''}
        </div>
    `;
}

function updateBinderTotal() {
    if (libraryView === 'decks' && typeof updateDeckTotal === 'function') {
        updateDeckTotal();
        return;
    }
    const binder = getCurrentBinder();
    const total = binder ? binderTotalValue(binder) : 0;
    const totalElement = document.getElementById('total-value');
    if (totalElement) totalElement.innerText = formatEur(total);
}

function indexCardNodes() {
    cardNodes = new Map();
    const grid = document.getElementById('card-grid');
    if (!grid) return;
    grid.querySelectorAll('.card-item').forEach(node => {
        const key = node.dataset.cardKey || node.dataset.cardId;
        if (!key) return;
        if (!cardNodes.has(key)) cardNodes.set(key, []);
        cardNodes.get(key).push(node);
    });
}

function raritySortRank(rarity) {
    const value = String(rarity || '').toLowerCase();
    if (/secret|rainbow|hyper/.test(value)) return 100;
    if (/special illustration|illustration rare|alt art/.test(value)) return 90;
    if (/ultra|gold|vmax|vstar|ex\b|gx\b/.test(value)) return 80;
    if (/holo|foil/.test(value)) return 70;
    if (/promo/.test(value)) return 60;
    if (/rare/.test(value)) return 50;
    if (/uncommon/.test(value)) return 40;
    if (/common/.test(value)) return 30;
    return 10;
}

function compareCardNames(a, b) {
    return String(a.name || '').localeCompare(String(b.name || ''), 'sk', {
        sensitivity: 'base',
        numeric: true
    });
}

function cardAddedTime(card) {
    const value = Date.parse(card.addedAt || '');
    return Number.isFinite(value) ? value : 0;
}

function gradingGrade(card) {
    const value = Number(card && card.grading && card.grading.grade);
    return Number.isFinite(value) && value > 0 ? value : 0;
}

function formatGrade(value) {
    const grade = Number(value);
    if (!Number.isFinite(grade) || grade <= 0) return '—';
    return grade.toFixed(1).replace('.', ',');
}

function parseGradingLabel(label) {
    const text = String(label || '').trim();
    if (!text || /ungraded/i.test(text)) return null;
    const match = text.match(/(?:PSA|BGS|CGC|SGC|TAG|ACE)?\s*(10(?:\.0)?|[1-9](?:\.[0-9])?)/i);
    if (!match) return null;
    const score = Number(match[1]);
    if (!Number.isFinite(score) || score <= 0) return null;
    const company = (text.match(/\b(PSA|BGS|CGC|SGC|TAG|ACE)\b/i) || [])[1];
    return {
        score,
        company: company ? company.toUpperCase() : 'OTHER'
    };
}

/** Price from the PriceCharting grade closest to the AI result. */
function gradingPriceForCard(card) {
    const target = gradingGrade(card);
    if (target <= 0) return null;
    const grades = Array.isArray(card && card.gradePrices) ? card.gradePrices : [];
    let candidates = [];
    for (const grade of grades) {
        const parsed = parseGradingLabel(grade && grade.label);
        const value = toEur(grade && grade.price, 'USD');
        if (!parsed || !Number.isFinite(value) || value <= 0) continue;
        candidates.push({
            ...parsed,
            value,
            label: String(grade.label || '')
        });
    }
    if (candidates.length === 0) {
        let legacy = null;
        for (const grade of grades) {
            const value = toEur(grade && grade.price, 'USD');
            if (!Number.isFinite(value) || value <= 0) continue;
            if (!legacy || value > legacy.value) {
                legacy = { value, label: String(grade.label || 'grade'), score: 0 };
            }
        }
        return legacy;
    }

    const companyRank = item => {
        switch (item.company) {
            case 'PSA': return 0;
            case 'BGS': return 1;
            case 'CGC': return 2;
            case 'SGC': return 3;
            case 'TAG': return 4;
            case 'ACE': return 5;
            default: return 9;
        }
    };

    // PriceCharting uses "Grade 7/8/9/9.5" for the common grades and brands
    // only the high end (PSA 10, BGS 10...). Do not discard those generic
    // grades when PSA rows exist, or every card ends up using the PSA 10 price.
    const below = candidates
        .filter(item => item.score <= target + 0.001)
        .sort((a, b) =>
            b.score - a.score ||
            companyRank(a) - companyRank(b) ||
            a.value - b.value
        );
    if (below.length > 0) return below[0];

    const above = candidates
        .filter(item => item.score > target)
        .sort((a, b) =>
            a.score - b.score ||
            companyRank(a) - companyRank(b) ||
            a.value - b.value
        );
    if (above.length > 0 && above[0].score - target <= 1.5) return above[0];

    // Last resort: nearest available grade price. Keeps a graded card from
    // losing its price when PriceCharting has an unusual grade table.
    const nearest = candidates
        .slice()
        .sort((a, b) =>
            Math.abs(a.score - target) - Math.abs(b.score - target) ||
            companyRank(a) - companyRank(b) ||
            a.value - b.value
        );
    return nearest[0] || null;
}

function sortedBinderCards(cards, mode) {
    const indexed = cards.map((card, index) => ({ card, index }));
    if (mode === 'custom' || !BINDER_SORT_MODES.includes(mode)) {
        return indexed.map(item => item.card);
    }

    indexed.sort((a, b) => {
        const cardA = a.card;
        const cardB = b.card;
        let result = 0;

        if (mode === 'name') {
            result = compareCardNames(cardA, cardB);
        } else if (mode === 'rarity') {
            result = raritySortRank(cardB.rarity) - raritySortRank(cardA.rarity) ||
                compareCardNames(cardA, cardB);
        } else if (mode === 'price_desc') {
            result = cardEurValue(cardB) - cardEurValue(cardA);
        } else if (mode === 'price_asc') {
            result = cardEurValue(cardA) - cardEurValue(cardB);
        } else if (mode === 'recent') {
            result = cardAddedTime(cardB) - cardAddedTime(cardA) || b.index - a.index;
        } else if (mode === 'set') {
            result = String(cardA.set || '').localeCompare(String(cardB.set || ''), 'sk', {
                sensitivity: 'base'
            }) || String(cardA.number || '').localeCompare(String(cardB.number || ''), 'sk', {
                numeric: true
            }) || compareCardNames(cardA, cardB);
        } else if (mode === 'grading') {
            result = gradingGrade(cardB) - gradingGrade(cardA) || compareCardNames(cardA, cardB);
        }

        return result || a.index - b.index;
    });

    return indexed.map(item => item.card);
}

function binderSortLabel(value) {
    const option = BINDER_SORT_OPTIONS.find(item => item.value === value);
    return option ? option.label : 'Vlastné';
}

function renderSortPicker() {
    const container = document.getElementById('sort-options');
    if (!container) return;
    const binder = getCurrentBinder();
    const current = binder && BINDER_SORT_MODES.includes(binder.sortMode)
        ? binder.sortMode
        : 'custom';

    container.innerHTML = BINDER_SORT_OPTIONS.map(option => `
        <button class="sort-option ${option.value === current ? 'active' : ''}"
                onclick="selectSortMode('${option.value}')">
            <span class="sort-option-icon" aria-hidden="true">${option.icon}</span>
            <span class="sort-option-copy">
                <strong>${option.label}</strong>
                <small>${option.description}</small>
            </span>
            <span class="sort-option-check" aria-hidden="true">✓</span>
        </button>
    `).join('');
}

function showSortPicker() {
    renderSortPicker();
    document.getElementById('sort-modal').classList.add('active');
}

function closeSortPicker(event) {
    if (event && event.target !== event.currentTarget) return;
    document.getElementById('sort-modal').classList.remove('active');
}

function selectSortMode(value) {
    setBinderSort(value);
    closeSortPicker();
}

function setBinderSort(value) {
    const binder = getCurrentBinder();
    if (!binder || !BINDER_SORT_MODES.includes(value)) return;
    binder.sortMode = value;
    if (value !== 'custom') reorderMode = false;
    saveState();
    renderBinder();
}

function toggleReorderMode() {
    const binder = getCurrentBinder();
    if (!binder || binder.sortMode !== 'custom' || binder.cards.length < 2) return;
    reorderMode = !reorderMode;
    renderBinder(true);
}

function moveCardInBinder(cardId, delta) {
    const binder = getCurrentBinder();
    if (!binder || binder.sortMode !== 'custom') return;
    const index = binder.cards.findIndex(card => card.id === cardId);
    const target = index + Number(delta);
    if (index < 0 || target < 0 || target >= binder.cards.length) return;

    const [card] = binder.cards.splice(index, 1);
    binder.cards.splice(target, 0, card);
    saveState();
    renderBinder(true);
}

function normalizeFilterText(value) {
    return String(value || '')
        .toLowerCase()
        .normalize('NFD')
        .replace(/[\u0300-\u036f]/g, '');
}

const MTG_COLOR_FILTER_LABELS = {
    W: 'biela white',
    U: 'modra blue',
    B: 'cierna black',
    R: 'cervena red',
    G: 'zelena green'
};

// Scryfall stores the set code in `set` and the full set name in `set_name`.
// Older saved cards may only carry the code (or only the name), so keep a
// small code -> name map for readable MTG set labels in filter selects.
const MTG_SET_NAMES_BY_CODE = {
    lea: 'Limited Edition Alpha',
    leb: 'Limited Edition Beta',
    '2ed': 'Unlimited Edition',
    '3ed': 'Revised Edition',
    '4ed': 'Fourth Edition',
    '5ed': 'Fifth Edition',
    '6ed': 'Classic Sixth Edition',
    '7ed': 'Seventh Edition',
    '8ed': 'Eighth Edition',
    '9ed': 'Ninth Edition',
    '10e': 'Tenth Edition',
    m10: 'Magic 2010',
    m11: 'Magic 2011',
    m12: 'Magic 2012',
    m13: 'Magic 2013',
    m14: 'Magic 2014',
    m15: 'Magic 2015',
    ori: 'Magic Origins',
    m19: 'Core Set 2019',
    m20: 'Core Set 2020',
    m21: 'Core Set 2021',
    fdn: 'Foundations',
    dft: 'Aetherdrift',
    blb: 'Bloomburrow',
    otj: 'Outlaws of Thunder Junction',
    mkm: 'Murders at Karlov Manor',
    lci: 'The Lost Caverns of Ixalan',
    woe: 'Wilds of Eldraine',
    mom: 'March of the Machine',
    mat: 'March of the Machine: The Aftermath',
    one: 'Phyrexia: All Will Be One',
    bro: "The Brothers' War",
    dmu: 'Dominaria United',
    snc: 'Streets of New Capenna',
    neo: 'Kamigawa: Neon Dynasty',
    vow: 'Innistrad: Crimson Vow',
    mid: 'Innistrad: Midnight Hunt',
    afr: 'Adventures in the Forgotten Realms',
    stx: 'Strixhaven: School of Mages',
    khm: 'Kaldheim',
    znr: 'Zendikar Rising',
    iko: 'Ikoria: Lair of Behemoths',
    thb: 'Theros Beyond Death',
    eld: 'Throne of Eldraine',
    war: 'War of the Spark',
    rna: 'Ravnica Allegiance',
    grn: 'Guilds of Ravnica',
    dom: 'Dominaria',
    rix: 'Rivals of Ixalan',
    xln: 'Ixalan',
    hou: 'Hour of Devastation',
    akh: 'Amonkhet',
    aer: 'Aether Revolt',
    kld: 'Kaladesh',
    emn: 'Eldritch Moon',
    soi: 'Shadows over Innistrad',
    ogw: 'Oath of the Gatewatch',
    bfz: 'Battle for Zendikar',
    dtk: 'Dragons of Tarkir',
    frf: 'Fate Reforged',
    ktk: 'Khans of Tarkir',
    ths: 'Theros',
    rtr: 'Return to Ravnica',
    avr: 'Avacyn Restored',
    isd: 'Innistrad',
    nph: 'New Phyrexia',
    mbs: 'Mirrodin Besieged',
    som: 'Scars of Mirrodin',
    roe: 'Rise of the Eldrazi',
    wwk: 'Worldwake',
    zen: 'Zendikar',
    ala: 'Shards of Alara',
    lrw: 'Lorwyn',
    mor: 'Morningtide',
    shm: 'Shadowmoor',
    eve: 'Eventide',
    tsp: 'Time Spiral',
    plc: 'Planar Chaos',
    fut: 'Future Sight',
    rav: 'Ravnica: City of Guilds',
    gpt: 'Guildpact',
    dis: 'Dissension',
    dsk: 'Duskmourn: House of Horror',
    tdm: 'Tarkir: Dragonstorm',
    fin: 'Final Fantasy',
    eoe: 'Edge of Eternities',
    spg: 'Special Guests',
    mh1: 'Modern Horizons',
    mh2: 'Modern Horizons 2',
    mh3: 'Modern Horizons 3',
    '2xm': 'Double Masters',
    '2x2': 'Double Masters 2022',
    uma: 'Ultimate Masters',
    ema: 'Eternal Masters',
    ima: 'Iconic Masters',
    cmm: 'Commander Masters',
    cmr: 'Commander Legends',
    clb: "Commander Legends: Battle for Baldur's Gate",
    c21: 'Commander 2021',
    c20: 'Commander 2020',
    c19: 'Commander 2019',
    c18: 'Commander 2018',
    c17: 'Commander 2017',
    c16: 'Commander 2016',
    c15: 'Commander 2015',
    c14: 'Commander 2014',
    c13: 'Commander 2013',
    dmc: 'Dominaria United Commander',
    onc: 'Phyrexia: All Will Be One Commander',
    otc: 'Outlaws of Thunder Junction Commander',
    m3c: 'Modern Horizons 3 Commander',
    blc: 'Bloomburrow Commander',
    drc: 'Aetherdrift Commander',
    eoc: 'Edge of Eternities Commander',
    brr: "The Brothers' War Retro Artifacts",
    sta: 'Strixhaven Mystical Archive',
    plst: 'The List',
    sld: 'Secret Lair Drop',
    big: 'The Big Score'
};

const MOVE_KIND_GROUPS = [
    {
        game: 'mtg',
        label: 'MTG – farba',
        options: [
            ['mtg-color-W', 'Biela (White)'],
            ['mtg-color-U', 'Modrá (Blue)'],
            ['mtg-color-B', 'Čierna (Black)'],
            ['mtg-color-R', 'Červená (Red)'],
            ['mtg-color-G', 'Zelená (Green)'],
            ['mtg-color-C', 'Bezfarebná (Colorless)']
        ]
    },
    {
        game: 'mtg',
        label: 'MTG – typ',
        options: [
            ['mtg-type-land', 'Land (krajina)'],
            ['mtg-type-creature', 'Creature (tvor)'],
            ['mtg-type-instant', 'Instant'],
            ['mtg-type-sorcery', 'Sorcery'],
            ['mtg-type-artifact', 'Artifact'],
            ['mtg-type-enchantment', 'Enchantment'],
            ['mtg-type-planeswalker', 'Planeswalker'],
            ['mtg-type-battle', 'Battle'],
            ['mtg-type-saga', 'Saga']
        ]
    },
    {
        game: 'pokemon',
        label: 'Pokémon – kategória',
        options: [
            ['poke-cat-pokemon', 'Pokémon'],
            ['poke-cat-trainer', 'Trainer'],
            ['poke-cat-energy', 'Energy']
        ]
    },
    {
        game: 'pokemon',
        label: 'Pokémon – Trainer typ',
        options: [
            ['poke-trainer-item', 'Item'],
            ['poke-trainer-supporter', 'Supporter'],
            ['poke-trainer-stadium', 'Stadium'],
            ['poke-trainer-tool', 'Pokémon Tool']
        ]
    },
    {
        game: 'pokemon',
        label: 'Pokémon – typ',
        options: [
            ['poke-type-grass', 'Grass'],
            ['poke-type-fire', 'Fire'],
            ['poke-type-water', 'Water'],
            ['poke-type-lightning', 'Lightning'],
            ['poke-type-psychic', 'Psychic'],
            ['poke-type-fighting', 'Fighting'],
            ['poke-type-darkness', 'Darkness'],
            ['poke-type-metal', 'Metal'],
            ['poke-type-dragon', 'Dragon'],
            ['poke-type-fairy', 'Fairy'],
            ['poke-type-colorless', 'Colorless']
        ]
    }
];

function moveCardsKindOptions(game = '') {
    const normalizedGame = game === 'mtg' || game === 'pokemon' ? game : '';
    const groups = MOVE_KIND_GROUPS.filter(group => !normalizedGame || group.game === normalizedGame);
    return `
        <option value="">Všetko (bez obmedzenia)</option>
        ${groups.map(group => `
            <optgroup label="${escapeHtml(group.label)}">
                ${group.options.map(([value, label]) => `<option value="${value}">${escapeHtml(label)}</option>`).join('')}
            </optgroup>
        `).join('')}
    `;
}

function pushFilterText(value, parts, depth = 0) {
    if (value === null || value === undefined || depth > 4) return;
    if (Array.isArray(value)) {
        value.forEach(item => pushFilterText(item, parts, depth + 1));
        return;
    }
    if (typeof value === 'object') {
        [
            'name', 'typeLine', 'type_line', 'oracleText', 'flavorText', 'manaCost',
            'effect', 'text', 'types', 'category', 'stage', 'trainerType',
            'energyType', 'keywords', 'rules', 'abilities', 'attacks',
            'description', 'power', 'toughness', 'loyalty'
        ].forEach(key => pushFilterText(value[key], parts, depth + 1));
        return;
    }
    const text = String(value).trim();
    if (text) parts.push(text);
}

function cardFilterText(card) {
    if (!card) return '';
    const parts = [];
    [
        card.name, card.set, card.setId, card.number, card.artist, card.finish,
        card.variantLabel, card.treatment, card.rarity, card.language,
        card.typeLine, card.oracleText, card.flavorText, card.manaCost,
        card.keywords, card.colors, card.colorIdentity, card.pokemonRules,
        card.cardFaces
    ].forEach(value => pushFilterText(value, parts));
    (Array.isArray(card.colors) ? card.colors : []).forEach(color => {
        if (MTG_COLOR_FILTER_LABELS[color]) parts.push(MTG_COLOR_FILTER_LABELS[color]);
    });
    (Array.isArray(card.colorIdentity) ? card.colorIdentity : []).forEach(color => {
        if (MTG_COLOR_FILTER_LABELS[color]) parts.push(MTG_COLOR_FILTER_LABELS[color]);
    });
    return normalizeFilterText(parts.join(' '));
}

function cardSetValue(card) {
    if (!card) return '';
    const rawSet = String(card.set || '').trim();
    const rawId = String(card.setId || '').trim();
    if (isMtgCard(card)) {
        const code = (rawId || (/^[A-Za-z0-9-]{2,8}$/.test(rawSet) ? rawSet : '')).toLowerCase();
        const known = MTG_SET_NAMES_BY_CODE[code];
        if (known) return known;
    }
    return rawSet || rawId;
}

function cardMatchesSet(card, selectedSet) {
    if (!selectedSet) return true;
    const wanted = normalizeFilterText(selectedSet).trim();
    const candidates = [cardSetValue(card), card && card.set, card && card.setId]
        .map(value => normalizeFilterText(String(value || '').trim()))
        .filter(Boolean);
    return candidates.includes(wanted);
}

function collectBinderSetOptions(cards, game = '') {
    const byValue = new Map();
    (cards || []).forEach(card => {
        if (!card) return;
        if (game && gameClass(card.game) !== game) return;
        const value = cardSetValue(card);
        if (!value) return;
        const entry = byValue.get(value) || { value, codes: new Set() };
        if (isMtgCard(card)) {
            [card.set, card.setId].forEach(raw => {
                const text = String(raw || '').trim();
                if (!text || text.toUpperCase() === value.toUpperCase()) return;
                if (/^[A-Za-z0-9-]{2,8}$/.test(text)) entry.codes.add(text.toUpperCase());
            });
        }
        byValue.set(value, entry);
    });
    return Array.from(byValue.values())
        .map(entry => {
            const code = Array.from(entry.codes).sort()[0];
            return { value: entry.value, label: code ? `${entry.value} (${code})` : entry.value };
        })
        .sort((a, b) => a.label.localeCompare(b.label, 'sk'));
}

function collectBinderRarityOptions(cards, game = '') {
    const byKey = new Map();
    (cards || []).forEach(card => {
        if (!card || (game && gameClass(card.game) !== game)) return;
        const rarity = normalizeRarity(card.rarity);
        if (!rarity || rarity === 'Neznáma') return;
        const key = rarity.toLowerCase();
        if (!byKey.has(key)) {
            byKey.set(key, rarity.charAt(0).toUpperCase() + rarity.slice(1));
        }
    });
    const order = ['common', 'uncommon', 'rare', 'mythic', 'special', 'bonus', 'holo', 'promo'];
    return Array.from(byKey.entries())
        .sort((a, b) => {
            const ai = order.indexOf(a[0]);
            const bi = order.indexOf(b[0]);
            if (ai !== -1 || bi !== -1) {
                return (ai === -1 ? 99 : ai) - (bi === -1 ? 99 : bi);
            }
            return a[1].localeCompare(b[1], 'sk');
        })
        .map(([key, label]) => ({ value: key, label }));
}

function collectBinderFinishOptions(cards, game = '') {
    const values = new Set();
    (cards || []).forEach(card => {
        if (!card || (game && gameClass(card.game) !== game)) return;
        const finishes = finishList(card).map(normalizeFinish).filter(Boolean);
        if (finishes.length === 0) values.add('normal');
        else finishes.forEach(finish => values.add(finish));
    });
    return Array.from(values)
        .sort((a, b) => finishLabelValue(a).localeCompare(finishLabelValue(b), 'sk'))
        .map(value => ({ value, label: finishLabelValue(value) }));
}

function collectBinderLanguageOptions(cards, game = '') {
    const values = new Set();
    (cards || []).forEach(card => {
        if (!card || (game && gameClass(card.game) !== game)) return;
        values.add(normalizeLanguage(card.language));
    });
    return Array.from(values)
        .sort()
        .map(value => ({ value, label: `${languageFlag(value)} ${languageLabel(value)}` }));
}

function setSelectOptions(select, options, placeholder, selected) {
    if (!select) return '';
    const html = `<option value="">${escapeHtml(placeholder)}</option>` +
        (options || []).map(option =>
            `<option value="${escapeHtml(option.value)}">${escapeHtml(option.label)}</option>`
        ).join('');
    if (select.dataset.optionsHtml !== html) {
        select.innerHTML = html;
        select.dataset.optionsHtml = html;
    }
    const selectedValue = String(selected || '');
    const optionNodes = select.options ? Array.from(select.options) : [];
    const allowed = optionNodes.some(option => option.value === selectedValue);
    const nextValue = allowed ? selectedValue : '';
    if (select.value !== nextValue) select.value = nextValue;
    return nextValue;
}

function populateBinderFilterSelects(cards) {
    if (!binderFilterPanelOpen && binderStructuredFilterCount() === 0) return;
    const game = binderFilters.game;
    const gameSelect = document.getElementById('binder-filter-game');
    if (gameSelect && gameSelect.value !== game) gameSelect.value = game;

    const scoped = (cards || []).filter(card => !game || gameClass(card.game) === game);

    const kindSelect = document.getElementById('binder-filter-kind');
    if (kindSelect) {
        const html = moveCardsKindOptions(game);
        if (kindSelect.dataset.optionsKey !== html) {
            kindSelect.innerHTML = html;
            kindSelect.dataset.optionsKey = html;
        }
        const kindOptions = kindSelect.options ? Array.from(kindSelect.options) : [];
        if (!kindOptions.some(option => option.value === binderFilters.kind)) {
            binderFilters.kind = '';
        }
        if (kindSelect.value !== binderFilters.kind) kindSelect.value = binderFilters.kind;
    }

    const setSelect = document.getElementById('binder-filter-set');
    binderFilters.set = setSelectOptions(setSelect, collectBinderSetOptions(scoped, game), 'Všetky edície', binderFilters.set);

    const raritySelect = document.getElementById('binder-filter-rarity');
    binderFilters.rarity = setSelectOptions(raritySelect, collectBinderRarityOptions(scoped, game), 'Všetky rarity', binderFilters.rarity);

    const finishSelect = document.getElementById('binder-filter-finish');
    binderFilters.finish = setSelectOptions(finishSelect, collectBinderFinishOptions(scoped, game), 'Všetky prevedenia', binderFilters.finish);

    const languageSelect = document.getElementById('binder-filter-language');
    binderFilters.language = setSelectOptions(languageSelect, collectBinderLanguageOptions(scoped, game), 'Všetky jazyky', binderFilters.language);
    refreshThemedSelects();
}

function binderStructuredFilterCount() {
    return BINDER_FILTER_KEYS.reduce((count, key) => count + (binderFilters[key] ? 1 : 0), 0);
}

function binderFilterIsActive() {
    return normalizeFilterText(binderFilterQuery).trim().length > 0 || binderStructuredFilterCount() > 0;
}

function binderCardFilter() {
    return {
        game: binderFilters.game,
        kind: binderFilters.kind,
        set: binderFilters.set,
        rarity: binderFilters.rarity,
        finish: binderFilters.finish,
        language: binderFilters.language,
        text: binderFilterQuery
    };
}

function updateBinderFilterControls(total, visible) {
    const clear = document.getElementById('binder-filter-clear');
    const count = document.getElementById('binder-filter-count');
    const summary = document.getElementById('binder-filter-summary');
    const badge = document.getElementById('binder-filter-badge');
    const toggle = document.getElementById('binder-filter-toggle');
    const structured = binderStructuredFilterCount();
    const active = normalizeFilterText(binderFilterQuery).trim().length > 0 || structured > 0;
    if (clear) clear.classList.toggle('hidden', !active);
    if (summary) summary.classList.toggle('hidden', total <= 0);
    if (badge) {
        badge.innerText = String(structured);
        badge.classList.toggle('hidden', structured === 0);
    }
    if (toggle) {
        toggle.classList.toggle('active', active);
        toggle.setAttribute('aria-expanded', binderFilterPanelOpen ? 'true' : 'false');
    }
    if (count) {
        count.innerText = active
            ? `${visible} / ${total}`
            : (total > 0 ? `${total} ${cardCountLabel(total)}` : '');
    }
}

function setBinderFilter(value) {
    binderFilterQuery = String(value || '');
    if (binderFilterRenderTimer) {
        clearTimeout(binderFilterRenderTimer);
        binderFilterRenderTimer = null;
    }
    updateBinderFilterControls(0, 0);
    renderBinder(true);
}

// Typing in a large binder re-renders every matching tile; coalesce rapid
// keystrokes so typing stays responsive while the final query still applies.
function queueBinderFilter(value) {
    binderFilterQuery = String(value || '');
    if (binderFilterRenderTimer) clearTimeout(binderFilterRenderTimer);
    binderFilterRenderTimer = setTimeout(() => {
        binderFilterRenderTimer = null;
        renderBinder(true);
    }, 120);
}

function toggleBinderFilterPanel() {
    const binder = getCurrentBinder();
    if (!binder || binderCardCount(binder) < 5) return;
    binderFilterPanelOpen = !binderFilterPanelOpen;
    const panel = document.getElementById('binder-filter-panel');
    if (panel) panel.classList.toggle('hidden', !binderFilterPanelOpen);
    const toggle = document.getElementById('binder-filter-toggle');
    if (toggle) toggle.setAttribute('aria-expanded', binderFilterPanelOpen ? 'true' : 'false');
    if (binderFilterPanelOpen) {
        populateBinderFilterSelects(binder.cards);
    }
}

function handleBinderFilterGameChange() {
    const select = document.getElementById('binder-filter-game');
    const nextGame = select ? String(select.value || '') : '';
    if (binderFilters.game !== nextGame) {
        binderFilters.game = nextGame;
        binderFilters.kind = '';
        binderFilters.set = '';
    }
    renderBinder(true);
}

function setBinderStructuredFilter(key, value) {
    if (!BINDER_FILTER_KEYS.includes(key)) return;
    binderFilters[key] = String(value || '');
    renderBinder(true);
}

function updateBinderSearchClearVisibility() {
    const input = document.getElementById('binder-filter-input');
    const button = document.getElementById('binder-filter-clear');
    if (!input || !button) return;
    button.classList.toggle('hidden', input.value.trim().length === 0);
}

function clearBinderSearchText() {
    const input = document.getElementById('binder-filter-input');
    if (!input) return;
    if (binderFilterRenderTimer) {
        clearTimeout(binderFilterRenderTimer);
        binderFilterRenderTimer = null;
    }
    binderFilterQuery = '';
    input.value = '';
    updateBinderSearchClearVisibility();
    renderBinder(true);
    input.focus();
}

function clearBinderFilter(reRender = true) {
    if (binderFilterRenderTimer) {
        clearTimeout(binderFilterRenderTimer);
        binderFilterRenderTimer = null;
    }
    binderFilterQuery = '';
    BINDER_FILTER_KEYS.forEach(key => { binderFilters[key] = ''; });
    const ids = [
        'binder-filter-input', 'binder-filter-game', 'binder-filter-kind', 'binder-filter-set',
        'binder-filter-rarity', 'binder-filter-finish', 'binder-filter-language'
    ];
    ids.forEach(id => {
        const node = document.getElementById(id);
        if (node && node.value) node.value = '';
    });
    updateBinderSearchClearVisibility();
    refreshThemedSelects();
    if (reRender) renderBinder(true);
}

// --- Theme-aware custom select sheet ---
// Android WebView renders native <select> dropdowns as an OS dialog (white
// background on dark themes). Every select.text-input is wrapped with a
// theme-styled trigger button; tapping it opens our own bottom sheet. The
// native select remains in the DOM (hidden) so existing value/onchange code
// keeps working unchanged.
function themedSelectOptions(select) {
    if (!select || !select.options) return [];
    return Array.from(select.options).map(option => {
        const parent = option.parentElement || option.parentNode;
        const isGroup = parent && String(parent.tagName || '').toLowerCase() === 'optgroup';
        const group = isGroup
            ? String(parent.label || (parent.getAttribute && parent.getAttribute('label')) || '').trim()
            : '';
        return {
            value: String(option.value ?? ''),
            label: String(option.textContent || option.label || option.value || '').trim(),
            group,
            disabled: option.disabled === true
        };
    });
}

function themedSelectTitle(select) {
    if (!select) return '';
    const selectors = [];
    if (select.id) {
        selectors.push(`label[for="${select.id}-trigger"]`, `label[for="${select.id}"]`);
    }
    if (document.querySelector) {
        for (const selector of selectors) {
            const label = document.querySelector(selector);
            if (!label) continue;
            const labelSpan = label.querySelector ? label.querySelector('.field-label') : null;
            const text = String((labelSpan ? labelSpan.textContent : label.textContent) || '').trim();
            if (text) return text;
        }
    }
    const field = select.closest ? select.closest('.binder-filter-field') : null;
    const fieldLabel = field && field.querySelector ? field.querySelector('.field-label') : null;
    if (fieldLabel) return String(fieldLabel.textContent || '').trim();
    return String(select.getAttribute ? select.getAttribute('aria-label') || '' : '').trim();
}

function themedSelectOptionLabel(select) {
    if (!select || !select.options || select.options.length === 0) return '';
    const index = Number(select.selectedIndex);
    const option = index >= 0 && index < select.options.length ? select.options[index] : select.options[0];
    return option ? String(option.textContent || option.label || option.value || '').trim() : '';
}

function refreshThemedSelect(select) {
    if (!select || !select.closest) return;
    const wrapper = select.closest('.themed-select');
    if (!wrapper) return;
    const trigger = wrapper.querySelector('.themed-select-trigger');
    if (!trigger) return;
    const valueNode = trigger.querySelector('.themed-select-value');
    if (valueNode) valueNode.textContent = themedSelectOptionLabel(select);
    trigger.classList.toggle('placeholder', !String(select.value || ''));
}

function refreshThemedSelects(root = document) {
    if (!root || !root.querySelectorAll) return;
    Array.from(root.querySelectorAll('select.text-input')).forEach(refreshThemedSelect);
}

function enhanceThemedSelects(root = document) {
    if (!root || !root.querySelectorAll || !document.createElement) return;
    Array.from(root.querySelectorAll('select.text-input')).forEach(select => {
        if (!select || !select.parentNode) return;
        if (select.dataset) {
            if (select.dataset.themedSelect === '1') return;
            select.dataset.themedSelect = '1';
        }
        if (select.closest && select.closest('.themed-select')) return;

        const wrapper = document.createElement('div');
        wrapper.className = 'themed-select';
        const trigger = document.createElement('button');
        trigger.type = 'button';
        trigger.className = 'themed-select-trigger';
        trigger.setAttribute('aria-haspopup', 'listbox');
        trigger.setAttribute('aria-expanded', 'false');
        const triggerId = `${select.id || 'themed-select'}-trigger`;
        trigger.id = triggerId;
        const valueNode = document.createElement('span');
        valueNode.className = 'themed-select-value';
        trigger.appendChild(valueNode);

        select.parentNode.insertBefore(wrapper, select);
        wrapper.appendChild(select);
        wrapper.appendChild(trigger);

        select.setAttribute('tabindex', '-1');
        select.setAttribute('aria-hidden', 'true');
        if (select.id && document.querySelectorAll) {
            document.querySelectorAll(`label[for="${select.id}"]`).forEach(label => {
                label.setAttribute('for', triggerId);
            });
        }
        trigger.addEventListener('click', event => {
            event.preventDefault();
            event.stopPropagation();
            openThemedSelect(select);
        });
        refreshThemedSelect(select);
    });
    refreshThemedSelects(root);
}

function openThemedSelect(select) {
    const modal = document.getElementById('themed-select-modal');
    const list = document.getElementById('themed-select-list');
    const title = document.getElementById('themed-select-title');
    if (!select || !modal || !list) return;
    const options = themedSelectOptions(select);
    const selectedIndex = Math.max(0, Number(select.selectedIndex));
    themedSelectState = { select, options, selectedIndex };
    if (title) {
        const heading = themedSelectTitle(select);
        title.innerText = heading;
        title.classList.toggle('hidden', !heading);
    }
    let lastGroup = '';
    list.innerHTML = options.map((option, index) => {
        let groupHtml = '';
        if (option.group) {
            if (option.group !== lastGroup) {
                groupHtml = `<div class="themed-select-group-label">${escapeHtml(option.group)}</div>`;
                lastGroup = option.group;
            }
        } else {
            lastGroup = '';
        }
        const selected = index === selectedIndex;
        return `${groupHtml}
            <button type="button" class="themed-select-option ${selected ? 'selected' : ''}"
                    role="option" aria-selected="${selected ? 'true' : 'false'}"
                    ${option.disabled ? 'disabled' : ''}
                    onclick="chooseThemedSelectOption(${index})">
                <span class="themed-select-option-label">${escapeHtml(option.label)}</span>
                <span class="themed-select-radio" aria-hidden="true"></span>
            </button>`;
    }).join('');
    modal.classList.add('active');
    if (select.closest) {
        const wrapper = select.closest('.themed-select');
        const trigger = wrapper ? wrapper.querySelector('.themed-select-trigger') : null;
        if (trigger) trigger.setAttribute('aria-expanded', 'true');
    }
    requestAnimationFrame(() => {
        const current = list.querySelector('.themed-select-option.selected');
        if (current && current.scrollIntoView) {
            try { current.scrollIntoView({ block: 'center' }); } catch (_) {}
        }
    });
}

function closeThemedSelect(event) {
    if (event && event.target !== event.currentTarget) return;
    const modal = document.getElementById('themed-select-modal');
    if (modal) modal.classList.remove('active');
    const state = themedSelectState;
    themedSelectState = null;
    if (state && state.select && state.select.closest) {
        const wrapper = state.select.closest('.themed-select');
        const trigger = wrapper ? wrapper.querySelector('.themed-select-trigger') : null;
        if (trigger) trigger.setAttribute('aria-expanded', 'false');
    }
}

function chooseThemedSelectOption(index) {
    const state = themedSelectState;
    if (!state || !state.select) {
        closeThemedSelect();
        return;
    }
    const select = state.select;
    const option = state.options[Number(index)];
    closeThemedSelect();
    if (!option || option.disabled) return;
    if (String(select.value) === String(option.value)) return;
    select.value = option.value;
    // Setting value directly also handles values that exist only once; the
    // selectedIndex fallback guards against unusual option markup.
    if (String(select.value) !== String(option.value) && select.options) {
        const at = Array.from(select.options).findIndex(item => String(item.value) === String(option.value));
        if (at >= 0) select.selectedIndex = at;
    }
    if (select.dispatchEvent) {
        select.dispatchEvent(new Event('change', { bubbles: true }));
    }
    refreshThemedSelect(select);
}

function renderBinder(preserveScroll = false) {
    pendingBinderRenderAfterPicker = false;
    if (binderRenderAppendHandle) {
        cancelAnimationFrame(binderRenderAppendHandle);
        binderRenderAppendHandle = null;
    }
    binderRenderToken += 1;
    const renderToken = binderRenderToken;
    if (libraryView === 'decks' && typeof renderDeckView === 'function') {
        renderDeckView(preserveScroll);
        updateScrollTopButton();
        return;
    }
    if (typeof hideDeckViewPanels === 'function') hideDeckViewPanels();
    const binder = getCurrentBinder();
    if (!binder) return;
    if (cardSelectionMode) {
        const validKeys = new Set(binder.cards.map(card => cardEntryKey(card)));
        Array.from(selectedCardKeys).forEach(key => {
            if (!validKeys.has(key)) selectedCardKeys.delete(key);
        });
        if (selectedCardKeys.size === 0) cardSelectionMode = false;
    }

    const scrollY = preserveScroll ? window.scrollY : null;
    const restoreScroll = () => {
        if (preserveScroll) requestAnimationFrame(() => window.scrollTo(0, scrollY));
    };

    const binderName = document.getElementById('binder-name');
    if (binderName) binderName.innerText = binder.name;

    const sortMode = binder.sortMode || 'custom';
    const sortLabel = document.getElementById('binder-sort-label');
    if (sortLabel) sortLabel.innerText = binderSortLabel(sortMode);

    const grid = document.getElementById('card-grid');
    const emptyState = document.getElementById('empty-state');
    if (!grid || !emptyState) return;
    cancelPendingPriceTileUpdates();
    const loading = document.getElementById('binder-loading');
    if (!stateHydrated) {
        // Keep the loading placeholder until Flutter hydrates the saved state;
        // never flash "Žiadne karty" before the real binders arrive.
        grid.innerHTML = '';
        grid.classList.add('hidden');
        emptyState.classList.add('hidden');
        if (loading) loading.classList.remove('hidden');
        const loadingControls = document.getElementById('binder-controls');
        if (loadingControls) loadingControls.classList.add('hidden');
        cardNodes = new Map();
        updateScrollTopButton();
        return;
    }
    if (loading) loading.classList.add('hidden');
    requestAnimationFrame(updateScrollTopButton);

    // Small binders (fewer than 5 cards in total) stay clean: the search /
    // sort / filter row is hidden until the fifth card is added.
    const controlsVisible = binderCardCount(binder) >= 5;
    const controls = document.getElementById('binder-controls');
    if (controls) controls.classList.toggle('hidden', !controlsVisible);
    if (!controlsVisible) {
        if (binderFilterPanelOpen) {
            binderFilterPanelOpen = false;
            const panel = document.getElementById('binder-filter-panel');
            if (panel) panel.classList.add('hidden');
        }
        if (binderFilterIsActive()) clearBinderFilter(false);
    }

    const filterInput = document.getElementById('binder-filter-input');
    if (filterInput && filterInput.value !== binderFilterQuery) {
        filterInput.value = binderFilterQuery;
    }
    updateBinderSearchClearVisibility();
    populateBinderFilterSelects(binder.cards);
    const filterActive = binderFilterIsActive();

    const reorderButton = document.getElementById('reorder-toggle');
    if (reorderButton) {
        const canReorder = controlsVisible && sortMode === 'custom' && binder.cards.length > 1 && !filterActive;
        if (!canReorder) reorderMode = false;
        reorderButton.classList.toggle('hidden', !canReorder);
        reorderButton.classList.toggle('active', canReorder && reorderMode);
        reorderButton.innerText = reorderMode ? 'Hotovo' : 'Presúvať';
    }

    const setEmptyStateCopy = (title, text) => {
        const heading = emptyState.querySelector('h3');
        const paragraph = emptyState.querySelector('p');
        if (heading) heading.innerText = title;
        if (paragraph) paragraph.innerText = text;
    };

    if (binder.cards.length === 0) {
        grid.innerHTML = '';
        grid.classList.add('hidden');
        emptyState.classList.remove('hidden');
        setEmptyStateCopy('Žiadne karty', 'Použi vyhľadávanie alebo skenovanie na pridanie kariet.');
        updateBinderFilterControls(0, 0);
        cardNodes = new Map();
        updateBinderTotal();
        requestBinderLikes();
        syncCardSelectionDom();
        restoreScroll();
        return;
    }

    const allCards = sortedBinderCards(binder.cards, sortMode);
    const activeFilter = binderCardFilter();
    const cards = filterActive
        ? allCards.filter(card => cardMatchesMoveFilter(card, activeFilter))
        : allCards;
    updateBinderFilterControls(allCards.length, cards.length);

    if (cards.length === 0) {
        grid.innerHTML = '';
        grid.classList.add('hidden');
        emptyState.classList.remove('hidden');
        setEmptyStateCopy('Nenašli sa žiadne karty', 'Skús iný výraz alebo uprav filter.');
        cardNodes = new Map();
        updateBinderTotal();
        requestBinderLikes();
        syncCardSelectionDom();
        restoreScroll();
        return;
    }

    grid.classList.remove('hidden');
    emptyState.classList.add('hidden');
    setEmptyStateCopy('Žiadne karty', 'Použi vyhľadávanie alebo skenovanie na pridanie kariet.');

    // Large binders are rendered in chunks: the first screen appears
    // immediately and the remaining tiles are appended one animation frame at
    // a time. This keeps opening a 600-card binder responsive on phones.
    const reorderTiles = reorderMode && sortMode === 'custom';
    const tileHtml = (card, index) => cardTileHtml(card, {
        reorder: reorderTiles,
        index,
        total: cards.length
    });
    const initialCount = Math.min(cards.length, BINDER_INITIAL_RENDER_COUNT);
    let renderedCount = initialCount;
    grid.innerHTML = cards.slice(0, initialCount)
        .map((card, index) => tileHtml(card, index))
        .join('');
    indexCardNodes();
    setupLazyCardImages();
    syncCardSelectionDom();
    updateBinderTotal();
    requestBinderLikes();
    restoreScroll();

    if (renderedCount < cards.length) {
        const appendNextChunk = () => {
            binderRenderAppendHandle = null;
            if (renderToken !== binderRenderToken) return;
            // Do not compete with the binder picker slide-up animation; append
            // the remaining tiles as soon as the sheet is closed.
            if (document.getElementById('binder-modal')?.classList.contains('active')) {
                binderRenderAppendHandle = requestAnimationFrame(appendNextChunk);
                return;
            }
            const end = Math.min(cards.length, renderedCount + BINDER_APPEND_CHUNK_SIZE);
            let html = '';
            for (let index = renderedCount; index < end; index += 1) {
                html += tileHtml(cards[index], index);
            }
            grid.insertAdjacentHTML('beforeend', html);
            renderedCount = end;
            indexCardNodes();
            setupLazyCardImages();
            if (renderedCount < cards.length) {
                binderRenderAppendHandle = requestAnimationFrame(appendNextChunk);
            } else {
                syncCardSelectionDom();
            }
        };
        binderRenderAppendHandle = requestAnimationFrame(appendNextChunk);
    }
}

// --- Multi-select cards (long press enters selection, tap toggles) ---
function updateCardSelectionBar() {
    const bar = document.getElementById('card-selection-bar');
    const grid = document.getElementById('card-grid');
    if (grid) grid.classList.toggle('selection-active', cardSelectionMode);
    if (!bar) return;
    bar.classList.toggle('hidden', !cardSelectionMode);
    if (!cardSelectionMode) return;
    const binder = getCurrentBinder();
    const cards = binder
        ? binder.cards.filter(card => selectedCardKeys.has(cardEntryKey(card)))
        : [];
    const pieces = cards.reduce((sum, card) => sum + cardQuantity(card), 0);
    const count = document.getElementById('card-selection-count');
    if (count) {
        count.innerText = `${cards.length} ${cardCountLabel(cards.length)}${pieces > cards.length ? ` • ${pieces} ks` : ''}`;
    }
}

function syncCardSelectionDom() {
    const grid = document.getElementById('card-grid');
    if (grid) {
        grid.classList.toggle('selection-active', cardSelectionMode);
        grid.querySelectorAll('.card-item').forEach(node => {
            const key = node.dataset.cardKey || '';
            node.classList.toggle('selected', cardSelectionMode && selectedCardKeys.has(key));
        });
    }
    updateCardSelectionBar();
}

function enterCardSelection(entryKey) {
    if (!entryKey || libraryView === 'decks') return;
    const binder = getCurrentBinder();
    if (!binder || !binder.cards.some(card => cardEntryKey(card) === entryKey)) return;
    clearTileDelete();
    cardSelectionMode = true;
    selectedCardKeys.add(entryKey);
    suppressCardClick = true;
    clearTimeout(suppressClickTimer);
    suppressClickTimer = setTimeout(() => { suppressCardClick = false; }, 800);
    syncCardSelectionDom();
}

function toggleCardSelection(entryKey) {
    if (!cardSelectionMode || !entryKey) return;
    if (selectedCardKeys.has(entryKey)) selectedCardKeys.delete(entryKey);
    else selectedCardKeys.add(entryKey);
    if (selectedCardKeys.size === 0) {
        cardSelectionMode = false;
    }
    syncCardSelectionDom();
}

function exitCardSelection(rerender = false) {
    cardSelectionMode = false;
    selectedCardKeys.clear();
    selectionTransferMode = '';
    const bar = document.getElementById('card-selection-bar');
    if (bar) bar.classList.add('hidden');
    const grid = document.getElementById('card-grid');
    if (grid) {
        grid.classList.remove('selection-active');
        grid.querySelectorAll('.card-item.selected').forEach(node => node.classList.remove('selected'));
    }
    if (rerender) renderBinder(true);
}

function selectedCardsInBinder() {
    const binder = getCurrentBinder();
    if (!binder) return { binder: null, cards: [] };
    return {
        binder,
        cards: binder.cards.filter(card => selectedCardKeys.has(cardEntryKey(card)))
    };
}

function deleteSelectedCards() {
    const { binder, cards } = selectedCardsInBinder();
    if (!binder || cards.length === 0) return;
    const keys = new Set(cards.map(cardEntryKey));
    const pieces = cards.reduce((sum, card) => sum + cardQuantity(card), 0);
    askConfirm(
        `Zmazať ${cards.length} vybraných záznamov${pieces > cards.length ? ` (${pieces} ks)` : ''} z balíka „${binder.name}“? Táto akcia sa nedá vrátiť.`,
        () => {
            binder.cards = binder.cards.filter(card => !keys.has(cardEntryKey(card)));
            cleanupOrphanData();
            saveState();
            exitCardSelection(false);
            renderBinderSelector();
            renderBinder();
            if (document.getElementById('binder-modal')?.classList.contains('active')) {
                renderBinderPicker();
            }
            showToast(`Zmazané z balíka ${binder.name}: ${cards.length} záznamov • ${pieces} ks.`);
        }
    );
}

function openSelectionTargetModal(mode) {
    const { binder, cards } = selectedCardsInBinder();
    const modal = document.getElementById('selection-target-modal');
    if (!binder || !modal) return;
    if (cards.length === 0) return;
    const others = state.binders.filter(item => item.id !== binder.id);
    selectionTransferMode = mode === 'move' ? 'move' : 'copy';
    const moving = selectionTransferMode === 'move';
    const title = document.getElementById('selection-target-title');
    const subtitle = document.getElementById('selection-target-subtitle');
    const content = document.getElementById('selection-target-content');
    if (title) title.innerText = moving ? 'Presunúť do balíka' : 'Skopírovať do balíka';
    if (subtitle) subtitle.innerText = `Zdroj: ${binder.name} • vybrané ${cards.length} ${cardCountLabel(cards.length)}`;
    if (!content) return;
    if (others.length === 0) {
        content.innerHTML = `
            <p class="settings-note">Na ${moving ? 'presun' : 'skopírovanie'} potrebuješ druhý balík. Vytvor ho v ponuke Balíky a skús znova.</p>
            <div style="display:flex; justify-content:flex-end; margin-top:12px;">
                <button class="btn-secondary" type="button" onclick="closeSelectionTargetModal()">Zavrieť</button>
            </div>
        `;
    } else {
        content.innerHTML = `
            <div style="display:flex; flex-direction:column; gap:10px;">
                <div>
                    <label class="field-label" for="selection-target-binder">Cieľový balík</label>
                    <select id="selection-target-binder" class="text-input" style="width:100%;">
                        ${others.map(item => `<option value="${escapeHtml(item.id)}">${escapeHtml(item.name)} (${binderCardCount(item)} ks)</option>`).join('')}
                    </select>
                </div>
                <div style="display:flex; gap:8px; margin-top:4px;">
                    <button class="btn-secondary" type="button" style="flex:1;" onclick="closeSelectionTargetModal()">Zrušiť</button>
                    <button class="btn-primary" type="button" style="flex:1;" onclick="applySelectionTransfer()">${moving ? 'Presunúť' : 'Skopírovať'}</button>
                </div>
            </div>
        `;
        enhanceThemedSelects(content);
    }
    modal.classList.add('active');
}

function closeSelectionTargetModal(event) {
    if (event && event.target !== event.currentTarget) return;
    const modal = document.getElementById('selection-target-modal');
    if (modal) modal.classList.remove('active');
    selectionTransferMode = '';
}

function applySelectionTransfer() {
    const source = getCurrentBinder();
    const targetNode = document.getElementById('selection-target-binder');
    const targetId = targetNode ? String(targetNode.value || '') : '';
    const target = state.binders.find(binder => binder.id === targetId && binder.id !== (source && source.id));
    if (!source) return;
    if (!target) {
        showErrorToast('Vyber cieľový balík.');
        return;
    }
    const selected = source.cards.filter(card => selectedCardKeys.has(cardEntryKey(card)));
    if (selected.length === 0) {
        closeSelectionTargetModal();
        exitCardSelection(false);
        return;
    }
    const mode = selectionTransferMode === 'move' ? 'move' : 'copy';
    const keys = new Set(selected.map(cardEntryKey));
    let affected = 0;
    selected.forEach(card => {
        const count = cardQuantity(card);
        addCardEntryToBinder(target, card, { count });
        affected += count;
    });
    if (mode === 'move') {
        source.cards = source.cards.filter(card => !keys.has(cardEntryKey(card)));
    }
    closeSelectionTargetModal();
    exitCardSelection(false);
    cleanupOrphanData();
    saveState();
    renderBinderSelector();
    renderBinder(true);
    if (document.getElementById('binder-modal')?.classList.contains('active')) {
        renderBinderPicker();
    }
    showBriefToast(
        mode === 'move'
            ? `Presunuté do ${target.name}: ${selected.length} záznamov • ${affected} ks`
            : `Skopírované do ${target.name}: ${selected.length} záznamov • ${affected} ks`
    );
}

function syncScanTarget() {
    if (!window.flutterBridge || typeof window.flutterBridge.postMessage !== 'function') return;
    const binder = typeof getCurrentBinder === 'function' ? getCurrentBinder() : null;
    const name = binder ? String(binder.name || '') : '';
    if (name === lastScanTargetName) return;
    lastScanTargetName = name;
    try {
        window.flutterBridge.postMessage('setScanTarget:' + JSON.stringify({ name }));
    } catch (_) {}
}

function renderBinderSelector() {
    const binder = getCurrentBinder();
    const deck = (state.decks || []).find(item => item.id === state.currentDeckId);
    const label = document.getElementById('binder-picker-label');
    if (label) {
        if (libraryView === 'decks') {
            if (deck && typeof deckDisplayNameHtml === 'function') label.innerHTML = deckDisplayNameHtml(deck);
            else label.innerText = deck ? deck.name : 'Decky';
        } else {
            label.innerText = binder ? binder.name : 'Balíky';
        }
    }
    syncScanTarget();
    if (typeof syncLibraryPickerLayout === 'function') syncLibraryPickerLayout();
    if (typeof syncPickerGameIdentity === 'function') syncPickerGameIdentity();

    // Keep an open picker in sync when a binder/deck is renamed or created.
    const picker = document.getElementById('binder-modal');
    if (picker && picker.classList.contains('active')) {
        if (libraryView === 'decks' && typeof renderDeckPickerIfOpen === 'function') {
            renderDeckPickerIfOpen();
        } else {
            renderBinderPicker();
        }
    }
    schedulePickerWarmup();
}

function cardCountLabel(count) {
    if (count === 1) return 'karta';
    if (count >= 2 && count <= 4) return 'karty';
    return 'kariet';
}

function stackThumbnailHtml(src) {
    return `<img src="${src}" alt="" decoding="async" onerror="handleCardImageError(this)">`;
}

function pickerStackImageUris(binder) {
    const images = [];
    for (const card of Array.isArray(binder && binder.cards) ? binder.cards : []) {
        if (card && typeof card.imageUri === 'string' && card.imageUri.length > 0) {
            images.push(card.imageUri);
            if (images.length >= 3) break;
        }
    }
    return images;
}

function binderPickerSignature() {
    const parts = [String(state.currentBinderId || ''), String(libraryView || '')];
    (state.binders || []).forEach(binder => {
        parts.push([
            binder.id,
            binder.name,
            binderCardCount(binder),
            Math.round(binderTotalValue(binder) * 100),
            cardsGameMix(binder.cards),
            pickerStackImageUris(binder).join('|')
        ].join('~'));
    });
    (state.sharedBinders || []).forEach(binder => {
        const covers = Array.isArray(binder.coverImages)
            ? binder.coverImages.filter(Boolean).slice(0, 3)
            : [];
        parts.push([
            'shared',
            binder.id,
            binder.name,
            binder.ownerNickname,
            Number(binder.cardCount) || 0,
            Math.round((Number(binder.totalValue) || 0) * 100),
            covers.join('|')
        ].join('~'));
    });
    return parts.join('||');
}

// Prepare the hidden picker DOM (and its thumbnails) while the app is idle.
// The sheet can then open with every card preview already loaded at once.
function schedulePickerWarmup(delay = 180) {
    if (!stateHydrated) return;
    if (pickerWarmupTimer) clearTimeout(pickerWarmupTimer);
    pickerWarmupTimer = setTimeout(() => {
        pickerWarmupTimer = null;
        if (!stateHydrated) return;
        const run = () => {
            const modal = document.getElementById('binder-modal');
            if (!stateHydrated || (modal && modal.classList.contains('active'))) return;
            renderBinderPicker();
            if (typeof renderDeckPicker === 'function') renderDeckPicker();
        };
        if (typeof window.requestIdleCallback === 'function') {
            window.requestIdleCallback(run, { timeout: 800 });
        } else {
            run();
        }
    }, delay);
}

function renderBinderStack(binder) {
    const images = pickerStackImageUris(binder);

    if (images.length === 0) {
        return Array.from({ length: 3 }, () => '<span class="stack-placeholder"></span>').join('');
    }

    return Array.from({ length: 3 }, (_, index) => {
        const src = thumbnailImageSource(images[index % images.length]);
        return stackThumbnailHtml(src);
    }).join('');
}

function renderBinderPicker() {
    const container = document.getElementById('binder-picker-content');
    if (!container) return;
    const signature = binderPickerSignature();
    if (container.dataset.pickerSignature === signature && container.childElementCount > 0) {
        return;
    }

    container.innerHTML = state.binders.map(binder => {
        const isCurrent = binder.id === state.currentBinderId;
        const count = binderCardCount(binder);
        const total = binderTotalValue(binder);
        const game = cardsGameMix(binder.cards);
        const gameBadge = game ? gameIdentityTagHtml(game) : '';

        return `
            <div class="binder-card game-card ${game ? `game-${game}` : ''} ${isCurrent ? 'active' : ''}"
                 data-game="${game || 'none'}"
                 onclick="selectBinder(${jsString(binder.id)})"
                 role="button"
                 tabindex="0"
                 onkeydown="if(event.key==='Enter'||event.key===' '){event.preventDefault();selectBinder(${jsString(binder.id)});}">
                <div class="binder-card-top">
                    <div class="binder-card-name" title="${escapeHtml(binder.name)}">${escapeHtml(binder.name)}</div>
                    <button class="binder-edit-btn"
                            onclick="event.stopPropagation();openRenameBinder(${jsString(binder.id)})"
                            title="Premenovať balík"
                            aria-label="Premenovať balík">✎</button>
                </div>
                <div class="binder-card-meta">
                    <span class="binder-card-count">${count} ${cardCountLabel(count)}</span>
                    ${isCurrent ? '<span class="binder-current-badge">Aktuálny</span>' : ''}
                </div>
                <div class="binder-card-game-row">${gameBadge}</div>
                <div class="binder-card-stack">${renderBinderStack(binder)}</div>
                <div class="binder-card-total">${formatEur(total)}</div>
            </div>
        `;
    }).join('');
    container.dataset.pickerSignature = signature;

    renderSharedBinderPicker();
    if (typeof syncLibraryPickerLayout === 'function') syncLibraryPickerLayout();
    if (typeof syncPickerGameIdentity === 'function') syncPickerGameIdentity();
}

function syncPickerGameIdentity() {
    const modal = document.getElementById('binder-modal');
    if (!modal) return;
    const sheet = modal.querySelector('.modal-content');
    if (!sheet) return;
    let game = '';
    if (libraryView === 'decks') {
        const deck = (state.decks || []).find(item => item.id === state.currentDeckId);
        game = deck ? (deck.game === 'pokemon' ? 'pokemon' : 'mtg') : '';
    } else {
        const binder = typeof getCurrentBinder === 'function' ? getCurrentBinder() : null;
        game = binder ? cardsGameMix(binder.cards) : '';
    }
    sheet.dataset.game = game || 'none';
    const badge = document.getElementById('picker-game-badge');
    if (badge) badge.innerHTML = game ? gameIdentityTagHtml(game) : '';
}

function renderSharedBinderPicker() {
    const section = document.getElementById('shared-binder-picker');
    const grid = document.getElementById('shared-binder-grid');
    if (!section || !grid) return;

    if (libraryView === 'decks' || !Array.isArray(state.sharedBinders) || state.sharedBinders.length === 0) {
        section.classList.add('hidden');
        grid.innerHTML = '';
        return;
    }

    section.classList.remove('hidden');
    grid.innerHTML = state.sharedBinders.map(binder => {
        const images = Array.isArray(binder.coverImages)
            ? binder.coverImages.filter(Boolean).slice(0, 3)
            : [];
        const stack = images.length === 0
            ? Array.from({ length: 3 }, () => '<span class="stack-placeholder"></span>').join('')
            : Array.from({ length: 3 }, (_, index) => {
                const src = images[index % images.length];
                return stackThumbnailHtml(escapeHtml(src));
            }).join('');
        const count = Number(binder.cardCount) || 0;
        const total = Number(binder.totalValue) || 0;
        return `
            <div class="binder-card shared-binder-card"
                 onclick="openSharedBinderFromPicker(${jsString(binder.id || '')})"
                 role="button"
                 tabindex="0"
                 onkeydown="if(event.key==='Enter'||event.key===' '){event.preventDefault();openSharedBinderFromPicker(${jsString(binder.id || '')});}">
                <div class="shared-owner-badge">Od ${escapeHtml(binder.ownerNickname || 'kamoša')}</div>
                <div class="binder-card-name">${escapeHtml(binder.name || 'Balík')}</div>
                <div class="binder-card-meta">
                    <span>${count} ${cardCountLabel(count)}</span>
                </div>
                <div class="binder-card-stack">${stack}</div>
                <div class="binder-card-total">${formatEur(total)}</div>
            </div>
        `;
    }).join('');
}

function showBinderPicker() {
    if (libraryView === 'decks' && typeof renderDeckPicker === 'function') {
        renderDeckPicker();
    } else {
        renderBinderPicker();
    }
    if (typeof syncLibraryPickerLayout === 'function') syncLibraryPickerLayout();
    const modal = document.getElementById('binder-modal');
    modal.classList.remove('picker-ready');
    if (pickerSweepTimer) clearTimeout(pickerSweepTimer);
    modal.classList.add('active');
    // Resume the decorative game sweep only after the slide-up animation ends.
    pickerSweepTimer = setTimeout(() => {
        pickerSweepTimer = null;
        if (modal.classList.contains('active')) modal.classList.add('picker-ready');
    }, 330);
    // Let the sheet start its slide-up animation before the network refresh.
    scheduleSharedBinderSummariesRefresh();
}

function openCurrentActions() {
    if (libraryView === 'decks' && typeof openDeckActions === 'function') {
        openDeckActions(state.currentDeckId);
        return;
    }
    openBinderActions(state.currentBinderId);
}

function closeBinderPicker(event) {
    if (event && event.target !== event.currentTarget) return;
    if (pickerSweepTimer) {
        clearTimeout(pickerSweepTimer);
        pickerSweepTimer = null;
    }
    document.getElementById('binder-modal').classList.remove('active', 'picker-ready');
    if (pendingBinderRenderAfterPicker) {
        const token = binderRenderToken;
        pendingBinderRenderAfterPicker = false;
        requestAnimationFrame(() => {
            if (token !== binderRenderToken) return;
            if (document.getElementById('binder-modal')?.classList.contains('active')) return;
            renderBinder();
        });
    }
}

function selectBinder(binderId) {
    const binder = state.binders.find(b => b.id === binderId);
    if (!binder) return;

    state.currentBinderId = binderId;
    reorderMode = false;
    pendingBinderRenderAfterPicker = false;
    exitCardSelection(false);
    clearBinderFilter(false);
    saveStateDebounced();
    closeBinderPicker();
    renderBinderSelector();
    renderBinder();
    updateNav('nav-binder');
}

function openCreateBinder({ reuseEmpty = false } = {}) {
    const current = getCurrentBinder();
    const canReuse = reuseEmpty && current && state.binders.length === 1 && current.cards.length === 0;
    editingBinderId = canReuse ? current.id : null;

    const title = document.getElementById('binder-name-title');
    const hint = document.getElementById('binder-name-hint');
    const input = document.getElementById('binder-name-input');

    if (title) title.innerText = canReuse ? 'Prvý balík' : 'Nový balík';
    if (hint) hint.innerText = canReuse
        ? 'Pomenuj svoj prvý balík. Predvolený prázdny balík premenujeme.'
        : 'Zadaj názov nového balíka.';
    if (input) input.value = canReuse ? 'Moja zbierka' : '';
    document.getElementById('binder-name-modal').classList.add('active');
    setTimeout(() => {
        if (input) {
            input.focus();
            input.select();
        }
    }, 80);
}

function openRenameBinder(binderId) {
    const binder = state.binders.find(b => b.id === binderId);
    if (!binder) return;

    editingBinderId = binderId;

    const title = document.getElementById('binder-name-title');
    const hint = document.getElementById('binder-name-hint');
    const input = document.getElementById('binder-name-input');

    if (title) title.innerText = 'Premenovať balík';
    if (hint) hint.innerText = 'Zmeň názov balíka. Karty zostanú zachované.';
    if (input) input.value = binder.name;

    document.getElementById('binder-name-modal').classList.add('active');
    setTimeout(() => {
        if (input) {
            input.focus();
            input.select();
        }
    }, 80);
}

function renameCurrentBinder() {
    if (state.currentBinderId) openRenameBinder(state.currentBinderId);
}

function closeBinderNameModal(event) {
    if (event && event.target !== event.currentTarget) return;
    document.getElementById('binder-name-modal').classList.remove('active');
    editingBinderId = null;
}

function saveBinderName() {
    const input = document.getElementById('binder-name-input');
    const name = input ? input.value.trim() : '';
    if (!name) {
        showErrorToast('Zadaj názov balíka.');
        if (input) input.focus();
        return;
    }

    const wasPickerOpen = document.getElementById('binder-modal').classList.contains('active');
    const binderId = editingBinderId;

    if (binderId) {
        const binder = state.binders.find(b => b.id === binderId);
        if (!binder) {
            closeBinderNameModal();
            return;
        }

        binder.name = name;
        closeBinderNameModal();
        saveState();
        renderBinderSelector();
        renderBinder();
        if (wasPickerOpen) {
            renderBinderPicker();
            if (onboardingBinderFlow) {
                closeBinderPicker();
                onboardingBinderFlow = false;
            }
        }
        if (document.getElementById('binder-actions-modal').classList.contains('active')) {
            binderActionsId = binderId;
            renderBinderActions();
        }
        showToast(`Balík premenovaný na ${name}.`);
        return;
    }

    const newBinder = {
        id: 'binder_' + Date.now(),
        name,
        cards: [],
        priceHistory: [],
        sortMode: 'custom'
    };
    state.binders.push(newBinder);
    state.currentBinderId = newBinder.id;

    closeBinderNameModal();
    if (wasPickerOpen) closeBinderPicker();
    onboardingBinderFlow = false;
    saveState();
    renderBinderSelector();
    renderBinder();
    updateNav('nav-binder');
    showToast(`Balík ${name} vytvorený.`);
}

// --- Binder management ---
function openBinderActions(binderId) {
    const binder = state.binders.find(item => item.id === binderId);
    if (!binder) return;
    binderActionsId = binderId;
    renderBinderActions();
    document.getElementById('binder-actions-modal').classList.add('active');
}

function closeBinderActions(event) {
    if (event && event.target !== event.currentTarget) return;
    document.getElementById('binder-actions-modal').classList.remove('active');
    binderActionsId = null;
}

function renameBinderFromActions() {
    if (binderActionsId) openRenameBinder(binderActionsId);
}

function binderActionIcon(name) {
    const icons = {
        share: '<path d="M12 15V4"/><path d="m8 8 4-4 4 4"/><path d="M5 12v6a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2v-6"/>',
        send: '<path d="m21 3-7.2 18-3.6-7.2L3 10.2 21 3Z"/><path d="m10.2 13.8 4.3-4.3"/>',
        plus: '<path d="M12 5v14M5 12h14"/>',
        move: '<path d="M4 12h15"/><path d="m14 7 5 5-5 5"/>',
        moveOut: '<path d="M14 5h5v5"/><path d="M19 5l-8 8"/><path d="M19 14v4a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2h4"/>',
        csv: '<path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8Z"/><path d="M14 2v6h6"/><path d="M8 13h8M8 17h8M8 9h2"/>',
        pdf: '<path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8Z"/><path d="M14 2v6h6"/><rect x="8" y="12" width="8" height="6" rx="1"/>',
        empty: '<path d="M4 7h16"/><path d="M9 7V4h6v3"/><path d="m6 7 1 13h10l1-13"/><path d="M10 11v5M14 11v5"/>',
        delete: '<path d="M6 6l12 12M18 6 6 18"/>'
    };
    return `<span class="action-icon"><svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${icons[name] || icons.share}</svg></span>`;
}

function renderBinderActions() {
    const binder = state.binders.find(item => item.id === binderActionsId);
    const container = document.getElementById('binder-actions-content');
    if (!binder || !container) return;

    const pokemonCount = binder.cards
        .filter(card => gameClass(card.game) === 'pokemon')
        .reduce((sum, card) => sum + cardQuantity(card), 0);
    const mtgCount = binder.cards
        .filter(card => gameClass(card.game) === 'mtg')
        .reduce((sum, card) => sum + cardQuantity(card), 0);
    const totalCount = binderCardCount(binder);
    container.innerHTML = `
        <div class="binder-actions-summary">
            <div class="binder-actions-name-row">
                <div class="binder-actions-name">${escapeHtml(binder.name)}</div>
                <button class="binder-actions-edit" onclick="renameBinderFromActions()" title="Premenovať balík" aria-label="Premenovať balík">
                    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                        <path d="M12 20h9"/>
                        <path d="M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4Z"/>
                    </svg>
                </button>
            </div>
            <div class="binder-actions-meta">${totalCount} ${cardCountLabel(totalCount)} · ${pokemonCount} Pokémon · ${mtgCount} MTG</div>
        </div>
        <div class="settings-section">
            <div class="settings-section-title">Zdieľanie</div>
            <button class="action-row" onclick="shareBinderFromActions()">
                ${binderActionIcon('share')}
                <span>
                    <strong>${binder.sharedId ? 'Spravovať zdieľanie' : 'Zdieľať balík'}</strong>
                    <small>${binder.sharedId ? 'QR kód, Android share alebo zrušenie zdieľania.' : 'Pošli balík kamošovi cez QR alebo Android share menu.'}</small>
                </span>
            </button>
            <button class="action-row" onclick="sendBinderFromActions()">
                ${binderActionIcon('send')}
                <span>
                    <strong>Poslať balík</strong>
                    <small>Pošle kamošovi kópiu celého balíka bez tvojho mena. Pridá si ju medzi svoje balíky.</small>
                </span>
            </button>
        </div>
        <div class="settings-section">
            <div class="settings-section-title">Pridať z kolekcie</div>
            <button class="action-row" onclick="addAllCardsByGame('pokemon')">
                ${binderActionIcon('plus')}
                <span><strong>Pridať všetky Pokémon karty</strong><small>Skopíruje unikátne Pokémon karty z ostatných balíkov.</small></span>
            </button>
            <button class="action-row" onclick="addAllCardsByGame('mtg')">
                ${binderActionIcon('plus')}
                <span><strong>Pridať všetky MTG karty</strong><small>Skopíruje unikátne MTG karty z ostatných balíkov.</small></span>
            </button>
        </div>
        <div class="settings-section">
            <div class="settings-section-title">Presunúť alebo skopírovať</div>
            <button class="action-row" onclick="openMoveCardsModal()">
                ${binderActionIcon('move')}
                <span><strong>Presunúť / skopírovať karty…</strong><small>Podľa hry, edície, farby, typu (napr. zelené Land, biele MTG, Pokémon Trainer) alebo textu do iného balíka.</small></span>
            </button>
        </div>
        <div class="settings-section">
            <div class="settings-section-title">Export balíka</div>
            <button class="action-row" data-binder-export="csv" onclick="exportBinderCsv()">
                ${binderActionIcon('csv')}
                <span><strong>Exportovať CSV</strong><small>Zoznam kariet s edíciou, číslom, stavom a cenami v poradí ako v balíku.</small></span>
            </button>
            <button class="action-row" data-binder-export="pdf" onclick="exportBinderPdf()">
                ${binderActionIcon('pdf')}
                <span><strong>Exportovať PDF</strong><small>Karty ako obrázky s cenami, v poradí ako v balíku.</small></span>
            </button>
            <div id="binder-export-status" class="binder-export-status hidden" role="status" aria-live="polite"></div>
        </div>
        <div class="settings-section danger-section">
            <div class="settings-section-title">Nebezpečné akcie</div>
            <button class="action-row danger" onclick="emptyBinder()">
                ${binderActionIcon('empty')}
                <span><strong>Vyprázdniť balík</strong><small>Odstráni karty, ale balík zostane. Nevyužité údaje sa uvoľnia.</small></span>
            </button>
            <button class="action-row danger" onclick="deleteBinder()">
                ${binderActionIcon('delete')}
                <span><strong>Zmazať balík</strong><small>Odstráni balík aj jeho karty. Nevyužité údaje sa uvoľnia.</small></span>
            </button>
        </div>
    `;
    // Some older descriptions carried a second part after a dash; keep only
    // the concise first part in this modal.
    container.querySelectorAll('.action-row small').forEach(node => {
        const text = node.textContent || '';
        const cut = text.split(/\s+[–—-]\s+/)[0];
        if (cut !== text) node.textContent = cut;
    });
    if (binderExportBusy) setBinderExportBusy(true);
}

let moveCardsSourceId = '';

function cardMtgColors(card) {
    const colors = new Set();
    const add = list => {
        if (!Array.isArray(list)) return;
        list.forEach(color => {
            const value = String(color || '').toUpperCase();
            if (['W', 'U', 'B', 'R', 'G'].includes(value)) colors.add(value);
        });
    };
    add(card.colors);
    add(card.colorIdentity);
    if (colors.size === 0 && card.manaCost) {
        const symbols = String(card.manaCost).match(/\{[^}]+\}/g) || [];
        symbols.forEach(symbol => {
            const upper = symbol.toUpperCase();
            ['W', 'U', 'B', 'R', 'G'].forEach(color => {
                if (upper.includes(color)) colors.add(color);
            });
        });
    }
    return colors;
}

function cardPokemonCategory(card) {
    const pr = card.pokemonRules || {};
    const raw = String(pr.category || card.cardType || '').toLowerCase();
    if (raw.includes('trainer')) return 'trainer';
    if (raw.includes('energy')) return 'energy';
    if (raw.includes('pokemon') || raw.includes('pokémon')) return 'pokemon';
    return '';
}

function cardMatchesMoveFilter(card, filter) {
    const game = gameClass(card.game);
    if (filter.game && game !== filter.game) return false;
    if (filter.set && !cardMatchesSet(card, filter.set)) return false;
    if (filter.kind) {
        const kind = filter.kind;
        if (kind.startsWith('mtg-color-')) {
            if (game !== 'mtg') return false;
            const wanted = kind.slice('mtg-color-'.length);
            const colors = cardMtgColors(card);
            if (wanted === 'C') {
                if (colors.size > 0) return false;
            } else if (!colors.has(wanted)) {
                return false;
            }
        } else if (kind.startsWith('mtg-type-')) {
            if (game !== 'mtg') return false;
            const type = kind.slice('mtg-type-'.length);
            const typeLine = String(card.typeLine || '').toLowerCase();
            if (!typeLine) return false;
            const pattern = new RegExp('\\b' + type.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '\\b', 'i');
            if (!pattern.test(typeLine)) return false;
        } else if (kind.startsWith('poke-cat-')) {
            if (game !== 'pokemon') return false;
            if (cardPokemonCategory(card) !== kind.slice('poke-cat-'.length)) return false;
        } else if (kind.startsWith('poke-trainer-')) {
            if (game !== 'pokemon') return false;
            if (cardPokemonCategory(card) !== 'trainer') return false;
            const pr = card.pokemonRules || {};
            const trainerType = String(pr.trainerType || '').toLowerCase();
            if (!trainerType.includes(kind.slice('poke-trainer-'.length))) return false;
        } else if (kind.startsWith('poke-type-')) {
            if (game !== 'pokemon') return false;
            const wanted = kind.slice('poke-type-'.length).toLowerCase();
            const pr = card.pokemonRules || {};
            const types = Array.isArray(pr.types)
                ? pr.types.map(type => String(type || '').toLowerCase())
                : [];
            if (!types.includes(wanted)) return false;
        }
    }
    if (filter.rarity) {
        if (normalizeFilterText(normalizeRarity(card.rarity)) !== normalizeFilterText(filter.rarity)) {
            return false;
        }
    }
    if (filter.finish) {
        const wantedFinish = normalizeFinish(filter.finish);
        const finishes = finishList(card).map(normalizeFinish).filter(Boolean);
        const fallbackFinish = primaryFinish(card) || 'normal';
        const matched = finishes.includes(wantedFinish) || fallbackFinish === wantedFinish;
        if (!matched) return false;
    }
    if (filter.language) {
        if (normalizeLanguage(card.language) !== normalizeLanguage(filter.language)) {
            return false;
        }
    }
    if (filter.text) {
        const tokens = normalizeFilterText(filter.text).trim().split(/\s+/).filter(Boolean);
        if (tokens.length > 0) {
            const haystack = cardFilterText(card);
            if (!tokens.every(token => haystack.includes(token))) return false;
        }
    }
    if (filter.priceMode) {
        const amount = parseMovePriceAmount(filter.priceAmount);
        // An invalid/empty amount must never silently disable the filter and
        // match every card.
        if (amount === null) return false;
        const rawValue = cardEurValue(card);
        const value = rawValue > 0 ? rawValue : 0;
        const valueCents = Math.round(value * 100);
        const amountCents = Math.round(amount * 100);
        // Cards without a price are treated as 0 €: they belong in
        // "X € or less" (a cheaper basket should also catch unpriced cards),
        // but not in positive "X € or more" / "equal to X €" bands.
        const mode = filter.priceMode === 'lt' ? 'lte'
            : (filter.priceMode === 'gt' ? 'gte' : filter.priceMode);
        if (mode === 'lte' && valueCents > amountCents) return false;
        if (mode === 'gte') {
            if (rawValue <= 0 && amount > 0) return false;
            if (valueCents < amountCents) return false;
        }
        if (mode === 'eq') {
            if (rawValue <= 0 && amount > 0) return false;
            if (valueCents !== amountCents) return false;
        }
    }
    return true;
}

function parseMovePriceAmount(raw) {
    let text = String(raw ?? '')
        .trim()
        .replace(/\s+/g, '')
        .replace(/€/g, '')
        .replace(/eur/gi, '');
    if (!text) return null;
    // Accept both decimal comma and decimal dot, plus common thousands forms
    // like "1.234,56" or "1,234.56".
    const lastComma = text.lastIndexOf(',');
    const lastDot = text.lastIndexOf('.');
    if (lastComma >= 0 && lastDot >= 0) {
        if (lastComma > lastDot) {
            text = text.replace(/\./g, '').replace(',', '.');
        } else {
            text = text.replace(/,/g, '');
        }
    } else if (lastComma >= 0) {
        const parts = text.split(',');
        if (parts.length === 2) {
            text = `${parts[0]}.${parts[1]}`;
        } else if (parts.slice(1).every(part => part.length === 3)) {
            text = parts.join('');
        } else {
            return null;
        }
    } else if ((text.match(/\./g) || []).length > 1) {
        const parts = text.split('.');
        if (!parts.slice(1).every(part => part.length === 3)) return null;
        text = parts.join('');
    }
    if (!/^\d+(\.\d+)?$/.test(text)) return null;
    const value = Number(text);
    if (!Number.isFinite(value) || value < 0) return null;
    return value;
}

function moveCardsFilterFromModal() {
    const valueOf = id => {
        const node = document.getElementById(id);
        return node ? String(node.value || '').trim() : '';
    };
    return {
        game: valueOf('move-filter-game'),
        kind: valueOf('move-filter-kind'),
        set: valueOf('move-filter-set'),
        text: valueOf('move-filter-text'),
        priceMode: valueOf('move-filter-price-mode'),
        priceAmount: valueOf('move-filter-price-amount')
    };
}

function matchingMoveCards(source) {
    if (!source) return [];
    const filter = moveCardsFilterFromModal();
    return source.cards.filter(card => cardMatchesMoveFilter(card, filter));
}

function updateMoveCardsPreview() {
    const source = state.binders.find(binder => binder.id === moveCardsSourceId);
    const preview = document.getElementById('move-cards-preview');
    if (!source || !preview) return;
    const filter = moveCardsFilterFromModal();
    if (filter.priceMode && parseMovePriceAmount(filter.priceAmount) === null) {
        preview.innerText = 'Zadaj platnú sumu pre cenový filter (napr. 0,11 alebo 0.11).';
        ['move-cards-move-btn', 'move-cards-copy-btn'].forEach(id => {
            const button = document.getElementById(id);
            if (button) button.disabled = true;
        });
        return;
    }
    const matching = matchingMoveCards(source);
    const copies = matching.reduce((sum, card) => sum + cardQuantity(card), 0);
    preview.innerText = `Zodpovedá ${matching.length} záznamov • ${copies} ks`;
    ['move-cards-move-btn', 'move-cards-copy-btn'].forEach(id => {
        const button = document.getElementById(id);
        if (button) button.disabled = matching.length === 0;
    });
}

function syncMoveFilterOptions({ resetKind = false, resetSet = false } = {}) {
    const source = state.binders.find(binder => binder.id === moveCardsSourceId);
    const gameNode = document.getElementById('move-filter-game');
    if (!gameNode) return;
    const game = String(gameNode.value || '').trim();

    const kindSelect = document.getElementById('move-filter-kind');
    if (kindSelect) {
        const html = moveCardsKindOptions(game);
        if (kindSelect.dataset.optionsKey !== html) {
            kindSelect.innerHTML = html;
            kindSelect.dataset.optionsKey = html;
        }
        const kindOptions = kindSelect.options ? Array.from(kindSelect.options) : [];
        if (resetKind || !kindOptions.some(option => option.value === kindSelect.value)) {
            kindSelect.value = '';
        }
    }

    const setSelect = document.getElementById('move-filter-set');
    if (setSelect) {
        const previousSet = resetSet ? '' : String(setSelect.value || '');
        const sets = source ? collectBinderSetOptions(source.cards, game) : [];
        setSelectOptions(setSelect, sets, 'Všetky edície', previousSet);
    }
    refreshThemedSelects();
}

function handleMoveFilterGameChange() {
    syncMoveFilterOptions({ resetKind: true, resetSet: true });
    updateMoveCardsPreview();
}

function openMoveCardsModal() {
    const source = state.binders.find(binder => binder.id === binderActionsId) || getCurrentBinder();
    if (!source) return;
    moveCardsSourceId = source.id;
    const others = state.binders.filter(binder => binder.id !== source.id);
    const content = document.getElementById('move-cards-content');
    const modal = document.getElementById('move-cards-modal');
    const subtitle = document.getElementById('move-cards-subtitle');
    if (!content || !modal) return;
    if (subtitle) {
        subtitle.innerText = `Zdroj: ${source.name} • ${binderCardCount(source)} ks`;
    }
    if (others.length === 0) {
        content.innerHTML = `
            <p class="settings-note">Na presun alebo skopírovanie potrebuješ druhý balík. Vytvor ho v ponuke Balíky a skús znova.</p>
            <div style="display:flex; justify-content:flex-end; margin-top:12px;">
                <button class="btn-secondary" type="button" onclick="closeMoveCardsModal()">Zavrieť</button>
            </div>
        `;
        closeBinderActions();
        modal.classList.add('active');
        return;
    }
    content.innerHTML = `
        <div class="move-cards-form" style="display:flex; flex-direction:column; gap:10px;">
            <div>
                <label class="field-label" for="move-filter-game">Hra</label>
                <select id="move-filter-game" class="text-input" onchange="handleMoveFilterGameChange()" style="width:100%;">
                    <option value="">Všetky hry</option>
                    <option value="pokemon">Pokémon</option>
                    <option value="mtg">MTG</option>
                </select>
            </div>
            <div>
                <label class="field-label" for="move-filter-kind">Farba / typ / kategória</label>
                <select id="move-filter-kind" class="text-input" onchange="updateMoveCardsPreview()" style="width:100%;"></select>
            </div>
            <div>
                <label class="field-label" for="move-filter-set">Edícia (set)</label>
                <select id="move-filter-set" class="text-input" onchange="updateMoveCardsPreview()" style="width:100%;"></select>
            </div>
            <div>
                <label class="field-label" for="move-filter-text">Názov alebo text karty</label>
                <input id="move-filter-text" class="text-input" type="text" autocomplete="off"
                       placeholder="napr. flying, treasure, charizard…"
                       oninput="updateMoveCardsPreview()" style="width:100%;">
            </div>
            <div>
                <label class="field-label" for="move-filter-price-mode">Cena karty</label>
                <div style="display:flex; gap:8px; align-items:stretch;">
                    <select id="move-filter-price-mode" class="text-input" onchange="updateMoveCardsPreview()" style="flex:1 1 auto; min-width:0;">
                        <option value="">Bez obmedzenia ceny</option>
                        <option value="lte">Cena je menej alebo rovnako (≤, aj bez ceny)</option>
                        <option value="gte">Cena je viac alebo rovnako (≥)</option>
                        <option value="eq">Cena sa rovná (=)</option>
                    </select>
                    <div style="position:relative; flex:0 0 126px;">
                        <input id="move-filter-price-amount" class="text-input" type="text"
                               inputmode="decimal" autocomplete="off" placeholder="napr. 0,11"
                               oninput="updateMoveCardsPreview()"
                               style="width:100%; padding-right:30px;">
                        <span style="position:absolute; right:12px; top:50%; transform:translateY(-50%); color:var(--text-muted); font-weight:700; pointer-events:none;">€</span>
                    </div>
                </div>
            </div>
            <div>
                <label class="field-label" for="move-target-binder">Cieľový balík</label>
                <select id="move-target-binder" class="text-input" style="width:100%;">
                    <option value="">— vyber balík —</option>
                    ${others.map(binder => `<option value="${escapeHtml(binder.id)}">${escapeHtml(binder.name)} (${binderCardCount(binder)} ks)</option>`).join('')}
                </select>
            </div>
            <div id="move-cards-preview" style="font-size:12px; color:var(--text-muted); font-weight:700;"></div>
            <div style="display:flex; flex-direction:column; gap:8px; margin-top:4px;">
                <button id="move-cards-move-btn" class="btn-primary" type="button" onclick="applyMoveOrCopyCards('move')">Presunúť do cieľového balíka</button>
                <button id="move-cards-copy-btn" class="btn-secondary" type="button" onclick="applyMoveOrCopyCards('copy')">Skopírovať do cieľového balíka</button>
            </div>
        </div>
    `;
    enhanceThemedSelects(content);
    closeBinderActions();
    modal.classList.add('active');
    syncMoveFilterOptions();
    updateMoveCardsPreview();
}

function closeMoveCardsModal(event) {
    if (event && event.target !== event.currentTarget) return;
    const modal = document.getElementById('move-cards-modal');
    if (modal) modal.classList.remove('active');
    moveCardsSourceId = '';
}

function applyMoveOrCopyCards(mode) {
    const source = state.binders.find(binder => binder.id === moveCardsSourceId);
    const targetNode = document.getElementById('move-target-binder');
    const targetId = targetNode ? String(targetNode.value || '') : '';
    if (!source) return;
    const target = state.binders.find(binder => binder.id === targetId && binder.id !== source.id);
    if (!target) {
        showErrorToast('Vyber cieľový balík.');
        return;
    }
    const filter = moveCardsFilterFromModal();
    if (filter.priceMode && parseMovePriceAmount(filter.priceAmount) === null) {
        showErrorToast('Zadaj platnú sumu pre cenový filter (napr. 0,11 alebo 0.11).');
        return;
    }
    const matching = matchingMoveCards(source);
    if (matching.length === 0) {
        showErrorToast('Filtru nezodpovedá žiadna karta.');
        return;
    }
    let affected = 0;
    if (mode === 'move') {
        const moved = new Set(matching);
        matching.forEach(card => {
            const count = cardQuantity(card);
            addCardEntryToBinder(target, card, { count });
            affected += count;
        });
        source.cards = source.cards.filter(card => !moved.has(card));
    } else {
        matching.forEach(card => {
            const count = cardQuantity(card);
            addCardEntryToBinder(target, card, { count });
            affected += count;
        });
    }
    cleanupOrphanData();
    saveState();
    renderBinderSelector();
    renderBinder(true);
    if (document.getElementById('binder-modal').classList.contains('active')) {
        renderBinderPicker();
    }
    closeMoveCardsModal();
    showBriefToast(
        mode === 'move'
            ? `Presunuté do ${target.name}: ${matching.length} záznamov • ${affected} ks`
            : `Skopírované do ${target.name}: ${matching.length} záznamov • ${affected} ks`
    );
}

function uniqueBinderName(base) {
    let name = base;
    let index = 2;
    while (state.binders.some(binder => binder.name === name)) {
        name = `${base} ${index}`;
        index += 1;
    }
    return name;
}

function addAllCardsByGame(game) {
    const binder = state.binders.find(item => item.id === binderActionsId);
    if (!binder) return;

    const existing = new Set(binder.cards.map(cardKey));
    const seen = new Set();
    const cardsToAdd = [];

    state.binders.forEach(source => {
        if (source.id === binder.id) return;
        source.cards.forEach(card => {
            if (gameClass(card.game) !== game) return;
            const key = cardKey(card);
            if (existing.has(key) || seen.has(key)) return;
            seen.add(key);
            cardsToAdd.push(card);
        });
    });

    const gameLabel = game === 'mtg' ? 'MTG' : 'Pokémon';
    if (cardsToAdd.length === 0) {
        showErrorToast(`V kolekcii nie sú ďalšie ${gameLabel} karty.`);
        return;
    }

    askConfirm(
        `Pridať všetky ${gameLabel} karty do balíka „${binder.name}“? Skopíruje sa ${cardsToAdd.length} unikátnych kariet z ostatných balíkov.`,
        () => {
            const target = state.binders.find(item => item.id === binder.id);
            if (!target) return;
            const targetKeys = new Set(target.cards.map(cardKey));
            let added = 0;
            cardsToAdd.forEach(card => {
                const key = cardKey(card);
                if (targetKeys.has(key)) return;
                targetKeys.add(key);
                target.cards.push({ ...card, addedAt: new Date().toISOString() });
                added += 1;
            });
            if (added === 0) {
                showErrorToast(`V kolekcii nie sú ďalšie ${gameLabel} karty.`);
                return;
            }
            saveState();
            renderBinderSelector();
            renderBinder();
            if (document.getElementById('binder-modal').classList.contains('active')) renderBinderPicker();
            closeBinderActions();
            showToast(`Pridaných ${added} kariet.`);
        },
        {
            title: 'Pridať z kolekcie',
            confirmLabel: 'Pridať karty',
            tone: 'primary'
        }
    );
}

function emptyBinder() {
    const binder = state.binders.find(item => item.id === binderActionsId);
    if (!binder) return;
    askConfirm(
        `Vyprázdniť balík „${binder.name}“? Balík zostane, odstránia sa z neho všetky karty.`,
        () => {
            binder.cards = [];
            binder.priceHistory = [];
            cleanupOrphanData();
            saveState();
            renderBinderSelector();
            renderBinder();
            closeBinderActions();
            showErrorToast(`Balík ${binder.name} je prázdny.`);
        }
    );
}

function deleteBinder() {
    const binder = state.binders.find(item => item.id === binderActionsId);
    if (!binder) return;
    askConfirm(
        `Zmazať balík „${binder.name}“ aj s kartami? Táto akcia sa nedá vrátiť.`,
        () => {
            if (binder.sharedId && window.flutterBridge) {
                window.flutterBridge.postMessage('stopShared:' + JSON.stringify({ id: binder.sharedId }));
            }
            state.binders = state.binders.filter(item => item.id !== binder.id);
            if (state.binders.length === 0) {
                state.binders.push({
                    id: 'binder_1',
                    name: DEFAULT_BINDER_NAME,
                    cards: [],
                    priceHistory: [],
                    sortMode: 'custom'
                });
            }
            if (!state.binders.some(item => item.id === state.currentBinderId)) {
                state.currentBinderId = state.binders[0].id;
            }

            cleanupOrphanData();
            saveState();
            renderBinderSelector();
            renderBinder();
            updateNav('nav-binder');
            closeBinderActions();
            showToast(`Balík ${binder.name} bol zmazaný.`);
        }
    );
}

let confirmAction = null;

function askConfirm(message, action, { title = 'Potvrdenie', confirmLabel = 'Potvrdiť', tone = 'danger' } = {}) {
    confirmAction = action;
    const titleNode = document.getElementById('confirm-title');
    if (titleNode) titleNode.innerText = title;
    const messageNode = document.getElementById('confirm-message');
    if (messageNode) messageNode.innerText = message;
    const okButton = document.getElementById('confirm-ok');
    if (okButton) {
        const primary = tone === 'primary';
        okButton.innerText = confirmLabel;
        okButton.classList.toggle('btn-primary', primary);
        okButton.classList.toggle('btn-danger', !primary);
    }
    document.getElementById('confirm-modal').classList.add('active');
}

function closeConfirm(event) {
    if (event && event.target !== event.currentTarget) return;
    document.getElementById('confirm-modal').classList.remove('active');
    confirmAction = null;
}

function runConfirmAction() {
    const action = confirmAction;
    confirmAction = null;
    document.getElementById('confirm-modal').classList.remove('active');
    if (action) action();
}

function cleanupOrphanData() {
    const referenced = new Set();
    state.binders.forEach(binder => binder.cards.forEach(card => referenced.add(cardKey(card))));

    // Search results are only a temporary preview. When the search sheet is
    // closed, drop anything that no binder references so its card JSON can be
    // garbage-collected.
    const searchOpen = document.getElementById('search-modal')?.classList.contains('active');
    if (!searchOpen) {
        state.searchResults = (state.searchResults || []).filter(card =>
            referenced.has(cardKey(card)) || previewCardId === card.id
        );
    }

    if (state.cardCache && typeof state.cardCache === 'object') {
        Object.keys(state.cardCache).forEach(key => {
            if (!referenced.has(key)) delete state.cardCache[key];
        });
    }
}

// --- Price history ---
function formatChartMoney(value) {
    return formatEur(value);
}

function formatChartDate(timestamp) {
    const date = new Date(timestamp);
    return `${date.getDate()}. ${date.getMonth() + 1}.`;
}

function dayCountLabel(days) {
    if (days <= 0) return 'dnes';
    if (days === 1) return '1 deň';
    if (days >= 2 && days <= 4) return `${days} dni`;
    return `${days} dní`;
}

function recordPriceSnapshot(card, price) {
    const value = Number(price);
    if (!card || !Number.isFinite(value) || value <= 0) return;

    const now = new Date();
    const today = now.toISOString().slice(0, 10);
    if (!Array.isArray(card.priceHistory)) card.priceHistory = [];

    const existing = card.priceHistory.find(point => point && point.date === today);
    if (existing) {
        existing.price = value;
        existing.source = 'local';
    } else {
        card.priceHistory.push({ date: today, price: value, source: 'local' });
    }

    const cutoff = new Date(now.getTime() - 31 * 86400000).toISOString().slice(0, 10);
    card.priceHistory = card.priceHistory
        .filter(point => point && point.date >= cutoff && Number.isFinite(Number(point.price)))
        .map(point => ({
            date: String(point.date),
            price: Number(point.price),
            source: point.source === 'cardmarket' ? 'cardmarket' : 'local'
        }))
        .sort((a, b) => a.date.localeCompare(b.date))
        .slice(-40);
}

function renderPriceHistory(card) {
    if (!card) return '';

    if (card.detailsLoaded === false) {
        return `
            <div class="price-history">
                <div class="price-history-header">
                    <div class="price-history-title">Vývoj ceny</div>
                </div>
                <div class="price-history-empty">Načítavam históriu ceny...</div>
            </div>
        `;
    }

    const currentPrice = cardEurValue(card, card.currentPrice ?? card.price ?? 0);
    let points = Array.isArray(card.priceHistory)
        ? card.priceHistory
            .map(point => ({
                t: Date.parse(String(point.date) + 'T00:00:00'),
                p: cardEurValue(card, point.price),
                source: point.source === 'cardmarket' ? 'cardmarket' : 'local'
            }))
            .filter(point => Number.isFinite(point.t) && Number.isFinite(point.p) && point.p > 0)
            .sort((a, b) => a.t - b.t)
        : [];

    if (points.length === 0 && currentPrice > 0) {
        points = [{ t: Date.now(), p: currentPrice, source: 'local' }];
    }

    if (points.length === 0) {
        const languageNote = normalizeLanguage(card.language) !== 'en'
            ? '<div class="price-history-note">Pre japonské, čínske a kórejské karty TCGdex cenu zatiaľ neposkytuje.</div>'
            : '';
        return `
            <div class="price-history">
                <div class="price-history-header">
                    <div class="price-history-title">Vývoj ceny</div>
                </div>
                <div class="price-history-empty">História ceny zatiaľ nie je dostupná.</div>
                ${languageNote}
            </div>
        `;
    }

    const hasCardmarket = points.some(point => point.source === 'cardmarket');
    const prices = points.map(point => point.p);
    let minPrice = Math.min(...prices);
    let maxPrice = Math.max(...prices);
    if (minPrice === maxPrice) {
        const padding = Math.max(minPrice * 0.1, 0.01);
        minPrice = Math.max(0, minPrice - padding);
        maxPrice += padding;
    } else {
        const padding = (maxPrice - minPrice) * 0.15;
        minPrice = Math.max(0, minPrice - padding);
        maxPrice += padding;
    }

    let minTime = points[0].t;
    let maxTime = points[points.length - 1].t;
    if (minTime === maxTime) {
        minTime -= 86400000;
        maxTime += 86400000;
    }

    const width = 320;
    const height = 150;
    const left = 44;
    const right = 10;
    const top = 14;
    const bottom = 26;
    const plotWidth = width - left - right;
    const plotHeight = height - top - bottom;

    const xFor = time => left + ((time - minTime) / (maxTime - minTime)) * plotWidth;
    const yFor = price => top + (1 - (price - minPrice) / (maxPrice - minPrice)) * plotHeight;

    const linePoints = points.map((point, index) => {
        const x = xFor(point.t).toFixed(1);
        const y = yFor(point.p).toFixed(1);
        return `${index === 0 ? 'M' : 'L'} ${x} ${y}`;
    }).join(' ');
    const areaPoints = `${linePoints} L ${xFor(points[points.length - 1].t).toFixed(1)} ${height - bottom} L ${xFor(points[0].t).toFixed(1)} ${height - bottom} Z`;

    const gridLines = [0, 0.5, 1].map(ratio => {
        const y = (top + ratio * plotHeight).toFixed(1);
        return `<line x1="${left}" y1="${y}" x2="${width - right}" y2="${y}" stroke="rgba(148,163,184,0.14)" stroke-width="1"/>`;
    }).join('');

    const dots = points.map((point, index) => {
        const show = points.length <= 12 || index === 0 || index === points.length - 1;
        if (!show) return '';
        const x = xFor(point.t).toFixed(1);
        const y = yFor(point.p).toFixed(1);
        return `<circle cx="${x}" cy="${y}" r="3" fill="#10b981" stroke="#16161a" stroke-width="1.5"><title>${formatChartDate(point.t)}: ${formatChartMoney(point.p)}</title></circle>`;
    }).join('');

    const firstLabel = formatChartDate(points[0].t);
    const lastLabel = formatChartDate(points[points.length - 1].t);
    const spanDays = Math.round((maxTime - minTime) / 86400000);
    const midLabel = spanDays >= 10
        ? `<text x="${(left + plotWidth / 2).toFixed(1)}" y="${height - 8}" text-anchor="middle" fill="#94a3b8" font-size="8">${formatChartDate((minTime + maxTime) / 2)}</text>`
        : '';
    const xLabels = points.length >= 2
        ? `<text x="${left}" y="${height - 8}" text-anchor="start" fill="#94a3b8" font-size="8">${firstLabel}</text>
           <text x="${width - right}" y="${height - 8}" text-anchor="end" fill="#94a3b8" font-size="8">${lastLabel}</text>
           ${midLabel}`
        : `<text x="${(width / 2).toFixed(1)}" y="${height - 8}" text-anchor="middle" fill="#94a3b8" font-size="8">Dnes</text>`;

    const firstPrice = points[0].p;
    const lastPrice = points[points.length - 1].p;
    const change = firstPrice > 0 ? ((lastPrice - firstPrice) / firstPrice) * 100 : 0;
    const hasChange = points.length >= 2;
    const changeClass = change >= 0 ? 'up' : 'down';
    const changeText = `${change >= 0 ? '▲' : '▼'} ${Math.abs(change).toFixed(1)} %`;

    const subtitle = points.length === 1
        ? 'Prvé meranie'
        : `${dayCountLabel(spanDays)} · ${hasCardmarket ? 'Cardmarket trend' : 'Lokálne merania'}`;

    const note = points.length === 1
        ? 'Graf sa doplní pri ďalšej aktualizácii ceny.'
        : (hasCardmarket
            ? 'Staršie body sú 30/7/1-dňové priemery Cardmarketu, novšie sa ukladajú pri aktualizácii cien.'
            : 'Graf sa dopĺňa pri každej aktualizácii ceny.');

    const singleLine = points.length === 1
        ? `<line x1="${left}" y1="${yFor(points[0].p).toFixed(1)}" x2="${width - right}" y2="${yFor(points[0].p).toFixed(1)}" stroke="#10b981" stroke-width="2" stroke-dasharray="5 5" opacity="0.55"/>`
        : '';

    return `
        <div class="price-history">
            <div class="price-history-header">
                <div>
                    <div class="price-history-title">Vývoj ceny</div>
                    <div class="price-history-subtitle">${subtitle}</div>
                </div>
                ${hasChange ? `<div class="price-history-change ${changeClass}">${changeText}</div>` : ''}
            </div>
            <svg class="price-chart" viewBox="0 0 ${width} ${height}" role="img" aria-label="Vývoj ceny karty">
                <defs>
                    <linearGradient id="priceChartGradient" x1="0" y1="0" x2="0" y2="1">
                        <stop offset="0%" stop-color="#10b981" stop-opacity="0.3"/>
                        <stop offset="100%" stop-color="#10b981" stop-opacity="0"/>
                    </linearGradient>
                </defs>
                ${gridLines}
                <text x="2" y="${top + 4}" fill="#94a3b8" font-size="8">${formatChartMoney(maxPrice)}</text>
                <text x="2" y="${height - bottom + 4}" fill="#94a3b8" font-size="8">${formatChartMoney(minPrice)}</text>
                ${singleLine}
                ${points.length >= 2 ? `<path d="${areaPoints}" fill="url(#priceChartGradient)"/>` : ''}
                ${points.length >= 2 ? `<path d="${linePoints}" fill="none" stroke="#10b981" stroke-width="2" stroke-linejoin="round" stroke-linecap="round"/>` : ''}
                ${dots}
                ${xLabels}
            </svg>
            <div class="price-history-note">${note}</div>
        </div>
    `;
}

function historyFromEntries(entries) {
    const dates = new Set();
    entries.forEach(({ card }) => {
        (card.priceHistory || []).forEach(point => dates.add(point.date));
    });
    const today = new Date().toISOString().slice(0, 10);
    dates.add(today);

    const sortedDates = Array.from(dates).sort().slice(-60);
    const points = [];

    sortedDates.forEach(date => {
        let total = 0;
        entries.forEach(({ card }) => {
            const history = (card.priceHistory || []).slice().sort((a, b) => a.date.localeCompare(b.date));
            let price = 0;
            for (const point of history) {
                if (point.date <= date) price = point.price;
                else break;
            }
            if (price <= 0 && history.length > 0) price = history[0].price;
            if (price <= 0) price = Number(card.currentPrice) || 0;
            total += cardEurValue(card, price);
        });
        if (total > 0) points.push({ date, price: total, source: 'local' });
    });

    return points;
}

function mergeHistory(existing, computed) {
    const byDate = new Map();
    (computed || []).forEach(point => byDate.set(point.date, point));
    (existing || []).forEach(point => byDate.set(point.date, point));
    return Array.from(byDate.values())
        .sort((a, b) => a.date.localeCompare(b.date))
        .slice(-60);
}

function ensureValueHistory() {
    state.binders.forEach(binder => {
        const entries = binder.cards.map(card => ({ binder, card }));
        binder.priceHistory = mergeHistory(
            binder.priceHistory,
            historyFromEntries(entries)
        );
    });

    const allEntries = [];
    state.binders.forEach(binder => {
        binder.cards.forEach(card => allEntries.push({ binder, card }));
    });
    state.collectionHistory = mergeHistory(
        state.collectionHistory,
        historyFromEntries(allEntries)
    );
}

function recordValueSnapshot(history, value) {
    const price = Number(value) || 0;
    if (!Array.isArray(history) || price <= 0) return;
    const today = new Date().toISOString().slice(0, 10);
    const existing = history.find(point => point.date === today);
    if (existing) {
        existing.price = price;
    } else {
        history.push({ date: today, price, source: 'local' });
    }
    history.sort((a, b) => a.date.localeCompare(b.date));
    if (history.length > 60) history.splice(0, history.length - 60);
}

function recordValueSnapshots() {
    let collectionTotal = 0;
    state.binders.forEach(binder => {
        const total = binder.cards.reduce(
            (sum, card) => sum + cardEurValue(card),
            0
        );
        recordValueSnapshot(binder.priceHistory, total);
        collectionTotal += total;
    });
    recordValueSnapshot(state.collectionHistory, collectionTotal);
}

function recordValueSnapshotsDebounced() {
    clearTimeout(valueSnapshotTimer);
    valueSnapshotTimer = setTimeout(() => {
        recordValueSnapshots();
        saveStateDebounced();
    }, 1200);
}

function renderValueChart(points, { title, subtitle = '', emptyText = 'História hodnoty sa dopĺňa pri aktualizácii cien.', color = '#3b82f6', chartId = 'valueChart' } = {}) {
    const clean = (points || [])
        .map(point => ({
            t: Date.parse(String(point.date) + 'T00:00:00'),
            p: Number(point.price),
            date: point.date
        }))
        .filter(point => Number.isFinite(point.t) && Number.isFinite(point.p) && point.p > 0)
        .sort((a, b) => a.t - b.t);

    if (clean.length === 0) {
        return `
            <div class="value-chart-card">
                <div class="value-chart-head">
                    <div class="value-chart-title">${escapeHtml(title)}</div>
                </div>
                <div class="value-chart-empty">${escapeHtml(emptyText)}</div>
            </div>
        `;
    }

    const width = 320;
    const height = 132;
    const left = 42;
    const right = 10;
    const top = 12;
    const bottom = 24;
    const plotWidth = width - left - right;
    const plotHeight = height - top - bottom;

    let minPrice = Math.min(...clean.map(point => point.p));
    let maxPrice = Math.max(...clean.map(point => point.p));
    if (minPrice === maxPrice) {
        const padding = Math.max(minPrice * 0.08, 0.01);
        minPrice = Math.max(0, minPrice - padding);
        maxPrice += padding;
    } else {
        const padding = (maxPrice - minPrice) * 0.12;
        minPrice = Math.max(0, minPrice - padding);
        maxPrice += padding;
    }

    let minTime = clean[0].t;
    let maxTime = clean[clean.length - 1].t;
    if (minTime === maxTime) {
        minTime -= 86400000;
        maxTime += 86400000;
    }

    const xFor = time => left + ((time - minTime) / (maxTime - minTime)) * plotWidth;
    const yFor = price => top + (1 - (price - minPrice) / (maxPrice - minPrice)) * plotHeight;

    const linePoints = clean.map((point, index) =>
        `${index === 0 ? 'M' : 'L'} ${xFor(point.t).toFixed(1)} ${yFor(point.p).toFixed(1)}`
    ).join(' ');
    const areaPoints = `${linePoints} L ${xFor(clean[clean.length - 1].t).toFixed(1)} ${height - bottom} L ${xFor(clean[0].t).toFixed(1)} ${height - bottom} Z`;

    const gridLines = [0, 0.5, 1].map(ratio => {
        const y = (top + ratio * plotHeight).toFixed(1);
        return `<line x1="${left}" y1="${y}" x2="${width - right}" y2="${y}" stroke="rgba(148,163,184,0.14)" stroke-width="1"/>`;
    }).join('');

    const dots = clean.map((point, index) => {
        if (clean.length > 12 && index !== 0 && index !== clean.length - 1) return '';
        return `<circle cx="${xFor(point.t).toFixed(1)}" cy="${yFor(point.p).toFixed(1)}" r="2.6" fill="${color}" stroke="#16161a" stroke-width="1.4"><title>${formatChartDate(point.t)}: ${formatChartMoney(point.p)}</title></circle>`;
    }).join('');

    const spanDays = Math.round((maxTime - minTime) / 86400000);
    const first = clean[0].p;
    const last = clean[clean.length - 1].p;
    const change = first > 0 ? ((last - first) / first) * 100 : 0;
    const changeClass = change >= 0 ? 'up' : 'down';
    const changeText = `${change >= 0 ? '▲' : '▼'} ${Math.abs(change).toFixed(1)} %`;
    const changeHtml = clean.length >= 2
        ? `<div class="value-chart-change ${changeClass}">${changeText}</div>`
        : '';
    const subtitleText = subtitle || (clean.length === 1
        ? 'Prvé meranie'
        : `${dayCountLabel(spanDays)} · lokálne merania`);

    const singleLine = clean.length === 1
        ? `<line x1="${left}" y1="${yFor(clean[0].p).toFixed(1)}" x2="${width - right}" y2="${yFor(clean[0].p).toFixed(1)}" stroke="${color}" stroke-width="2" stroke-dasharray="5 5" opacity="0.55"/>`
        : '';

    return `
        <div class="value-chart-card">
            <div class="value-chart-head">
                <div>
                    <div class="value-chart-title">${escapeHtml(title)}</div>
                    <div class="value-chart-subtitle">${escapeHtml(subtitleText)}</div>
                </div>
                ${changeHtml}
            </div>
            <svg class="value-chart" viewBox="0 0 ${width} ${height}" role="img" aria-label="${escapeHtml(title)}">
                <defs>
                    <linearGradient id="${chartId}" x1="0" y1="0" x2="0" y2="1">
                        <stop offset="0%" stop-color="${color}" stop-opacity="0.3"/>
                        <stop offset="100%" stop-color="${color}" stop-opacity="0"/>
                    </linearGradient>
                </defs>
                ${gridLines}
                <text x="2" y="${top + 4}" fill="#94a3b8" font-size="8">${formatChartMoney(maxPrice)}</text>
                <text x="2" y="${height - bottom + 4}" fill="#94a3b8" font-size="8">${formatChartMoney(minPrice)}</text>
                ${singleLine}
                ${clean.length >= 2 ? `<path d="${areaPoints}" fill="url(#${chartId})"/>` : ''}
                ${clean.length >= 2 ? `<path d="${linePoints}" fill="none" stroke="${color}" stroke-width="2" stroke-linejoin="round" stroke-linecap="round"/>` : ''}
                ${dots}
                <text x="${left}" y="${height - 8}" text-anchor="start" fill="#94a3b8" font-size="8">${formatChartDate(clean[0].t)}</text>
                <text x="${width - right}" y="${height - 8}" text-anchor="end" fill="#94a3b8" font-size="8">${formatChartDate(clean[clean.length - 1].t)}</text>
            </svg>
        </div>
    `;
}

function openCardModal() {
    const modal = document.getElementById('card-modal');
    if (!modal) return;

    const wasActive = modal.classList.contains('active');
    const content = modal.querySelector('.modal-content');
    if (content) content.scrollTop = 0;
    modal.classList.add('active');
    if (!wasActive) beginHoloTilt();

    // Some WebViews apply layout after the modal becomes visible.
    requestAnimationFrame(() => {
        if (content) content.scrollTop = 0;
    });
}

function cardVisualHtml(card) {
    const effect = cardDetailEffect(card);
    const holo = state.settings.holoEffect && Boolean(effect);
    const glow = state.settings.glowEffect && isHighValue(card);
    const classes = Array.from(new Set([
        'holo-card',
        holo ? 'holo' : '',
        holo ? `fx-${effect}` : '',
        glow ? 'glow' : ''
    ])).filter(Boolean).join(' ');

    const detailSrc = imageSource(card.imageUri);
    const placeholderSrc = thumbnailImageSource(card.imageUri);
    const placeholder = placeholderSrc && placeholderSrc !== detailSrc && placeholderSrc !== FALLBACK_IMAGE
        ? `<img class="detail-image-placeholder" src="${placeholderSrc}" alt="" aria-hidden="true"
                 decoding="async" referrerpolicy="no-referrer"
                 onerror="this.style.display='none'">`
        : '';

    return `
        <div class="detail-visual">
            <div class="${classes}" data-holo-card>
                <div class="holo-card-inner ${placeholder ? 'has-placeholder' : ''}">
                    ${placeholder}
                    <img class="detail-image-main" src="${detailSrc}"
                         decoding="async"
                         referrerpolicy="no-referrer"
                         onerror="handleCardImageError(this)">
                    <div class="holo-shine"></div>
                    <div class="holo-grain"></div>
                    <div class="holo-stars"></div>
                    <div class="holo-rim"></div>
                </div>
            </div>
            ${glow ? '<div class="glow-caption">High value</div>' : ''}
            ${card.customImage ? '<div class="detail-custom-badge">Custom</div>' : ''}
        </div>
    `;
}

function showReloadImageButton() {
    const button = document.getElementById('reload-image-btn');
    if (button) button.classList.remove('hidden');
}

function hasCardImage(card) {
    return Boolean(card && card.imageUri && card.imageUri !== FALLBACK_IMAGE);
}

function findCardForImage(cardId) {
    if (libraryView === 'decks') {
        const deck = (state.decks || []).find(item => item.id === state.currentDeckId);
        if (deck) {
            const found = [...(deck.cards || []), ...(deck.sideboard || [])].find(item => item.id === cardId);
            if (found) return found;
        }
    }
    const binder = getCurrentBinder();
    let card = binder ? binder.cards.find(item => item.id === cardId) : null;
    if (card) return card;
    card = state.searchResults.find(item => item.id === cardId);
    if (card) return card;
    for (const other of state.binders) {
        const found = other.cards.find(item => item.id === cardId);
        if (found) return found;
    }
    return null;
}

function thumbnailImageUrl(uri) {
    const value = String(uri || '').trim();
    if (!value) return '';
    if (value.includes('assets.tcgdex.net')) {
        return value.replace(/\/high\.(webp|png|jpg)(\?.*)?$/i, '/low.$1$2');
    }
    if (value.includes('images.scryfall.io') || value.includes('cards.scryfall.io')) {
        return value.replace(/\/large\//, '/normal/');
    }
    if (value.includes('images.pokemontcg.io')) {
        return value.replace(/_hires\.png/i, '.png');
    }
    return value;
}

function thumbnailImageSource(uri) {
    return imageSource(thumbnailImageUrl(uri));
}

// --- Detail image prefetch (makes opening a card feel instantaneous) ---
const detailImageCache = new Set();
const detailPreloadQueue = [];
let detailPreloadActive = false;

function preloadDetailImageSrc(src) {
    const value = String(src || '').trim();
    if (!value || value === FALLBACK_IMAGE) return;
    if (detailImageCache.has(value)) return;
    detailImageCache.add(value);
    if (value.startsWith('data:')) return;
    detailPreloadQueue.push(value);
    scheduleDetailPreload();
}

function preloadCardDetailImage(card) {
    if (!card || !card.imageUri) return;
    preloadDetailImageSrc(imageSource(card.imageUri));
}

function scheduleDetailPreload() {
    if (detailPreloadActive || detailPreloadQueue.length === 0) return;
    const run = () => {
        if (detailPreloadActive || detailPreloadQueue.length === 0) return;
        const src = detailPreloadQueue.shift();
        detailPreloadActive = true;
        const image = new Image();
        image.decoding = 'async';
        image.referrerPolicy = 'no-referrer';
        let finished = false;
        const done = () => {
            if (finished) return;
            finished = true;
            detailPreloadActive = false;
            scheduleDetailPreload();
        };
        image.onload = done;
        image.onerror = done;
        image.src = src;
        setTimeout(done, 5000);
    };
    if (typeof window.requestIdleCallback === 'function') {
        window.requestIdleCallback(run, { timeout: 500 });
    } else {
        setTimeout(run, 30);
    }
}

let cardImageObserver = null;

function loadLazyCardImage(image) {
    if (!image || image.dataset.loaded === '1') return;
    const src = image.dataset.src;
    if (!src) return;
    image.dataset.loaded = '1';
    image.removeAttribute('data-src');
    image.src = src;
}

function setupLazyCardImages() {
    const images = Array.from(document.querySelectorAll('#card-grid img.lazy-card-img:not([data-loaded="1"])'));
    if (images.length === 0) return;
    if (typeof IntersectionObserver === 'undefined') {
        images.forEach(loadLazyCardImage);
        return;
    }
    if (cardImageObserver) cardImageObserver.disconnect();
    cardImageObserver = new IntersectionObserver(entries => {
        entries.forEach(entry => {
            if (!entry.isIntersecting) return;
            cardImageObserver.unobserve(entry.target);
            const image = entry.target;
            const detailSrc = image.dataset.detailSrc || '';
            loadLazyCardImage(image);
            if (detailSrc && detailSrc !== FALLBACK_IMAGE) {
                const prefetch = () => preloadDetailImageSrc(detailSrc);
                if (image.complete && image.naturalWidth > 0) prefetch();
                else image.addEventListener('load', prefetch, { once: true });
            }
        });
    }, { rootMargin: '900px 0px' });
    images.forEach(image => cardImageObserver.observe(image));
}

// --- Card rules / mechanics ---
const MTG_MECHANICS = [
    ['flying', 'Lietanie (Flying)', 'Tvor s lietaním môže byť blokovaný iba tvormi s lietaním alebo dosahom (Reach).'],
    ['reach', 'Dosah (Reach)', 'Tvor s dosahom môže blokovať tvory s lietaním.'],
    ['deathtouch', 'Dotyk smrti (Deathtouch)', 'Akékoľvek poškodenie spôsobené týmto tvorom inému tvorovi ho zničí.'],
    ['trample', 'Dupot (Trample)', 'Nadbytočné bojové poškodenie po zničení blokujúcich tvorov prechádza na obraňujúceho hráča alebo planeswalkera.'],
    ['haste', 'Unáhlenie (Haste)', 'Tvor môže útočiť a používať schopnosti s {T} hneď v tom kole, v ktorom prišiel na bojisko.'],
    ['vigilance', 'Ostražitosť (Vigilance)', 'Tvor sa útokom neotáča.'],
    ['lifelink', 'Upíjanie (Lifelink)', 'Keď tento zdroj spôsobí poškodenie, jeho kontrolór získa rovnaký počet životov.'],
    ['first strike', 'Prvý úder (First strike)', 'Poškodenie z tvorov s prvým úderom sa vyhodnotí pred bežným bojovým poškodením.'],
    ['double strike', 'Dvojitý úder (Double strike)', 'Tvor spôsobí poškodenie v kroku prvého úderu aj v kroku bežného bojového poškodenia.'],
    ['menace', 'Hrozba (Menace)', 'Tvora možno blokovať iba dvoma alebo viacerými tvormi naraz.'],
    ['ward', 'Ochrana (Ward)', 'Protihráč musí zaplatiť uvedenú cenu za každý cieľ, ktorý chce týmto tvorom zvoliť.'],
    ['hexproof', 'Nezamerateľnosť (Hexproof)', 'Protihráči nemôžu tvora zvoliť za cieľ kúziel ani schopností.'],
    ['shroud', 'Závoj (Shroud)', 'Tvora nemôže za cieľ zvoliť žiadny hráč, ani jeho kontrolór.'],
    ['indestructible', 'Nezničiteľnosť (Indestructible)', 'Tvora nemožno zničiť poškodením ani efektmi typu destroy.'],
    ['defender', 'Obránca (Defender)', 'Tvor nemôže útočiť.'],
    ['flash', 'Blesk (Flash)', 'Kartu môžeš zahrať kedykoľvek, ako keby bola instant.'],
    ['prowess', 'Zdatnosť (Prowess)', 'Kedykoľvek zahras kúzlo, ktoré nie je tvor, tvor dostane +1/+1 do konca kola.'],
    ['protection', 'Ochrana (Protection)', 'Tvor nemôže byť blokovaný, zvolený za cieľ ani poškodený zdrojom uvedenej vlastnosti.'],
    ['banding', 'Skupinovanie (Banding)', 'Tvory s bandingom môžu útočiť a blokovať ako skupina a kontrolór rozhoduje o rozdelení bojového poškodenia.'],
    ['rampage', 'Besnenie (Rampage)', 'Keď tvora blokuje viac blokujúcich tvorov, dostane +N/+N za každého ďalšieho blokujúceho.'],
    ['flanking', 'Krídelný útok (Flanking)', 'Blokujúci tvor bez flankingu dostane -1/-1 do konca kola za každého útočníka s flankingom.'],
    ['intimidate', 'Zastrašenie (Intimidate)', 'Tvora môžu blokovať iba tvory artefaktové alebo s rovnakou farbou.'],
    ['fear', 'Strach (Fear)', 'Tvora môžu blokovať iba artefaktové tvory a tvory čiernej farby.'],
    ['shadow', 'Tieň (Shadow)', 'Tvor s tieňom môže blokovať a byť blokovaný iba tvormi s tieňom.'],
    ['horsemanship', 'Jazdectvo (Horsemanship)', 'Tvora môžu blokovať iba tvory s jazdectvom.'],
    ['provoke', 'Provokácia (Provoke)', 'Keď tvor útočí, môžeš vybrať tvora obrancu, ktorý ho musí blokovať, ak môže.'],
    ['annihilator', 'Anihilátor (Annihilator)', 'Keď tvor útočí, obraňujúci hráč obetuje N trvalých predmetov.'],
    ['battle cry', 'Bojový pokrik (Battle cry)', 'Kedykoľvek tvor útočí, každý iný útočiaci tvor dostane +1/+0 do konca kola.'],
    ['bloodthirst', 'Smäd po krvi (Bloodthirst)', 'Ak protihráč stratil život v tomto kole, tvor pri vstupe na bojisko dostane N žetónov +1/+1.'],
    ['exalted', 'Povýšenie (Exalted)', 'Kedykoľvek útočí osamotený tvor, dostane +1/+1 do konca kola za každý exalted.'],
    ['devour', 'Požieranie (Devour)', 'Keď tvor prišiel na bojisko, môžeš obetovať ľubovoľný počet tvorov; dostane +N/+N za každý.'],
    ['changeling', 'Premenlivosť (Changeling)', 'Tvor má všetky typy tvorov.'],
    ['infect', 'Infekcia (Infect)', 'Poškodenie sa udeľuje vo forme -1/-1 žetónov tvorom a jedových žetónov hráčom; hráč s 10 jedovými žetónmi prehráva.'],
    ['wither', 'Chradnutie (Wither)', 'Poškodenie sa udeľuje vo forme -1/-1 žetónov namiesto bežného poškodenia.'],
    ['toxic', 'Toxicita (Toxic)', 'Keď tvor spôsobí hráčovi bojové poškodenie, dostane ďalších N jedových žetónov.'],
    ['equip', 'Vybavenie (Equip)', 'Za cenu equip môžeš vybavenie pripojiť k tvorovi, ktorého kontroluješ; pripojiť ho možno iba v ktoromkoľvek okamihu, keď by si mohol zahrať sorcery.'],
    ['enchant', 'Očarovanie (Enchant)', 'Aura alebo iná karta s enchant sa pripája k trvalému predmetu uvedeného typu; ak zmizne, ide do hrobára.'],
    ['crew', 'Posádka (Crew)', 'Vozidlo sa stane artefaktovým tvorom do konca kola, ak sa na jeho posádku použije dostatok tvorov s dostatočnou silou.'],
    ['saddle', 'Sedlo (Saddle)', 'Mount sa stane nasadnutým, ak sa na jeho osedlanie použije dostatok tvorov s dostatočnou silou.'],
    ['reconfigure', 'Rekonfigurácia (Reconfigure)', 'Za cenu rekonfigurácie sa vybavenie pripojí k tvorovi alebo sa od neho odpojí; počas pripojenia je to tvor.'],
    ['living weapon', 'Živá zbraň (Living weapon)', 'Keď vybavenie vstúpi na bojisko, vytvorí žetón tvor 0/0 Phyrexian Germ a automaticky sa k nemu pripojí.'],
    ['fortify', 'Opevnenie (Fortify)', 'Za cenu fortify môžeš opevnenie pripojiť k zemi, ktorú kontroluješ.'],
    ['level up', 'Zvyšovanie úrovne (Level up)', 'Za cenu level up pridáš na kartu úroveň; podľa počtu úrovní platia uvedené schopnosti a sila/odolnosť.'],
    ['class', 'Trieda (Class)', 'Keď trieda vstúpi na bojisko, získaš jej prvú úroveň; za uvedené ceny môžeš zvyšovať úroveň a odomykať ďalšie schopnosti.'],
    ['cycling', 'Cyklovanie (Cycling)', 'Za cenu cyklovania môžeš kartu zahodiť a ťahať kartu.'],
    ['kicker', 'Kop (Kicker)', 'Pri zahraní kúzla môžeš zaplatiť dodatočnú cenu; ak tak urobíš, kúzlo je „kicked“ a aktivujú sa posilnené efekty.'],
    ['multikicker', 'Viacnásobný kop (Multikicker)', 'Pri zahraní môžeš zaplatiť dodatočnú cenu viackrát; kúzlo je kicked za každé zaplatenie.'],
    ['flashback', 'Návrat (Flashback)', 'Kartu môžeš zahrať z hrobára za cenu flashback; potom ju vyhoď z hry.'],
    ['madness', 'Šialenstvo (Madness)', 'Ak zahodíš túto kartu, môžeš ju za cenu madness zahrať namiesto toho, aby zostala v hrobári.'],
    ['morph', 'Premena (Morph)', 'Kartu môžeš zahrať lícom nadol ako tvora 2/2 za 3 many; kedykoľvek za cenu morph ju môžeš otočiť lícom nahor.'],
    ['megamorph', 'Megamorfo (Megamorph)', 'Ako morph, ale po otočení lícom nahor dostane tvor žetón +1/+1.'],
    ['manifest', 'Prejavenie (Manifest)', 'Kartu z knižnice položíš lícom nadol ako tvora 2/2; ak je to tvor, môžeš ho otočiť lícom nahor za cenu many.'],
    ['manifest dread', 'Prejavenie hrôzy (Manifest dread)', 'Pozri sa na dve vrchné karty knižnice, jednu prejav lícom nadol ako tvora 2/2 a druhú polož do hrobára.'],
    ['disguise', 'Maska (Disguise)', 'Kartu môžeš zahrať lícom nadol ako tvora 2/2 s ochranou Ward {2}; otočiť ju môžeš za cenu disguise.'],
    ['cloak', 'Plášť (Cloak)', 'Kartu položíš lícom nadol ako tvora 2/2 s ochranou Ward {2}; ak je to tvor, možno ho otočiť lícom nahor za cenu many.'],
    ['suspect', 'Podozrenie (Suspect)', 'Podozrivý tvor má hrozbu (Menace) a nemôže blokovať.'],
    ['foretell', 'Veštba (Foretell)', 'Počas svojho kola môžeš zaplatiť 2 a vyložiť kartu lícom nadol; neskôr ju môžeš zahrať za cenu foretell.'],
    ['disturb', 'Nepokoj (Disturb)', 'Kartu môžeš zahrať z hrobára otočenú na druhú stranu za cenu disturb.'],
    ['daybound', 'Denná strana (Daybound)', 'Ak je noc, karta vstúpi na bojisko ako nocná strana; ak je deň, ako denná.'],
    ['nightbound', 'Nočná strana (Nightbound)', 'Ak je deň, karta vstúpi na bojisko ako denná strana; ak je noc, ako nočná.'],
    ['decayed', 'Rozpad (Decayed)', 'Tvor nemôže blokovať; keď útočí, na konci boja ho obetuj.'],
    ['casualty', 'Obetný (Casualty)', 'Pri zahraní môžeš obetovať tvora s dostatočnou silou; ak tak urobíš, kúzlo získa uvedený bonus.'],
    ['blitz', 'Bleskový útok (Blitz)', 'Za cenu blitz môžeš tvora zahrať a dať mu Unáhlenie; na konci kola ho obetuj a ťahaj kartu.'],
    ['connive', 'Konšpirácia (Connive)', 'Ťahaj N kariet, potom za každú kartu zahoď kartu a ak to nebol pozemok, daj tvorovi +1/+1 žetón.'],
    ['corrupted', 'Skazený (Corrupted)', 'Schopnosť je aktívna, ak protihráč má aspoň tri jedové žetóny.'],
    ['incubate', 'Inkubácia (Incubate)', 'Vytvoríš žetón Inkubátor s N žetónmi +1/+1; za 2 ho môžeš premeniť na tvora 0/0 Phyrexian s týmito žetónmi.'],
    ['amass', 'Zhromažďovanie (Amass)', 'Pridáš N žetónov +1/+1 na Army, ktorú kontroluješ; ak žiadnu nemáš, vytvoríš žetón tvor 0/0 Army a potom naň pridáš žetóny.'],
    ['treasure', 'Poklad (Treasure)', 'Žetón Poklad možno obetovať a pridať jednu manu ľubovoľnej farby.'],
    ['food', 'Jedlo (Food)', 'Žetón Jedlo možno zaplatiť 2, obetovať ho a získať 3 životy.'],
    ['clue', 'Stopa (Clue)', 'Žetón Stopa možno zaplatiť 2, obetovať ho a ťahať kartu.'],
    ['blood', 'Krv (Blood)', 'Žetón Krv možno zaplatiť 1, obetovať ho a zahoď kartu, potom ťahaj kartu.'],
    ['powerstone', 'Energetický kameň (Powerstone)', 'Žetón Energetický kameň možno otvoriť a pridať bezfarebnú manu; tú možno použiť iba na zahranie artefaktového kúzla.'],
    ['map', 'Mapa (Map)', 'Žetón Mapa možno zaplatiť 1, otvoriť ho, obetovať a hľadať v knižnici pozemok.'],
    ['scry', 'Hádanie (Scry)', 'Pozri sa na N vrchných kariet knižnice; ľubovoľný počet z nich môžeš dať na spodok knižnice a zvyšok vrátiť navrch.'],
    ['surveil', 'Dohľad (Surveil)', 'Pozri sa na N vrchných kariet knižnice; ľubovoľný počet z nich pošli do hrobára a zvyšok vráť navrch.'],
    ['mill', 'Mletie (Mill)', 'Pošli N vrchných kariet knižnice daného hráča do jeho hrobára.'],
    ['investigate', 'Vyšetrovanie (Investigate)', 'Vytvoríš žetón Stopa (Clue).'],
    ['proliferate', 'Rozmnožovanie (Proliferate)', 'Vyber ľubovoľný počet trvalých predmetov a hráčov; každý dostane ďalší žetón každého druhu, ktorý už má.'],
    ['populate', 'Osídlenie (Populate)', 'Vytvoríš kópiu žetónu tvora, ktorého kontroluješ.'],
    ['convoke', 'Zvolanie (Convoke)', 'Za každú manu kúzla môžeš otvoriť tvora, ktorého kontroluješ; otvorení tvorovia pomáhajú zaplatiť cenu.'],
    ['delve', 'Kopanie (Delve)', 'Za každú manu kúzla môžeš vyhodiť kartu zo svojho hrobára.'],
    ['improvise', 'Improvizácia (Improvise)', 'Za každú manu kúzla môžeš otvoriť artefakt, ktorý kontroluješ.'],
    ['affinity', 'Spolupatričnosť (Affinity)', 'Kúzlo stojí o 1 bezfarebnú manu menej za každý trvalý predmet uvedeného typu, ktorý kontroluješ.'],
    ['cascade', 'Kaskáda (Cascade)', 'Keď kúzlo zahráš, vyhoď karty z vrchu knižnice, kým nenájdeš kúzlo s nižšou cenou; môžeš ho zahrať bez zaplatenia.'],
    ['storm', 'Búrka (Storm)', 'Keď kúzlo zahráš, skopíruj ho raz za každé kúzlo zahraté pred ním v tomto kole.'],
    ['companion', 'Spoločník (Companion)', 'Mimo hry môžeš mať jedného spoločníka; ak tvoja hlavná knižnica splní podmienku, môžeš ho dať do ruky za 3 many.'],
    ['mutate', 'Mutácia (Mutate)', 'Za cenu mutácie môžeš kúzlo zahrať ako mutujúceho tvora na tvora, ktorého vlastníš; spoja sa do jedného tvora so všetkými schopnosťami.'],
    ['aftermath', 'Následok (Aftermath)', 'Druhú stranu karty možno zahrať iba z hrobára; po zahratí ju vyhoď z hry.'],
    ['escape', 'Únik (Escape)', 'Kartu môžeš zahrať z hrobára za cenu escape; musíš vyhodiť uvedený počet iných kariet z hrobára.'],
    ['embalm', 'Balzamovanie (Embalm)', 'Za cenu embalm vytvoríš bielu múmiu kópiu karty; kópia je žetón a nemá cenu many.'],
    ['eternalize', 'Zvečnenie (Eternalize)', 'Ako embalm, ale vytvorí čiernu múmiu kópiu 4/4.'],
    ['unearth', 'Vykopanie (Unearth)', 'Za cenu unearth vráť tvora z hrobára na bojisko; získa Unáhlenie a na konci kola ho vyhoď z hry.'],
    ['persist', 'Vytrvalosť (Persist)', 'Keď tvor zomrie, ak nemal žetón -1/-1, vráti sa na bojisko so žetónom -1/-1.'],
    ['undying', 'Nesmrteľnosť (Undying)', 'Keď tvor zomrie, ak nemal žetón +1/+1, vráti sa na bojisko so žetónom +1/+1.'],
    ['soulbond', 'Spätosť duší (Soulbond)', 'Dvaja tvorovia môžu byť spárovaní; keď je spárovaný tvor na bojisku, obaja dostanú uvedený bonus.'],
    ['partner', 'Partner (Partner)', 'Dvaja velitelia s partnerom môžu byť spoločne tvojimi veliteľmi.'],
    ['background', 'Pozadie (Background)', 'Pozadie možno priradiť k veliteľovi s „Choose a Background“; dáva mu uvedenú schopnosť.'],
    ['choose a background', 'Voľba pozadia (Choose a Background)', 'Tento veliteľ môže mať priradené jedno legendárne Očarovanie — Pozadie.'],
    ['venture into the dungeon', 'Výprava do podzemia (Venture into the dungeon)', 'Vstúp do miestnosti podzemia a aktivuj jej efekt; po dokončení podzemia pokračuješ ďalším.'],
    ['initiative', 'Iniciatíva (Initiative)', 'Prevezmeš iniciatívu a podnikneš výpravu do podzemia Undercity.'],
    ['the ring tempts you', 'Prsteň ťa pokúša (The Ring Tempts You)', 'Prsteň získa novú schopnosť a vyberieš si tvora, ktorý sa stane nositeľom Prsteňa.'],
    ['start your engines', 'Naštartuj motory (Start your engines!)', 'Ak kontroluješ vozidlo alebo tvora s touto schopnosťou, získavaš rýchlosť; na začiatku boja môžeš zvýšiť rýchlosť o 1.'],
    ['speed', 'Rýchlosť (Speed)', 'Rýchlosť je hodnota od 0 do 4; schopnosti môžu vyžadovať maximálnu rýchlosť.'],
    ['max speed', 'Maximálna rýchlosť (Max speed)', 'Schopnosť je aktívna, keď máš rýchlosť 4.'],
    ['mobilize', 'Mobilizácia (Mobilize)', 'Keď tvor útočí, vytvoríš N žetónov tvorov 1/1 červení bojovníci, ktorí sú v boji otvorení.'],
    ['station', 'Stanica (Station)', 'Za cenu stanice môžeš otvoriť iného tvora, ktorého kontroluješ, a pridať mu toľko žetónov náboja, aká je jeho sila.'],
    ['exhaust', 'Vyčerpanie (Exhaust)', 'Schopnosť s exhaust môžeš aktivovať iba raz; použije sa iba raz za hru.'],
    ['harmonize', 'Harmonizácia (Harmonize)', 'Za cenu harmonizácie môžeš otvoriť tvora, ktorého kontroluješ; zníži cenu kúzla o 1 a možno ho použiť iba raz za kolo.'],
    ['landfall', 'Dosah na zem (Landfall)', 'Schopnosť sa aktivuje vždy, keď pozemok vstúpi na bojisko pod tvojou kontrolou.'],
    ['ferocious', 'Divokosť (Ferocious)', 'Schopnosť je aktívna, ak kontroluješ tvora so silou 4 alebo viac.'],
    ['morbid', 'Morbidita (Morbid)', 'Schopnosť je aktívna, ak v tomto kole zomrel tvor.'],
    ['threshold', 'Prah (Threshold)', 'Schopnosť je aktívna, ak máš v hrobári aspoň sedem kariet.'],
    ['delirium', 'Delírium (Delirium)', 'Schopnosť je aktívna, ak máš v hrobári aspoň štyri rôzne typy kariet.'],
    ['metalcraft', 'Kováčstvo (Metalcraft)', 'Schopnosť je aktívna, ak kontroluješ aspoň tri artefakty.'],
    ['spell mastery', 'Mistrovství kúziel (Spell mastery)', 'Schopnosť je aktívna, ak máš v hrobári aspoň dve instant alebo sorcery karty.'],
    ['revolt', 'Vzbura (Revolt)', 'Schopnosť je aktívna, ak v tomto kole opustil bojisko trvalý predmet pod tvojou kontrolou.'],
    ['raid', 'Nájazd (Raid)', 'Schopnosť je aktívna, ak si v tomto kole útočil tvorom.'],
    ['spectacle', 'Podívaná (Spectacle)', 'Za cenu spectacle môžeš kúzlo zahrať, ak protihráč v tomto kole stratil život.'],
    ['surge', 'Príval (Surge)', 'Za cenu surge môžeš kúzlo zahrať, ak v tomto kole zahral iný hráč kúzlo alebo jeho kópia.'],
    ['emerge', 'Vynorenie (Emerge)', 'Za cenu emerge môžeš obetovať tvora a znížiť cenu kúzla o jeho cenu many.'],
    ['bestow', 'Darovanie (Bestow)', 'Za cenu bestow môžeš kúzlo zahrať ako Auru na tvora; ak je cieľ neplatný, stane sa tvorom.'],
    ['awaken', 'Prebudenie (Awaken)', 'Za cenu awaken dáš N žetónov +1/+1 na pozemok, ktorý kontroluješ; ak to bol pozemok, stane sa tvorom 0/0 Elementál.'],
    ['exploit', 'Vykorisťovanie (Exploit)', 'Keď tvor vstúpi na bojisko, môžeš obetovať tvora; ak tak urobíš, aktivuje sa uvedený efekt.'],
    ['renown', 'Sláva (Renown)', 'Keď tvor spôsobí hráčovi bojové poškodenie, ak nie je slávny, stane sa slávnym a dostane N žetónov +1/+1.'],
    ['dash', 'Pád (Dash)', 'Za cenu dash môžeš tvora zahrať; získa Unáhlenie a na konci kola sa vráti do ruky.'],
    ['skulk', 'Plíženie (Skulk)', 'Tvora nemôžu blokovať tvory s väčšou silou.'],
    ['bushido', 'Bušidó (Bushido)', 'Kedykoľvek sa tvor stane blokujúcim alebo blokovaným, dostane +N/+N do konca kola.'],
    ['graft', 'Štepenie (Graft)', 'Tvor vstúpi na bojisko s N žetónmi +1/+1; kedykoľvek iný tvor vstúpi na bojisko, môžeš naň presunúť žetón +1/+1.'],
    ['haunt', 'Prenasledovanie (Haunt)', 'Po smrti karty ju vyhoď z hry a prenasleduj ňou tvora; keď ten tvor zomrie, aktivuje sa efekt.'],
    ['dredge', 'Bagrovanie (Dredge)', 'Namiesto ťahania karty môžeš vyhodiť N kariet z knižnice a vrátiť túto kartu z hrobára do ruky.'],
    ['scavenge', 'Zber (Scavenge)', 'Za cenu scavenge vyhoď tvora z hrobára a daj inému tvorovi +N/+N žetóny podľa jeho sily.'],
    ['bloodrush', 'Krvný útok (Bloodrush)', 'Za cenu bloodrush zahoď tvora z ruky; cieľový útočiaci tvor dostane do konca kola jeho silu a odolnosť.'],
    ['splice', 'Splietanie (Splice)', 'Za cenu splice môžeš odhaliť kartu z ruky a pridať jej efekt ku kúzlu rovnakého typu.'],
    ['transmute', 'Premena (Transmute)', 'Za cenu transmute zahoď kartu a hľadaj v knižnici kartu s rovnakou cenou many.'],
    ['transfigure', 'Pretvorenie (Transfigure)', 'Ako transmute, ale hľadá tvora s rovnakou cenou many.'],
    ['buyback', 'Odkúpenie (Buyback)', 'Ak zaplatíš dodatočnú cenu buyback, vráť kúzlo po vyriešení do ruky namiesto hrobára.'],
    ['retrace', 'Obnovenie (Retrace)', 'Kúzlo môžeš zahrať z hrobára, ak zaplatíš jeho cenu a zahodíš pozemok.'],
    ['rebound', 'Odraz (Rebound)', 'Ak kúzlo zahráš z ruky, po vyriešení ho vyhoď z hry; na začiatku svojho ďalšieho upkeepu ho môžeš zahrať zadarmo.'],
    ['miracle', 'Zázrak (Miracle)', 'Ak je to prvá karta, ktorú v tomto kole ťaháš, môžeš ju zahrať za cenu miracle.'],
    ['split second', 'Zlomok sekundy (Split second)', 'Kým je kúzlo na zásobníku, hráči nemôžu zahrať kúzla ani aktivovať schopnosti, ktoré nie sú schopnosťami many.'],
    ['suspend', 'Odloženie (Suspend)', 'Za cenu suspend vyhoď kartu z ruky s N časovými žetónmi; každé ťahanie odoberie jeden a po poslednom ju môžeš zahrať zadarmo.'],
    ['vanishing', 'Miznutie (Vanishing)', 'Tvor vstúpi na bojisko s N časovými žetónmi; na začiatku upkeegu odober jeden a keď ich nemá, obetuj ho.'],
    ['fading', 'Vyhasínanie (Fading)', 'Tvor vstúpi na bojisko s N žetónmi fade; na začiatku upkeegu odober jeden a keď ich nemá, obetuj ho.'],
    ['echo', 'Ozvena (Echo)', 'Na začiatku svojho ďalšieho upkeegu zaplať cenu echo, inak tvor zomrie.'],
    ['cumulative upkeep', 'Kumulatívna údržba (Cumulative upkeep)', 'Na začiatku upkeegu zaplať cenu za každý vekový žetón; potom pridaj vekový žetón.'],
    ['saga', 'Saga', 'Saga je Očarovanie, ktoré získava kapitoly podľa počtu žetónov príbehu (lore). Keď vstúpi na bojisko a po každom ťahu, pridáš lore žetón; kapitola s rovnakým číslom sa aktivuje. Po poslednej kapitole sa obetuje.'],
    ['adventure', 'Dobrodružstvo (Adventure)', 'Kartu tvor/dobrodružstvo môžeš zahrať ako kúzlo dobrodružstva; po vyriešení ide do exilu a neskôr ju môžeš zahrať ako tvora.'],
    ['aura', 'Aura', 'Aura je Očarovanie, ktoré sa pripája k trvalému predmetu; ak cieľ zmizne, aura ide do hrobára.'],
    ['equipment', 'Vybavenie (Equipment)', 'Vybavenie je Artefakt, ktorý sa za cenu equip pripája k tvorovi a dáva mu bonus; ak tvor zmizne, vybavenie zostane na bojisku.'],
    ['vehicle', 'Vozidlo (Vehicle)', 'Vozidlo je Artefakt, ktorý sa po zaplatení posádky (crew) stane do konca kola artefaktovým tvorom.'],
    ['planeswalker', 'Planeswalker', 'Planeswalker je trvalý predmet so schopnosťami loajality (+/−); protihráči ho môžu napadnúť a poškodenie mu uberá loajalitu.'],
    ['battle', 'Bitka (Battle)', 'Bitka je trvalý predmet s obranou; útočí sa na ňu ako na planeswalkera a po zničení sa aktivuje jej efekt.'],
    ['room', 'Miestnosť (Room)', 'Miestnosť je Očarovanie s dvoma dverami; za cenu druhých dverí odomkneš druhú polovicu karty.'],
    ['case', 'Prípad (Case)', 'Prípad je Očarovanie, ktoré sa po splnení uvedenej podmienky vyrieši a získa bonus.'],
    ['omen', 'Znamenie (Omen)', 'Kartu so znamením môžeš zahrať ako kúzlo; po vyriešení sa vmieša do knižnice.'],
    ['plot', 'Zápletka (Plot)', 'Za cenu plot môžeš kartu vyložiť lícom nadol z ruky; v neskoršom kole ju môžeš zahrať zadarmo.'],
    ['offspring', 'Potomstvo (Offspring)', 'Za dodatočnú cenu offspring vytvoríš pri vstupe na bojisko kópiu tvora 1/1.'],
    ['gift', 'Dar (Gift)', 'Pri zahraní môžeš protihráčovi dať dar (napr. kartu alebo žetón) a získať bonusový efekt.'],
    ['support', 'Podpora (Support)', 'Za každý support N daj N žetónov +1/+1 na N rôznych tvorov; môžeš ich dať aj menej.'],
    ['melee', 'Melee', 'Za každého protihráča, ktorého si v tomto kole napadol, dostane tvor +1/+1 do konca kola.'],
    ['dethrone', 'Zosadenie (Dethrone)', 'Keď tvor útočí na hráča s najviac životmi, dostane +1/+1 žetón.'],
    ['myriad', 'Myriáda (Myriad)', 'Keď tvor útočí, vytvorí kópiu pre každého protihráča okrem obraňujúceho; kópie sú v boji otvorené a na konci boja sa vyhodia.'],
    ['encore', 'Prídavok (Encore)', 'Za cenu encore vytvoríš kópiu tvora z hrobára pre každého protihráča; kópie sú v boji otvorené a na konci boja sa vyhodia.'],
    ['afterlife', 'Posmrtný život (Afterlife)', 'Keď tvor zomrie, vytvoríš N žetónov tvorov 1/1 bieli a čierni Duch s lietaním.'],
    ['adapt', 'Adaptácia (Adapt)', 'Ak nemáš na tvorovi žetón +1/+1, môžeš zaplatiť cenu adapt a dať mu N žetónov +1/+1.'],
    ['explore', 'Prieskum (Explore)', 'Odkry vrchnú kartu knižnice; ak je to pozemok, daj ju do ruky, inak na ňu daj žetón +1/+1 a môžeš ju líznuť.'],
    ['rally', 'Zhromaždenie (Rally)', 'Schopnosť sa aktivuje vždy, keď tvor alebo Aliance vstúpi na bojisko pod tvojou kontrolou.'],
    ['cohort', 'Kohorta (Cohort)', 'Za cenu cohort môžeš otvoriť iného tvora, ktorého kontroluješ; aktivuje sa iba raz za kolo.'],
    ['bolster', 'Posilnenie (Bolster)', 'Vyber tvora s najnižšou odolnosťou, ktorého kontroluješ, a daj mu N žetónov +1/+1.'],
    ['enchantment', 'Očarovanie (Enchantment)', 'Očarovanie je typ trvalého predmetu, ktorý zostáva na bojisku a poskytuje trvalý efekt alebo schopnosť.'],
    ['instant', 'Instant', 'Instant je kúzlo, ktoré môžeš zahrať kedykoľvek, keď máš prioritu, vrátane kola protihráča.'],
    ['sorcery', 'Sorcery', 'Sorcery je kúzlo, ktoré môžeš zahrať iba počas svojho kola, keď je zásobník prázdny.'],
    ['token', 'Žetón (Token)', 'Žetón je dočasný trvalý predmet alebo karta vytvorená efektom; keď opustí bojisko, prestane existovať.'],
];

const POKEMON_MECHANIC_HELP = [
    ['ex', 'Pokémon ex', 'Pokémon ex je silnejší variant; keď je vyradený (Knocked Out), protihráč získa 2 ceny namiesto 1.'],
    ['v', 'Pokémon V', 'Pokémon V je silnejší variant; keď je vyradený, protihráč získa 2 ceny.'],
    ['vmax', 'Pokémon VMAX', 'Pokémon VMAX evolvuje z Pokémona V; keď je vyradený, protihráč získa 3 ceny.'],
    ['vstar', 'Pokémon VSTAR', 'Pokémon VSTAR evolvuje z Pokémona V; keď je vyradený, protihráč získa 2 ceny a môže použiť schopnosť VSTAR Power.'],
    ['tera', 'Tera', 'Tera Pokémon má kryštalický typ; kým je na lavičke, nemôže dostať poškodenie zo schopností a útokov.'],
    ['ability', 'Schopnosť (Ability)', 'Schopnosť je efekt, ktorý môžeš použiť počas svojho kola, ak nie je označený ako pasívny alebo obmedzený.'],
    ['item', 'Predmet (Item)', 'Predmet je karta trénera, ktorú môžeš zahrať ľubovoľný počet krát počas svojho kola.'],
    ['supporter', 'Podporovateľ (Supporter)', 'Podporovateľa môžeš zahrať iba raz počas svojho kola.'],
    ['stadium', 'Štadión (Stadium)', 'Štadión je karta trénera, ktorá zostáva v hre; iba jeden štadión môže byť aktívny.'],
    ['tool', 'Nástroj (Pokémon Tool)', 'Nástroj sa pripája k Pokémonovi a dáva mu bonus; jeden Pokémon môže mať iba jeden nástroj.'],
    ['rule box', 'Rule Box', 'Karty s Rule Boxom (napr. ex, V, VSTAR) majú špeciálne pravidlo o cenách pri vyradení.'],
    ['knocked out', 'Vyradenie (Knocked Out)', 'Keď Pokémon stratí všetky HP, je vyradený; jeho karta ide do odpadu a protihráč berie ceny.'],
    ['prize card', 'Cenová karta (Prize card)', 'Cenové karty sú karty odložené na začiatku hry; za vyradených Pokémonov berieš jednu alebo viac cien.'],
    ['weakness', 'Slabina (Weakness)', 'Ak útočník má typ uvedený v slabine, poškodenie sa zvýši o uvedenú hodnotu.'],
    ['resistance', 'Odolnosť (Resistance)', 'Ak útočník má typ uvedený v odolnosti, poškodenie sa zníži o uvedenú hodnotu.'],
    ['retreat', 'Ústup (Retreat)', 'Za uvedený počet energii môžeš Pokémona presunúť z aktívneho miesta na lavičku.'],
    ['basic energy', 'Základná energia (Basic Energy)', 'Základná energia poskytuje jednu energiu svojho typu a môže byť pripojená k Pokémonovi.'],
    ['special energy', 'Špeciálna energia (Special Energy)', 'Špeciálna energia má špeciálny efekt a zvyčajne poskytuje viac alebo špecifické typy energie.'],
];

function escapeRegExp(value) {
    return String(value).replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

function rulesReminderFor(text, term) {
    if (!text || !term) return '';
    const pattern = new RegExp(escapeRegExp(term).replace(/\s+/g, '\\s+'), 'i');
    const match = pattern.exec(text);
    if (!match) return '';
    const after = text.slice(match.index + match[0].length);
    const open = after.indexOf('(');
    if (open < 0 || open > 48) return '';
    const close = after.indexOf(')', open);
    if (close < 0) return '';
    return after.slice(open + 1, close).trim();
}

function mtgRulesText(card) {
    const parts = [];
    if (card.typeLine) parts.push(card.typeLine);
    if (card.oracleText) parts.push(card.oracleText);
    if (Array.isArray(card.cardFaces)) {
        card.cardFaces.forEach(face => {
            if (face && face.typeLine) parts.push(face.typeLine);
            if (face && face.oracleText) parts.push(face.oracleText);
            if (face && face.name) parts.push(face.name);
        });
    }
    return parts.join('\n');
}

function findMtgMechanics(card) {
    const text = mtgRulesText(card);
    const lower = text.toLowerCase();
    const keywords = (Array.isArray(card.keywords) ? card.keywords : [])
        .map(k => String(k || '').trim())
        .filter(Boolean);
    const keywordLower = keywords.map(k => k.toLowerCase());
    const found = [];
    const seen = new Set();
    MTG_MECHANICS.forEach(([key, name, help]) => {
        if (seen.has(key)) return;
        const words = key.split(/\s+/).map(escapeRegExp).join('\\s+');
        const pattern = new RegExp('\\b' + words + '(?:s|es)?\\b', 'i');
        const keywordHit = keywordLower.some(k => k === key || k.startsWith(key + ' '));
        if (keywordHit || pattern.test(lower)) {
            seen.add(key);
            found.push({ name, help });
        }
    });
    keywords.forEach(keyword => {
        const lowerKeyword = keyword.toLowerCase();
        if (seen.has(lowerKeyword)) return;
        if (MTG_MECHANICS.some(([key]) => lowerKeyword === key || lowerKeyword.startsWith(key + ' '))) return;
        const reminder = rulesReminderFor(text, keyword);
        seen.add(lowerKeyword);
        found.push({
            name: keyword,
            help: reminder
                ? `Pripomienka z karty: ${reminder}`
                : 'Kľúčové slovo z karty. Presné pravidlo nájdeš v oficiálnych pravidlách MTG.'
        });
    });
    return found;
}

function findPokemonMechanics(card) {
    const pr = card.pokemonRules || {};
    const name = String(card.name || '').toLowerCase();
    const parts = [
        name,
        pr.stage || '',
        pr.trainerType || '',
        pr.category || '',
        pr.effect || '',
        pr.description || '',
        ...(Array.isArray(pr.rules) ? pr.rules : []),
        ...(Array.isArray(pr.attacks) ? pr.attacks.map(a => `${a.name || ''} ${a.effect || ''}`) : []),
        ...(Array.isArray(pr.abilities) ? pr.abilities.map(a => `${a.name || ''} ${a.type || ''} ${a.effect || ''}`) : [])
    ];
    const text = parts.join('\n').toLowerCase();
    const found = [];
    const seen = new Set();
    POKEMON_MECHANIC_HELP.forEach(([key, name, help]) => {
        if (seen.has(key)) return;
        const pattern = new RegExp('\\b' + escapeRegExp(key).replace(/\s+/g, '\\s+') + '\\b', 'i');
        if (pattern.test(text) || (key === 'ex' && /(?:^|\s)ex(?:\s|$)/i.test(card.name || ''))) {
            seen.add(key);
            found.push({ name, help });
        }
    });
    return found;
}

function rulesSection(title, body) {
    if (!body) return '';
    return `
        <div style="margin:0 0 14px;">
            <div style="font-size:11px;font-weight:800;letter-spacing:0.06em;text-transform:uppercase;color:#94a3b8;margin-bottom:6px;">${escapeHtml(title)}</div>
            <div style="font-size:13px;line-height:1.5;color:#e5e7eb;background:#1E1E24;border:1px solid rgba(255,255,255,0.10);border-radius:10px;padding:10px 12px;white-space:pre-wrap;">${escapeHtml(body)}</div>
        </div>
    `;
}

const rulesTranslations = new Map();
let rulesShowOriginal = false;
let rulesTranslationLoading = false;
let rulesTranslationError = '';
let rulesTranslationRequestId = '';
let rulesTranslationCardId = '';
let rulesTranslationTargetLang = '';

function cardRulesSegments(card) {
    const segments = [];
    if (isMtgCard(card)) {
        const faces = Array.isArray(card.cardFaces)
            ? card.cardFaces.filter(face => face && (face.oracleText || face.typeLine || face.name))
            : [];
        if (faces.length > 0) {
            faces.forEach(face => {
                if (face.oracleText) segments.push(String(face.oracleText));
                if (face.flavorText) segments.push(String(face.flavorText));
            });
        } else {
            if (card.oracleText) segments.push(String(card.oracleText));
            if (card.flavorText) segments.push(String(card.flavorText));
        }
        return segments;
    }
    const pr = card.pokemonRules || {};
    (Array.isArray(pr.abilities) ? pr.abilities : []).forEach(ability => {
        const text = ability.effect || ability.text || '';
        if (text) segments.push(String(text));
    });
    (Array.isArray(pr.attacks) ? pr.attacks : []).forEach(attack => {
        if (attack.effect) segments.push(String(attack.effect));
    });
    (Array.isArray(pr.rules) ? pr.rules : []).forEach(rule => {
        if (rule) segments.push(String(rule));
    });
    if (pr.effect) segments.push(String(pr.effect));
    if (pr.description) segments.push(String(pr.description));
    if (pr.ancientTrait && pr.ancientTrait.text) segments.push(String(pr.ancientTrait.text));
    return segments;
}

function rulesTranslator(translations) {
    let index = 0;
    const useTranslation = Array.isArray(translations) && translations.length > 0 && !rulesShowOriginal;
    return original => {
        const value = original ? String(original) : '';
        if (!value) return '';
        const i = index++;
        if (useTranslation && i < translations.length && translations[i]) {
            return String(translations[i]);
        }
        return value;
    };
}

function renderMtgRulesHtml(card, translations = null) {
    const tr = rulesTranslator(translations);
    const faces = Array.isArray(card.cardFaces) ? card.cardFaces.filter(face => face && (face.oracleText || face.typeLine || face.name)) : [];
    let html = '';
    const headerBits = [];
    if (card.typeLine) headerBits.push(card.typeLine);
    if (card.manaCost) headerBits.push(card.manaCost);
    if (card.power || card.toughness) headerBits.push(`${card.power || '?'}/${card.toughness || '?'}`);
    if (card.loyalty) headerBits.push(`loajalita ${card.loyalty}`);
    if (headerBits.length > 0) {
        html += `<div style="font-size:12px;color:#94a3b8;margin:0 0 10px;">${escapeHtml(headerBits.join(' • '))}</div>`;
    }
    if (faces.length > 0) {
        faces.forEach(face => {
            const title = [face.name, face.typeLine, face.manaCost].filter(Boolean).join(' • ');
            const oracle = tr(face.oracleText);
            const flavor = tr(face.flavorText);
            const body = [oracle, flavor ? `„${flavor}“` : ''].filter(Boolean).join('\n\n');
            html += rulesSection(title || 'Strana karty', body);
        });
    } else {
        const oracle = tr(card.oracleText);
        const flavor = tr(card.flavorText);
        const bodyParts = [];
        if (oracle) bodyParts.push(oracle);
        if (flavor) bodyParts.push(`„${flavor}“`);
        if (bodyParts.length > 0) {
            html += rulesSection('Text karty', bodyParts.join('\n\n'));
        } else {
            html += rulesSection('Text karty', 'Táto karta nemá text pravidiel.');
        }
    }
    const mechanics = findMtgMechanics(card);
    if (mechanics.length > 0) {
        const rows = mechanics.map(item => `
            <div style="padding:8px 10px;border-radius:9px;background:#1E1E24;border:1px solid rgba(255,255,255,0.10);">
                <div style="font-size:12px;font-weight:800;color:#fff;margin-bottom:2px;">${escapeHtml(item.name)}</div>
                <div style="font-size:12px;line-height:1.45;color:#cbd5e1;">${escapeHtml(item.help)}</div>
            </div>
        `).join('');
        html += `
            <div style="margin:0 0 6px;">
                <div style="font-size:11px;font-weight:800;letter-spacing:0.06em;text-transform:uppercase;color:#94a3b8;margin-bottom:6px;">Mechaniky a pojmy</div>
                <div style="display:flex;flex-direction:column;gap:6px;">${rows}</div>
            </div>
        `;
    } else {
        html += rulesSection('Mechaniky a pojmy', 'Na karte neboli rozpoznané žiadne kľúčové mechaniky.');
    }
    return html;
}

function renderPokemonRulesHtml(card, translations = null) {
    const tr = rulesTranslator(translations);
    const pr = card.pokemonRules || {};
    const info = [];
    if (pr.category) info.push(pr.category);
    if (pr.stage) info.push(pr.stage);
    if (pr.hp) info.push(`HP ${pr.hp}`);
    if (Array.isArray(pr.types) && pr.types.length > 0) info.push(`typ ${pr.types.join(', ')}`);
    if (pr.trainerType) info.push(pr.trainerType);
    if (pr.energyType) info.push(`energia ${pr.energyType}`);
    if (pr.evolveFrom) info.push(`evolvuje z ${pr.evolveFrom}`);
    if (pr.regulationMark) info.push(`reg. značka ${pr.regulationMark}`);
    let html = '';
    if (info.length > 0) {
        html += `<div style="font-size:12px;color:#94a3b8;margin:0 0 10px;">${escapeHtml(info.join(' • '))}</div>`;
    }
    const abilities = Array.isArray(pr.abilities) ? pr.abilities : [];
    abilities.forEach(ability => {
        const title = [ability.type || 'Schopnosť', ability.name].filter(Boolean).join(' — ');
        html += rulesSection(title, tr(ability.effect || ability.text || ''));
    });
    const attacks = Array.isArray(pr.attacks) ? pr.attacks : [];
    if (attacks.length > 0) {
        const body = attacks.map(attack => {
            const cost = Array.isArray(attack.cost) ? attack.cost.join(' ') : '';
            const head = [attack.name, cost, attack.damage].filter(Boolean).join('  •  ');
            const effect = tr(attack.effect || '');
            return effect ? `${head}\n${effect}` : head;
        }).join('\n\n');
        html += rulesSection('Útoky', body);
    }
    const rules = Array.isArray(pr.rules) ? pr.rules.filter(Boolean) : [];
    const translatedRules = rules.map(rule => tr(rule)).filter(Boolean);
    if (translatedRules.length > 0) html += rulesSection('Pravidlá', translatedRules.join('\n'));
    if (pr.effect) html += rulesSection('Efekt karty', tr(pr.effect));
    if (pr.description) html += rulesSection('Text karty', tr(pr.description));
    if (pr.ancientTrait && (pr.ancientTrait.name || pr.ancientTrait.text)) {
        html += rulesSection(`Staroveká črta — ${pr.ancientTrait.name || ''}`, tr(pr.ancientTrait.text || ''));
    }
    if (!html) html += rulesSection('Text karty', 'Pre túto kartu nie je dostupný text pravidiel.');
    const mechanics = findPokemonMechanics(card);
    if (mechanics.length > 0) {
        const rows = mechanics.map(item => `
            <div style="padding:8px 10px;border-radius:9px;background:#1E1E24;border:1px solid rgba(255,255,255,0.10);">
                <div style="font-size:12px;font-weight:800;color:#fff;margin-bottom:2px;">${escapeHtml(item.name)}</div>
                <div style="font-size:12px;line-height:1.45;color:#cbd5e1;">${escapeHtml(item.help)}</div>
            </div>
        `).join('');
        html += `
            <div style="margin:0;">
                <div style="font-size:11px;font-weight:800;letter-spacing:0.06em;text-transform:uppercase;color:#94a3b8;margin-bottom:6px;">Vysvetlivky</div>
                <div style="display:flex;flex-direction:column;gap:6px;">${rows}</div>
            </div>
        `;
    }
    return html;
}

function cardHasRulesData(card) {
    if (!card) return false;
    if (isMtgCard(card)) {
        return card.rulesLoaded === true || card.typeLine !== undefined || card.oracleText !== undefined ||
            (Array.isArray(card.keywords) && card.keywords.length > 0) ||
            (Array.isArray(card.cardFaces) && card.cardFaces.length > 0);
    }
    return !!(card.pokemonRules && card.pokemonRules.rulesLoaded);
}

let rulesRequestCardId = '';
let rulesRequestEntryKey = '';

function findRulesCard(cardId, entryKey = '') {
    const isSearchPreview = cardModalReturnTo === 'search' && previewCardId === cardId;
    if (isSearchPreview) {
        const found = (state.searchResults || []).find(card =>
            card && card.id === cardId && (!entryKey || cardEntryKey(card) === entryKey)
        ) || (state.searchResults || []).find(card => card && card.id === cardId);
        if (found) return found;
    }
    if (libraryView === 'decks') {
        const deck = (state.decks || []).find(item => item.id === state.currentDeckId);
        if (deck) {
            const pool = [...(deck.cards || []), ...(deck.sideboard || [])];
            const found = (entryKey ? pool.find(card => card && cardEntryKey(card) === entryKey) : null)
                || pool.find(card => card && card.id === cardId);
            if (found) return found;
        }
    }
    const binder = getCurrentBinder();
    if (binder) {
        let found = entryKey ? binder.cards.find(card => cardEntryKey(card) === entryKey) : null;
        if (!found) found = binder.cards.find(card => card.id === cardId);
        if (found) return found;
    }
    return findCardForImage(cardId) || (state.searchResults || []).find(card => card && card.id === cardId) || null;
}

function rulesTranslationLanguage() {
    const live = window.RaritioI18n && typeof window.RaritioI18n.getLanguage === 'function'
        ? window.RaritioI18n.getLanguage()
        : ((state && state.settings && state.settings.language) || 'sk');
    return normalizeLanguageCode(live) || 'sk';
}

function rulesTranslationSourceLanguage(card) {
    const lang = normalizeLanguage(card && card.language);
    if (lang === 'zh-cn') return 'zh-cn';
    if (lang === 'zh-tw') return 'zh-TW';
    return lang;
}

function rulesTranslationCacheKey(cardId, target) {
    return `${cardId}|${target}`;
}

function rulesTranslationToggleKey(target) {
    if (target === 'de') return 'Zobraziť nemecký preklad';
    if (target === 'cs') return 'Zobraziť český preklad';
    return 'Zobraziť slovenský preklad';
}

function rulesTranslationActionKey(target) {
    if (target === 'de') return 'Preložiť do nemčiny';
    if (target === 'cs') return 'Preložiť do češtiny';
    return 'Preložiť do slovenčiny';
}

function refreshOpenCardRulesIfNeeded() {
    const modal = document.getElementById('card-rules-modal');
    if (!modal || !modal.classList.contains('active')) return;
    const card = findRulesCard(rulesRequestCardId, rulesRequestEntryKey);
    if (card) renderCardRulesModal(card);
}

function renderCardRulesModal(card) {
    const content = document.getElementById('card-rules-content');
    const subtitle = document.getElementById('card-rules-subtitle');
    if (!content) return;
    if (subtitle) {
        const extra = isMtgCard(card) ? (card.typeLine || '') : ((card.pokemonRules && (card.pokemonRules.stage || card.pokemonRules.category)) || '');
        subtitle.innerText = [card.name || '', extra].filter(Boolean).join(' • ');
    }
    const target = rulesTranslationLanguage();
    const source = rulesTranslationSourceLanguage(card);
    const canTranslate = target !== 'en' && source !== target;
    const translations = rulesTranslations.get(rulesTranslationCacheKey(card.id, target)) || null;
    const hasTranslation = Array.isArray(translations) && translations.length > 0;
    const showTranslated = canTranslate && hasTranslation && !rulesShowOriginal;
    const toolbar = `
        <div style="display:flex;flex-wrap:wrap;gap:8px;align-items:center;justify-content:flex-end;margin:0 0 12px;">
            ${canTranslate && hasTranslation ? `<button type="button" class="btn-secondary" style="padding:7px 10px;font-size:12px;" onclick="toggleRulesOriginal()">${rulesShowOriginal ? rulesTranslationToggleKey(target) : 'Zobraziť originál'}</button>` : ''}
            ${canTranslate ? `<button type="button" class="btn-secondary" style="padding:7px 10px;font-size:12px;" onclick="translateCardRules()" ${rulesTranslationLoading ? 'disabled' : ''}>${rulesTranslationLoading ? 'Prekladám…' : (hasTranslation ? 'Preložiť znova' : rulesTranslationActionKey(target))}</button>` : ''}
        </div>
        ${showTranslated ? '<div style="font-size:11px;color:#94a3b8;margin:-6px 0 10px;">Automatický strojový preklad (Google Translate).</div>' : ''}
        ${rulesTranslationError ? `<div style="font-size:12px;color:#ff8a80;margin:0 0 10px;">${escapeHtml(rulesTranslationError)}</div>` : ''}
    `;
    content.innerHTML = toolbar + (isMtgCard(card)
        ? renderMtgRulesHtml(card, showTranslated ? translations : null)
        : renderPokemonRulesHtml(card, showTranslated ? translations : null));
}

function translateCardRules() {
    if (rulesTranslationLoading) return;
    const card = findRulesCard(rulesRequestCardId, rulesRequestEntryKey);
    if (!card) return;
    const target = rulesTranslationLanguage();
    const source = rulesTranslationSourceLanguage(card);
    if (target === 'en' || source === target) return;
    const segments = cardRulesSegments(card);
    if (segments.length === 0) {
        rulesTranslationError = 'Karta nemá text na preklad.';
        renderCardRulesModal(card);
        return;
    }
    if (!window.flutterBridge) {
        rulesTranslationError = 'Preklad vyžaduje pripojenie k internetu.';
        renderCardRulesModal(card);
        return;
    }
    rulesTranslationLoading = true;
    rulesTranslationError = '';
    rulesTranslationCardId = card.id;
    rulesTranslationTargetLang = target;
    rulesTranslationRequestId = 'rules_' + Date.now() + '_' + Math.floor(Math.random() * 10000);
    renderCardRulesModal(card);
    const sourceForApi = source === 'zh-cn' ? 'zh-CN' : source;
    window.flutterBridge.postMessage('translateText:' + JSON.stringify({
        requestId: rulesTranslationRequestId,
        texts: segments,
        source: sourceForApi,
        target
    }));
}

function handleTextTranslation(requestId, translations, error) {
    if (requestId !== rulesTranslationRequestId) return;
    rulesTranslationLoading = false;
    if (error || !Array.isArray(translations) || translations.length === 0) {
        rulesTranslationError = 'Text karty sa nepodarilo preložiť. Skontroluj pripojenie a skús znova.';
    } else {
        rulesTranslations.set(rulesTranslationCacheKey(rulesTranslationCardId, rulesTranslationTargetLang), translations);
        rulesTranslationError = '';
        rulesShowOriginal = false;
    }
    const card = findRulesCard(rulesRequestCardId, rulesRequestEntryKey);
    if (card) renderCardRulesModal(card);
}

function toggleRulesOriginal() {
    const card = findRulesCard(rulesRequestCardId, rulesRequestEntryKey);
    if (!card) return;
    rulesShowOriginal = !rulesShowOriginal;
    renderCardRulesModal(card);
}

function openCardRules(cardId, entryKey = '') {
    const card = findRulesCard(cardId, entryKey);
    if (!card) return;
    if (rulesRequestCardId !== card.id) {
        rulesShowOriginal = false;
        rulesTranslationLoading = false;
        rulesTranslationError = '';
        rulesTranslationRequestId = '';
    }
    rulesRequestCardId = card.id;
    rulesRequestEntryKey = entryKey || cardEntryKey(card);
    const modal = document.getElementById('card-rules-modal');
    const content = document.getElementById('card-rules-content');
    if (!modal || !content) return;
    modal.classList.add('active');
    if (cardHasRulesData(card)) {
        renderCardRulesModal(card);
        return;
    }
    const subtitle = document.getElementById('card-rules-subtitle');
    if (subtitle) subtitle.innerText = card.name || '';
    content.innerHTML = '<div style="padding:18px 0;text-align:center;color:#94a3b8;font-size:13px;">Načítavam popis karty…</div>';
    if (!window.flutterBridge) {
        content.innerHTML = '<div style="padding:18px 0;text-align:center;color:#ff8a80;font-size:13px;">Popis karty sa nepodarilo načítať.</div>';
        return;
    }
    window.flutterBridge.postMessage('cardRules:' + JSON.stringify({
        id: card.id,
        game: card.game || 'pokemon',
        language: normalizeLanguage(card.language),
        name: card.name || '',
        set: card.set || '',
        number: card.number || ''
    }));
}

function handleCardRules(data) {
    if (!data || !data.id) return;
    const mtgFields = ['typeLine', 'manaCost', 'oracleText', 'flavorText', 'power', 'toughness', 'loyalty', 'defense', 'colors', 'colorIdentity', 'keywords', 'layout', 'cardFaces', 'rulesLoaded'];
    updateCardEverywhere(data.id, card => {
        if (data.game === 'mtg' || isMtgCard(card)) {
            mtgFields.forEach(field => {
                if (data[field] !== undefined) card[field] = data[field];
            });
            ['set', 'setId', 'rarity', 'number', 'artist'].forEach(field => {
                const value = data[field];
                if (value !== undefined && value !== null && String(value).trim() !== '' &&
                    !String(card[field] || '').trim()) {
                    card[field] = value;
                }
            });
        }
        if (data.pokemonRules) card.pokemonRules = data.pokemonRules;
    });
    saveStateDebounced();
    if (rulesRequestCardId && rulesRequestCardId === data.id) {
        const modal = document.getElementById('card-rules-modal');
        if (modal && modal.classList.contains('active')) {
            const card = findRulesCard(data.id, rulesRequestEntryKey) ||
                (state.searchResults || []).find(item => item && item.id === data.id);
            if (card) renderCardRulesModal(card);
        }
    }
}

function handleCardRulesError(cardId) {
    if (rulesRequestCardId !== cardId) return;
    const modal = document.getElementById('card-rules-modal');
    if (!modal || !modal.classList.contains('active')) return;
    const content = document.getElementById('card-rules-content');
    if (content) {
        content.innerHTML = '<div style="padding:18px 0;text-align:center;color:#ff8a80;font-size:13px;">Popis karty sa nepodarilo načítať. Skús to znova neskôr.</div>';
    }
}

function closeCardRules(event) {
    if (event && event.target !== event.currentTarget) return;
    const modal = document.getElementById('card-rules-modal');
    if (modal) modal.classList.remove('active');
}

function renderDetailImageActions(card) {
    const hasImage = hasCardImage(card);
    const customLabel = card.customImage ? 'Odfotiť znova' : 'Odfotiť vlastnú kartu';
    return `
        <div class="detail-image-actions">
            <button id="reload-image-btn"
                    class="btn-secondary reload-image-btn ${hasImage ? 'hidden' : ''}"
                    onclick="reloadCardImage(${jsString(card.id)})">Obnoviť obrázok</button>
            ${(!hasImage || card.customImage) ? `
                <button id="custom-image-btn"
                        class="btn-secondary reload-image-btn custom-image-btn"
                        onclick="captureCustomCardImage(${jsString(card.id)})">${customLabel}</button>
            ` : ''}
        </div>
    `;
}

function updateCardEverywhere(cardId, updater) {
    let updated = false;
    const apply = card => {
        if (card && card.id === cardId) {
            updater(card);
            updated = true;
        }
    };
    state.searchResults.forEach(apply);
    state.binders.forEach(binder => binder.cards.forEach(apply));
    return updated;
}

function refreshOpenCardDetail(cardId) {
    if (previewCardId !== cardId) return;
    const modal = document.getElementById('card-modal');
    if (!modal || !modal.classList.contains('active')) return;
    if (cardModalReturnTo === 'search') {
        const preview = state.searchResults.find(card => card.id === cardId);
        if (preview) renderPreview(preview);
    } else {
        showCardDetails(cardId, true, previewCardKey);
    }
}

function captureCustomCardImage(cardId) {
    const card = findCardForImage(cardId);
    if (!card) return;
    if (!window.flutterBridge) {
        showErrorToast('Bridge nie je dostupný.');
        return;
    }

    const button = document.getElementById('custom-image-btn');
    if (button) {
        button.disabled = true;
        button.innerText = 'Otváram kameru...';
    }

    window.flutterBridge.postMessage('captureCardPhoto:' + JSON.stringify({
        id: card.id,
        game: card.game,
        language: normalizeLanguage(card.language)
    }));
}

function handleCustomCardImageProcessing(cardId) {
    const button = document.getElementById('custom-image-btn');
    if (button) {
        button.disabled = true;
        button.innerText = 'Upravujem fotku...';
    }
}

function handleCustomCardImage(cardId, dataUri) {
    const image = String(dataUri || '');
    const isStoredPhoto = image.startsWith('raritio-custom://');
    if (!isStoredPhoto && !image.startsWith('data:image/')) {
        handleCustomCardImageError(cardId);
        return;
    }

    const updated = updateCardEverywhere(cardId, card => {
        card.imageUri = image;
        card.customImage = true;
    });
    if (!updated) return;

    saveState();
    renderBinder();
    refreshOpenCardDetail(cardId);
    showToast('Vlastná fotka karty bola uložená.');
}

function handleCustomCardImageCancelled(cardId) {
    refreshOpenCardDetail(cardId);
}

function handleCustomCardImageError(cardId) {
    refreshOpenCardDetail(cardId);
    showErrorToast('Fotku sa nepodarilo upraviť. Skús to znova.');
}

function reloadCardImage(cardId) {
    const card = findCardForImage(cardId);
    if (!card) return;
    if (!window.flutterBridge) {
        showErrorToast('Bridge nie je dostupný.');
        return;
    }

    const button = document.getElementById('reload-image-btn');
    if (button) {
        button.disabled = true;
        button.innerText = 'Načítavam obrázok...';
    }

    window.flutterBridge.postMessage('reloadCardImage:' + JSON.stringify({
        id: card.id,
        name: card.name,
        set: card.set,
        number: card.number,
        game: card.game,
        language: normalizeLanguage(card.language)
    }));
}

function handleCardImageReload(cardId, imageUri) {
    const nextImage = String(imageUri || '');
    let updated = false;

    state.searchResults.forEach(card => {
        if (card.id === cardId) {
            card.imageUri = nextImage;
            card.customImage = false;
            updated = true;
        }
    });
    state.binders.forEach(binder => {
        binder.cards.forEach(card => {
            if (card.id === cardId) {
                card.imageUri = nextImage;
                card.customImage = false;
                updated = true;
            }
        });
    });
    if (!updated) return;

    saveState();
    renderBinder();

    if (previewCardId === cardId) {
        const modal = document.getElementById('card-modal');
        if (modal && modal.classList.contains('active')) {
            if (cardModalReturnTo === 'search') {
                const preview = state.searchResults.find(card => card.id === cardId);
                if (preview) renderPreview(preview);
            } else {
                showCardDetails(cardId, true, previewCardKey);
            }
        }
    }
    showToast('Obrázok karty bol obnovený.');
}

function handleCardImageReloadError(cardId) {
    const button = document.getElementById('reload-image-btn');
    if (button) {
        button.disabled = false;
        button.innerText = 'Obnoviť obrázok';
        button.classList.remove('hidden');
    }
    showErrorToast('Obrázok karty sa nepodarilo načítať.');
}

function renderGradePrices(card) {
    if (!state.settings.priceCharting || isMtgCard(card)) return '';

    const grades = Array.isArray(card.gradePrices) ? card.gradePrices : [];
    const loading = priceChartingRequests.has(card.id);
    const chartingUrl = safeExternalUrl(card.priceChartingUrl);
    const sourceLink = chartingUrl
        ? `<a class="grade-link" href="${escapeHtml(chartingUrl)}" target="_blank" rel="noopener">PriceCharting ↗</a>`
        : '';

    if (grades.length === 0) {
        if (loading) {
            return `
                <div class="grade-prices">
                    <div class="grade-prices-head">
                        <div class="grade-title">Pricecharting ceny</div>
                        ${sourceLink}
                    </div>
                    <div class="grade-loading">Načítavam ceny z PriceCharting...</div>
                </div>
            `;
        }
        if (card.priceChartingError) {
            return `
                <div class="grade-prices">
                    <div class="grade-prices-head">
                        <div class="grade-title">Pricecharting ceny</div>
                        ${sourceLink}
                    </div>
                    <div class="grade-loading">Ceny z PriceCharting sa nepodarilo načítať.</div>
                    <button class="grade-load-btn" onclick="requestPriceChartingForCurrent()">Skúsiť znova</button>
                </div>
            `;
        }
        return `
            <div class="grade-prices">
                <div class="grade-prices-head">
                    <div class="grade-title">Pricecharting ceny</div>
                    ${sourceLink}
                </div>
                <button class="grade-load-btn" onclick="requestPriceChartingForCurrent()">Načítať ceny</button>
            </div>
        `;
    }

    return `
        <div class="grade-prices">
            <div class="grade-prices-head">
                <div>
                    <div class="grade-title">Pricecharting ceny</div>
                    <div class="grade-subtitle">všetky dostupné grade</div>
                </div>
                ${sourceLink}
            </div>
            <div class="grade-grid">
                ${grades.map(grade => `
                    <div class="grade-row">
                        <span class="grade-label">${escapeHtml(grade.label)}</span>
                        <span class="grade-value">${formatChartMoney(toEur(grade.price, 'USD'))}</span>
                    </div>
                `).join('')}
            </div>
            <div class="grade-note">Zdroj: PriceCharting. Zobrazené sú všetky dostupné grade. Ceny sú prepočítané na EUR a môžu sa líšiť podľa stavu karty.</div>
        </div>
    `;
}

function gradingPriceHtml(card) {
    const best = gradingPriceForCard(card);
    if (!best) return '-';
    return `${formatEur(best.value)} <span class="grading-max-label">${escapeHtml(best.label)}</span>`;
}

function renderGradingPanel(card) {
    const grading = card && card.grading ? card.grading : null;
    const status = grading ? String(grading.status || '') : '';
    const grade = gradingGrade(card);
    const detailButton = (label) => `
        <button class="grading-action" onclick="startCardGrading(${jsString(card.id)})">
            ${escapeHtml(label)}
        </button>
    `;

    if (status === 'processing') {
        return `
            <div class="grading-panel processing">
                <div class="grading-panel-head">
                    <div>
                        <div class="grading-title">AI grading</div>
                        <div class="grading-subtitle">Ximilar práve hodnotí fotky</div>
                    </div>
                    <span class="grading-spinner" aria-hidden="true"></span>
                </div>
                <p class="grading-copy">Hodnotenie zvyčajne trvá 10–30 sekúnd. Môžeš pokračovať v prehliadaní aplikácie, ozveme sa, keď bude hotové.</p>
            </div>
        `;
    }

    if (status === 'error') {
        return `
            <div class="grading-panel error">
                <div class="grading-panel-head">
                    <div>
                        <div class="grading-title">AI grading</div>
                        <div class="grading-subtitle">Hodnotenie sa nepodarilo</div>
                    </div>
                </div>
                <p class="grading-copy">${escapeHtml(grading.error || 'Skús to znova.')}</p>
                ${detailButton('Skúsiť znova')}
            </div>
        `;
    }

    if (grade <= 0) {
        return `
            <div class="grading-panel">
                <div class="grading-panel-head">
                    <div>
                        <div class="grading-title">AI grading</div>
                        <div class="grading-subtitle">Ximilar pre-grading z fotiek</div>
                    </div>
                    <span class="grading-badge-empty">Nové</span>
                </div>
                <p class="grading-copy">Odfoť prednú a zadnú stranu. AI odhadne centrovanie, rohy, okraje a povrch karty.</p>
                ${detailButton('Ohodnoť kartu')}
                <p class="grading-note">Odhad, nie oficiálna známka PSA/BGS/CGC.</p>
            </div>
        `;
    }

    const sub = [
        ['Rohy', grading.corners],
        ['Okraje', grading.edges],
        ['Povrch', grading.surface],
        ['Centrovanie', grading.centering]
    ].filter(([, value]) => Number.isFinite(Number(value)) && Number(value) > 0);

    const predictedPrice = gradingPriceForCard(card);
    return `
        <div class="grading-panel done">
            <div class="grading-panel-head">
                <div>
                    <div class="grading-title">AI grading</div>
                    <div class="grading-subtitle">${escapeHtml(grading.condition || 'Odhad stavu')} · Ximilar</div>
                </div>
                <div class="grading-score">${formatGrade(grade)}</div>
            </div>
            ${sub.length ? `
                <div class="grading-subgrades">
                    ${sub.map(([label, value]) => `
                        <div class="grading-subgrade">
                            <span>${escapeHtml(label)}</span>
                            <strong>${formatGrade(value)}</strong>
                        </div>
                    `).join('')}
                </div>
            ` : ''}
            ${predictedPrice ? `<div class="grading-max-line">Cena pri grade ${formatGrade(grade)} <strong>${formatEur(predictedPrice.value)}</strong> <span>${escapeHtml(predictedPrice.label)}</span></div>` : ''}
            <div class="grading-actions">
                ${detailButton('Ohodnotiť znova')}
                ${grading.frontImageUrl ? `<button class="grading-link" onclick="openExternalUrl(${jsString(safeExternalUrl(grading.frontImageUrl))})">Náhľad AI</button>` : ''}
            </div>
            <p class="grading-note">Odhad z fotiek, nie oficiálna známka. Foto z ${escapeHtml(grading.gradedAt ? new Date(grading.gradedAt).toLocaleDateString('sk-SK') : 'Ximilar')}.</p>
        </div>
    `;
}

function startCardGrading(cardId) {
    const card = findCardForImage(cardId) || state.binders.flatMap(b => b.cards).find(c => c.id === cardId);
    if (!card) return;
    if (!window.flutterBridge) {
        showErrorToast('Bridge nie je dostupný.');
        return;
    }
    if (!gradingConfigured) {
        showGradingSetup(card.id);
        return;
    }
    window.flutterBridge.postMessage('startCardGrading:' + JSON.stringify({
        id: card.id,
        name: card.name,
        game: card.game
    }));
}

function handleGradingStarted(cardId) {
    const updated = updateCardEverywhere(cardId, card => {
        card.grading = {
            status: 'processing',
            startedAt: new Date().toISOString(),
            provider: 'ximilar'
        };
    });
    if (!updated) return;
    saveState();
    renderBinder(true);
    refreshOpenCardDetail(cardId);
    showToast('Hodnotenie prebieha na pozadí. Ozveme sa, keď bude hotové.');
}

function handleGradingCancelled(cardId) {
    refreshOpenCardDetail(cardId);
}

function handleGradingError(cardId, message) {
    const text = String(message || 'Hodnotenie zlyhalo.');
    const updated = updateCardEverywhere(cardId, card => {
        card.grading = {
            status: 'error',
            error: text,
            provider: 'ximilar'
        };
    });
    if (!updated) return;
    saveState();
    renderBinder(true);
    refreshOpenCardDetail(cardId);
    showErrorToast(text);
}

let gradingReadyCardId = '';

function handleGradingResult(cardId, result, openDetail = false) {
    const grade = Number(result && result.grade);
    if (!Number.isFinite(grade) || grade <= 0) return;
    const updated = updateCardEverywhere(cardId, card => {
        card.grading = { ...result, status: 'done', grade };
    });
    if (!updated) {
        showErrorToast('Karta už nie je v zbierke, hodnotenie sa neuložilo.');
        return;
    }
    saveState();
    renderBinder(true);
    if (previewCardId === cardId) showCardDetails(cardId, true, previewCardKey);
    if (openDetail) {
        openGradedCard(cardId);
    } else {
        showGradingReady(cardId, result);
    }
}

function showGradingReady(cardId, result) {
    gradingReadyCardId = cardId;
    const card = state.binders.flatMap(b => b.cards).find(c => c.id === cardId);
    const name = card && card.name ? card.name : 'Karta';
    const nameNode = document.getElementById('grading-ready-name');
    const gradeNode = document.getElementById('grading-ready-grade');
    const conditionNode = document.getElementById('grading-ready-condition');
    if (nameNode) nameNode.innerText = name;
    if (gradeNode) gradeNode.innerText = formatGrade(result.grade);
    if (conditionNode) conditionNode.innerText = String(result.condition || 'AI odhad');
    const modal = document.getElementById('grading-ready-modal');
    if (modal) modal.classList.add('active');
}

function closeGradingReady(event) {
    if (event && event.target !== event.currentTarget) return;
    const modal = document.getElementById('grading-ready-modal');
    if (modal) modal.classList.remove('active');
}

function openGradedCardFromReady() {
    const cardId = gradingReadyCardId;
    const modal = document.getElementById('grading-ready-modal');
    if (modal) modal.classList.remove('active');
    if (cardId) openGradedCard(cardId);
}

function openGradedCard(cardId) {
    const binder = state.binders.find(item => item.cards.some(card => card.id === cardId));
    if (binder) {
        state.currentBinderId = binder.id;
        renderBinderSelector();
        renderBinder();
    }
    if (typeof updateNav === 'function') updateNav('nav-binder');
    showCardDetails(cardId);
}

function openExternalUrl(url) {
    const safe = safeExternalUrl(url);
    if (!safe || !window.flutterBridge) return;
    window.flutterBridge.postMessage('openExternal:' + JSON.stringify({ url: safe }));
}

function showGradingSetup(cardId) {
    pendingGradingSetupCardId = String(cardId || '');
    const input = document.getElementById('grading-setup-token');
    const status = document.getElementById('grading-setup-status');
    if (input) input.value = '';
    if (status) {
        status.innerText = 'Token sa uloží len do tohto zariadenia. Free plán Ximilaru dáva 10 hodnotení mesačne.';
    }
    const modal = document.getElementById('grading-setup-modal');
    if (modal) modal.classList.add('active');
}

function closeGradingSetup(event) {
    if (event && event.target !== event.currentTarget) return;
    pendingGradingSetupCardId = '';
    const modal = document.getElementById('grading-setup-modal');
    if (modal) modal.classList.remove('active');
}

function saveGradingTokenFromSetup() {
    const input = document.getElementById('grading-setup-token');
    const token = input ? input.value.trim() : '';
    const status = document.getElementById('grading-setup-status');
    if (!token) {
        if (status) status.innerText = 'Najprv vlož API token z Ximilar App.';
        return;
    }
    if (!window.flutterBridge) {
        if (status) status.innerText = 'Bridge nie je dostupný.';
        return;
    }
    if (status) status.innerText = 'Ukladám token...';
    window.flutterBridge.postMessage('saveGradingToken:' + JSON.stringify({ token }));
}

function requestGradingConfig() {
    if (!window.flutterBridge) return;
    window.flutterBridge.postMessage('gradingConfig:');
}

function formatCacheBytes(bytes) {
    const value = Math.max(0, Number(bytes) || 0);
    if (value >= 1024 * 1024) return `${(value / (1024 * 1024)).toFixed(1).replace('.', ',')} MB`;
    if (value >= 1024) return `${Math.round(value / 1024)} kB`;
    return `${Math.round(value)} B`;
}

function requestImageCacheStats() {
    if (!window.flutterBridge) return;
    try { window.flutterBridge.postMessage('getImageCacheStats:'); } catch (_) {}
}

function handleImageCacheStats(data) {
    const stats = data && typeof data === 'object' ? data : {};
    const status = document.getElementById('image-cache-status');
    if (status) {
        const used = formatCacheBytes(stats.usedBytes);
        const limit = formatCacheBytes(stats.limitBytes);
        const photos = Math.max(0, Math.floor(Number(stats.photoCount) || 0));
        const photoSize = formatCacheBytes(stats.photoBytes);
        status.innerText = `Stiahnuté obrázky: ${used} z ${limit} · vlastné fotky: ${photos} (${photoSize})`;
    }
    const button = document.getElementById('clear-image-cache-btn');
    if (button) {
        button.disabled = false;
        button.innerText = 'Vyčistiť stiahnuté obrázky';
        if (stats.cleared === true) {
            showToast('Stiahnuté obrázky boli vymazané. Vlastné fotky zostali.');
        }
    }
}

function clearImageCache() {
    if (!window.flutterBridge) return;
    const button = document.getElementById('clear-image-cache-btn');
    if (button) {
        button.disabled = true;
        button.innerText = 'Čistím…';
    }
    try {
        window.flutterBridge.postMessage('clearImageCache:');
    } catch (_) {
        if (button) {
            button.disabled = false;
            button.innerText = 'Vyčistiť stiahnuté obrázky';
        }
    }
}

function handleGradingConfig(data) {
    gradingConfigured = !!(data && data.configured);
    const status = document.getElementById('grading-token-status');
    if (status) {
        status.innerText = gradingConfigured
            ? 'Ximilar token je uložený v tomto zariadení.'
            : 'Token nie je nastavený. Free plán Ximilaru dáva 1 000 kreditov/mesiac = 10 hodnotení.';
    }
}

function saveGradingToken() {
    const input = document.getElementById('grading-token-input');
    const token = input ? input.value.trim() : '';
    if (!token) {
        showErrorToast('Vlož Ximilar API token.');
        return;
    }
    if (!window.flutterBridge) {
        showErrorToast('Bridge nie je dostupný.');
        return;
    }
    window.flutterBridge.postMessage('saveGradingToken:' + JSON.stringify({ token }));
}

function clearGradingToken() {
    if (!window.flutterBridge) return;
    window.flutterBridge.postMessage('clearGradingToken:');
}

function handleGradingTokenSaved(ok, message) {
    const text = String(message || (ok ? 'Uložené.' : 'Nepodarilo sa uložiť token.'));
    const input = document.getElementById('grading-token-input');
    if (ok && input) input.value = '';
    const status = document.getElementById('grading-token-status');
    if (status && message) status.innerText = message;

    const setupInput = document.getElementById('grading-setup-token');
    const setupStatus = document.getElementById('grading-setup-status');
    if (setupStatus) setupStatus.innerText = text;
    if (ok && setupInput) setupInput.value = '';

    showToast(text);

    if (ok && pendingGradingSetupCardId) {
        const cardId = pendingGradingSetupCardId;
        pendingGradingSetupCardId = '';
        const modal = document.getElementById('grading-setup-modal');
        if (modal) modal.classList.remove('active');
        setTimeout(() => startCardGrading(cardId), 0);
    }
}

const PRICE_CHARTING_RETRY_MS = 10 * 60 * 1000;

/** PriceCharting lists special foils as a separate product, e.g. "Drednaw [Cracked Ice]". */
function priceChartingVariantForCard(card) {
    if (!card) return '';
    const label = String(card.variantLabel || '').trim();
    if (label && label.toLowerCase() !== 'normal') return label;
    const finish = finishLabel(card);
    return finish && finish.toLowerCase() !== 'normal' ? finish : '';
}

function requestPriceCharting(card) {
    // MTG cards have no PriceCharting grade table, so don't even search for it.
    // Chinese/Korean dataset cards are not indexed by PriceCharting/TCGdex the
    // same way, so avoid pointless failing requests too.
    if (!card || isMtgCard(card) || card.source === 'ptcg-chs' || card.source === 'ptcg-kr' || !state.settings.priceCharting || !window.flutterBridge) return;
    const variant = priceChartingVariantForCard(card);
    // Older saved cards may only contain a subset of the grade table, or were
    // fetched without the special-foil variant (for example Cracked Ice).
    if (Array.isArray(card.gradePrices) && card.gradePrices.length > 0 && card.priceChartingFull &&
        String(card.priceChartingVariant || '') === variant) return;
    if (card.priceChartingError) {
        const failedAt = Number(card.priceChartingErrorAt) || 0;
        // A failed lookup used to block the card forever. Retry automatically
        // after a short cooldown; old saved errors without a timestamp retry now.
        if (failedAt && Date.now() - failedAt < PRICE_CHARTING_RETRY_MS) return;
        card.priceChartingError = false;
    }
    if (priceChartingRequests.has(card.id)) return;

    priceChartingRequests.add(card.id);
    window.flutterBridge.postMessage('fetchPriceCharting:' + JSON.stringify({
        id: card.id,
        name: card.name,
        set: card.set,
        number: card.number,
        game: card.game,
        language: normalizeLanguage(card.language),
        variant,
        priceChartingUrl: card.priceChartingUrl || ''
    }));
}

function requestPriceChartingForCurrent() {
    if (!previewCardId) return;
    let card = state.searchResults.find(item => item.id === previewCardId);
    if (!card) {
        const binder = getCurrentBinder();
        card = binder ? binder.cards.find(item => item.id === previewCardId) : null;
    }
    if (!card) return;
    card.priceChartingError = false;
    card.priceChartingErrorAt = 0;
    card.priceChartingFull = false;
    requestPriceCharting(card);
    if (previewCardId) {
        const cardModal = document.getElementById('card-modal');
        if (cardModal && cardModal.classList.contains('active')) {
            if (cardModalReturnTo === 'search') {
                renderPreview(card);
            } else {
                showCardDetails(previewCardId, true);
            }
        }
    }
}

function handlePriceCharting(cardId, data, language = null, game = null) {
    priceChartingRequests.delete(cardId);
    if (!data || typeof data !== 'object') return;

    const wantedLanguage = language ? normalizeLanguage(language) : null;
    const wantedGame = game ? String(game).toLowerCase() : null;
    let updatedCard = null;
    const updateCard = card => {
        if (!card || card.id !== cardId) return;
        if (wantedLanguage && normalizeLanguage(card.language) !== wantedLanguage) return;
        if (wantedGame && String(card.game || 'pokemon').toLowerCase() !== wantedGame) return;
        const isMtg = isMtgCard(card) || wantedGame === 'mtg';
        // MTG has no grade table. A PriceCharting fallback may still supply a
        // base price, but its grades are intentionally ignored.
        const grades = isMtg ? [] : (Array.isArray(data.gradePrices) ? data.gradePrices : []);
        const fallbackPrice = Number(data.price) || 0;
        card.gradePrices = grades;
        card.priceChartingFull = !isMtg && (grades.length > 0 || fallbackPrice > 0);
        card.priceChartingUrl = String(data.url || card.priceChartingUrl || '');
        card.priceChartingUpdated = String(data.updated || new Date().toISOString());
        card.priceChartingError = !isMtg && grades.length === 0 && fallbackPrice <= 0;
        card.priceChartingErrorAt = 0;
        if (!isMtg) card.priceChartingVariant = priceChartingVariantForCard(card);


        const currentPrice = cardEurValue(card);
        const source = String(card.priceSource || '').toLowerCase();
        // Cardmarket/TCGdex is the base price. PriceCharting is only a fallback
        // when no base price exists, so never replace it here.
        const hasBasePrice = currentPrice > 0 && source !== 'pricecharting';
        if (fallbackPrice > 0 && !hasBasePrice) {
            card.currentPrice = fallbackPrice;
            card.priceSource = 'pricecharting';
            card.priceCurrency = 'USD';
            card.lastUpdated = new Date().toISOString();
        }
        updatedCard = card;
    };

    state.binders.forEach(binder => binder.cards.forEach(updateCard));
    state.searchResults.forEach(updateCard);

    if (!updatedCard) return;

    ensureValueHistory();
    recordValueSnapshotsDebounced();
    saveStateDebounced();

    const nodes = cardNodesFor(cardId, previewCardKey);
    nodes.forEach(node => {
        const priceNode = node.querySelector('.card-price');
        if (priceNode) priceNode.innerText = formatCardPrice(updatedCard);
        node.classList.toggle('glow', state.settings.glowEffect && isHighValue(updatedCard));
    });
    updateBinderTotal();

    const activeBinder = getCurrentBinder();
    if (gradingGrade(updatedCard) > 0) {
        // The card tile was rendered before its grade prices arrived, so its
        // inline grading price would otherwise stay missing.
        renderBinder(true);
    } else if (activeBinder && (activeBinder.sortMode === 'price_desc' || activeBinder.sortMode === 'price_asc')) {
        renderBinder(true);
    }

    if (previewCardId === cardId) {
        if (cardModalReturnTo === 'search') {
            const card = state.searchResults.find(item => item.id === cardId);
            if (card) renderPreview(card);
        } else {
            showCardDetails(cardId, true, previewCardKey);
        }
    }

    if (document.getElementById('overview-modal').classList.contains('active')) {
        renderOverview();
    }
}

function handlePriceChartingError(cardId, language = null, game = null) {
    priceChartingRequests.delete(cardId);
    const wantedLanguage = language ? normalizeLanguage(language) : null;
    const wantedGame = game ? String(game).toLowerCase() : null;
    const matches = card =>
        card && card.id === cardId &&
        (!wantedLanguage || normalizeLanguage(card.language) === wantedLanguage) &&
        (!wantedGame || String(card.game || 'pokemon').toLowerCase() === wantedGame);
    let failed = null;
    state.binders.forEach(binder => binder.cards.forEach(card => {
        if (matches(card)) {
            card.priceChartingError = true;
            card.priceChartingErrorAt = Date.now();
            failed = card;
        }
    }));
    state.searchResults.forEach(card => {
        if (matches(card)) {
            card.priceChartingError = true;
            card.priceChartingErrorAt = Date.now();
            failed = card;
        }
    });
    if (failed && previewCardId === cardId) {
        if (cardModalReturnTo === 'search') {
            const card = state.searchResults.find(item => item.id === cardId);
            if (card) renderPreview(card);
        } else {
            showCardDetails(cardId, true, previewCardKey);
        }
    }
}

const HOLO_DEG_TO_RAD = Math.PI / 180;
const HOLO_RAD_TO_DEG = 180 / Math.PI;

function holoQuatMultiply(a, b) {
    const aw = a[0], ax = a[1], ay = a[2], az = a[3];
    const bw = b[0], bx = b[1], by = b[2], bz = b[3];
    return [
        aw * bw - ax * bx - ay * by - az * bz,
        aw * bx + ax * bw + ay * bz - az * by,
        aw * by - ax * bz + ay * bw + az * bx,
        aw * bz + ax * by - ay * bx + az * bw
    ];
}

function holoQuatConjugate(q) {
    return [q[0], -q[1], -q[2], -q[3]];
}

// W3C device orientation (Z-X'-Y'') as a quaternion. Quaternions avoid the
// Euler gimbal-lock jumps that happen when the phone is held vertically
// (beta around 90 degrees).
function holoOrientationQuaternion(alpha, beta, gamma) {
    const a = alpha * HOLO_DEG_TO_RAD * 0.5;
    const b = beta * HOLO_DEG_TO_RAD * 0.5;
    const g = gamma * HOLO_DEG_TO_RAD * 0.5;
    const qz = [Math.cos(a), 0, 0, Math.sin(a)];
    const qx = [Math.cos(b), Math.sin(b), 0, 0];
    const qy = [Math.cos(g), 0, Math.sin(g), 0];
    return holoQuatMultiply(holoQuatMultiply(qz, qx), qy);
}

function holoRelativeTiltDegrees(baseQuat, currentQuat) {
    let [w, x, y, z] = holoQuatMultiply(holoQuatConjugate(baseQuat), currentQuat);
    if (w < 0) {
        w = -w;
        x = -x;
        y = -y;
        z = -z;
    }
    const sinHalf = Math.hypot(x, y, z);
    if (sinHalf < 1e-6) return { x: 0, y: 0, z: 0 };
    const angle = 2 * Math.atan2(sinHalf, w);
    const scale = angle / sinHalf * HOLO_RAD_TO_DEG;
    return { x: x * scale, y: y * scale, z: z * scale };
}

function writeHoloTilt(rotateX, rotateY, shineX, shineY) {
    const card = document.querySelector('#card-detail-content .holo-card');
    if (!card) return;
    card.style.setProperty('--rx', `${rotateX.toFixed(2)}deg`);
    card.style.setProperty('--ry', `${rotateY.toFixed(2)}deg`);
    // Unitless 0..100 values: the finish effects combine them with CSS units
    // (percentages for background positions, px/deg for parallax layers).
    card.style.setProperty('--mx', shineX.toFixed(1));
    card.style.setProperty('--my', shineY.toFixed(1));
}

function applyHoloTilt(rotateX, rotateY, shineX, shineY) {
    if (holoTiltFrame) {
        cancelAnimationFrame(holoTiltFrame);
        holoTiltFrame = null;
    }
    holoTiltTarget = { rx: rotateX, ry: rotateY, mx: shineX, my: shineY };
    holoTiltCurrent = { rx: rotateX, ry: rotateY, mx: shineX, my: shineY };
    writeHoloTilt(rotateX, rotateY, shineX, shineY);
}

// Low-pass filtered, frame-synced tilt updates: sensor noise and tiny hand
// tremors no longer make the card jump around.
function queueHoloTilt(rotateX, rotateY, shineX, shineY) {
    holoTiltTarget = { rx: rotateX, ry: rotateY, mx: shineX, my: shineY };
    if (holoTiltFrame) return;
    const step = () => {
        const t = holoTiltTarget;
        const c = holoTiltCurrent;
        const k = 0.22;
        c.rx += (t.rx - c.rx) * k;
        c.ry += (t.ry - c.ry) * k;
        c.mx += (t.mx - c.mx) * k;
        c.my += (t.my - c.my) * k;
        const settled = Math.abs(t.rx - c.rx) < 0.04 &&
            Math.abs(t.ry - c.ry) < 0.04 &&
            Math.abs(t.mx - c.mx) < 0.06 &&
            Math.abs(t.my - c.my) < 0.06;
        if (settled) {
            c.rx = t.rx;
            c.ry = t.ry;
            c.mx = t.mx;
            c.my = t.my;
            holoTiltFrame = null;
            writeHoloTilt(c.rx, c.ry, c.mx, c.my);
            return;
        }
        writeHoloTilt(c.rx, c.ry, c.mx, c.my);
        holoTiltFrame = requestAnimationFrame(step);
    };
    holoTiltFrame = requestAnimationFrame(step);
}

function ensureHoloOrientationListener() {
    if (holoTiltBound) return;
    holoTiltBound = true;
    window.addEventListener('deviceorientation', event => {
        if (event.beta === null || event.beta === undefined) return;
        const beta = Number(event.beta);
        const gamma = Number(event.gamma) || 0;
        const alpha = Number(event.alpha) || 0;
        if (!Number.isFinite(beta)) return;
        holoLastOrientation = { beta, gamma, known: true, at: Date.now() };

        if (!state.settings.holoEffect) return;
        const modal = document.getElementById('card-modal');
        if (!modal || !modal.classList.contains('active')) return;

        const currentQuat = holoOrientationQuaternion(alpha, beta, gamma);
        // Always calibrate to the phone's current pose on the first event
        // after opening the detail. When lying down or holding the phone at
        // an angle the card therefore starts straight, and only movement
        // relative to that pose tilts it.
        if (holoCalibrating || !holoTiltBase.quat) {
            holoTiltBase = { beta, gamma, quat: currentQuat };
            holoCalibrating = false;
            applyHoloTilt(0, 0, 50, 50);
            return;
        }

        const relative = holoRelativeTiltDegrees(holoTiltBase.quat, currentQuat);
        // Small dead zone suppresses hand tremor while keeping larger tilts
        // responsive, even when the phone is upright (the old Euler values
        // jumped at that angle).
        const deadZone = 0.8;
        const effX = Math.abs(relative.x) < deadZone
            ? 0
            : relative.x - Math.sign(relative.x) * deadZone;
        const effY = Math.abs(relative.y) < deadZone
            ? 0
            : relative.y - Math.sign(relative.y) * deadZone;
        const rotateX = Math.max(-22, Math.min(22, effX / 3.2));
        const rotateY = Math.max(-26, Math.min(26, -effY / 3.1));
        const shineX = Math.max(0, Math.min(100, 50 + effY * 2.3));
        const shineY = Math.max(0, Math.min(100, 50 + effX * 2.0));
        queueHoloTilt(rotateX, rotateY, shineX, shineY);
    }, true);
}

function beginHoloTilt() {
    ensureHoloOrientationListener();
    if (holoTiltFrame) {
        cancelAnimationFrame(holoTiltFrame);
        holoTiltFrame = null;
    }
    // Recalibrate on the first orientation event of this opening instead of
    // reusing an old pose from a previous detail view.
    holoCalibrating = true;
    holoTiltBase = { beta: null, gamma: null, quat: null };
    applyHoloTilt(0, 0, 50, 50);
}

function resetHoloTilt() {
    holoCalibrating = false;
    queueHoloTilt(0, 0, 50, 50);
}

function attachHoloTilt() {
    ensureHoloOrientationListener();

    const card = document.querySelector('#card-detail-content .holo-card');
    if (!card) return;

    card.addEventListener('pointermove', event => {
        if (!state.settings.holoEffect) return;
        const rect = card.getBoundingClientRect();
        if (rect.width === 0 || rect.height === 0) return;
        const x = Math.max(0, Math.min(1, (event.clientX - rect.left) / rect.width));
        const y = Math.max(0, Math.min(1, (event.clientY - rect.top) / rect.height));
        const rotateY = (x - 0.5) * 42;
        const rotateX = (0.5 - y) * 36;
        queueHoloTilt(rotateX, rotateY, x * 100, y * 100);
    }, { passive: true });
    card.addEventListener('pointerleave', resetHoloTilt);
}

// --- Card Details ---
function showCardDetails(cardId, preserveScroll = false, entryKey = '') {
    if (libraryView === 'decks' && typeof showDeckCardDetails === 'function') {
        showDeckCardDetails(cardId, preserveScroll, entryKey);
        return;
    }
    const binder = getCurrentBinder();
    if (!binder) return;

    let card = entryKey
        ? binder.cards.find(c => c.id === cardId && cardEntryKey(c) === entryKey)
        : null;
    if (!card && !entryKey) card = binder.cards.find(c => c.id === cardId);
    if (!card) card = binder.cards.find(c => c.id === cardId);
    if (!card) return;
    preloadCardDetailImage(card);
    const cardKeyValue = cardEntryKey(card);

    const modal = document.getElementById('card-modal');
    const modalContent = modal ? modal.querySelector('.modal-content') : null;
    const wasActive = modal ? modal.classList.contains('active') : false;
    const previousScroll = preserveScroll && wasActive && modalContent
        ? modalContent.scrollTop
        : 0;

    if (!isMtgCard(card) && state.settings.priceCharting &&
        (!Array.isArray(card.gradePrices) || card.gradePrices.length === 0 || !card.priceChartingFull)) {
        requestPriceCharting(card);
    }

    const qtyButtonStyle = 'width:28px;height:28px;border-radius:8px;border:1px solid rgba(255,255,255,0.2);background:rgba(255,255,255,0.08);color:inherit;font-size:16px;font-weight:800;line-height:1;cursor:pointer;';
    const content = document.getElementById('card-detail-content');
    content.innerHTML = `
        ${cardVisualHtml(card)}
        ${renderDetailImageActions(card)}
        <button type="button" class="btn-secondary card-rules-btn"
                onclick="openCardRules(${jsString(card.id)}, ${jsString(cardKeyValue)})"
                style="width:100%;margin:8px 0 4px;display:flex;align-items:center;justify-content:center;gap:8px;">
            Popis karty
        </button>
        <div class="detail-heading">
            <div class="detail-name" role="button" tabindex="0"
             title="Kliknutím skopíruješ názov karty"
             style="cursor:pointer;"
             onclick="copyCardName(this.textContent)">${escapeHtml(card.name)}</div>
            <div class="detail-set">${escapeHtml(card.set || '-')}</div>
        </div>
        <div class="detail-grid">
            <div class="detail-card"><span class="detail-card-label">Jazyk</span><span class="detail-card-value">${languageFlag(card.language)} ${escapeHtml(languageLabel(card.language))}</span></div>
            <div class="detail-card"><span class="detail-card-label">Edícia</span><span class="detail-card-value">${escapeHtml(card.set || '-')}</span></div>
            <div class="detail-card"><span class="detail-card-label">Rarita</span><span class="detail-card-value">${escapeHtml(card.rarity || '-')}</span></div>
            ${renderFinishCard(card)}
            <div class="detail-card"><span class="detail-card-label">Číslo</span><span class="detail-card-value">${escapeHtml(card.number || '-')}</span></div>
            <div class="detail-card"><span class="detail-card-label">Autor</span><span class="detail-card-value">${escapeHtml(card.artist || '-')}</span></div>
            <div class="detail-card"><span class="detail-card-label">Cena</span><span class="detail-card-value price" id="detail-price">${formatCardPrice(card)}</span></div>
            <div class="detail-card detail-card-quantity">
                <span class="detail-card-label">Počet kusov</span>
                <span class="detail-card-value" style="display:flex;align-items:center;gap:8px;">
                    <button type="button" aria-label="Znížiť počet" style="${qtyButtonStyle}" onclick="adjustCardQuantity(${jsString(card.id)}, ${jsString(cardKeyValue)}, -1)">−</button>
                    <strong>${cardQuantity(card)}×</strong>
                    <button type="button" aria-label="Zvýšiť počet" style="${qtyButtonStyle}" onclick="adjustCardQuantity(${jsString(card.id)}, ${jsString(cardKeyValue)}, 1)">+</button>
                </span>
            </div>
            <div class="detail-card"><span class="detail-card-label">Cena gradingu</span><span class="detail-card-value grading-max-value">${gradingPriceHtml(card)}</span></div>
            <div class="detail-card"><span class="detail-card-label">Zdroj ceny</span><span class="detail-card-value">${escapeHtml(priceSourceLabel(card))}</span></div>
        </div>
        <div id="grading-container">${renderGradingPanel(card)}</div>
        <div id="grade-prices-container">${renderGradePrices(card)}</div>
        <div id="price-history-container">${renderPriceHistory(card)}</div>
        <div class="binder-picker">
            <div class="binder-picker-title">Zaradenie do balíkov</div>
            ${renderMembershipCheckboxes(card)}
        </div>
        <button class="btn-danger" onclick="openRemoveDialog(${jsString(card.id)}, ${jsString(cardKeyValue)})">Odstrániť z tohto balíka</button>
    `;

    cardModalReturnTo = null;
    previewCardId = card.id;
    previewCardKey = cardKeyValue;

    if (preserveScroll && wasActive) {
        // Re-rendering after a binder checkbox change should not throw the
        // user back to the top; opening a different card still starts at 0.
        if (modalContent) modalContent.scrollTop = previousScroll;
        requestAnimationFrame(() => {
            if (modalContent) modalContent.scrollTop = previousScroll;
            attachHoloTilt();
        });
    } else {
        openCardModal();
        requestAnimationFrame(attachHoloTilt);
    }
}

function adjustCardQuantity(cardId, entryKey, delta) {
    const binder = getCurrentBinder();
    if (!binder) return;
    const index = binder.cards.findIndex(
        card => card.id === cardId && cardEntryKey(card) === entryKey
    );
    if (index < 0) return;
    const card = binder.cards[index];
    const next = cardQuantity(card) + Number(delta);
    if (next < 1) {
        removeCardFromBinder(cardId, entryKey);
        return;
    }
    card.quantity = next;
    card.lastUpdated = new Date().toISOString();
    saveState();
    renderBinderSelector();
    renderBinder();
    showCardDetails(cardId, true, entryKey);
}

function priceSourceLabel(card) {
    const source = String(card.priceSource || card.source || '').toLowerCase();
    if (source === 'pricecharting') return 'PriceCharting';
    if (source === 'cardmarket') return 'Cardmarket';
    if (source === 'tcgplayer') return 'TCGPlayer';
    if (source === 'scryfall') return 'Scryfall';
    if (source === 'tcgdex') return 'TCGdex';
    return source ? source : '-';
}

function renderMembershipCheckboxes(card) {
    const entryKey = cardEntryKey(card);
    return state.binders.map(binder => {
        const has = binder.cards.some(c => cardEntryKey(c) === entryKey);
        return `
            <label class="binder-check">
                <input type="checkbox" class="binder-membership-check" data-binder-id="${escapeHtml(binder.id)}" ${has ? 'checked' : ''} onchange="toggleCardInBinder(${jsString(card.id)}, ${jsString(binder.id)}, this.checked, ${jsString(entryKey)})">
                ${escapeHtml(binder.name)}
            </label>
        `;
    }).join('');
}

function removeCardFromBinder(cardId, entryKey = '') {
    const binder = getCurrentBinder();
    if (!binder) return;
    const key = entryKey || previewCardKey;
    const index = binder.cards.findIndex(
        card => card.id === cardId && (!key || cardEntryKey(card) === key)
    );
    if (index < 0) return;
    const card = binder.cards[index];
    const cardKeyValue = cardEntryKey(card);
    if (cardQuantity(card) > 1) {
        card.quantity = cardQuantity(card) - 1;
        card.lastUpdated = new Date().toISOString();
    } else {
        binder.cards.splice(index, 1);
    }
    cleanupOrphanData();
    saveState();
    renderBinderSelector();
    renderBinder();
    const stillThere = binder.cards.some(c => cardEntryKey(c) === cardKeyValue);
    if (stillThere) {
        showCardDetails(cardId, true, cardKeyValue);
    } else {
        closeCardModal();
    }
}

function clearTileDelete() {
    deleteRevealKey = '';
    document.querySelectorAll('.card-item.delete-reveal').forEach(node => {
        node.classList.remove('delete-reveal');
    });
}

function showTileDelete(entryKey) {
    if (!entryKey) return;
    deleteRevealKey = entryKey;
    suppressCardClick = true;
    clearTimeout(suppressClickTimer);
    suppressClickTimer = setTimeout(() => { suppressCardClick = false; }, 800);
    document.querySelectorAll('.card-item').forEach(node => {
        node.classList.toggle('delete-reveal', node.dataset.cardKey === entryKey);
    });
}

function openRemoveDialog(cardId, entryKey = '') {
    const binder = getCurrentBinder();
    if (!binder) return;
    const card = binder.cards.find(c => c.id === cardId && cardEntryKey(c) === entryKey) ||
        binder.cards.find(c => c.id === cardId);
    if (!card) return;
    const key = cardEntryKey(card);
    const max = cardQuantity(card);
    clearTileDelete();
    // With a single copy there is nothing to choose — remove it right away.
    if (max <= 1) {
        removeCopiesFromBinder(cardId, key, 1);
        return;
    }
    removeCopiesTarget = { cardId, entryKey: key, max };
    removeCopiesCount = 1;

    const sub = document.getElementById('remove-copies-sub');
    if (sub) {
        const variant = cardVariantLabel(card);
        const number = card.number ? ` #${card.number}` : '';
        sub.innerText = `${card.name}${number} · ${variant} — v balíku ${max} ks. Koľko kusov chceš odobrať?`;
    }
    const options = document.getElementById('remove-copies-options');
    const sliderWrap = document.getElementById('remove-slider-wrap');
    const slider = document.getElementById('remove-copies-slider');
    if (max > 5) {
        if (options) {
            options.innerHTML = [1, 2, 3].map(n => `
                <button type="button" class="remove-copy-option" data-remove-count="${n}"
                        onclick="selectRemoveCount(${n})">${n} ks</button>
            `).join('');
        }
        if (sliderWrap) sliderWrap.style.display = 'block';
        if (slider) {
            slider.min = '1';
            slider.max = String(max);
            slider.value = '1';
        }
    } else {
        if (options) {
            options.innerHTML = Array.from({ length: max }, (_, i) => i + 1).map(n => `
                <button type="button" class="remove-copy-option" data-remove-count="${n}"
                        onclick="selectRemoveCount(${n})">${n} ks</button>
            `).join('');
        }
        if (sliderWrap) sliderWrap.style.display = 'none';
    }
    selectRemoveCount(1);
    const modal = document.getElementById('remove-copies-modal');
    if (modal) modal.classList.add('active');
}

function selectRemoveCount(value) {
    const target = removeCopiesTarget;
    if (!target) return;
    const chosen = Math.max(1, Math.min(target.max, Math.floor(Number(value) || 1)));
    removeCopiesCount = chosen;
    const slider = document.getElementById('remove-copies-slider');
    if (slider && target.max > 5) slider.value = String(chosen);
    const valueEl = document.getElementById('remove-copies-value');
    if (valueEl) {
        valueEl.innerText = target.max > 5 ? `${chosen} z ${target.max} ks` : `${chosen} ks`;
    }
    document.querySelectorAll('#remove-copies-options .remove-copy-option').forEach(btn => {
        btn.classList.toggle('active', Number(btn.dataset.removeCount) === chosen);
    });
    const confirm = document.getElementById('remove-copies-confirm');
    if (confirm) {
        confirm.innerText = chosen === target.max
            ? `Odobrať všetkých ${chosen} ks`
            : `Odobrať ${chosen} ks`;
    }
}

function closeRemoveCopiesModal(event) {
    if (event && event.target !== event.currentTarget) return;
    const modal = document.getElementById('remove-copies-modal');
    if (modal) modal.classList.remove('active');
    removeCopiesTarget = null;
    removeCopiesCount = 1;
}

function removeCopiesFromBinder(cardId, entryKey, amount) {
    const binder = getCurrentBinder();
    if (!binder) return;
    const index = binder.cards.findIndex(c => cardEntryKey(c) === entryKey);
    if (index < 0) return;
    const card = binder.cards[index];
    const count = Math.max(1, Math.floor(Number(amount) || 1));
    const remaining = cardQuantity(card) - count;
    if (remaining > 0) {
        card.quantity = remaining;
        card.lastUpdated = new Date().toISOString();
    } else {
        binder.cards.splice(index, 1);
    }

    cleanupOrphanData();
    saveState();
    renderBinderSelector();
    renderBinder();
    if (document.getElementById('binder-modal').classList.contains('active')) {
        renderBinderPicker();
    }
    if (document.getElementById('overview-modal').classList.contains('active')) {
        renderOverview();
    }

    if (previewCardId === cardId && cardModalReturnTo !== 'search') {
        const nextCard = binder.cards.find(c => cardEntryKey(c) === entryKey) ||
            binder.cards.find(c => c.id === cardId);
        if (nextCard) {
            showCardDetails(cardId, true, cardEntryKey(nextCard));
        } else {
            closeCardModal();
        }
    }
}

function confirmRemoveCopies() {
    const target = removeCopiesTarget;
    if (!target) return;
    const amount = Math.max(1, Math.min(target.max, removeCopiesCount));
    removeCopiesFromBinder(target.cardId, target.entryKey, amount);
    closeRemoveCopiesModal();
}

function toggleCardInBinder(cardId, binderId, checked, entryKey = '') {
    const currentBinder = getCurrentBinder();
    const sourceKey = entryKey || previewCardKey;
    let sourceCard = currentBinder && sourceKey
        ? currentBinder.cards.find(c => cardEntryKey(c) === sourceKey)
        : null;
    if (!sourceCard && currentBinder) {
        sourceCard = currentBinder.cards.find(c => c.id === cardId);
    }
    if (!sourceCard) {
        const allCards = state.binders.flatMap(b => b.cards);
        sourceCard = sourceKey
            ? allCards.find(c => c.id === cardId && cardEntryKey(c) === sourceKey)
            : null;
        if (!sourceCard) sourceCard = allCards.find(c => c.id === cardId);
    }

    if (!sourceCard) return;
    const sourceEntryKey = cardEntryKey(sourceCard);

    const binder = state.binders.find(b => b.id === binderId);
    if (!binder) return;

    if (checked) {
        if (!binder.cards.some(c => cardEntryKey(c) === sourceEntryKey)) {
            binder.cards.push({
                ...sourceCard,
                quantity: 1,
                addedAt: new Date().toISOString()
            });
        }
    } else {
        binder.cards = binder.cards.filter(c => cardEntryKey(c) !== sourceEntryKey);
    }

    saveState();
    renderBinderSelector();
    renderBinder();

    const activeBinder = getCurrentBinder();
    if (!activeBinder || !activeBinder.cards.some(c => c.id === cardId)) {
        closeCardModal();
    } else {
        showCardDetails(cardId, true, sourceEntryKey);
    }
}

// --- Search ---
function updateSearchClearVisibility() {
    const input = document.getElementById('search-input');
    const button = document.getElementById('search-clear');
    if (!input || !button) return;
    button.classList.toggle('hidden', input.value.trim().length === 0);
}

function clearSearchInput(focus = true) {
    const input = document.getElementById('search-input');
    if (!input) return;
    input.value = '';
    searchRequestId += 1;
    updateSearchClearVisibility();
    const results = document.getElementById('search-results');
    if (results) results.innerHTML = '';
    if (focus) input.focus();
}

function showSearch({ focus = true } = {}) {
    document.getElementById('search-modal').classList.add('active');
    updateSearchClearVisibility();
    const input = document.getElementById('search-input');
    if (input) {
        if (focus) {
            setTimeout(() => {
                const modal = document.getElementById('search-modal');
                if (modal && modal.classList.contains('active')) input.focus();
            }, 60);
        } else {
            // Scanning opens the result list without summoning the keyboard.
            input.blur();
            setTimeout(() => input.blur(), 60);
        }
    }
    updateNav('nav-search');
}

function performSearch(fromScan = false, language = null, game = null) {
    const query = document.getElementById('search-input').value.trim();
    if (!query) return;

    searchFromScan = fromScan === true;

    const requested = language && language !== 'auto'
        ? language
        : detectLanguage(query);
    const resolvedLanguage = normalizeLanguage(requested);

    const resultsContainer = document.getElementById('search-results');
    resultsContainer.innerHTML = '<p style="color:var(--text-muted); text-align:center; padding:20px;">Hľadám...</p>';

    if (window.flutterBridge) {
        searchRequestId += 1;
        window.flutterBridge.postMessage('searchCards:' + JSON.stringify({
            query,
            ocr: fromScan === true,
            requestId: searchRequestId,
            language: resolvedLanguage,
            game: game || (fromScan ? scanGame : 'all')
        }));
    } else {
        resultsContainer.innerHTML = '<p style="color:var(--danger); text-align:center;">Bridge neaktívny.</p>';
    }
}

function handleSearchResults(results, usedQuery, requestId) {
    if (typeof requestId === 'number' && requestId !== searchRequestId) {
        // A newer search has already started; ignore this late response.
        return;
    }

    if (!Array.isArray(results)) results = [];
    state.searchResults = results.map(card => normalizeCard({
        ...card,
        language: normalizeLanguage(card.language || detectLanguage(card.name || ''))
    }));
    results = state.searchResults;

    const input = document.getElementById('search-input');
    if (input && typeof usedQuery === 'string' && usedQuery.trim().length > 0) {
        const corrected = usedQuery.trim();
        if (corrected !== input.value.trim()) {
            input.value = corrected;
            if (results.length > 0) {
                showToast(`Text upravený na „${corrected}“.`);
            }
        }
    }
    updateSearchClearVisibility();

    const container = document.getElementById('search-results');
    container.innerHTML = '';

    if (results.length === 0) {
        container.innerHTML = '<p style="color:var(--text-muted); text-align:center; padding:20px;">Žiadne výsledky.</p>';
        return;
    }

    results.forEach(card => {
        const div = document.createElement('div');
        div.className = 'search-result-item';
        div.dataset.cardId = card.id;
        div.onclick = () => showSearchPreview(card.id);

        const treatment = String(card.treatment || '').trim();
        const subtitle = [
            card.set,
            card.number ? '#' + card.number : '',
            treatment && treatment !== 'Normal' ? treatment : ''
        ]
            .filter(Boolean)
            .join(' • ');
        const priceLine = card.detailsLoaded
            ? `<p class="search-result-price" style="color:var(--success); font-weight:bold;">${formatCardPrice(card, card.currentPrice ?? card.price)}</p>`
            : '';
        const addButton = card.detailsLoaded
            ? `<button class="add-btn" onclick="event.stopPropagation(); showSearchPreview(${jsString(card.id)})">Pridať</button>`
            : `<span style="font-size:0.7rem;color:var(--text-muted);">detail →</span>`;

        div.innerHTML = `
            <img loading="lazy" src="${thumbnailImageSource(card.imageUri)}" data-detail-src="${imageSource(card.imageUri)}" decoding="async" onerror="handleCardImageError(this)">
            <div class="search-result-info">
                <h4>${escapeHtml(card.name)} <span class="search-result-flag" title="${escapeHtml(languageLabel(card.language))}">${languageFlag(card.language)}</span></h4>
                <p>${escapeHtml(subtitle)}</p>
                ${priceLine}
            </div>
            ${addButton}
        `;
        container.appendChild(div);
    });
}

function renderAddBinderCheckboxes(card) {
    return state.binders.map(binder => {
        const existingKey = cardEntryKey(card);
        const existing = binder.cards.find(c => cardEntryKey(c) === existingKey);
        const already = Boolean(existing);
        const checked = already || binder.id === state.currentBinderId;
        const note = already ? ` (už ${cardQuantity(existing)}×)` : '';
        return `
            <label class="binder-check">
                <input type="checkbox" class="binder-add-check" data-binder-id="${escapeHtml(binder.id)}" ${checked ? 'checked' : ''}>
                ${escapeHtml(binder.name)}${note}
            </label>
        `;
    }).join('');
}

function renderPreview(card) {
    const content = document.getElementById('card-detail-content');
    const priceText = card.detailsLoaded
        ? formatCardPrice(card, card.price ?? card.currentPrice)
        : 'Načítavam...';

    if (!isMtgCard(card) && card.detailsLoaded && state.settings.priceCharting &&
        (!Array.isArray(card.gradePrices) || card.gradePrices.length === 0 || !card.priceChartingFull)) {
        requestPriceCharting(card);
    }

    const addButton = card.detailsLoaded
        ? `<button class="btn-primary" onclick="addCardToSelectedBinders(${jsString(card.id)})">Pridať do vybraných balíkov</button>`
        : `<button class="btn-primary" disabled style="opacity:0.5;">Načítavam detaily...</button>`;

    content.innerHTML = `
        ${cardVisualHtml(card)}
        ${renderDetailImageActions(card)}
        <button type="button" class="btn-secondary card-rules-btn"
                onclick="openCardRules(${jsString(card.id)}, ${jsString(cardEntryKey(card))})"
                style="width:100%;margin:8px 0 4px;display:flex;align-items:center;justify-content:center;gap:8px;">
            Popis karty
        </button>
        <div class="detail-heading">
            <div class="detail-name" role="button" tabindex="0"
             title="Kliknutím skopíruješ názov karty"
             style="cursor:pointer;"
             onclick="copyCardName(this.textContent)">${escapeHtml(card.name)}</div>
            <div class="detail-set">${escapeHtml(card.set || '-')}</div>
        </div>
        <div class="detail-grid">
            <div class="detail-card"><span class="detail-card-label">Jazyk</span><span class="detail-card-value">${languageFlag(card.language)} ${escapeHtml(languageLabel(card.language))}</span></div>
            <div class="detail-card"><span class="detail-card-label">Edícia</span><span class="detail-card-value">${escapeHtml(card.set || '-')}</span></div>
            <div class="detail-card"><span class="detail-card-label">Rarita</span><span class="detail-card-value">${escapeHtml(card.rarity || '-')}</span></div>
            ${renderFinishCard(card)}
            <div class="detail-card"><span class="detail-card-label">Číslo</span><span class="detail-card-value">${escapeHtml(card.number || '-')}</span></div>
            <div class="detail-card"><span class="detail-card-label">Autor</span><span class="detail-card-value">${escapeHtml(card.artist || '-')}</span></div>
            <div class="detail-card"><span class="detail-card-label">Cena</span><span class="detail-card-value price" id="detail-price">${priceText}</span></div>
            <div class="detail-card"><span class="detail-card-label">Zdroj ceny</span><span class="detail-card-value">${escapeHtml(priceSourceLabel(card))}</span></div>
        </div>
        <div id="grade-prices-container">${renderGradePrices(card)}</div>
        <div id="price-history-container">${renderPriceHistory(card)}</div>
        <div class="binder-picker">
            <div class="binder-picker-title">Pridať do balíkov</div>
            ${renderAddBinderCheckboxes(card)}
            ${addButton}
        </div>
    `;
    requestAnimationFrame(attachHoloTilt);
}

function showSearchPreview(cardId) {
    const card = state.searchResults.find(c => c.id === cardId);
    if (!card) return;

    preloadCardDetailImage(card);
    previewCardId = cardId;
    previewCardKey = cardEntryKey(card);
    cardModalReturnTo = 'search';
    renderPreview(card);

    const searchInput = document.getElementById('search-input');
    if (searchInput) searchInput.blur();
    document.getElementById('search-modal').classList.remove('active');
    openCardModal();

    // Pokemon summaries come without prices/details: fetch them now.
    if (!card.detailsLoaded) {
        if (window.flutterBridge) {
            window.flutterBridge.postMessage('cardDetails:' + JSON.stringify({
                game: card.game,
                id: card.id,
                language: normalizeLanguage(card.language)
            }));
        } else {
            handleCardDetailsError(card.id);
        }
    } else {
        requestPriceCharting(card);
    }
}

function mergeCardFields(base, update) {
    const merged = { ...(base || {}), ...(update || {}) };
    ['imageUri', 'set', 'setId', 'rarity', 'artist', 'number', 'finish'].forEach(field => {
        const value = update ? update[field] : '';
        if ((value === undefined || value === null || String(value).trim() === '') &&
            base && base[field] !== undefined && base[field] !== null) {
            merged[field] = base[field];
        }
    });
    if (!Array.isArray(merged.finishes) || merged.finishes.length === 0) {
        merged.finishes = base && Array.isArray(base.finishes) ? base.finishes : [];
    }
    if (merged.foil === undefined) merged.foil = base ? base.foil : false;
    if (base && base.customImage === true) {
        merged.imageUri = base.imageUri;
        merged.customImage = true;
    }
    return normalizeCard(merged);
}

function handleCardDetails(details) {
    const normalized = normalizeCard(details);
    const index = state.searchResults.findIndex(c => c.id === normalized.id);
    let card = normalized;
    if (index >= 0) {
        card = mergeCardFields(state.searchResults[index], normalized);
        state.searchResults[index] = card;
    }
    if (previewCardId === normalized.id) {
        renderPreview(card);
    }
    handleSearchResults(state.searchResults);
    if (card.detailsLoaded) requestPriceCharting(card);
}

function handleCardDetailsError(cardId) {
    showErrorToast('Nepodarilo sa načítať detaily karty.');
    const index = state.searchResults.findIndex(c => c.id === cardId);
    if (index >= 0) {
        state.searchResults[index] = { ...state.searchResults[index], detailsLoaded: true };
        if (previewCardId === cardId) {
            renderPreview(state.searchResults[index]);
        }
        handleSearchResults(state.searchResults);
    }
}

function findBinderEntry(binder, card) {
    if (!binder || !card) return null;
    const key = cardEntryKey(card);
    let existing = binder.cards.find(item => cardEntryKey(item) === key) || null;
    if (existing) return existing;
    // Older saved cards may have no variantId. Match them by finish when the
    // match is unambiguous, so a previously added card gets +1 instead of a
    // second slot.
    const game = String(card.game || 'pokemon').toLowerCase() === 'mtg' ? 'mtg' : 'pokemon';
    const finish = normalizeFinish(card.finish) || primaryFinish(card);
    if (!finish) return null;
    const legacy = binder.cards.filter(item =>
        item.id === card.id &&
        normalizeLanguage(item.language) === normalizeLanguage(card.language) &&
        (String(item.game || 'pokemon').toLowerCase() === 'mtg' ? 'mtg' : 'pokemon') === game &&
        !String(item.variantId || '').trim() &&
        (normalizeFinish(item.finish) || primaryFinish(item)) === finish
    );
    return legacy.length === 1 ? legacy[0] : null;
}

function buildBinderCard(card) {
    return {
        ...card,
        currentPrice: Number(card.price ?? card.currentPrice) || 0,
        language: normalizeLanguage(card.language),
        addedAt: new Date().toISOString(),
        lastUpdated: new Date().toISOString(),
        source: card.source || (card.game === 'mtg' ? 'scryfall' : 'tcgdex'),
        quantity: 1
    };
}

/**
 * Adds one copy of a card variant to a binder. Same card + same variant
 * increments the quantity; another variant (normal / holo / reverse / Poké
 * Ball reverse...) gets its own slot.
 */
function addCardEntryToBinder(binder, card, { count = 1 } = {}) {
    const amount = Math.max(1, Math.floor(Number(count) || 1));
    const existing = findBinderEntry(binder, card);
    if (existing) {
        existing.quantity = cardQuantity(existing) + amount;
        existing.lastUpdated = new Date().toISOString();
        // Upgrade a legacy entry (without variantId) to the full variant info.
        if (!String(existing.variantId || '').trim() && card.variantId) {
            existing.variantId = card.variantId;
            existing.finish = card.finish || existing.finish;
            existing.finishes = Array.isArray(card.finishes) ? card.finishes : existing.finishes;
            existing.variantLabel = card.variantLabel || existing.variantLabel;
            if (Array.isArray(card.variants) && card.variants.length > 0) {
                existing.variants = card.variants;
            }
        }
        const incomingPrice = Number(card.currentPrice ?? card.price) || 0;
        if (!(Number(existing.currentPrice) > 0) && incomingPrice > 0) {
            existing.currentPrice = incomingPrice;
            existing.priceCurrency = card.priceCurrency || existing.priceCurrency;
            recordPriceSnapshot(existing, incomingPrice);
        }
        return { status: 'incremented', quantity: existing.quantity, card: existing };
    }
    const newCard = buildBinderCard(card);
    newCard.quantity = amount;
    recordPriceSnapshot(newCard, newCard.currentPrice);
    binder.cards.push(newCard);
    return { status: 'added', quantity: newCard.quantity, card: newCard };
}

function addScannedCard(payload) {
    try {
        const addQuantity = Math.max(
            1,
            Math.min(99, Math.floor(Number(payload && payload.addQuantity) || 1))
        );
        const card = normalizeCard(payload);
        const binder = getCurrentBinder();
        if (!binder) return 'no-binder';
        if (!card.id) return 'error';

        const result = addCardEntryToBinder(binder, card, { count: addQuantity });
        saveState();
        renderBinderSelector();
        renderBinder();
        return `added:${result.quantity}`;
    } catch (e) {
        console.error('addScannedCard failed', e);
        return 'error';
    }
}

function addCardToSelectedBinders(cardId) {
    const card = state.searchResults.find(c => c.id === cardId);
    if (!card) return;

    if (!card.detailsLoaded) {
        showErrorToast('Počkaj, načítavam detaily karty...');
        return;
    }

    const selectedIds = Array.from(
        document.querySelectorAll('#card-detail-content .binder-add-check:checked:not(:disabled)')
    ).map(input => input.dataset.binderId);

    if (selectedIds.length === 0) {
        showErrorToast('Vyber aspoň jeden balík.');
        return;
    }

    const normalized = normalizeCard(card);
    let added = 0;
    selectedIds.forEach(binderId => {
        const binder = state.binders.find(b => b.id === binderId);
        if (!binder) return;
        addCardEntryToBinder(binder, normalized);
        added++;
    });

    if (added === 0) {
        showErrorToast('Karta sa nepodarila pridať do balíka.');
        return;
    }

    const wasScanSearch = searchFromScan;
    const wasSearch = cardModalReturnTo === 'search';

    saveState();
    cleanupOrphanData();
    renderBinderSelector();
    renderBinder();
    if (document.getElementById('binder-modal').classList.contains('active')) {
        renderBinderPicker();
    }

    // Remove from search results so the user does not add it twice by mistake.
    state.searchResults = state.searchResults.filter(c => c.id !== cardId);
    handleSearchResults(state.searchResults);

    document.getElementById('card-modal').classList.remove('active');
    document.getElementById('search-modal').classList.remove('active');
    previewCardId = null;
    previewCardKey = '';
    cardModalReturnTo = null;
    searchFromScan = false;
    clearSearchInput(false);

    if (wasScanSearch) {
        // A card added from a scan should immediately continue with the next
        // scan instead of leaving the user on the empty search screen.
        setTimeout(scanCard, 250);
    } else if (wasSearch) {
        showSearch({ focus: false });
    }
}

// --- Scanning ---
function scanCard() {
    if (isScanning) return;
    isScanning = true;
    updateNav('nav-scan');
    if (window.flutterBridge) {
        showToast('Skenujem kartu...');
        window.flutterBridge.postMessage('scanCard:');
    } else {
        alert('Bridge neaktívny.');
        isScanning = false;
    }
}

let toastTimer = null;

function showToast(msg) {
    // Transient success/progress toasts were intentionally removed: they
    // covered the binder and scanner for a few seconds. Real problems go
    // through showErrorToast(), which stays until the user taps it.
}

function showErrorToast(msg, onClick = null) {
    const text = String(msg || '').trim();
    if (!text) return;
    const toast = document.getElementById('toast');
    if (!toast) return;
    toast.innerText = text;
    toast.style.display = 'block';
    toast.onclick = () => {
        toast.style.display = 'none';
        if (typeof onClick === 'function') onClick();
    };
}

let copyToastTimer = null;

function showBriefToast(message) {
    const text = String(message || '').trim();
    if (!text) return;
    const toast = document.getElementById('toast');
    if (!toast) return;
    clearTimeout(copyToastTimer);
    toast.innerText = text;
    toast.style.display = 'block';
    toast.style.borderColor = 'rgba(255,255,255,0.25)';
    toast.onclick = () => { toast.style.display = 'none'; };
    copyToastTimer = setTimeout(() => {
        toast.style.display = 'none';
        toast.style.borderColor = 'rgba(255,138,128,0.85)';
    }, 2200);
}

function copyCardName(text) {
    const value = String(text || '').trim();
    if (!value) return;
    const feedback = () => showBriefToast('Názov karty skopírovaný.');
    if (window.flutterBridge) {
        window.flutterBridge.postMessage('copyText:' + value);
        feedback();
        return;
    }
    if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(value).then(feedback).catch(() => {});
    }
}

function showError(msg) {
    isScanning = false;
    showErrorToast(msg);
}

function handleScanResult(result) {
    isScanning = false;

    let text = '';
    let language = 'en';
    if (typeof result === 'string') {
        text = result;
        language = detectLanguage(text);
    } else if (result && typeof result === 'object') {
        text = String(result.text || '');
        language = normalizeLanguage(result.language || detectLanguage(text));
        if (result.game === 'pokemon' || result.game === 'mtg') {
            scanGame = result.game;
        }
    }

    const query = text.split('\n')[0].trim();
    if (!query) {
        showError("Nepodarilo sa rozpoznať žiadny text.");
        return;
    }

    // The OCR language is only a hint; the actual script in the query wins.
    const detected = detectLanguage(query);
    if (detected === 'en') {
        language = 'en';
    } else if (detected === 'ja') {
        language = 'ja';
    } else if (detected === 'ko') {
        language = 'ko';
    } else if (language === 'en' || !language) {
        language = detected;
    }

    document.getElementById('search-input').value = query;
    updateSearchClearVisibility();
    showSearch({ focus: false });
    performSearch(true, language);
}

// --- Price Verification ---
const pendingPriceTileUpdates = new Map();
let priceRefreshTileFrame = null;
let priceRefreshPendingSave = false;

function cancelPendingPriceTileUpdates() {
    pendingPriceTileUpdates.clear();
    if (priceRefreshTileFrame) {
        cancelAnimationFrame(priceRefreshTileFrame);
        priceRefreshTileFrame = null;
    }
}

function updatePriceTileNode(node, card) {
    if (!node || !node.isConnected) return;
    const priceNode = node.querySelector('.card-price');
    if (priceNode) {
        const priceText = formatCardTilePrice(card);
        if (priceNode.textContent !== priceText) priceNode.textContent = priceText;
        const exact = formatCardPrice(card);
        if (priceNode.title !== exact) priceNode.title = exact;
        const isLong = priceText.length > 11 && priceText.length <= 14;
        const isXLong = priceText.length > 14;
        if (priceNode.classList.contains('price-long') !== isLong) {
            priceNode.classList.toggle('price-long', isLong);
        }
        if (priceNode.classList.contains('price-xlong') !== isXLong) {
            priceNode.classList.toggle('price-xlong', isXLong);
        }
    }
    const shouldGlow = state.settings.glowEffect && isHighValue(card);
    if (node.classList.contains('glow') !== shouldGlow) {
        node.classList.toggle('glow', shouldGlow);
    }
}

function flushPendingPriceTileUpdates() {
    if (priceRefreshTileFrame) {
        cancelAnimationFrame(priceRefreshTileFrame);
        priceRefreshTileFrame = null;
    }
    if (pendingPriceTileUpdates.size === 0) return;
    const entries = Array.from(pendingPriceTileUpdates.entries());
    pendingPriceTileUpdates.clear();
    entries.forEach(([key, card]) => {
        const nodes = cardNodes.get(key);
        if (!nodes || nodes.length === 0) return;
        nodes.forEach(node => updatePriceTileNode(node, card));
    });
}

function schedulePriceTileUpdate(key, card) {
    if (!key || !card) return;
    pendingPriceTileUpdates.set(key, card);
    if (priceRefreshTileFrame) return;
    priceRefreshTileFrame = requestAnimationFrame(() => {
        priceRefreshTileFrame = null;
        flushPendingPriceTileUpdates();
    });
}

function armPriceRefreshSafetyTimer() {
    if (priceRefreshSafetyTimer) clearTimeout(priceRefreshSafetyTimer);
    priceRefreshSafetyTimer = setTimeout(() => {
        priceRefreshSafetyTimer = null;
        // Every arriving price resets this watchdog. A long 800-card refresh
        // must not be mistaken for a dead native worker and flush mid-refresh.
        if (priceRefreshInFlight) flushPriceRefreshUI();
    }, 90000);
}

function flushPriceRefreshUI() {
    if (priceRefreshSafetyTimer) {
        clearTimeout(priceRefreshSafetyTimer);
        priceRefreshSafetyTimer = null;
    }
    priceRefreshInFlight = false;
    priceRefreshPendingUI = false;
    flushPendingPriceTileUpdates();
    if (priceRefreshPendingSave) {
        priceRefreshPendingSave = false;
        if (valueSnapshotTimer) {
            clearTimeout(valueSnapshotTimer);
            valueSnapshotTimer = null;
        }
        recordValueSnapshots();
        saveState();
    }
    updateBinderTotal();
    if (document.getElementById('binder-modal').classList.contains('active')) {
        renderBinderPicker();
    }
    const overviewModal = document.getElementById('overview-modal');
    if (overviewModal && overviewModal.classList.contains('active')) {
        renderOverview();
    }
    const binder = getCurrentBinder();
    if (libraryView !== 'decks' && binder && (binder.sortMode === 'price_desc' || binder.sortMode === 'price_asc')) {
        renderBinder(true);
    }
}

function priceLogicNeedsRefresh() {
    try {
        return localStorage.getItem('raritio_price_logic_version') !== PRICE_LOGIC_VERSION;
    } catch (_) {
        return false;
    }
}

function markPriceLogicVersion() {
    try {
        localStorage.setItem('raritio_price_logic_version', PRICE_LOGIC_VERSION);
    } catch (_) {}
}

function lastAutoPriceRefreshAt() {
    try {
        const stored = Number(localStorage.getItem(AUTO_PRICE_REFRESH_STORAGE_KEY)) || 0;
        if (stored > 0) return stored;
    } catch (_) {}
    // First launch after upgrading: infer the last refresh from the freshest
    // card price so a recent manual refresh does not immediately run again.
    let newest = 0;
    (state.binders || []).forEach(binder => {
        (binder.cards || []).forEach(card => {
            const stamp = Date.parse(String((card && card.lastUpdated) || ''));
            if (Number.isFinite(stamp) && stamp > newest) newest = stamp;
        });
    });
    return newest;
}

function markAutoPriceRefresh() {
    try {
        localStorage.setItem(AUTO_PRICE_REFRESH_STORAGE_KEY, String(Date.now()));
    } catch (_) {}
}

// Startup price refresh is deliberately delayed until the UI is idle and runs
// at most once every three days. Manual refresh in Settings is always allowed.
function scheduleAutomaticPriceRefresh({ repriceHolo = false } = {}) {
    if (!window.flutterBridge) return;
    if (autoPriceRefreshTimer) clearTimeout(autoPriceRefreshTimer);
    const attempt = delay => {
        autoPriceRefreshTimer = setTimeout(() => {
            autoPriceRefreshTimer = null;
            if (!stateHydrated) return;
            if (onboardingActive) {
                attempt(2500);
                return;
            }
            if (priceRefreshInFlight) {
                attempt(4000);
                return;
            }
            const now = Date.now();
            const last = lastAutoPriceRefreshAt();
            if (!repriceHolo && last > 0 && now - last < AUTO_PRICE_REFRESH_INTERVAL_MS) return;
            const run = () => {
                if (!stateHydrated || onboardingActive || priceRefreshInFlight) {
                    if (onboardingActive) attempt(2500);
                    return;
                }
                refreshAllPrices({ silent: true, force: false, repriceHolo });
            };
            if (typeof window.requestIdleCallback === 'function') {
                window.requestIdleCallback(run, { timeout: 2500 });
            } else {
                setTimeout(run, 500);
            }
        }, delay);
    };
    attempt(2200);
}

function refreshAllPrices({ silent = false, force = false, repriceHolo = false } = {}) {
    if (!window.flutterBridge) return false;
    requestExchangeRate();
    if (priceRefreshInFlight) {
        if (!silent) showToast('Ceny sa už aktualizujú...');
        return false;
    }

    const now = Date.now();
    if (!force && now - lastPriceRefresh < 30000) return false;
    lastPriceRefresh = now;
    if (repriceHolo) markPriceLogicVersion();

    const uniqueCards = new Map();
    const autoPriceMaxAge = 6 * 60 * 60 * 1000;
    state.binders.forEach(binder => {
        binder.cards.forEach(card => {
            if (!card || !card.id) return;
            // Chinese dataset cards are not priced by TCGdex/Scryfall. Korean
            // cards are kept: the native side maps them to Japanese TCGdex.
            if (card.source === 'ptcg-chs') return;
            // Automatic startup refresh: skip cards whose price was fetched
            // recently, so reopening the app with a big binder does not fire
            // dozens of Scryfall requests and trigger an IP rate limit.
            const needsHoloReprice = repriceHolo && primaryFinish(card) === 'holo';
            if (!force && !needsHoloReprice) {
                const updatedAt = Date.parse(String(card.lastUpdated || ''));
                if (Number.isFinite(updatedAt) &&
                    now - updatedAt < autoPriceMaxAge &&
                    Number(card.currentPrice) > 0) {
                    return;
                }
            }
            const key = cardKey(card);
            if (!uniqueCards.has(key)) {
                uniqueCards.set(key, card);
            }
        });
    });

    if (uniqueCards.size === 0) {
        markAutoPriceRefresh();
        if (!silent) showToast('Žiadne karty na aktualizáciu.');
        return false;
    }

    if (!silent) showToast('Aktualizujem ceny...');
    priceRefreshSilent = silent;
    priceRefreshInFlight = true;
    priceRefreshPendingUI = false;
    priceRefreshPendingSave = false;
    priceRefreshTileFrame = null;
    pendingPriceTileUpdates.clear();
    armPriceRefreshSafetyTimer();

    // Cards without a price go first so the few missing ones are repaired
    // right away instead of waiting at the end of a long 800-card queue.
    const orderedCards = Array.from(uniqueCards.values()).sort((a, b) => {
        const aHasPrice = Number(a.currentPrice) > 0 ? 1 : 0;
        const bHasPrice = Number(b.currentPrice) > 0 ? 1 : 0;
        return aHasPrice - bHasPrice;
    });
    orderedCards.forEach(card => {
        window.flutterBridge.postMessage('fetchPrice:' + JSON.stringify({
            id: card.id,
            game: card.game,
            name: card.name,
            set: card.set || '',
            setId: card.setId || '',
            number: card.number || '',
            source: card.source || 'tcgdex',
            language: normalizeLanguage(card.language),
            variantId: card.variantId || '',
            finish: primaryFinish(card),
            variantLabel: priceChartingVariantForCard(card),
            priceChartingUrl: card.priceChartingUrl || ''
        }));
    });
    return true;
}

function setPriceRefreshButtonBusy(busy) {
    const button = document.getElementById('refresh-prices-btn');
    if (!button) return;
    button.classList.toggle('spinning', busy);
    button.setAttribute('aria-busy', busy ? 'true' : 'false');
    button.innerText = busy ? 'Aktualizujem ceny…' : 'Aktualizovať ceny';
}

function manualRefreshPrices() {
    setPriceRefreshButtonBusy(true);
    const started = refreshAllPrices({ silent: false, force: true });
    if (!started) {
        setPriceRefreshButtonBusy(false);
        return;
    }
    clearTimeout(priceSpinTimer);
    priceSpinTimer = setTimeout(() => {
        setPriceRefreshButtonBusy(false);
    }, 90000);
}

function updatePriceInUI(cardId, price, language = null, game = null, variantId = '', finish = '', source = '', currency = '') {
    // Any response from the native price worker counts as progress, even if
    // the card was removed from the binder while the queue was running.
    if (priceRefreshInFlight) armPriceRefreshSafetyTimer();
    const wantedLanguage = language ? normalizeLanguage(language) : null;
    const wantedGame = game ? String(game).toLowerCase() : null;
    let updated = false;
    let updatedCard = null;
    const updatedEntries = [];

    state.binders.forEach(binder => {
        binder.cards.forEach(card => {
            if (card.id === cardId &&
                (!wantedLanguage || normalizeLanguage(card.language) === wantedLanguage) &&
                (!wantedGame || String(card.game || 'pokemon').toLowerCase() === wantedGame) &&
                cardMatchesVariant(card, variantId, finish)) {
                card.currentPrice = price;
                card.lastUpdated = new Date().toISOString();
                if (source) {
                    card.priceSource = source;
                    card.priceCurrency = currency || (source === 'cardmarket' ? 'EUR' : 'USD');
                } else if (!card.priceSource || card.priceSource === 'tcgdex' || card.priceSource === 'pricecharting') {
                    card.priceSource = String(card.game || '').toLowerCase() === 'mtg'
                        ? 'scryfall'
                        : 'cardmarket';
                    card.priceCurrency = String(card.game || '').toLowerCase() === 'mtg'
                        ? 'USD'
                        : 'EUR';
                }
                // Keep the stored finish picker in sync with the refreshed price,
                // otherwise re-selecting the same finish would restore the old value.
                if (Array.isArray(card.variants) && card.variants.length > 0) {
                    let matchedVariant = false;
                    card.variants.forEach(variant => {
                        if (!variant) return;
                        const variantKey = String(variant.id || variant.variantId || '');
                        if (variantId && variantKey === String(variantId)) {
                            variant.price = price;
                            variant.priceSource = card.priceSource;
                            variant.priceCurrency = card.priceCurrency;
                            matchedVariant = true;
                        }
                    });
                    if (!matchedVariant && finish) {
                        const wantedFinish = normalizeFinish(finish);
                        card.variants.forEach(variant => {
                            if (variant && normalizeFinish(variant.finish) === wantedFinish) {
                                variant.price = price;
                                variant.priceSource = card.priceSource;
                                variant.priceCurrency = card.priceCurrency;
                            }
                        });
                    }
                }
                recordPriceSnapshot(card, price);
                updatedEntries.push([cardEntryKey(card), card]);
                updatedCard = card;
                updated = true;
            }
        });
    });

    if (!updated) return;

    if (priceRefreshInFlight) {
        // Persist and record history once at the end of the whole refresh.
        priceRefreshPendingSave = true;
    } else {
        recordValueSnapshotsDebounced();
        saveStateDebounced();
    }

    // Update only the tiles that show this exact variant, coalesced to one
    // animation frame and skipping DOM writes when nothing actually changed.
    updatedEntries.forEach(([key, card]) => schedulePriceTileUpdate(key, card));

    // Keep an open detail modal in sync without restarting its animation.
    const cardModal = document.getElementById('card-modal');
    if (cardModal.classList.contains('active') && previewCardId === cardId) {
        const priceElement = document.getElementById('detail-price');
        if (priceElement) {
            priceElement.innerText = formatCardPrice(updatedCard, price);
        }
        if (cardModalReturnTo === 'search') {
            const index = state.searchResults.findIndex(c => c.id === cardId);
            if (index >= 0) {
                state.searchResults[index].price = price;
                state.searchResults[index].currentPrice = price;
                state.searchResults[index].detailsLoaded = true;
                if (updatedCard && Array.isArray(updatedCard.priceHistory)) {
                    state.searchResults[index].priceHistory = updatedCard.priceHistory;
                }
                updateSearchResultPrice(cardId, price);
            }
        }
    }

    if (priceRefreshInFlight) {
        // Prices are arriving card by card. Do not rerender the binder picker,
        // totals or overview here: wait for onPriceRefreshFinished so the
        // whole binder value changes once and the cards do not blink.
        priceRefreshPendingUI = true;
        armPriceRefreshSafetyTimer();
        return;
    }

    flushPendingPriceTileUpdates();
    updateBinderTotal();

    if (document.getElementById('binder-modal').classList.contains('active')) {
        renderBinderPicker();
    }

    const overviewModal = document.getElementById('overview-modal');
    if (overviewModal && overviewModal.classList.contains('active')) {
        renderOverview();
    }
}

function updateSearchResultPrice(cardId, price) {
    const results = document.querySelectorAll('.search-result-item');
    results.forEach(item => {
        if (item.dataset.cardId !== cardId) return;
        const priceNode = item.querySelector('.search-result-price');
        const card = findCardForImage(cardId);
        if (priceNode) priceNode.innerText = formatCardPrice(card, price);
    });
}

function onPriceRefreshFinished(success = 0, failed = 0, failedCards = []) {
    markAutoPriceRefresh();
    setPriceRefreshButtonBusy(false);
    clearTimeout(priceSpinTimer);

    if (priceRefreshInFlight || priceRefreshPendingUI || priceRefreshPendingSave) {
        flushPriceRefreshUI();
    }

    const wasSilent = priceRefreshSilent;
    priceRefreshSilent = false;

    if (failed === 0) {
        if (!wasSilent) showToast('Ceny aktualizované.');
        return;
    }
    // Automatic refresh on startup must never nag about a card without a
    // price; only a manual refresh shows the failure summary.
    if (wasSilent) return;

    const cards = Array.isArray(failedCards) ? failedCards : [];
    const hint = cards.length > 0 ? ' Klikni pre zoznam kariet.' : '';
    if (success === 0) {
        showErrorToast(
            `Ceny sa nepodarilo aktualizovať (${failed}).${hint}`,
            cards.length > 0 ? () => openPriceFailures(cards) : null
        );
    } else {
        showErrorToast(
            `Ceny aktualizované: ${success}, nepodarilo sa ${failed}.${hint}`,
            cards.length > 0 ? () => openPriceFailures(cards) : null
        );
    }
}

let priceFailureCards = [];

function failureCardEntry(item) {
    const id = String((item && item.id) || '');
    if (!id) return null;
    const wantedLanguage = item.language ? normalizeLanguage(item.language) : '';
    const wantedVariant = String(item.variantId || '');
    const wantedFinish = String(item.finish || '');
    const match = card => {
        if (!card || card.id !== id) return false;
        if (wantedLanguage && normalizeLanguage(card.language) !== wantedLanguage) return false;
        if (wantedVariant || wantedFinish) {
            return cardMatchesVariant(card, wantedVariant, wantedFinish);
        }
        return true;
    };
    const current = getCurrentBinder();
    if (current) {
        const found = current.cards.find(match);
        if (found) return { binder: current, card: found };
    }
    for (const binder of state.binders) {
        const found = binder.cards.find(match);
        if (found) return { binder, card: found };
    }
    // Last resort: the variant changed slightly since the refresh started.
    for (const binder of state.binders) {
        const found = binder.cards.find(card => card && card.id === id);
        if (found) return { binder, card: found };
    }
    return null;
}

function openPriceFailures(cards) {
    priceFailureCards = Array.isArray(cards) ? cards : [];
    const modal = document.getElementById('price-failures-modal');
    const list = document.getElementById('price-failures-list');
    const subtitle = document.getElementById('price-failures-subtitle');
    if (!modal || !list) return;
    if (subtitle) {
        subtitle.innerText = priceFailureCards.length > 0
            ? `Tieto karty sa nepodarilo aktualizovať (${priceFailureCards.length}):`
            : 'Ceny sa nepodarilo aktualizovať.';
    }
    list.innerHTML = '';
    if (priceFailureCards.length === 0) {
        list.innerHTML = '<div style="color:#94a3b8;font-size:13px;padding:8px 0;">Detail kariet nie je dostupný.</div>';
    }
    priceFailureCards.forEach(item => {
        const entry = failureCardEntry(item);
        const finishRaw = String((item && item.finish) || '').toLowerCase();
        const finish = finishRaw && finishRaw !== 'normal' && finishRaw !== 'firstedition'
            ? finishLabelValue(finishRaw)
            : '';
        const meta = [
            item && item.set ? item.set : '',
            item && item.number ? '#' + item.number : '',
            finish
        ].filter(Boolean).join(' • ');
        const row = document.createElement('button');
        row.type = 'button';
        row.style.cssText = 'display:flex;flex-direction:column;align-items:flex-start;gap:2px;width:100%;text-align:left;padding:10px 12px;border-radius:10px;border:1px solid rgba(255,255,255,0.14);background:#1E1E24;color:#fff;cursor:pointer;font:inherit;';
        row.innerHTML = `
            <span style="font-size:14px;font-weight:800;color:#fff;">${escapeHtml((item && item.name) || 'Neznáma karta')}</span>
            <span style="font-size:12px;color:#94a3b8;">${escapeHtml(meta || 'Bez detailov')}${entry ? ' • klikni pre detail' : ' • už nie je v zbierke'}</span>
        `;
        row.onclick = () => {
            closePriceFailures();
            if (!entry) return;
            if (entry.binder.id !== state.currentBinderId) {
                state.currentBinderId = entry.binder.id;
                saveState();
                renderBinderSelector();
                renderBinder();
            }
            updateNav('nav-binder');
            showCardDetails(entry.card.id, false, cardEntryKey(entry.card));
        };
        list.appendChild(row);
    });
    modal.classList.add('active');
}

function closePriceFailures(event) {
    if (event && event.target !== event.currentTarget) return;
    const modal = document.getElementById('price-failures-modal');
    if (modal) modal.classList.remove('active');
}

// --- Overview ---
function showOverview(binderId = null) {
    overviewBinderId = binderId;
    renderOverview();
    document.getElementById('overview-modal').classList.add('active');
    updateNav('nav-overview');
}

function closeOverview(event) {
    if (event && event.target !== event.currentTarget) return;
    document.getElementById('overview-modal').classList.remove('active');
    overviewBinderId = null;
    updateNav('nav-binder');
}

function selectOverviewBinder(binderId) {
    overviewBinderId = binderId || null;
    renderOverview();
}

function openOverviewCard(binderId, cardId, entryKey = '') {
    const binder = state.binders.find(b => b.id === binderId);
    if (!binder || !binder.cards.some(c => c.id === cardId)) return;

    state.currentBinderId = binderId;
    saveState();
    closeOverview();
    renderBinderSelector();
    renderBinder();
    const hasEntry = entryKey && binder.cards.some(c => cardEntryKey(c) === entryKey);
    showCardDetails(cardId, false, hasEntry ? entryKey : '');
}

function renderOverviewTabs() {
    const tabs = [
        `<button class="overview-tab ${overviewBinderId === null ? 'active' : ''}"
                 onclick="selectOverviewBinder(null)">Celá zbierka</button>`
    ];
    state.binders.forEach(binder => {
        tabs.push(`
            <button class="overview-tab ${overviewBinderId === binder.id ? 'active' : ''}"
                    onclick="selectOverviewBinder(${jsString(binder.id)})">
                ${escapeHtml(binder.name)}
            </button>
        `);
    });
    return `<div class="overview-tabs">${tabs.join('')}</div>`;
}

function renderTopCards(entries) {
    const top = entries
        .map(entry => ({ ...entry, value: cardEurValue(entry.card) * cardQuantity(entry.card) }))
        .filter(entry => entry.value > 0)
        .sort((a, b) => b.value - a.value)
        .slice(0, 3);

    if (top.length === 0) {
        return `<div class="overview-empty-small">Zatiaľ nie sú dostupné ceny kariet.</div>`;
    }

    return `
        <div class="overview-top-list">
            ${top.map((entry, index) => {
                const price = entry.value;
                const finish = finishLabel(entry.card);
                const qty = cardQuantity(entry.card);
                return `
                    <button class="overview-top-row"
                            onclick="openOverviewCard(${jsString(entry.binder.id)}, ${jsString(entry.card.id)}, ${jsString(cardEntryKey(entry.card))})">
                        <span class="overview-rank">${index + 1}</span>
                        <img src="${thumbnailImageSource(entry.card.imageUri)}" alt=""
                             loading="lazy" decoding="async" referrerpolicy="no-referrer"
                             onerror="handleCardImageError(this)">
                        <span class="overview-top-main">
                            <span class="overview-top-name">${escapeHtml(entry.card.name)}</span>
                            <span class="overview-top-sub">${escapeHtml(entry.card.set || '')} ${languageFlag(entry.card.language)}${finish ? ' · ' + escapeHtml(finish) : ''}${qty > 1 ? ` · ${qty}×` : ''}</span>
                        </span>
                        <span class="overview-top-price">${formatEur(price)}</span>
                    </button>
                `;
            }).join('')}
        </div>
    `;
}

function renderOverview() {
    const container = document.getElementById('overview-content');
    if (!container) return;

    ensureValueHistory();
    if (overviewBinderId && !state.binders.some(binder => binder.id === overviewBinderId)) {
        overviewBinderId = null;
    }

    const selectedBinder = overviewBinderId
        ? state.binders.find(binder => binder.id === overviewBinderId)
        : null;
    const overviewTitle = document.getElementById('overview-title');
    if (overviewTitle) {
        overviewTitle.innerText = selectedBinder ? 'Prehľad balíka' : 'Prehľad zbierky';
    }

    const allEntries = [];
    state.binders.forEach(binder => {
        binder.cards.forEach(card => allEntries.push({ binder, card }));
    });

    const entries = selectedBinder
        ? selectedBinder.cards.map(card => ({ binder: selectedBinder, card }))
        : allEntries;

    const collectionValue = allEntries.reduce(
        (sum, { card }) => sum + cardEurValue(card) * cardQuantity(card),
        0
    );

    if (!selectedBinder && allEntries.length === 0) {
        container.innerHTML = `
            ${renderOverviewTabs()}
            <div class="overview-empty">
                Zbierka je zatiaľ prázdna.<br>
                Pridaj karty cez Hľadať alebo Skenovať.
            </div>
        `;
        return;
    }

    const totalCards = entries.reduce((sum, { card }) => sum + cardQuantity(card), 0);
    const uniqueCards = new Set(entries.map(({ card }) => cardKey(card))).size;
    const totalValue = entries.reduce(
        (sum, { card }) => sum + cardEurValue(card) * cardQuantity(card),
        0
    );
    const share = collectionValue > 0 ? (totalValue / collectionValue) * 100 : 0;

    const binderRows = selectedBinder ? '' : state.binders.map(binder => {
        const count = binderCardCount(binder);
        const value = binderTotalValue(binder);
        const binderShare = collectionValue > 0 ? (value / collectionValue) * 100 : 0;
        return `
            <button class="overview-row overview-binder-row"
                    onclick="selectOverviewBinder(${jsString(binder.id)})">
                <div class="overview-row-main">
                    <div class="overview-row-name">${escapeHtml(binder.name)}</div>
                    <div class="overview-row-sub">${count} ${cardCountLabel(count)}</div>
                    <div class="overview-bar"><div class="overview-bar-fill" style="width:${binderShare.toFixed(1)}%"></div></div>
                </div>
                <div class="overview-row-value">
                    ${formatEur(value)}
                    <span class="overview-chevron">›</span>
                </div>
            </button>
        `;
    }).join('');

    const languageCounts = new Map();
    entries.forEach(({ card }) => {
        const language = normalizeLanguage(card.language);
        languageCounts.set(language, (languageCounts.get(language) || 0) + cardQuantity(card));
    });
    const languageRows = Array.from(languageCounts.entries())
        .sort((a, b) => b[1] - a[1])
        .map(([language, count]) => {
            const meta = languageMeta(language);
            const languageShare = totalCards > 0 ? (count / totalCards) * 100 : 0;
            return `
                <div class="overview-row">
                    <span class="overview-language-flag">${meta.flag}</span>
                    <div class="overview-row-main">
                        <div class="overview-row-name">${escapeHtml(meta.label)}</div>
                        <div class="overview-bar"><div class="overview-bar-fill" style="width:${languageShare.toFixed(1)}%"></div></div>
                    </div>
                    <div class="overview-row-value" style="color:var(--text)">${count}</div>
                </div>
            `;
        }).join('');

    const averageValue = totalCards > 0 ? totalValue / totalCards : 0;
    const duplicateCount = Math.max(0, totalCards - uniqueCards);
    const recentCount = entries.reduce((sum, { card }) => {
        const timestamp = Date.parse(card.addedAt || '');
        return Number.isFinite(timestamp) &&
            Date.now() - timestamp <= 30 * 24 * 60 * 60 * 1000
            ? sum + cardQuantity(card)
            : sum;
    }, 0);
    let holoCount = 0;
    let reverseCount = 0;
    entries.forEach(({ card }) => {
        const finishes = Array.isArray(card.finishes) ? card.finishes.join(' ') : '';
        const finishText = `${card.finish || ''} ${finishes}`.toLowerCase();
        const qty = cardQuantity(card);
        if (finishText.includes('reverse')) reverseCount += qty;
        if (finishText.includes('holo') || card.foil === true) holoCount += qty;
    });

    let largestBinder = null;
    let mostValuableBinder = null;
    if (!selectedBinder) {
        state.binders.forEach(binder => {
            const count = binderCardCount(binder);
            const value = binderTotalValue(binder);
            if (!largestBinder || count > largestBinder.count) {
                largestBinder = { binder, count };
            }
            if (!mostValuableBinder || value > mostValuableBinder.value) {
                mostValuableBinder = { binder, value };
            }
        });
    }

    const factRows = [
        {
            label: 'Priemerná cena karty',
            sub: `${totalCards} ${cardCountLabel(totalCards)}`,
            value: formatEur(averageValue)
        },
        {
            label: 'Duplikáty',
            sub: duplicateCount === 1 ? 'karta navyše' : 'kariet navyše',
            value: String(duplicateCount)
        },
        {
            label: 'Pridané za 30 dní',
            sub: 'nové prírastky',
            value: String(recentCount)
        },
        {
            label: 'Holo / Reverse',
            sub: 'lesklé varianty',
            value: `${holoCount} / ${reverseCount}`
        },
        ...(!selectedBinder && largestBinder ? [{
            label: 'Najväčší balík',
            sub: escapeHtml(largestBinder.binder.name),
            value: `${largestBinder.count} kariet`
        }] : []),
        ...(!selectedBinder && mostValuableBinder && mostValuableBinder.value > 0 ? [{
            label: 'Najhodnotnejší balík',
            sub: escapeHtml(mostValuableBinder.binder.name),
            value: formatEur(mostValuableBinder.value)
        }] : [])
    ].map(row => `
        <div class="overview-row">
            <div class="overview-row-main">
                <div class="overview-row-name">${row.label}</div>
                <div class="overview-row-sub">${row.sub}</div>
            </div>
            <div class="overview-row-value" style="color:var(--text)">${row.value}</div>
        </div>
    `).join('');

    const chartPoints = selectedBinder
        ? selectedBinder.priceHistory
        : state.collectionHistory;
    const chartTitle = selectedBinder ? 'Hodnota balíka' : 'Hodnota zbierky';
    const chartSubtitle = selectedBinder
        ? `${selectedBinder.name} · ${totalCards} ${cardCountLabel(totalCards)}`
        : `${state.binders.length} balíkov · ${totalCards} ${cardCountLabel(totalCards)}`;
    const chart = renderValueChart(chartPoints, {
        title: chartTitle,
        subtitle: chartSubtitle,
        color: selectedBinder ? '#3b82f6' : '#10b981',
        chartId: selectedBinder ? 'binderValueChart' : 'collectionValueChart'
    });

    const emptyBinderHtml = selectedBinder && entries.length === 0
        ? `<div class="overview-empty-small">Tento balík je prázdny.</div>`
        : '';

    container.innerHTML = `
        ${renderOverviewTabs()}
        <div class="overview-stats">
            <div class="overview-stat">
                <div class="overview-stat-label">Karty</div>
                <div class="overview-stat-value">${totalCards}</div>
                <div class="overview-stat-sub">${uniqueCards} unikátnych</div>
            </div>
            <div class="overview-stat">
                <div class="overview-stat-label">Hodnota</div>
                <div class="overview-stat-value success">${formatEur(totalValue)}</div>
                <div class="overview-stat-sub">${selectedBinder ? `${share.toFixed(1)} % zbierky` : 'celá zbierka'}</div>
            </div>
            <div class="overview-stat">
                <div class="overview-stat-label">Balíky</div>
                <div class="overview-stat-value">${selectedBinder ? 1 : state.binders.length}</div>
                <div class="overview-stat-sub">${selectedBinder ? escapeHtml(selectedBinder.name) : 'kolekcia'}</div>
            </div>
        </div>
        ${chart}
        ${factRows && totalCards > 0 ? `
            <div class="overview-section">
                <div class="overview-section-title">Zaujímavosti</div>
                ${factRows}
            </div>
        ` : ''}
        ${emptyBinderHtml}
        ${binderRows ? `
            <div class="overview-section">
                <div class="overview-section-title">Balíky</div>
                ${binderRows}
            </div>
        ` : ''}
        <div class="overview-section">
            <div class="overview-section-title">${selectedBinder ? 'Top 3 v balíku' : 'Top 3 najhodnotnejšie karty'}</div>
            ${renderTopCards(entries)}
        </div>
        <div class="overview-section">
            <div class="overview-section-title">Jazyky</div>
            ${languageRows || '<div class="overview-empty-small">Žiadne karty.</div>'}
        </div>
    `;
}

// --- Settings / Data / Backup ---
function showDataModal() {
    // Opening settings from the binder picker/actions must not leave those
    // overlays visible behind the settings sheet.
    ['binder-modal', 'binder-actions-modal', 'binder-name-modal', 'deck-picker-modal', 'deck-actions-modal', 'deck-name-modal', 'deck-builder-modal', 'deck-intro-modal'].forEach(id => {
        const element = document.getElementById(id);
        if (element) element.classList.remove('active');
    });
    editingBinderId = null;
    binderActionsId = null;

    dataBusy = false;
    setDataStatus('');
    syncSettingsUI();
    if (typeof refreshThemedSelects === 'function') refreshThemedSelects();
    requestGradingConfig();
    document.getElementById('data-modal').classList.add('active');
}

function closeDataModal(event) {
    if (event && event.target !== event.currentTarget) return;
    document.getElementById('data-modal').classList.remove('active');
}

const RARITY_LEGEND_BY_THEME = {
    classic: [
        { label: 'Rainbow / Secret / Hyper Rare', description: 'Dúhový alebo secret rám – najvzácnejšie karty.', value: 'secret rainbow hyper' },
        { label: 'Special Illustration / Alt Art', description: 'Full-art, alt-art alebo illustration rare.', value: 'special illustration alt art' },
        { label: 'Ultra / Gold / VMAX / VSTAR / ex / GX', description: 'Ultra, gold a veľké Pokémon formy.', value: 'ultra gold vmax vstar ex gx' },
        { label: 'Holo / Foil', description: 'Holo alebo foil lesk.', value: 'holo foil' },
        { label: 'Promo', description: 'Promo karty.', value: 'promo' },
        { label: 'Rare', description: 'Bežná rare karta.', value: 'rare' },
        { label: 'Uncommon', description: 'Nezvyčajná karta.', value: 'uncommon' },
        { label: 'Common', description: 'Základná karta.', value: 'common' },
        { label: 'Neznáma', description: 'Rarita sa nepodarila rozpoznať.', value: 'unknown' }
    ],
    poke: [
        { label: 'Secret / Rainbow', description: 'Dúhový rám – najvzácnejšia Pokémon karta.', value: 'secret rainbow hyper', color: '#f472b6' },
        { label: 'Illustration / Alt Art', description: 'Full-art alebo alt-art, fialový rám.', value: 'special illustration alt art', color: '#a78bfa' },
        { label: 'Ultra / Gold / VMAX / VSTAR', description: 'Ultra, gold a veľké formy, zlatý rám.', value: 'ultra gold vmax vstar', color: '#f59e0b' },
        { label: 'Holo / Foil', description: 'Holo lesk, červeno-žltý rám.', value: 'holo foil', color: '#ef4444' },
        { label: 'Promo', description: 'Promo karta, ružový akcent.', value: 'promo', color: '#ec4899' },
        { label: 'Rare', description: 'Modrý rám.', value: 'rare', color: '#3b82f6' },
        { label: 'Uncommon', description: 'Zelený rám.', value: 'uncommon', color: '#22c55e' },
        { label: 'Common', description: 'Sivý rám.', value: 'common', color: '#94a3b8' },
        { label: 'Neznáma', description: 'Neznáma rarita, neutrálny rám.', value: 'unknown', color: '#64748b' }
    ],
    magic: [
        { label: 'Mythic', description: 'Mythic – oranžovo-červený rám.', value: 'mythic', color: '#f97316' },
        { label: 'Rare', description: 'Rare – zlatý rám.', value: 'rare', color: '#c9a227' },
        { label: 'Uncommon', description: 'Uncommon – strieborno-tealový rám.', value: 'uncommon', color: '#2dd4bf' },
        { label: 'Common', description: 'Common – grafitový rám.', value: 'common', color: '#94a3b8' },
        { label: 'Special / Foil', description: 'Foil alebo special – zlatý lesk.', value: 'holo foil', color: '#e8c967' },
        { label: 'Promo', description: 'Promo – purpurový akcent.', value: 'promo', color: '#c084fc' },
        { label: 'Neznáma', description: 'Neznáma rarita, tmavý rám.', value: 'unknown', color: '#64748b' }
    ],
    stone: [
        { label: 'Legendary', description: 'Legendary – zlatý vyrezávaný rám.', value: 'ultra gold', color: '#f59e0b' },
        { label: 'Epic', description: 'Epic – fialový kameň.', value: 'special illustration', color: '#a855f7' },
        { label: 'Rare', description: 'Rare – modrý kameň.', value: 'rare', color: '#3b82f6' },
        { label: 'Common', description: 'Common – kamenný rám.', value: 'common', color: '#94a3b8' },
        { label: 'Foil', description: 'Foil – zlatý lesk.', value: 'holo foil', color: '#e8c967' },
        { label: 'Neznáma', description: 'Neznáma rarita, neutrálny rám.', value: 'unknown', color: '#64748b' }
    ],
    glass: [
        { label: 'Secret / Rainbow', description: 'Dúhový priehľadný rám – najvzácnejšie karty.', value: 'secret rainbow hyper', color: '#f0abfc' },
        { label: 'Illustration / Alt Art', description: 'Fialový glass rám pre full-art a alt-art.', value: 'special illustration alt art', color: '#c084fc' },
        { label: 'Ultra / Gold', description: 'Teplý zlatý odlesk na priehľadnom ráme.', value: 'ultra gold vmax vstar', color: '#fbbf24' },
        { label: 'Holo / Foil', description: 'Ružovo-cyanový holografický odlesk.', value: 'holo foil', color: '#f0abfc' },
        { label: 'Promo', description: 'Promo karta s ružovým glass akcentom.', value: 'promo', color: '#fb7185' },
        { label: 'Rare', description: 'Modrý priehľadný rám.', value: 'rare', color: '#60a5fa' },
        { label: 'Uncommon', description: 'Mintový priehľadný rám.', value: 'uncommon', color: '#5eead4' },
        { label: 'Common', description: 'Jemný biely glass rám.', value: 'common', color: '#e2e8f0' },
        { label: 'Neznáma', description: 'Neznáma rarita, neutrálny glass rám.', value: 'unknown', color: '#94a3b8' }
    ]
};

const RARITY_LEGEND = RARITY_LEGEND_BY_THEME.classic;

function showRarityLegend() {
    const container = document.getElementById('rarity-legend-content');
    if (container) {
        const theme = state.settings.theme || 'classic';
        const entries = RARITY_LEGEND_BY_THEME[theme] || RARITY_LEGEND_BY_THEME.classic;
        container.innerHTML = entries.map(item => `
            <div class="rarity-legend-item">
                <span class="rarity-swatch" style="background:${item.color || rarityColor(item.value)}"></span>
                <span class="rarity-legend-copy">
                    <span class="rarity-legend-label">${escapeHtml(item.label)}</span>
                    <small class="rarity-legend-description">${escapeHtml(item.description || '')}</small>
                </span>
            </div>
        `).join('');
    }
    const modal = document.getElementById('rarity-legend-modal');
    if (modal) modal.classList.add('active');
}

function closeRarityLegend(event) {
    if (event && event.target !== event.currentTarget) return;
    const modal = document.getElementById('rarity-legend-modal');
    if (modal) modal.classList.remove('active');
}

function setAppVersion(version) {
    const node = document.getElementById('app-version');
    if (!node) return;
    node.innerText = String(version || '').trim();
}

function syncSettingsUI() {
    const settings = state.settings || DEFAULT_SETTINGS;
    document.querySelectorAll('[data-setting]').forEach(input => {
        const key = input.dataset.setting;
        if (key === 'glowThreshold') {
            input.value = String(settings.glowThreshold || 20);
        } else if (key === 'musicVolume') {
            const percent = Math.round(Math.min(1, Math.max(0, Number(settings.musicVolume ?? 0.20))) * 100);
            input.value = String(percent);
            const label = document.getElementById('music-volume-value');
            if (label) label.textContent = percent + ' %';
        } else if (input.type === 'checkbox') {
            input.checked = settings[key] !== false;
        }
    });
    syncPerformanceSettingsUI();
    syncSecurityUI();
    syncLanguageUI();
    requestImageCacheStats();
}

function toggleSetting(key, checked) {
    if (!(key in DEFAULT_SETTINGS)) return;
    if (key === 'autoBackup' && checked && !securityState.hasPin) {
        const input = document.querySelector('[data-setting="autoBackup"]');
        if (input) input.checked = false;
        state.settings.autoBackup = false;
        pendingAutoBackupEnable = true;
        startPinSetup(false);
        return;
    }
    state.settings[key] = !!checked;
    if (['glowEffect', 'holoEffect', 'gameEffects'].includes(key)) {
        state.settings.performanceMode = 'custom';
        state.settings.performanceChosen = true;
    }
    saveState();
    applySettings();
    if (['glowEffect', 'holoEffect', 'gameEffects'].includes(key)) syncPerformanceSettingsUI();
    renderBinder();
    if (key === 'autoBackup') {
        if (checked) {
            pendingAutoBackupEnable = false;
            requestAutomaticBackup();
        }
    }
    refreshOpenCardDetailIfNeeded();
    if (document.getElementById('overview-modal').classList.contains('active')) {
        renderOverview();
    }
}

// Re-renders an open card detail after an appearance/effect setting changed,
// so switching Holo/Glow/performance never leaves a stale card on screen.
function refreshOpenCardDetailIfNeeded() {
    if (!previewCardId) return;
    const cardModal = document.getElementById('card-modal');
    if (!cardModal || !cardModal.classList.contains('active')) return;
    if (cardModalReturnTo === 'search') {
        const card = state.searchResults.find(item => item.id === previewCardId);
        if (card) renderPreview(card);
        return;
    }
    showCardDetails(previewCardId, true);
}

function setGlowThreshold(value) {
    const threshold = Number(value);
    if (!Number.isFinite(threshold) || threshold <= 0) return;
    state.settings.glowThreshold = threshold;
    saveStateDebounced();
    applySettings();
    renderBinder();
}

function setMusicVolume(value) {
    const percent = Math.min(100, Math.max(0, Math.round(Number(value))));
    if (!Number.isFinite(percent)) return;
    state.settings.musicVolume = percent / 100;
    const label = document.getElementById('music-volume-value');
    if (label) label.textContent = percent + ' %';
    syncAppMusic();
    saveStateDebounced();
}

function setDataStatus(message) {
    const status = document.getElementById('data-status');
    if (status) status.innerText = message;
}

let historyTapCount = 0;
let historyTapTimer = null;

function handleHistoryTitleTap() {
    historyTapCount += 1;
    clearTimeout(historyTapTimer);
    historyTapTimer = setTimeout(() => { historyTapCount = 0; }, 3000);
    if (historyTapCount >= 8) {
        historyTapCount = 0;
        clearTimeout(historyTapTimer);
        showHiddenStats();
    }
}

function showHiddenStats() {
    const modal = document.getElementById('hidden-stats-modal');
    const content = document.getElementById('hidden-stats-content');
    if (!modal || !content) return;
    content.innerHTML = `
        <div class="hidden-stat">
            <div class="hidden-stat-label">Načítavam</div>
            <div class="hidden-stat-value">…</div>
        </div>
    `;
    modal.classList.add('active');
    if (window.flutterBridge) {
        window.flutterBridge.postMessage('fetchPublicStats:');
    } else {
        handlePublicStats({ error: 'Bridge nie je dostupný.' });
    }
}

function closeHiddenStats(event) {
    if (event && event.target !== event.currentTarget) return;
    const modal = document.getElementById('hidden-stats-modal');
    if (modal) modal.classList.remove('active');
}

function handlePublicStats(data) {
    const content = document.getElementById('hidden-stats-content');
    if (!content) return;
    const stats = data && typeof data === 'object' ? data : {};
    const note = document.querySelector('#hidden-stats-modal .hidden-stats-note');
    if (note) {
        note.innerText = stats.note ||
                'Stiahnutia sú zo GitHub Releases, ostatné čísla zo Supabase. Prázdne anonymné profily sa do používateľov nepočítajú.';
    }
    if (stats.error) {
        content.innerHTML = `<div class="hidden-stat" style="grid-column:1/-1"><div class="hidden-stat-label">Chyba</div><div class="hidden-stat-value" style="font-size:.8rem">${escapeHtml(stats.error)}</div></div>`;
        return;
    }

    const value = (number) => {
        if (number === null || number === undefined || Number.isNaN(Number(number))) return '—';
        return Number(number).toLocaleString('sk-SK');
    };
    const rows = [
        ['Stiahnutia APK', value(stats.downloads), 'GitHub Releases'],
        ['Aktívni používatelia', value(stats.users), 'so zdieľaním alebo lajkom'],
        ['Zdieľané balíky', value(stats.sharedBinders), 'aktívne'],
        ['Karty v zdieľaní', value(stats.sharedCards), 'v balíkoch'],
        ['Priateľské väzby', value(stats.friends), 'friendships / 2'],
        ['Lajky', value(stats.likes), 'shared_card_likes'],
        ['Posledná verzia', escapeHtml(stats.latestVersion || '—'), 'latest.json']
    ];
    content.innerHTML = rows.map(([label, number, sub]) => `
        <div class="hidden-stat">
            <div class="hidden-stat-label">${label}</div>
            <div class="hidden-stat-value">${number}</div>
            <div class="hidden-stat-sub">${sub}</div>
        </div>
    `).join('');

    const themeHost = document.getElementById('hidden-theme-stats');
    if (themeHost) {
        const labels = {
            classic: 'Klasika',
            poke: 'Poke',
            magic: 'Magic',
            stone: 'Stone',
            glass: 'Glass'
        };
        const themes = stats.themes && typeof stats.themes === 'object' ? stats.themes : {};
        const entries = Object.entries(themes)
            .map(([id, count]) => [id, Number(count) || 0])
            .filter(([, count]) => count > 0)
            .sort((a, b) => b[1] - a[1]);
        if (entries.length === 0) {
            themeHost.innerHTML = `
                <div class="hidden-theme-head">
                    <span class="hidden-theme-title">Témy aktívnych používateľov</span>
                </div>
                <div class="hidden-theme-empty">Témy sa zobrazia po aktualizácii SQL migrácie a použití tém.</div>
            `;
        } else {
            const total = entries.reduce((sum, [, count]) => sum + count, 0);
            const top = entries[0];
            themeHost.innerHTML = `
                <div class="hidden-theme-head">
                    <span class="hidden-theme-title">Témy aktívnych používateľov</span>
                    <span class="hidden-theme-top">Najviac: ${escapeHtml(labels[top[0]] || top[0])}</span>
                </div>
                ${entries.map(([id, count]) => {
                    const pct = total > 0 ? Math.round((count / total) * 100) : 0;
                    return `
                        <div class="hidden-theme-row">
                            <span class="hidden-theme-label">${escapeHtml(labels[id] || id)} · ${count}</span>
                            <span class="hidden-theme-track"><span class="hidden-theme-fill" style="width:${pct}%"></span></span>
                            <span class="hidden-theme-count">${count}</span>
                        </div>
                    `;
                }).join('')}
            `;
        }
    }
}

function showVersionHistory() {
    const list = document.getElementById('version-history-list');
    const modal = document.getElementById('version-history-modal');
    if (!list || !modal) return;

    const entries = Array.isArray(window.RARITIO_CHANGELOG)
        ? window.RARITIO_CHANGELOG
        : [];
    if (entries.length === 0) {
        list.innerHTML = '<p class="settings-note">História verzií nie je dostupná.</p>';
    } else {
        list.innerHTML = entries.map(entry => {
            const changes = Array.isArray(entry.changes) ? entry.changes : [];
            const bullets = changes
                .map(change => `<li>${escapeHtml(change)}</li>`)
                .join('');
            return `
                <div class="version-history-item">
                    <div class="version-history-head">
                        <span class="version-history-version">v${escapeHtml(entry.version)}</span>
                        <span class="version-history-date">${escapeHtml(entry.date || '')}</span>
                    </div>
                    ${bullets ? `<ul>${bullets}</ul>` : ''}
                </div>
            `;
        }).join('');
    }

    list.scrollTop = 0;
    modal.classList.add('active');
}

function closeVersionHistory(event) {
    if (event && event.target !== event.currentTarget) return;
    const modal = document.getElementById('version-history-modal');
    if (modal) modal.classList.remove('active');
}

function checkForUpdates() {
    if (!window.flutterBridge) {
        showErrorToast('Bridge nie je dostupný.');
        return;
    }
    window.flutterBridge.postMessage('checkUpdates:');
}

function backupData() {
    if (dataBusy) return;
    if (!window.flutterBridge) {
        setDataStatus('Bridge nie je dostupný.');
        return;
    }
    if (!securityState.hasPin) {
        pendingBackupAfterPin = true;
        setDataStatus('Najprv si nastav PIN. Bez PINu sa záloha nedá vytvoriť.');
        startPinSetup(false);
        return;
    }
    dataBusy = true;
    setDataStatus('Pripravujem zálohu...');
    window.flutterBridge.postMessage('backupState:' + JSON.stringify(serializableState()));
}

function restoreData() {
    if (dataBusy) return;
    if (!window.flutterBridge) {
        setDataStatus('Bridge nie je dostupný.');
        return;
    }
    dataBusy = true;
    setDataStatus('Vyber súbor so zálohou...');
    window.flutterBridge.postMessage('restoreState:');
}

function onBackupResult(success, message) {
    dataBusy = false;
    setDataStatus(message);
    // The status under the backup button already shows the success message.
    if (!success) showErrorToast(message);
}

function onRestoreResult(success, message) {
    dataBusy = false;
    setDataStatus(message);
    if (!success) showErrorToast(message);
    if (success && onboardingActive) {
        onboardingActive = false;
        document.body.classList.remove('onboarding-open');
        const overlay = document.getElementById('onboarding-overlay');
        if (overlay) overlay.classList.add('hidden');
        state.settings.onboardingCompleted = true;
        saveState();
        // The settings status line is hidden behind the closed onboarding,
        // so surface the restore result (for example which account was kept).
        showToast(message);
    }
    if (success) syncSettingsUI();
}

// --- UI Helpers ---
function updateNav(activeId) {
    document.querySelectorAll('.nav-btn').forEach(btn => btn.classList.remove('active'));
    const active = document.getElementById(activeId);
    if (active) active.classList.add('active');
    updateScrollTopButton();
}

function closeModal(event) {
    if (event && event.target !== event.currentTarget) return;
    document.getElementById('search-modal').classList.remove('active');
    const input = document.getElementById('search-input');
    if (input) input.blur();
    updateNav('nav-binder');
}

function handleAccountDeleted() {
    state.binders.forEach(binder => {
        binder.sharedId = '';
        binder.sharedToken = '';
    });
    state.sharedBinders = [];
    state.binderLikes = {};
    saveState();
    renderBinderSelector();
    renderBinder();
}

function handleAndroidBack() {
    const closeIfOpen = (id, close) => {
        const modal = document.getElementById(id);
        if (!modal || !modal.classList.contains('active')) return false;
        close();
        return true;
    };

    if (closeIfOpen('confirm-modal', closeConfirm)) return true;
    if (closeIfOpen('selection-target-modal', closeSelectionTargetModal)) return true;
    if (closeIfOpen('deck-intro-modal', closeDeckIntro)) return true;
    if (closeIfOpen('deck-builder-modal', closeDeckBuilderModal)) return true;
    if (closeIfOpen('finish-options-modal', closeFinishOptions)) return true;
    if (closeIfOpen('themed-select-modal', closeThemedSelect)) return true;
    if (closeIfOpen('move-cards-modal', closeMoveCardsModal)) return true;
    if (closeIfOpen('hidden-stats-modal', closeHiddenStats)) return true;
    if (closeIfOpen('version-history-modal', closeVersionHistory)) return true;
    if (closeIfOpen('deck-name-modal', closeDeckNameModal)) return true;
    if (closeIfOpen('binder-name-modal', closeBinderNameModal)) return true;
    if (closeIfOpen('sort-modal', closeSortPicker)) return true;
    if (closeIfOpen('deck-actions-modal', closeDeckActions)) return true;
    if (closeIfOpen('binder-actions-modal', closeBinderActions)) return true;
    if (closeIfOpen('binder-modal', closeBinderPicker)) return true;
    if (closeIfOpen('overview-modal', closeOverview)) return true;
    if (closeIfOpen('rarity-legend-modal', closeRarityLegend)) return true;
    if (closeIfOpen('data-modal', closeDataModal)) return true;
    if (closeIfOpen('card-modal', closeCardModal)) return true;
    if (closeIfOpen('search-modal', closeModal)) return true;
    if (cardSelectionMode) {
        exitCardSelection(true);
        return true;
    }
    return false;
}

function closeCardModal(event) {
    if (event && event.target !== event.currentTarget) return;
    document.getElementById('card-modal').classList.remove('active');
    previewCardId = null;
    previewCardKey = '';
    resetHoloTilt();

    // Returning from a search preview goes back to the search results.
    if (cardModalReturnTo === 'search') {
        document.getElementById('search-modal').classList.add('active');
    }
    cardModalReturnTo = null;
}

function closeAllModals() {
    ['search-modal', 'card-modal', 'data-modal', 'finish-options-modal', 'version-history-modal', 'hidden-stats-modal', 'binder-modal', 'binder-name-modal', 'binder-actions-modal', 'deck-picker-modal', 'deck-name-modal', 'deck-actions-modal', 'deck-builder-modal', 'deck-intro-modal', 'move-cards-modal', 'selection-target-modal', 'themed-select-modal', 'sort-modal', 'confirm-modal', 'overview-modal', 'rarity-legend-modal', 'remove-copies-modal'].forEach(id => {
        const element = document.getElementById(id);
        if (element) element.classList.remove('active');
    });
    deleteRevealKey = '';
    cardSelectionMode = false;
    selectedCardKeys.clear();
    selectionTransferMode = '';
    updateCardSelectionBar();
    removeCopiesTarget = null;
    removeCopiesCount = 1;
    const input = document.getElementById('search-input');
    if (input) input.blur();
    editingBinderId = null;
    binderActionsId = null;
    confirmAction = null;
}

function showBinder() {
    const openModal = document.querySelector('.modal-overlay.active');
    updateNav('nav-binder');

    // The bottom "Balíky" tab opens the binder picker immediately. Rendering
    // the (possibly 600-card) binder grid behind it is deferred until the
    // picker closes or a binder is selected.
    if (!openModal && state.binders.length > 0) {
        pendingBinderRenderAfterPicker = true;
        showBinderPicker();
        return;
    }
    renderBinder();
}

function arrangeHeader() {
    const brandRow = document.querySelector('.top-brand-row');
    const metaRow = document.querySelector('.top-meta-row');
    if (!brandRow || !metaRow) return;
    const heading = brandRow.querySelector('.binder-heading');
    const total = brandRow.querySelector('.total-value');
    const actions = metaRow.querySelector('.header-actions');
    if (!heading || !total || !actions) return;
    brandRow.appendChild(actions);
    const more = heading.querySelector('.binder-more-btn');
    if (more) {
        const settingsBtn = actions.querySelector('button[onclick="showDataModal()"]');
        if (settingsBtn) actions.insertBefore(more, settingsBtn);
        else actions.appendChild(more);
    }
    metaRow.appendChild(heading);
    metaRow.appendChild(total);
}

// --- Demo binder (sample cards for onboarding / Help) ---
function buildDemoBinderCards() {
    const now = new Date().toISOString();
    const pokemon = (card) => normalizeCard({
        game: 'pokemon',
        language: 'en',
        source: 'tcgdex',
        priceSource: 'cardmarket',
        priceCurrency: 'EUR',
        detailsLoaded: true,
        addedAt: now,
        lastUpdated: now,
        variants: [],
        variantId: '',
        variantLabel: '',
        keywords: [],
        ...card,
        pokemonRules: {
            category: 'Pokémon',
            rulesLoaded: true,
            rules: [],
            abilities: [],
            attacks: [],
            weaknesses: [],
            resistances: [],
            ...(card.pokemonRules || {})
        }
    });
    const mtg = (card) => normalizeCard({
        game: 'mtg',
        language: 'en',
        source: 'scryfall',
        priceSource: 'scryfall',
        priceCurrency: 'EUR',
        detailsLoaded: true,
        rulesLoaded: true,
        addedAt: now,
        lastUpdated: now,
        variants: [],
        variantId: '',
        variantLabel: '',
        finishes: ['normal'],
        finish: 'normal',
        foil: false,
        keywords: [],
        legalities: { commander: 'legal' },
        ...card
    });
    return [
        pokemon({
            id: 'sv03.5-006',
            name: 'Charizard ex',
            set: '151',
            setId: 'sv03.5',
            number: '006/165',
            rarity: 'Double rare',
            finish: 'holo',
            finishes: ['holo', 'normal'],
            foil: true,
            variantId: 'holo',
            variantLabel: 'Holo',
            imageUri: 'https://assets.tcgdex.net/en/sv/sv03.5/006/high.webp',
            currentPrice: 42.5,
            quantity: 1,
            cardType: 'pokemon',
            pokemonRules: {
                category: 'Pokémon',
                stage: 'Stage 2',
                hp: '330',
                types: ['Fire'],
                evolveFrom: 'Charmeleon',
                attacks: [{
                    name: 'Brave Wing',
                    cost: ['Fire'],
                    damage: '60+',
                    effect: 'If this Pokémon has any damage counters on it, this attack does 100 more damage.'
                }],
                retreat: '2',
                regulationMark: 'G'
            }
        }),
        pokemon({
            id: 'sv03.5-025',
            name: 'Pikachu',
            set: '151',
            setId: 'sv03.5',
            number: '025/165',
            rarity: 'Common',
            finish: 'normal',
            finishes: ['normal'],
            imageUri: 'https://assets.tcgdex.net/en/sv/sv03.5/025/high.webp',
            currentPrice: 0.45,
            quantity: 2,
            cardType: 'pokemon',
            pokemonRules: {
                category: 'Pokémon',
                stage: 'Basic',
                hp: '60',
                types: ['Lightning'],
                attacks: [
                    {
                        name: 'Charge',
                        cost: ['Lightning'],
                        damage: '',
                        effect: 'Search your deck for a Basic {L} Energy card and attach it to this Pokémon. Then, shuffle your deck.'
                    },
                    {
                        name: 'Thunder Jolt',
                        cost: ['Lightning', 'Colorless'],
                        damage: '30',
                        effect: ''
                    }
                ],
                retreat: '1',
                regulationMark: 'G'
            }
        }),
        pokemon({
            id: 'sv03.5-001',
            name: 'Bulbasaur',
            set: '151',
            setId: 'sv03.5',
            number: '001/165',
            rarity: 'Common',
            finish: 'reverse',
            finishes: ['reverse', 'normal'],
            foil: true,
            variantId: 'reverse',
            variantLabel: 'Reverse Holo',
            imageUri: 'https://assets.tcgdex.net/en/sv/sv03.5/001/high.webp',
            currentPrice: 0.8,
            quantity: 1,
            cardType: 'pokemon',
            pokemonRules: {
                category: 'Pokémon',
                stage: 'Basic',
                hp: '70',
                types: ['Grass'],
                attacks: [{
                    name: 'Leech Seed',
                    cost: ['Grass', 'Colorless'],
                    damage: '20',
                    effect: 'Heal 20 damage from this Pokémon.'
                }],
                retreat: '1',
                regulationMark: 'G'
            }
        }),
        pokemon({
            id: 'sv03.5-004',
            name: 'Charmander',
            set: '151',
            setId: 'sv03.5',
            number: '004/165',
            rarity: 'Common',
            finish: 'normal',
            finishes: ['normal'],
            imageUri: 'https://assets.tcgdex.net/en/sv/sv03.5/004/high.webp',
            currentPrice: 0.55,
            quantity: 1,
            cardType: 'pokemon',
            pokemonRules: {
                category: 'Pokémon',
                stage: 'Basic',
                hp: '70',
                types: ['Fire'],
                attacks: [{
                    name: 'Blazing Destruction',
                    cost: ['Fire'],
                    damage: '',
                    effect: 'Discard a Stadium in play.'
                }],
                retreat: '1',
                regulationMark: 'G'
            }
        }),
        pokemon({
            id: 'sv02-185',
            name: 'Iono',
            set: 'Paldea Evolved',
            setId: 'sv02',
            number: '185/193',
            rarity: 'Uncommon',
            finish: 'normal',
            finishes: ['normal'],
            imageUri: 'https://assets.tcgdex.net/en/sv/sv02/185/high.webp',
            currentPrice: 3.2,
            quantity: 1,
            cardType: 'trainer',
            pokemonRules: {
                category: 'Trainer',
                trainerType: 'Supporter',
                effect: 'Each player shuffles their hand and puts it on the bottom of their deck. If either player put any cards on the bottom of their deck in this way, each player draws a card for each of their remaining Prize cards.',
                regulationMark: 'G'
            }
        }),
        mtg({
            id: 'demo-mtg-sol-ring',
            name: 'Sol Ring',
            set: 'Reality Fracture Commander',
            setId: 'frc',
            number: '21',
            rarity: 'Uncommon',
            imageUri: 'https://cards.scryfall.io/normal/front/8/e/8ee443cc-e17a-493b-9c93-1f9e141a30e4.jpg?1789644446',
            currentPrice: 1.2,
            quantity: 1,
            manaValue: 1,
            manaCost: '{1}',
            typeLine: 'Artifact',
            oracleText: '{T}: Add {C}{C}.',
            colors: [],
            colorIdentity: [],
            oracleId: 'demo-sol-ring',
            legalities: { commander: 'legal' }
        }),
        mtg({
            id: 'demo-mtg-lightning-bolt',
            name: 'Lightning Bolt',
            set: 'Marvel Super Heroes Commander',
            setId: 'msc',
            number: '806',
            rarity: 'Uncommon',
            imageUri: 'https://cards.scryfall.io/normal/front/7/6/7673784e-db4b-43a1-8d55-1bb9fc1e284f.jpg?1783903008',
            currentPrice: 2.1,
            quantity: 1,
            manaValue: 1,
            manaCost: '{R}',
            typeLine: 'Instant',
            oracleText: 'Lightning Bolt deals 3 damage to any target.',
            colors: ['R'],
            colorIdentity: ['R'],
            oracleId: 'demo-lightning-bolt'
        }),
        mtg({
            id: 'demo-mtg-counterspell',
            name: 'Counterspell',
            set: 'Duskmourn: House of Horror Commander',
            setId: 'dsc',
            number: '114',
            rarity: 'Uncommon',
            imageUri: 'https://cards.scryfall.io/normal/front/4/f/4f616706-ec97-4923-bb1e-11a69fbaa1f8.jpg?1783909630',
            currentPrice: 0.8,
            quantity: 1,
            manaValue: 2,
            manaCost: '{U}{U}',
            typeLine: 'Instant',
            oracleText: 'Counter target spell.',
            colors: ['U'],
            colorIdentity: ['U'],
            oracleId: 'demo-counterspell'
        }),
        mtg({
            id: 'demo-mtg-llanowar-elves',
            name: 'Llanowar Elves',
            set: 'Foundations',
            setId: 'fdn',
            number: '227',
            rarity: 'Common',
            imageUri: 'https://cards.scryfall.io/normal/front/6/a/6a0b230b-d391-4998-a3f7-7b158a0ec2cd.jpg?1783909057',
            currentPrice: 0.25,
            quantity: 1,
            manaValue: 1,
            manaCost: '{G}',
            typeLine: 'Creature — Elf Druid',
            oracleText: '{T}: Add {G}.',
            colors: ['G'],
            colorIdentity: ['G'],
            keywords: [],
            power: '1',
            toughness: '1',
            oracleId: 'demo-llanowar-elves'
        }),
        mtg({
            id: 'demo-mtg-serra-angel',
            name: 'Serra Angel',
            set: 'Foundations',
            setId: 'fdn',
            number: '740',
            rarity: 'Uncommon',
            imageUri: 'https://cards.scryfall.io/normal/front/b/8/b8c5e74c-96e7-4a1f-93b7-14d776fe4b2d.jpg?1787563091',
            currentPrice: 0.35,
            quantity: 1,
            manaValue: 5,
            manaCost: '{3}{W}{W}',
            typeLine: 'Creature — Angel',
            oracleText: 'Flying, vigilance',
            colors: ['W'],
            colorIdentity: ['W'],
            keywords: ['Flying', 'Vigilance'],
            power: '4',
            toughness: '4',
            oracleId: 'demo-serra-angel'
        }),
        mtg({
            id: 'demo-mtg-shivan-dragon',
            name: 'Shivan Dragon',
            set: 'Foundations',
            setId: 'fdn',
            number: '763',
            rarity: 'Uncommon',
            finish: 'foil',
            finishes: ['foil', 'normal'],
            foil: true,
            variantId: 'foil',
            variantLabel: 'Foil',
            imageUri: 'https://cards.scryfall.io/normal/front/7/0/702c4781-670b-49ae-b511-90ed119841b0.jpg?1787562519',
            currentPrice: 0.5,
            quantity: 1,
            manaValue: 6,
            manaCost: '{4}{R}{R}',
            typeLine: 'Creature — Dragon',
            oracleText: 'Flying\n{R}: Shivan Dragon gets +1/+0 until end of turn.',
            colors: ['R'],
            colorIdentity: ['R'],
            keywords: ['Flying'],
            power: '5',
            toughness: '5',
            oracleId: 'demo-shivan-dragon'
        })
    ];
}

function createDemoBinderObject() {
    const names = new Set((state.binders || []).map(binder => String(binder.name || '').toLowerCase()));
    let name = 'Demo balík';
    let counter = 2;
    while (names.has(name.toLowerCase())) {
        name = `Demo balík (${counter})`;
        counter += 1;
    }
    return {
        id: 'binder_' + Date.now() + '_demo',
        name,
        cards: buildDemoBinderCards(),
        priceHistory: [],
        sortMode: 'custom'
    };
}

function addDemoBinder({ activate = true } = {}) {
    if (!Array.isArray(state.binders)) state.binders = [];
    const binder = createDemoBinderObject();
    state.binders.push(binder);
    if (activate) state.currentBinderId = binder.id;
    saveState();
    return binder;
}

function addDemoBinderFromSettings() {
    if (!stateHydrated) return;
    const binder = addDemoBinder({ activate: true });
    closeDataModal();
    libraryView = 'collection';
    if (typeof updateCollectionViewTabs === 'function') updateCollectionViewTabs();
    renderBinderSelector();
    renderBinder();
    updateNav('nav-binder');
    try { window.scrollTo(0, 0); } catch (_) {}
    showToast(`Demo balík pridaný (${binderCardCount(binder)} kariet).`);
}

// --- First-run onboarding ---
const ONBOARDING_COUNTRY_CODES = [
    'SK', 'CZ', 'PL', 'HU', 'AT', 'DE', 'UA', 'HR', 'SI', 'RO',
    'BG', 'RS', 'IT', 'FR', 'ES', 'PT', 'NL', 'BE', 'CH', 'GB',
    'IE', 'SE', 'NO', 'FI', 'DK', 'GR', 'TR', 'US', 'CA', 'BR',
    'MX', 'AR', 'CL', 'JP', 'KR', 'CN', 'TW', 'AU', 'NZ', 'IN', 'ZA'
];

function onboardingCountryName(code) {
    const value = String(code || '').toUpperCase();
    try {
        const names = new Intl.DisplayNames(['sk'], { type: 'region' });
        return names.of(value) || value;
    } catch (_) {
        return value || 'Neuvedené';
    }
}

function onboardingFlag(code) {
    const value = String(code || '').toUpperCase();
    if (!/^[A-Z]{2}$/.test(value)) return '🌍';
    return String.fromCodePoint(...Array.from(value).map(char => 127397 + char.charCodeAt(0)));
}

function onboardingCountryOptionsHtml() {
    return ONBOARDING_COUNTRY_CODES.map(code =>
        `<option value="${code}" ${code === onboardingCountry ? 'selected' : ''}>${onboardingFlag(code)} ${escapeHtml(onboardingCountryName(code))}</option>`
    ).join('');
}

function onboardingDetectedCountry() {
    const language = String(navigator.language || 'sk').toLowerCase();
    if (language.startsWith('sk')) return 'SK';
    if (language.startsWith('cs')) return 'CZ';
    if (language.startsWith('pl')) return 'PL';
    if (language.startsWith('hu')) return 'HU';
    if (language.startsWith('de')) return 'DE';
    if (language.startsWith('uk')) return 'UA';
    if (language.startsWith('hr')) return 'HR';
    if (language.startsWith('sl')) return 'SI';
    if (language.startsWith('ro')) return 'RO';
    if (language.startsWith('bg')) return 'BG';
    if (language.startsWith('sr')) return 'RS';
    if (language.startsWith('it')) return 'IT';
    if (language.startsWith('fr')) return 'FR';
    if (language.startsWith('es')) return 'ES';
    if (language.startsWith('pt')) return 'PT';
    if (language.startsWith('nl')) return 'NL';
    if (language.startsWith('sv')) return 'SE';
    if (language.startsWith('no')) return 'NO';
    if (language.startsWith('fi')) return 'FI';
    if (language.startsWith('da')) return 'DK';
    if (language.startsWith('el')) return 'GR';
    if (language.startsWith('tr')) return 'TR';
    if (language.startsWith('ja')) return 'JP';
    if (language.startsWith('ko')) return 'KR';
    if (language.startsWith('zh')) return 'CN';
    return 'SK';
}

function onboardingGuideIcon(name) {
    const icons = {
        scan: '<path d="M4 8V5.5A1.5 1.5 0 0 1 5.5 4H8"/><path d="M16 4h2.5A1.5 1.5 0 0 1 20 5.5V8"/><path d="M20 16v2.5a1.5 1.5 0 0 1-1.5 1.5H16"/><path d="M8 20H5.5A1.5 1.5 0 0 1 4 18.5V16"/><path d="M7 12h10"/>',
        binder: '<path d="M5 4h11a3 3 0 0 1 3 3v13H8a3 3 0 0 1-3-3V4Z"/><path d="M8 4v16"/><path d="M12 9h4M12 13h4"/>',
        decks: '<rect x="5" y="4" width="11" height="16" rx="2"/><path d="M9 8h3M9 12h3"/><path d="M19 7v11a2 2 0 0 1-2 2"/>',
        social: '<path d="M12 20s-7-4.35-7-9.5A4 4 0 0 1 12 7.5 4 4 0 0 1 19 10.5C19 15.65 12 20 12 20Z"/><path d="M8.5 12.5h7"/>',
        send: '<path d="m21 3-7.2 18-3.6-7.2L3 10.2 21 3Z"/><path d="m10.2 13.8 4.3-4.3"/>'
    };
    return `<svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${icons[name] || icons.binder}</svg>`;
}

function startOnboarding(force = false) {
    const overlay = document.getElementById('onboarding-overlay');
    if (!overlay) return;
    if (force) {
        closeDataModal();
        state.settings.onboardingCompleted = false;
    }
    onboardingActive = true;
    onboardingStep = 1;
    onboardingBusy = false;
    onboardingError = '';
    onboardingNickname = '';
    onboardingCountry = onboardingDetectedCountry();
    onboardingDiscoverable = true;
    onboardingProfile = null;
    onboardingAddDemo = false;
    onboardingPerformanceTouched = false;
    onboardingAppLockWanted = securityState.appLockEnabled;
    const currentPerf = (state.settings && state.settings.performanceMode) || 'full';
    onboardingPerformanceMode =
        state.settings.performanceChosen && ['full', 'balanced', 'low'].includes(currentPerf)
            ? currentPerf
            : detectedPerformance.tier;
    document.body.classList.add('onboarding-open');
    overlay.classList.remove('hidden');
    renderOnboarding();
}

function onboardingToggleGameEffects(checked) {
    state.settings.gameEffects = checked === true;
    applySettings();
    saveStateDebounced();
    renderOnboarding();
}

function onboardingToggleAudio(key, checked) {
    if (key !== 'appSounds' && key !== 'musicEnabled') return;
    toggleSetting(key, checked === true);
}

function onboardingBackupInfoHtml() {
    const backupOn = securityState.hasPin && state.settings.autoBackup !== false;
    return `
        <div class="onboarding-info-card">
            <strong>Denná záloha je ${backupOn ? 'zapnutá (chránená PINom)' : 'vypnutá'}</strong>
            <small>${securityState.hasPin
                ? 'Záloha je šifrovaná PINom a obsahuje balíky, nastavenia, účet, Ximilar token aj ochranu aplikácie.'
                : 'Bez PINu sa automatické zálohy nespúšťajú. PIN môžeš nastaviť neskôr v Nastaveniach → Záloha a obnova.'}</small>
        </div>
        <div class="onboarding-info-card">
            <strong>Aktualizácie</strong>
            <small>Raritio skontroluje novú verziu pri štarte, maximálne raz za 24 hodín.</small>
        </div>
    `;
}

function renderOnboarding() {
    const overlay = document.getElementById('onboarding-overlay');
    if (!overlay || !onboardingActive) return;
    const dots = [1, 2, 3, 4, 5, 6, 7].map(step =>
        `<span class="onboarding-dot ${step <= onboardingStep ? 'on' : ''}"></span>`
    ).join('');
    let body = '';
    if (onboardingStep === 1) {
        body = `
            <div class="onboarding-welcome">
                <div class="onboarding-logo">R</div>
                <h1>Vitaj v Raritio</h1>
                <p>Tvoja zbierka, ceny a AI grading na jednom mieste. Z naskenovaných kariet si vieš nechať automaticky zostaviť decky na hranie – pre Pokémon aj MTG.</p>
                <button class="btn-primary onboarding-main-btn" onclick="onboardingGo(2)">Začať</button>
                <button class="btn-secondary onboarding-main-btn" onclick="onboardingRestoreBackup()">Mám zálohu</button>
                <button class="onboarding-skip" onclick="onboardingSkip()">Preskočiť sprievodcu</button>
            </div>
        `;
    } else if (onboardingStep === 2) {
        body = `
            <div class="onboarding-heading">
                <h1>Ako ťa majú volať?</h1>
                <p>Prezývku a krajinu uvidia iba hráči, ktorým sa rozhodneš ukázať.</p>
            </div>
            <label class="onboarding-field-label" for="onboarding-nickname">Prezývka</label>
            <input id="onboarding-nickname" class="onboarding-input" maxlength="20"
                   autocomplete="nickname" placeholder="napr. Zdeno"
                   value="${escapeHtml(onboardingNickname)}"
                   oninput="onboardingNickname=this.value">
            <label class="onboarding-field-label" for="onboarding-country">Krajina</label>
            <select id="onboarding-country" class="onboarding-input" onchange="onboardingCountry=this.value">
                ${onboardingCountryOptionsHtml()}
            </select>
            <div class="onboarding-toggle-row">
                <div>
                    <strong>Nechaj ma nájsť</strong>
                    <small>V zozname hráčov bude iba prezývka a krajina. Friend kód sa nezobrazuje.</small>
                </div>
                <input type="checkbox" class="onboarding-switch" ${onboardingDiscoverable ? 'checked' : ''}
                       onchange="onboardingDiscoverable=this.checked">
            </div>
            ${onboardingError ? `<div class="onboarding-error">${escapeHtml(onboardingError)}</div>` : ''}
            ${onboardingError ? `<button class="onboarding-skip" onclick="onboardingUseLocalProfile()">Pokračovať bez profilu</button>` : ''}
            <button class="btn-primary onboarding-main-btn" onclick="onboardingSaveProfile()" ${onboardingBusy ? 'disabled' : ''}>
                ${onboardingBusy ? 'Ukladám...' : 'Pokračovať'}
            </button>
            <button class="onboarding-back" onclick="onboardingGo(1)">Späť</button>
        `;
    } else if (onboardingStep === 3) {
        const themeCards = THEMES.map(theme => `
            <button class="onboarding-theme ${theme.id === (state.settings.theme || 'glass') ? 'active' : ''}"
                    onclick="onboardingSetTheme('${theme.id}')">
                <span class="onboarding-theme-preview" style="background:linear-gradient(135deg,${theme.colors[0]},${theme.colors[1]} 55%,${theme.colors[2]})"></span>
                <span class="onboarding-theme-name">${escapeHtml(theme.label)}</span>
            </button>
        `).join('');
        body = `
            <div class="onboarding-heading">
                <h1>Vyber si vzhľad</h1>
                <p>Predvolená je Glass. Neskôr ju môžeš zmeniť v Nastaveniach.</p>
            </div>
            <div class="onboarding-theme-grid">${themeCards}</div>
            <div class="onboarding-toggle-row onboarding-game-fx-row">
                <div>
                    <strong>Efekty hier</strong>
                    <small>Jemné odlíšenie Pokémona a MTG v balíkoch, deckoch a skeneri.</small>
                </div>
                <input type="checkbox" class="onboarding-switch" ${state.settings.gameEffects !== false ? 'checked' : ''}
                       onchange="onboardingToggleGameEffects(this.checked)">
            </div>
            <div class="onboarding-game-fx-preview">
                ${gameBadgeHtml('pokemon')}${gameBadgeHtml('mtg')}
            </div>
            <div class="onboarding-toggle-row">
                <div>
                    <strong>Zvuky aplikácie</strong>
                    <small>Jemné zvuky pri skenovaní kariet a zvonček pri novej správe – iné pre Pokémon a MTG, so špeciálnym zvukom pri drahých kartách.</small>
                </div>
                <input type="checkbox" class="onboarding-switch" ${state.settings.appSounds !== false ? 'checked' : ''}
                       onchange="onboardingToggleAudio('appSounds', this.checked)">
            </div>
            <div class="onboarding-toggle-row">
                <div>
                    <strong>Hudba v pozadí</strong>
                    <small>Pustí hudbu podľa vybraného vzhľadu a hrá potichu, kým je appka otvorená.</small>
                </div>
                <input type="checkbox" class="onboarding-switch" ${state.settings.musicEnabled !== false ? 'checked' : ''}
                       onchange="onboardingToggleAudio('musicEnabled', this.checked)">
            </div>
            <button class="btn-primary onboarding-main-btn" onclick="onboardingGo(4)">Pokračovať</button>
            <button class="onboarding-back" onclick="onboardingGo(2)">Späť</button>
        `;
    } else if (onboardingStep === 4) {
        const recommended = onboardingPerformanceMode || detectedPerformance.tier;
        const perfOptions = [
            ['full', '🚀', 'Plný výkon', 'Všetky efekty, animácie a sklenený vzhľad. Najlepšie pre výkonné telefóny.'],
            ['balanced', '⚖️', 'Vyvážený', 'Holo detail zostáva, ale animované žiary v zozname a časť efektov sú vypnuté.'],
            ['low', '🪶', 'Úsporný', 'Bez náročných animácií, žiar a holo efektov. Ideálny pre slabšie alebo staršie telefóny.']
        ];
        body = `
            <div class="onboarding-heading">
                <h1>⚡ Výkon</h1>
                <p>Vyber, ako má Raritio vyzerať a behať na tvojom telefóne. Neskôr to zmeníš v Nastaveniach → Výkon.</p>
            </div>
            <div class="onboarding-info-card">
                <strong>Odporúčame: ${performanceTierLabel(detectedPerformance.tier)} výkon</strong>
                <small>${detectedPerformance.totalMemGb > 0
                    ? `Zistené: ${detectedPerformance.totalMemGb.toLocaleString('sk-SK', { maximumFractionDigits: 1 })} GB RAM${detectedPerformance.cores ? ` • ${detectedPerformance.cores} jadier` : ''}.`
                    : 'Automaticky sme odhadli výkon vášho telefónu.'}</small>
            </div>
            <div class="onboarding-performance-list">
                ${perfOptions.map(([id, emoji, title, desc]) => `
                    <button type="button" class="onboarding-performance-option ${recommended === id ? 'active' : ''}"
                            onclick="onboardingSetPerformance('${id}')">
                        <span class="onboarding-performance-emoji" aria-hidden="true">${emoji}</span>
                        <span class="onboarding-performance-copy">
                            <strong>${title}${detectedPerformance.tier === id ? ' <em>• odporúčané</em>' : ''}</strong>
                            <small>${desc}</small>
                        </span>
                        <span class="onboarding-performance-check" aria-hidden="true">✓</span>
                    </button>
                `).join('')}
            </div>
            <button class="btn-primary onboarding-main-btn" onclick="onboardingGo(5)">Pokračovať</button>
            <button class="onboarding-back" onclick="onboardingGo(3)">Späť</button>
        `;
    } else if (onboardingStep === 5) {
        const pinReady = securityState.hasPin;
        const lockWanted = pinReady ? securityState.appLockEnabled : onboardingAppLockWanted;
        body = `
            <div class="onboarding-heading">
                <h1>🔐 PIN a zálohy</h1>
                <p>PIN chráni zálohy, Ximilar token aj účet. Použiť ho môžeš aj na zamknutie aplikácie pri štarte.</p>
            </div>
            <div class="onboarding-info-card">
                <strong>${pinReady ? 'PIN je nastavený ✓' : 'PIN zatiaľ nie je nastavený'}</strong>
                <small>${pinReady
                    ? (state.settings.autoBackup !== false
                        ? 'Denná záloha je zapnutá. Zálohy sa ukladajú do Downloads/Raritio, maximálne 5.'
                        : 'Denná záloha je vypnutá. Môžeš ju zapnúť v Nastaveniach.')
                    : 'Bez PINu sa automatické zálohy nezapnú a záloha sa nedá vytvoriť. PIN si môžeš nastaviť aj neskôr v Nastaveniach.'}</small>
            </div>
            <label class="onboarding-toggle-row">
                <div>
                    <strong>Ochrana aplikácie PINom</strong>
                    <small>Pri spustení a po návrate do appky budeš musieť zadať PIN. Predvolene vypnuté.</small>
                </div>
                <input type="checkbox" class="onboarding-switch" ${lockWanted ? 'checked' : ''}
                       onchange="onboardingToggleAppLock(this.checked)">
            </label>
            ${onboardingError ? `<div class="onboarding-error">${escapeHtml(onboardingError)}</div>` : ''}
            ${pinReady
                ? `<button class="btn-primary onboarding-main-btn" onclick="onboardingContinueFromPin()">Pokračovať</button>`
                : `<button class="btn-primary onboarding-main-btn" onclick="startPinSetup(onboardingAppLockWanted)">Nastaviť PIN</button>
                   <button class="btn-secondary onboarding-main-btn" onclick="onboardingContinueFromPin()">Pokračovať bez PINu</button>`}
            <button class="onboarding-back" onclick="onboardingGo(4)">Späť</button>
        `;
    } else if (onboardingStep === 6) {
        const guides = [
            ['scan', 'Skenovanie kariet', 'Namier kartu do rámika. Pri rámiku vidíš cieľ „→ Balík: …“ a karta sa uloží do aktuálneho balíka v Zbierke.'],
            ['binder', 'Balíky a ceny', 'Karty triediš do balíkov. Hodnota balíka sa prepočíta až po dokončení aktualizácie cien.'],
            ['decks', 'Decky na hranie', 'Z naskenovaných kariet zostaví automatické hrateľné decky pre Pokémon aj MTG – vyberieš štýl, farby alebo typ a zvyšok navrhne algoritmus.'],
            ['social', 'Zdieľanie, lajky a ponuky', 'Zdieľaj balíky a karty s kamošmi, lajkuj ich karty a posielaj či prijímaj ponuky.'],
            ['send', 'Poslať balík', 'V Spravovať balík → Poslať balík pošleš kamošovi kópiu. Dostane upozornenie alebo naskenuje QR a balík si pridá ako vlastný.']
        ];
        body = `
            <div class="onboarding-heading">
                <h1>Ako to funguje</h1>
                <p>Najdôležitejšie funkcie v skratke.</p>
            </div>
            <div class="onboarding-guide-list">
                ${guides.map(([icon, title, text]) => `
                    <div class="onboarding-guide-card">
                        <span class="onboarding-guide-icon">${onboardingGuideIcon(icon)}</span>
                        <div>
                            <strong>${escapeHtml(title)}</strong>
                            <small>${escapeHtml(text)}</small>
                        </div>
                    </div>
                `).join('')}
            </div>
            <button class="btn-primary onboarding-main-btn" onclick="onboardingGo(7)">Pokračovať</button>
            <button class="onboarding-back" onclick="onboardingGo(5)">Späť</button>
        `;
    } else {
        const theme = THEMES.find(item => item.id === (state.settings.theme || 'glass')) || THEMES[4];
        const code = onboardingProfile && onboardingProfile.friendCode
            ? onboardingProfile.friendCode
            : '—';
        const nickname = onboardingProfile && onboardingProfile.nickname
            ? onboardingProfile.nickname
            : (onboardingNickname || 'Raritio hráč');
        body = `
            <div class="onboarding-done-icon">✓</div>
            <div class="onboarding-heading onboarding-center">
                <h1>Všetko je pripravené</h1>
                <p>Môžeš začať svojou zbierkou.</p>
            </div>
            <div class="onboarding-summary">
                <div><span>Prezývka</span><strong>${escapeHtml(nickname)}</strong></div>
                <div><span>Krajina</span><strong>${onboardingFlag(onboardingCountry)} ${escapeHtml(onboardingCountryName(onboardingCountry))}</strong></div>
                <div><span>Téma</span><strong>${escapeHtml(theme.label)}</strong></div>
                <div><span>PIN a zálohy</span><strong>${securityState.hasPin ? 'Nastavený PIN' : 'Bez PINu'}</strong></div>
                <div><span>Friend kód</span><strong>${escapeHtml(code)}</strong></div>
            </div>
            ${onboardingBackupInfoHtml()}
            <label class="onboarding-toggle-row onboarding-demo-row">
                <div>
                    <strong>Pridať demo balík</strong>
                    <small>Naplní nový balík ukážkovými Pokémon a MTG kartami na vyskúšanie. Kedykoľvek ho môžeš zmazať.</small>
                </div>
                <input type="checkbox" class="onboarding-switch" ${onboardingAddDemo ? 'checked' : ''}
                       onchange="onboardingAddDemo=this.checked">
            </label>
            <button class="btn-primary onboarding-main-btn" onclick="onboardingFinish(true)">Vytvoriť prvý balík</button>
            <button class="btn-secondary onboarding-main-btn" onclick="onboardingFinish(false)">Prejsť do zbierky</button>
        `;
    }
    overlay.innerHTML = `
        <div class="onboarding-shell">
            <div class="onboarding-top">
                <div class="onboarding-brand"><span class="onboarding-logo small">R</span> RARITIO</div>
                ${onboardingStep > 1 ? '<button class="onboarding-skip" onclick="onboardingSkip()">Preskočiť</button>' : ''}
            </div>
            <div class="onboarding-progress">${dots}</div>
            ${body}
        </div>
    `;
}

function onboardingGo(step) {
    if (step < 1 || step > 7) return;
    onboardingError = '';
    onboardingStep = step;
    renderOnboarding();
}

function onboardingContinueFromPin() {
    if (!securityState.hasPin) {
        state.settings.autoBackup = false;
        saveState();
        syncSettingsUI();
    }
    onboardingError = '';
    onboardingStep = 6;
    renderOnboarding();
}

function onboardingSetPerformance(mode) {
    if (!['full', 'balanced', 'low'].includes(mode)) return;
    onboardingPerformanceMode = mode;
    onboardingPerformanceTouched = true;
    applyPerformanceProfile(mode, { markChosen: false, persist: false });
    renderOnboarding();
}

function onboardingSetTheme(theme) {
    if (!THEMES.some(item => item.id === theme)) return;
    setTheme(theme);
    renderOnboarding();
}

function onboardingSaveProfile() {
    if (onboardingBusy) return;
    const nickname = String(onboardingNickname || '').trim();
    if (nickname.length < 2) {
        onboardingError = 'Zadaj prezývku aspoň s 2 znakmi.';
        renderOnboarding();
        return;
    }
    onboardingNickname = nickname;
    onboardingError = '';
    onboardingBusy = true;
    renderOnboarding();
    if (!window.flutterBridge) {
        onboardingBusy = false;
        onboardingProfile = { nickname, countryCode: onboardingCountry, friendCode: '' };
        onboardingGo(3);
        return;
    }
    window.flutterBridge.postMessage('onboardingProfile:' + JSON.stringify({
        nickname,
        countryCode: onboardingCountry,
        discoverable: onboardingDiscoverable
    }));
}

function onboardingUseLocalProfile() {
    onboardingProfile = {
        nickname: onboardingNickname || 'Raritio hráč',
        countryCode: onboardingCountry,
        friendCode: ''
    };
    onboardingBusy = false;
    onboardingError = '';
    onboardingGo(3);
}

function handleOnboardingProfile(data) {
    onboardingBusy = false;
    onboardingError = '';
    onboardingProfile = data && typeof data === 'object' ? data : null;
    if (onboardingProfile && onboardingProfile.nickname) {
        onboardingNickname = onboardingProfile.nickname;
    }
    onboardingGo(3);
}

function handleOnboardingProfileError(message) {
    onboardingBusy = false;
    onboardingError = String(message || 'Profil sa nepodarilo uložiť. Skontroluj pripojenie.');
    renderOnboarding();
}

function onboardingRestoreBackup() {
    if (window.flutterBridge) restoreData();
}

function onboardingSkip() {
    onboardingActive = false;
    onboardingAddDemo = false;
    document.body.classList.remove('onboarding-open');
    const overlay = document.getElementById('onboarding-overlay');
    if (overlay) overlay.classList.add('hidden');
    state.settings.onboardingCompleted = true;
    if (!securityState.hasPin) state.settings.autoBackup = false;
    if (!state.settings.performanceChosen) {
        applyPerformanceProfile(onboardingPerformanceMode || detectedPerformance.tier, { markChosen: true, persist: false });
    }
    saveState();
    showBinder();
}

function onboardingFinish(createBinder) {
    const addDemo = onboardingAddDemo;
    onboardingAddDemo = false;
    onboardingActive = false;
    document.body.classList.remove('onboarding-open');
    const overlay = document.getElementById('onboarding-overlay');
    if (overlay) overlay.classList.add('hidden');
    state.settings.onboardingCompleted = true;
    if (!securityState.hasPin) state.settings.autoBackup = false;
    if (!state.settings.performanceChosen) {
        applyPerformanceProfile(onboardingPerformanceMode || detectedPerformance.tier, { markChosen: true, persist: false });
    }
    let demoBinder = null;
    if (addDemo) {
        demoBinder = createDemoBinderObject();
        state.binders.push(demoBinder);
        if (!createBinder) state.currentBinderId = demoBinder.id;
    }
    saveState();
    if (securityState.hasPin && state.settings.autoBackup) requestAutomaticBackup();
    if (createBinder) {
        setTimeout(openFirstBinderFromOnboarding, 120);
    } else {
        renderBinderSelector();
        showBinder();
        if (demoBinder) showToast(`Demo balík pridaný (${binderCardCount(demoBinder)} kariet).`);
    }
}

function openFirstBinderFromOnboarding() {
    const current = getCurrentBinder();
    const reuseEmpty = !!(current && state.binders.length === 1 && current.cards.length === 0);
    onboardingBinderFlow = true;
    showBinderPicker();
    setTimeout(() => openCreateBinder({ reuseEmpty }), 120);
}

// --- Initialization ---
function init() {
    ensureHoloOrientationListener();
    // Start fetching the high-resolution detail image as soon as a tile is
    // pressed, so the card modal opens on an already cached image.
    const prefetchFromTarget = event => {
        const target = event.target && event.target.closest ? event.target.closest('.card-item, .search-result-item') : null;
        if (!target) return;
        const image = target.querySelector && target.querySelector('img[data-detail-src]');
        if (image && image.dataset.detailSrc) preloadDetailImageSrc(image.dataset.detailSrc);
    };
    document.addEventListener('pointerdown', prefetchFromTarget, { passive: true, capture: true });
    document.addEventListener('mouseover', prefetchFromTarget, { passive: true, capture: true });
    document.addEventListener('click', event => {
        const link = event.target.closest && event.target.closest('a[href]');
        if (!link) return;
        const href = link.getAttribute('href') || '';
        const trimmedHref = href.trim().toLowerCase();
        if (!href || href.startsWith('#')) return;
        if (trimmedHref.startsWith('javascript:') || trimmedHref.startsWith('data:') || trimmedHref.startsWith('vbscript:')) {
            event.preventDefault();
            event.stopPropagation();
            return;
        }
        let url;
        try {
            url = new URL(href, window.location.href);
        } catch (_) {
            return;
        }
        if (url.protocol !== 'https:') {
            event.preventDefault();
            event.stopPropagation();
            return;
        }
        event.preventDefault();
        event.stopPropagation();
        const systemBrowser = link.dataset.systemBrowser === 'true' ||
            link.getAttribute('data-system-browser') === 'true';
        if (window.flutterBridge) {
            window.flutterBridge.postMessage(
                (systemBrowser ? 'openSystemBrowser:' : 'openExternal:') +
                JSON.stringify({ url: url.href })
            );
        } else {
            window.open(url.href, '_blank', 'noopener');
        }
    }, true);

    arrangeHeader();
    const historyTitle = document.getElementById('version-history-title');
    if (historyTitle) historyTitle.addEventListener('click', handleHistoryTitleTap);
    applySettings();
    const searchInput = document.getElementById('search-input');
    if (searchInput) {
        searchInput.addEventListener('input', updateSearchClearVisibility);
        searchInput.addEventListener('keyup', updateSearchClearVisibility);
    }
    const binderFilterInput = document.getElementById('binder-filter-input');
    if (binderFilterInput) {
        binderFilterInput.addEventListener('input', updateBinderSearchClearVisibility);
        binderFilterInput.addEventListener('keyup', updateBinderSearchClearVisibility);
    }
    requestExchangeRate();
    requestGradingConfig();
    requestDevicePerformance();
    requestSecurityState();
    if (window.flutterBridge) {
        // Flutter calls hydrateState() as soon as the page finishes loading.
        // Keep the loading placeholder visible instead of rendering an empty
        // default binder for a frame.
        setBinderLoading(true);
    } else {
        setBinderLoading(false);
        renderBinderSelector();
        renderBinder();
    }
    updateSearchClearVisibility();
    updateBinderSearchClearVisibility();

    const grid = document.getElementById('card-grid');
    if (grid) {
        let longPressTimer = null;
        let longPressStart = null;
        const cancelLongPress = () => {
            if (longPressTimer) clearTimeout(longPressTimer);
            longPressTimer = null;
            longPressStart = null;
        };

        grid.addEventListener('touchstart', event => {
            if (libraryView === 'decks') {
                cancelLongPress();
                return;
            }
            if (event.touches.length !== 1) {
                cancelLongPress();
                return;
            }
            if (event.target.closest('.card-trash-btn') || event.target.closest('.card-reorder')) return;
            const item = event.target.closest('.card-item');
            if (!item) return;
            const touch = event.touches[0];
            longPressStart = { x: touch.clientX, y: touch.clientY, key: item.dataset.cardKey || '' };
            if (longPressTimer) clearTimeout(longPressTimer);
            longPressTimer = setTimeout(() => {
                longPressTimer = null;
                if (!longPressStart) return;
                enterCardSelection(longPressStart.key);
                try {
                    if (navigator.vibrate) navigator.vibrate(18);
                } catch (_) {}
            }, 420);
        }, { passive: true });

        grid.addEventListener('touchmove', event => {
            if (!longPressStart) return;
            const touch = event.touches[0];
            if (!touch) return;
            if (Math.hypot(
                touch.clientX - longPressStart.x,
                touch.clientY - longPressStart.y
            ) > 12) {
                cancelLongPress();
            }
        }, { passive: true });
        grid.addEventListener('touchend', cancelLongPress);
        grid.addEventListener('touchcancel', cancelLongPress);

        grid.addEventListener('contextmenu', event => {
            if (libraryView === 'decks') return;
            const item = event.target.closest('.card-item');
            if (!item) return;
            event.preventDefault();
            cancelLongPress();
            enterCardSelection(item.dataset.cardKey || '');
        });

        grid.addEventListener('click', event => {
            if (event.target.closest('.card-reorder')) return;
            if (event.target.closest('.card-trash-btn')) return;
            const item = event.target.closest('.card-item');
            if (!item || !grid.contains(item)) return;
            if (suppressCardClick) {
                suppressCardClick = false;
                return;
            }
            if (cardSelectionMode) {
                toggleCardSelection(item.dataset.cardKey || '');
                return;
            }
            if (deleteRevealKey) {
                const sameItem = item.dataset.cardKey === deleteRevealKey;
                if (sameItem) return;
                clearTileDelete();
                return;
            }
            showCardDetails(item.dataset.cardId, false, item.dataset.cardKey || '');
        });
    }

    const cancelDeleteOutside = event => {
        if (!deleteRevealKey) return;
        const target = event.target;
        if (target && target.closest) {
            if (target.closest('.card-trash-btn')) return;
            const item = target.closest('.card-item');
            if (item && item.dataset.cardKey === deleteRevealKey) return;
        }
        clearTileDelete();
    };
    document.addEventListener('touchstart', cancelDeleteOutside, { passive: true });
    document.addEventListener('click', cancelDeleteOutside);

    enhanceThemedSelects();
    document.addEventListener('keydown', event => {
        if (event.key === 'Escape' && themedSelectState) closeThemedSelect();
    });

    setInterval(() => {
        if (document.hidden) return;
        const binder = getCurrentBinder();
        if (binder && binder.sharedId) requestBinderLikes(true);
    }, 30000);
}

init();

