// --- MTG Deck Builder ---
// Builds playable MTG decks from every scanned MTG card in the collection.
// The pure algorithm at the top (generateMtgDeck, summarizeMtgDeck, ...) has
// no DOM dependencies and is covered by Node tests. The UI part below plugs
// into Raritio's existing state, modals and themed card tiles.

const MTG_DECK_COLOR_NAMES = {
    W: 'Biela',
    U: 'Modrá',
    B: 'Čierna',
    R: 'Červená',
    G: 'Zelená'
};

const MTG_DECK_FORMATS = {
    casual: {
        id: 'casual',
        label: 'Casual 60',
        description: 'Klasický 60-kartový deck pre hru s kamošmi. Max. 4 kópie karty, 24 landov, 15-kartový sideboard.',
        deckSize: 60,
        lands: 24,
        maxCopies: 4,
        sideboardSize: 15
    },
    commander: {
        id: 'commander',
        label: 'Commander 100',
        description: '100 kariet vrátane commandera, každá karta iba raz (základné landy výnimka). 37 landov.',
        deckSize: 100,
        lands: 37,
        maxCopies: 1,
        sideboardSize: 15
    }
};

const MTG_DECK_ARCHETYPES = {
    auto: 'Nechaj na algoritmus',
    aggro: 'Aggro',
    midrange: 'Midrange',
    control: 'Control',
    ramp: 'Ramp'
};

const MTG_DECK_BASIC_LANDS = {
    W: { id: 'virtual-plains', name: 'Plains', oracle: '({T}: Add {W}.)' },
    U: { id: 'virtual-island', name: 'Island', oracle: '({T}: Add {U}.)' },
    B: { id: 'virtual-swamp', name: 'Swamp', oracle: '({T}: Add {B}.)' },
    R: { id: 'virtual-mountain', name: 'Mountain', oracle: '({T}: Add {R}.)' },
    G: { id: 'virtual-forest', name: 'Forest', oracle: '({T}: Add {G}.)' },
    C: { id: 'virtual-wastes', name: 'Wastes', oracle: '({T}: Add {C}.)' }
};

const MTG_DECK_ARCHETYPE_WEIGHTS = {
    aggro: { creature: 1.4, threat: 1.5, removal: 1.0, draw: 0.6, ramp: 0.3, counter: 0.2, wipe: 0.2, finisher: 0.4 },
    midrange: { creature: 1.1, threat: 1.1, removal: 1.8, draw: 1.3, ramp: 1.2, counter: 0.8, wipe: 0.8, finisher: 1.3 },
    control: { creature: 0.4, threat: 0.5, removal: 2.4, draw: 1.9, ramp: 1.0, counter: 1.9, wipe: 2.0, finisher: 1.7 },
    ramp: { creature: 0.9, threat: 0.9, removal: 1.2, draw: 1.3, ramp: 2.7, counter: 0.6, wipe: 0.8, finisher: 2.0 }
};

const MTG_DECK_CURVE_TARGETS = {
    aggro: [0.02, 0.20, 0.30, 0.24, 0.13, 0.07, 0.04],
    midrange: [0.02, 0.10, 0.22, 0.26, 0.20, 0.12, 0.08],
    control: [0.02, 0.08, 0.17, 0.21, 0.22, 0.15, 0.15],
    ramp: [0.02, 0.12, 0.20, 0.20, 0.18, 0.14, 0.14]
};

const MTG_DECK_BASE_QUOTAS = {
    aggro: { removal: 4, wipe: 0, counter: 0, draw: 2, ramp: 1, finisher: 2, creature: 20 },
    midrange: { removal: 6, wipe: 1, counter: 1, draw: 4, ramp: 3, finisher: 3, creature: 16 },
    control: { removal: 7, wipe: 2, counter: 4, draw: 5, ramp: 2, finisher: 3, creature: 8 },
    ramp: { removal: 4, wipe: 1, counter: 1, draw: 4, ramp: 6, finisher: 4, creature: 12 }
};

const MTG_DECK_ROLE_LABELS = {
    commander: 'Commander',
    land: 'Land',
    creature: 'Creature',
    removal: 'Removal',
    wipe: 'Wipe',
    counter: 'Counter',
    draw: 'Draw',
    ramp: 'Ramp',
    finisher: 'Finisher',
    threat: 'Threat',
    other: 'Ostatné',
    sideboard: 'Sideboard'
};

function deckRoleLabel(role) {
    const key = String(role || '').trim().toLowerCase();
    return MTG_DECK_ROLE_LABELS[key] || String(role || '');
}

function mtgDeckColorsNormalize(value) {
    const list = Array.isArray(value) ? value : [];
    const set = new Set();
    list.forEach(item => {
        const color = String(item || '').trim().toUpperCase();
        if (color.length === 1 && 'WUBRG'.includes(color)) set.add(color);
    });
    return ['W', 'U', 'B', 'R', 'G'].filter(color => set.has(color));
}

function mtgDeckManaValue(card) {
    const raw = card ? (card.manaValue ?? card.mana_value ?? card.cmc) : undefined;
    if (raw !== undefined && raw !== null && raw !== '' && Number.isFinite(Number(raw))) {
        return Math.max(0, Number(raw));
    }
    const cost = String(card && (card.manaCost || card.mana_cost) || (card && card.cardFaces && card.cardFaces[0] && card.cardFaces[0].manaCost) || '');
    if (!cost) return 0;
    let total = 0;
    const symbols = cost.match(/\{[^}]+\}/g) || [];
    for (const rawSymbol of symbols) {
        const sym = rawSymbol.slice(1, -1).toUpperCase();
        if (/^\d+$/.test(sym)) {
            total += Number(sym);
            continue;
        }
        if (sym === 'X' || sym === 'Y' || sym === 'Z') continue;
        if (sym.includes('/')) {
            total += sym.includes('2') ? 2 : 1;
            continue;
        }
        total += 1;
    }
    return total;
}

function mtgDeckTypeLine(card) {
    if (!card) return '';
    const direct = String(card.typeLine || card.type_line || '').trim();
    if (direct) return direct;
    const faces = card.cardFaces || card.card_faces;
    if (Array.isArray(faces) && faces[0] && faces[0].typeLine) return String(faces[0].typeLine);
    return '';
}

function mtgDeckOracleText(card) {
    if (!card) return '';
    const direct = String(card.oracleText || card.oracle_text || '').trim();
    if (direct) return direct;
    const faces = card.cardFaces || card.card_faces;
    if (Array.isArray(faces)) return faces.map(face => String(face && (face.oracleText || face.oracle_text) || '')).filter(Boolean).join('\n');
    return '';
}

function mtgDeckKeywordList(card) {
    const raw = card && card.keywords;
    if (!Array.isArray(raw)) return [];
    return raw.map(item => String(item || '').trim()).filter(Boolean);
}

function mtgDeckColorIdentity(card) {
    const set = new Set();
    const add = list => {
        if (!Array.isArray(list)) return;
        list.forEach(item => {
            const value = String(item || '').trim().toUpperCase();
            if (value.length === 1 && 'WUBRG'.includes(value)) set.add(value);
        });
    };
    if (card) add(card.colorIdentity);
    if (set.size === 0 && card) add(card.colors);
    if (set.size === 0 && card) {
        const cost = String(card.manaCost || card.mana_cost || '');
        for (const rawSymbol of cost.match(/\{[^}]+\}/g) || []) {
            const sym = rawSymbol.slice(1, -1).toUpperCase();
            for (const color of 'WUBRG') {
                if (sym.includes(color)) set.add(color);
            }
        }
    }
    return ['W', 'U', 'B', 'R', 'G'].filter(color => set.has(color));
}

function mtgDeckColoredPips(card) {
    const pips = { W: 0, U: 0, B: 0, R: 0, G: 0 };
    const cost = String(card && (card.manaCost || card.mana_cost) || (card && card.cardFaces && card.cardFaces[0] && card.cardFaces[0].manaCost) || '');
    if (!cost) return pips;
    for (const rawSymbol of cost.match(/\{[^}]+\}/g) || []) {
        const sym = rawSymbol.slice(1, -1).toUpperCase();
        const colors = Array.from(new Set((sym.match(/[WUBRG]/g) || [])));
        if (colors.length === 0) continue;
        const share = 1 / colors.length;
        for (const color of colors) pips[color] += share;
    }
    return pips;
}

function mtgDeckPriceEur(card, exchangeRate = 0.92) {
    if (!card || card.virtual) return 0;
    const direct = Number(card.priceEur ?? card.price_eur);
    if (Number.isFinite(direct) && direct > 0) return direct;
    const price = Number(card.currentPrice ?? card.price ?? 0) || 0;
    if (price <= 0) return 0;
    const currency = String(card.priceCurrency || card.price_currency || 'EUR').toUpperCase();
    if (currency === 'EUR') return price;
    if (currency === 'USD') {
        const rate = Number(exchangeRate) > 0 ? Number(exchangeRate) : 0.92;
        return price * rate;
    }
    return price;
}

function mtgDeckIsLand(card) {
    return /\bland\b/i.test(mtgDeckTypeLine(card));
}

function mtgDeckBasicColorOf(card) {
    if (!card) return '';
    const typeLine = mtgDeckTypeLine(card).toLowerCase();
    const isLandType = /\bland\b/.test(typeLine) || /\bbasic\b/.test(typeLine);
    if (!isLandType) return '';
    const name = String(card.name || '').toLowerCase();
    if (name.includes('plains')) return 'W';
    if (name.includes('island')) return 'U';
    if (name.includes('swamp')) return 'B';
    if (name.includes('mountain')) return 'R';
    if (name.includes('forest')) return 'G';
    if (name.includes('wastes')) return 'C';
    if (/\bbasic\b/.test(typeLine) && /\bland\b/.test(typeLine)) {
        const identity = mtgDeckColorIdentity(card);
        if (identity.length === 1) return identity[0];
    }
    return '';
}

function mtgDeckIsBasicLand(card) {
    const typeLine = mtgDeckTypeLine(card).toLowerCase();
    if (/\bbasic\b/.test(typeLine) && /\bland\b/.test(typeLine)) return true;
    return Boolean(mtgDeckBasicColorOf(card));
}

function mtgDeckCommanderAllowed(card) {
    if (!card) return false;
    const legalities = card.legalities;
    if (!legalities || typeof legalities !== 'object') return true;
    const value = String(legalities.commander || '').toLowerCase();
    return value !== 'banned';
}

function mtgDeckCardProfile(card) {
    const typeLine = mtgDeckTypeLine(card);
    const lowerType = typeLine.toLowerCase();
    const text = mtgDeckOracleText(card).toLowerCase();
    const mv = mtgDeckManaValue(card);
    const roles = new Set();
    const tags = new Set();
    const keywords = mtgDeckKeywordList(card);
    const isLand = /\bland\b/.test(lowerType);
    const isCreature = /\bcreature\b/.test(lowerType);
    const isPlaneswalker = /\bplaneswalker\b/.test(lowerType);
    const isBasic = mtgDeckIsBasicLand(card);
    const isLegendary = /\blegendary\b/.test(lowerType);
    const isInstantOrSorcery = /\b(instant|sorcery)\b/.test(lowerType);
    const powerRaw = card && (card.power != null ? card.power : (card.cardFaces && card.cardFaces[0] && card.cardFaces[0].power));
    const parsedPower = Number(String(powerRaw ?? '').replace(/[^0-9]/g, ''));
    const power = Number.isFinite(parsedPower) ? parsedPower : 0;

    if (isLand) {
        return {
            isLand: true,
            isBasic,
            isCreature: false,
            isLegendary: false,
            isPlaneswalker: false,
            isInstantOrSorcery: false,
            mv,
            power: 0,
            roles,
            tags,
            subtypes: [],
            primaryRole: 'land',
            keywords
        };
    }

    if (isCreature) roles.add('creature');
    if (isPlaneswalker) roles.add('threat');

    if (/\badd (one|two|three|four|five|six|seven|eight|nine|ten|x|\{[^}]+\}|[0-9]+) mana\b|\badd \{[^}]+\}|\bsearch your library for (a|an|up to \w+|up to \d+|two|three) (basic )?lands?\b|\bput a land card\b|\bcreate a .{0,30}treasure token\b|\{t\}: add\b/i.test(text)) {
        roles.add('ramp');
    }
    if (/\bdraw (a|one|two|three|four|five|six|seven|eight|nine|ten|x|\d+) cards?\b|\bdraw cards equal to\b|\bdraw that many cards\b|\blook at the top .{0,30} cards? .{0,80}into your hand\b|\bput (a|up to \w+|target) card from your graveyard into your hand\b/i.test(text)) {
        roles.add('draw');
    }
    const hasDestroyExile = /\b(destroy|exile) (target|all|up to one target|up to two target|another target|each)\b/i.test(text);
    const hasDamage = /\bdeals? [x\d]+ damage to (target|any target|each)\b|\b(any|another) target\b.{0,30}\bdeals? [x\d]+ damage\b/i.test(text);
    const hasDebuff = /\btarget (creature|creatures) (gets? -|can't block|fights?)\b|\bfights? target\b|\btarget creature fights\b/i.test(text);
    const hasBounce = /\breturn target (creature|permanent|nonland permanent|artifact|enchantment|planeswalker|spell|card) .{0,50}to its owner's hand\b/i.test(text);
    const hasEdict = /\btarget (player|opponent) sacrifices?\b/i.test(text);
    if (hasDestroyExile || hasDamage || hasDebuff || hasBounce || hasEdict) roles.add('removal');
    if (/\b(destroy|exile) all\b|\ball creatures get -|\bdeals? [x\d]+ damage to each (other )?creature\b|\bdamage to each creature\b/i.test(text)) {
        roles.add('wipe');
    }
    if (/\bcounter target\b|\bcounter that spell\b/i.test(text)) roles.add('counter');
    if (/\byou win the game\b/i.test(text) || (mv >= 5 && (isCreature || isPlaneswalker)) || (isCreature && power >= 4 && mv >= 4)) {
        roles.add('finisher');
    }
    if (isCreature || isPlaneswalker) roles.add('threat');

    if (/\bcreate .{0,50}token\b/i.test(text)) tags.add('tokens');
    if (/\bgains? \d+ life\b/i.test(text)) tags.add('lifegain');
    if (/\bfrom your graveyard\b|\binto your graveyard\b|\bmill\b|\bsurveil\b/i.test(text)) tags.add('graveyard');
    if (/\+1\/\+1 counter/i.test(text)) tags.add('counters');
    if (/\bsacrifice\b/i.test(text)) tags.add('sacrifice');
    if (/\binstant or sorcery\b/i.test(text)) tags.add('spellslinger');
    if (/\bartifact\b|\bequipment\b/i.test(lowerType + ' ' + text)) tags.add('artifact');
    if (/\bexile .{0,70}return .{0,50} to the battlefield\b/i.test(text)) tags.add('blink');
    if (/\bdiscard\b/i.test(text)) tags.add('discard');
    if (/\bdeals? \d+ damage\b/i.test(text)) tags.add('burn');
    if (/\bwhen(ever)? .{0,50} enters\b/i.test(text)) tags.add('etb');
    if (/\bflying\b|\btrample\b|\bdeathtouch\b|\blifelink\b|\bhaste\b|\bvigilance\b/i.test(text) ||
        keywords.some(keyword => /flying|trample|deathtouch|lifelink|haste|vigilance/i.test(keyword))) {
        tags.add('combat');
    }

    const subtypes = [];
    const dash = typeLine.indexOf('—');
    if (dash >= 0) {
        for (const word of typeLine.slice(dash + 1).trim().split(/\s+/)) {
            const clean = word.replace(/[^A-Za-z]/g, '').toLowerCase();
            if (clean.length >= 3) subtypes.push(clean);
        }
    }

    let primaryRole = 'other';
    for (const role of ['counter', 'wipe', 'removal', 'ramp', 'draw', 'finisher', 'creature', 'threat']) {
        if (roles.has(role)) {
            primaryRole = role;
            break;
        }
    }

    return { isLand: false, isBasic, isCreature, isLegendary, isPlaneswalker, isInstantOrSorcery, mv, power, roles, tags, subtypes, primaryRole, keywords };
}

function mtgDeckEntryHasRole(entry, role) {
    const profile = entry.profile;
    switch (role) {
        case 'creature': return profile.isCreature;
        case 'removal': return profile.roles.has('removal') || profile.roles.has('wipe');
        case 'draw': return profile.roles.has('draw');
        case 'ramp': return profile.roles.has('ramp');
        case 'finisher': return profile.roles.has('finisher');
        case 'counter': return profile.roles.has('counter');
        case 'wipe': return profile.roles.has('wipe');
        default: return false;
    }
}

function mtgDeckStableHash(value) {
    let hash = 2166136261;
    const text = String(value || '');
    for (let i = 0; i < text.length; i++) {
        hash ^= text.charCodeAt(i);
        hash = Math.imul(hash, 16777619);
    }
    return hash >>> 0;
}

function mtgDeckJitter(key, seed) {
    const hash = mtgDeckStableHash(String(key || '') + '|' + String(seed || 1));
    return (hash % 1000) / 1000;
}

function mtgDeckChooseArchetype(entries) {
    if (!Array.isArray(entries) || entries.length === 0) return 'midrange';
    let total = 0;
    let aggro = 0;
    let control = 0;
    let ramp = 0;
    for (const entry of entries) {
        const profile = entry.profile;
        total += 1;
        if (profile.mv <= 2 && profile.isCreature) aggro += 1;
        if (profile.roles.has('removal') || profile.roles.has('wipe') || profile.roles.has('counter')) control += 1;
        if (profile.roles.has('draw')) control += 0.5;
        if (profile.roles.has('ramp')) ramp += 1;
        if (profile.mv >= 5) ramp += 0.5;
    }
    if (total === 0) return 'midrange';
    if (aggro / total >= 0.32) return 'aggro';
    if (ramp / total >= 0.18) return 'ramp';
    if (control / total >= 0.28) return 'control';
    return 'midrange';
}

function mtgDeckChooseColors(entries, format, settings) {
    const colors = ['W', 'U', 'B', 'R', 'G'];
    const palettes = [[]];
    for (const c of colors) palettes.push([c]);
    for (let i = 0; i < colors.length; i++) {
        for (let j = i + 1; j < colors.length; j++) {
            palettes.push([colors[i], colors[j]]);
        }
    }
    for (let i = 0; i < colors.length; i++) {
        for (let j = i + 1; j < colors.length; j++) {
            for (let k = j + 1; k < colors.length; k++) {
                palettes.push([colors[i], colors[j], colors[k]]);
            }
        }
    }
    const wantedSize = format.id === 'commander' ? 62 : 36;
    let best = null;
    for (const palette of palettes) {
        const allowed = new Set(palette);
        const usable = entries.filter(entry => !entry.profile.isLand && entry.identity.every(color => allowed.has(color)) &&
            (format.id !== 'commander' || mtgDeckCommanderAllowed(entry.card)));
        if (usable.length === 0) continue;
        const copyCount = usable.reduce((sum, entry) => sum + Math.min(entry.quantity, format.maxCopies), 0);
        if (copyCount === 0) continue;
        const scores = usable
            .map(entry => mtgDeckEntryBaseScore(entry, settings))
            .sort((a, b) => b - a);
        const top = scores.slice(0, Math.min(scores.length, wantedSize)).reduce((sum, value) => sum + value, 0);
        const coverage = Math.min(copyCount, wantedSize);
        const score = top * 0.55 + coverage * 0.9 - palette.length * (format.id === 'commander' ? 2.4 : 1.3);
        if (!best || score > best.score) best = { palette, score };
    }
    return best ? best.palette : [];
}

function mtgDeckEntryBaseScore(entry, settings) {
    const profile = entry.profile;
    const rarity = String(entry.card.rarity || '').toLowerCase();
    let score = rarity.includes('mythic') ? 4.2 : rarity.includes('rare') ? 3.3 : rarity.includes('uncommon') ? 2.1 : rarity.includes('common') ? 1.1 : 1.4;
    score += profile.roles.size * 0.85;
    score += Math.min(1.2, profile.tags.size * 0.25);
    if (profile.isCreature && profile.power >= 3) score += 0.5;
    if (profile.mv <= 2) score += 0.25;
    if (profile.mv >= 6) score -= settings && settings.format === 'aggro' ? 0.8 : 0.2;
    return score;
}

function mtgDeckEntryScore(entry, ctx) {
    const profile = entry.profile;
    const weights = MTG_DECK_ARCHETYPE_WEIGHTS[ctx.archetype] || MTG_DECK_ARCHETYPE_WEIGHTS.midrange;
    const rarity = String(entry.card.rarity || '').toLowerCase();
    let score = rarity.includes('mythic') ? 4.2 : rarity.includes('rare') ? 3.3 : rarity.includes('uncommon') ? 2.1 : rarity.includes('common') ? 1.1 : 1.4;
    for (const role of profile.roles) score += weights[role] || 0;
    if (profile.isCreature) {
        if (profile.power >= 3) score += 0.4;
        if (profile.keywords.length) score += Math.min(0.8, profile.keywords.length * 0.12);
    }
    const bucket = Math.min(6, Math.max(0, Math.floor(entry.mv)));
    const target = ctx.curveTargets[bucket] || 0;
    if (ctx.curveTotal > 0) {
        const share = ctx.curveCounts[bucket] / ctx.curveTotal;
        if (share < target * 0.85) score += 1.5;
        else if (share > target * 1.3) score -= 1.2;
    } else if (target >= 0.2) {
        score += 0.5;
    }
    if (bucket >= 6 && ctx.archetype !== 'ramp' && ctx.archetype !== 'control') score -= 0.9;
    if (ctx.archetype === 'aggro' && bucket <= 2) score += 0.7;
    let synergy = 0;
    for (const tag of profile.tags) synergy += Math.min(0.35, (ctx.tagCounts[tag] || 0) * 0.04);
    if (ctx.topSubtype && profile.subtypes.includes(ctx.topSubtype.name)) synergy += 0.9;
    score += Math.min(2.2, synergy);
    score += mtgDeckJitter(entry.nameKey, ctx.seed) * 0.35;
    return score;
}

function mtgDeckCommanderScore(entry) {
    const profile = entry.profile;
    const rarity = String(entry.card.rarity || '').toLowerCase();
    let score = 3;
    if (rarity.includes('mythic')) score += 1.5;
    else if (rarity.includes('rare')) score += 1.0;
    else if (rarity.includes('uncommon')) score += 0.4;
    if (profile.roles.has('draw')) score += 1.0;
    if (profile.roles.has('removal')) score += 0.8;
    if (profile.roles.has('ramp')) score += 0.6;
    if (profile.mv <= 4) score += 0.8;
    else if (profile.mv >= 6) score -= 0.4;
    score += Math.min(1.2, profile.tags.size * 0.25);
    return score;
}

function mtgDeckLandScore(entry) {
    const card = entry.card;
    const typeLine = mtgDeckTypeLine(card).toLowerCase();
    const text = mtgDeckOracleText(card).toLowerCase();
    const rarity = String(card.rarity || '').toLowerCase();
    let score = 1.0;
    if (rarity.includes('rare')) score += 0.8;
    else if (rarity.includes('uncommon')) score += 0.3;
    const basicTypes = ['plains', 'island', 'swamp', 'mountain', 'forest'].filter(type => typeLine.includes(type));
    const hasManaText = /\badd \{[^}]+\}|\badd (one|two|three) mana\b|\badd mana\b/.test(text) || /\{t\}: add\b/.test(text);
    const anyColor = /\badd (one|two|three) mana of any color\b|\bany color\b|\badd \{[wubrg]\}\b/.test(text);
    if (basicTypes.length >= 2) score += 2.2;
    else if (basicTypes.length === 1) score += 0.7;
    else if (anyColor) score += 1.5;
    else if (hasManaText) score += 0.6;
    if (!hasManaText && basicTypes.length === 0) return 0;
    if (/\benters (the battlefield )?tapped\b/.test(text) && basicTypes.length < 2) score -= 0.7;
    if (/\bsearch your library for a basic land\b|\bsacrifice\b.*\bsearch your library\b/.test(text)) score += 0.5;
    return score;
}

function mtgDeckSideboardScore(entry, ctx) {
    const profile = entry.profile;
    const weights = { removal: 2.4, wipe: 1.6, counter: 1.7, draw: 1.0, ramp: 0.8, creature: 0.9, threat: 1.0, finisher: 0.8 };
    let score = 0;
    for (const role of profile.roles) score += weights[role] || 0;
    const text = mtgDeckOracleText(entry.card).toLowerCase();
    if (/\b(artifact|enchantment)\b/.test(text) && /\b(destroy|exile)\b/.test(text)) score += 1.4;
    if (/\bgraveyard\b/.test(text)) score += 0.5;
    if (/\bgains? \d+ life\b/.test(text)) score += 0.4;
    if (/\bflying\b|\breach\b/.test(text)) score += 0.4;
    score += mtgDeckJitter(entry.nameKey + ':sb', ctx.seed) * 0.3;
    return score;
}

function mtgDeckVirtualLandsWarning(count) {
    if (count === 1) return 'Doplnený 1 virtuálny základný land (označený „Virtuálna“).';
    if (count >= 2 && count <= 4) return `Doplnené ${count} virtuálne základné landy (označené „Virtuálna“).`;
    return `Doplnených ${count} virtuálnych základných landov (označené „Virtuálna“).`;
}

function mtgDeckGroupName(card) {
    const profile = mtgDeckCardProfile(card);
    if (profile.isLand) return 'Lands';
    const typeLine = mtgDeckTypeLine(card).toLowerCase();
    if (profile.isCreature) return 'Creatures';
    if (/\bplaneswalker\b/.test(typeLine)) return 'Planeswalkers';
    if (/\binstant\b|\bsorcery\b/.test(typeLine)) return 'Instants & Sorceries';
    if (/\bartifact\b|\benchantment\b/.test(typeLine)) return 'Artifacts & Enchantments';
    return 'Other';
}

function mtgDeckVirtualLandImage(color) {
    const land = MTG_DECK_BASIC_LANDS[color] || MTG_DECK_BASIC_LANDS.C;
    const palette = {
        W: { bg: '#f1e6c8', fg: '#806a35' },
        U: { bg: '#bfe0f5', fg: '#215c8a' },
        B: { bg: '#3a3644', fg: '#d9c9e8' },
        R: { bg: '#f2b7a0', fg: '#8f2d1e' },
        G: { bg: '#b7d9ad', fg: '#2f5d2c' },
        C: { bg: '#cfd4dc', fg: '#4b5563' }
    }[color] || { bg: '#cfd4dc', fg: '#4b5563' };
    const initial = land.name.charAt(0);
    const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="300" height="420" viewBox="0 0 300 420">` +
        `<rect width="300" height="420" rx="18" fill="${palette.bg}"/>` +
        `<rect x="9" y="9" width="282" height="402" rx="13" fill="none" stroke="${palette.fg}" stroke-width="3" stroke-dasharray="10 7"/>` +
        `<circle cx="150" cy="150" r="66" fill="${palette.fg}" opacity="0.16"/>` +
        `<text x="150" y="162" text-anchor="middle" font-family="Georgia,serif" font-size="44" font-weight="700" fill="${palette.fg}">${initial}</text>` +
        `<text x="150" y="296" text-anchor="middle" font-family="Georgia,serif" font-size="34" font-weight="700" fill="${palette.fg}">${land.name}</text>` +
        `<text x="150" y="342" text-anchor="middle" font-family="sans-serif" font-size="13" font-weight="700" fill="${palette.fg}">VIRTUÁLNA ZÁKLADNÁ KRAJINA</text>` +
        `</svg>`;
    return 'data:image/svg+xml;charset=UTF-8,' + encodeURIComponent(svg);
}

function mtgDeckVirtualLand(color) {
    const land = MTG_DECK_BASIC_LANDS[color] || MTG_DECK_BASIC_LANDS.C;
    return {
        id: land.id,
        name: land.name,
        game: 'mtg',
        language: 'en',
        set: 'Virtuálna základná krajina',
        setId: 'virtual',
        setRelease: '',
        imageUri: mtgDeckVirtualLandImage(color),
        price: 0,
        currentPrice: 0,
        priceCurrency: 'EUR',
        priceSource: '',
        source: 'virtual',
        rarity: 'Basic Land',
        finish: 'normal',
        finishes: ['normal'],
        foil: false,
        variants: [],
        variantId: '',
        variantLabel: 'Normal',
        number: '',
        artist: '',
        treatment: 'Virtual',
        cardType: 'mtg',
        colors: [],
        colorIdentity: [color],
        typeLine: `Basic Land — ${land.name}`,
        oracleText: 'Virtuálna základná krajina — slúži ako náhrada za chýbajúcu kartu v tvojej zbierke.',
        keywords: [],
        virtual: true,
        deckRole: 'land',
        isCommander: false,
        quantity: 1,
        detailsLoaded: true,
        rulesLoaded: true,
        addedAt: new Date().toISOString(),
        lastUpdated: new Date().toISOString()
    };
}

function mtgDeckAutoName(colors, archetype, formatId) {
    const label = Array.isArray(colors) && colors.length
        ? colors.map(color => MTG_DECK_COLOR_NAMES[color] || color).join(' + ')
        : 'Bezfarebný';
    const arch = MTG_DECK_ARCHETYPES[archetype] || MTG_DECK_ARCHETYPES.midrange;
    return `${label} ${arch}${formatId === 'commander' ? ' Commander' : ''}`;
}

function mtgDeckFormatLabel(formatId) {
    return (MTG_DECK_FORMATS[formatId] || MTG_DECK_FORMATS.casual).label;
}

function mtgDeckArchetypeLabel(archetype) {
    return MTG_DECK_ARCHETYPES[archetype] || MTG_DECK_ARCHETYPES.midrange;
}

function mtgDeckColorLabel(colors) {
    const list = Array.isArray(colors) ? colors : [];
    return list.length ? list.map(color => MTG_DECK_COLOR_NAMES[color] || color).join(' + ') : 'Bezfarebný';
}

function mtgDeckFormatMoney(value) {
    const number = Number(value);
    if (!Number.isFinite(number)) return '0,00 €';
    return number.toFixed(2).replace('.', ',') + ' €';
}

function summarizeMtgDeck(cards, sideboard, formatId, exchangeRate = 0.92) {
    const format = MTG_DECK_FORMATS[formatId] || MTG_DECK_FORMATS.casual;
    const curve = [0, 0, 0, 0, 0, 0, 0];
    const roles = {};
    const pips = { W: 0, U: 0, B: 0, R: 0, G: 0 };
    let count = 0;
    let lands = 0;
    let spells = 0;
    let virtualCount = 0;
    let owned = 0;
    let value = 0;
    for (const card of Array.isArray(cards) ? cards : []) {
        const qty = Math.max(0, Number(card.quantity) || 1);
        count += qty;
        value += mtgDeckPriceEur(card, exchangeRate) * qty;
        if (card.virtual) virtualCount += qty;
        else owned += qty;
        const profile = mtgDeckCardProfile(card);
        if (profile.isLand) {
            lands += qty;
            continue;
        }
        spells += qty;
        const bucket = Math.min(6, Math.max(0, Math.floor(mtgDeckManaValue(card))));
        curve[bucket] += qty;
        const role = String(card.deckRole || profile.primaryRole || 'other').toLowerCase();
        roles[role] = (roles[role] || 0) + qty;
        const cardPips = mtgDeckColoredPips(card);
        for (const color of Object.keys(pips)) pips[color] += (cardPips[color] || 0) * qty;
    }
    const sideboardCount = (Array.isArray(sideboard) ? sideboard : []).reduce(
        (sum, card) => sum + Math.max(0, Number(card.quantity) || 1),
        0
    );
    return {
        format: { ...format },
        count,
        lands,
        spells,
        virtual: virtualCount,
        owned,
        value,
        sideboardCount,
        curve,
        roles,
        pips,
        shortfall: Math.max(0, format.deckSize - count)
    };
}

function generateMtgDeck(pool, options = {}) {
    const format = MTG_DECK_FORMATS[options.format] || MTG_DECK_FORMATS.casual;
    const seed = Number.isFinite(Number(options.seed)) ? Number(options.seed) : 1;
    const settings = {
        format: format.id,
        archetype: ['aggro', 'midrange', 'control', 'ramp'].includes(options.archetype) ? options.archetype : 'auto',
        colors: mtgDeckColorsNormalize(options.colors),
        includeVirtualBasics: options.includeVirtualBasics !== false,
        includeSideboard: options.includeSideboard !== false,
        maxCardPriceEur: Number(options.maxCardPriceEur) > 0 ? Number(options.maxCardPriceEur) : 0,
        exchangeRate: Number(options.exchangeRate) > 0 ? Number(options.exchangeRate) : 0.92,
        seed
    };
    const warnings = [];
    const addWarning = text => {
        if (text && !warnings.includes(text)) warnings.push(text);
    };
    const limitLabel = mtgDeckFormatMoney(settings.maxCardPriceEur);

    const byName = new Map();
    let excludedByPrice = 0;
    for (const item of Array.isArray(pool) ? pool : []) {
        const card = item && item.card ? item.card : item;
        if (!card || String(card.game || '').toLowerCase() !== 'mtg' || card.virtual) continue;
        const layout = String(card.layout || '').toLowerCase();
        const treatment = String(card.treatment || '').toLowerCase();
        const typeLine = mtgDeckTypeLine(card).toLowerCase();
        if (layout === 'token' || layout === 'emblem' || layout === 'art_series' ||
            layout === 'scheme' || layout === 'planar' || layout === 'vanguard' ||
            treatment === 'token' || /\btoken\b/.test(typeLine)) {
            continue;
        }
        const name = String(card.name || '').trim();
        if (!name) continue;
        const qtySource = item && item.card ? item.quantity : (card.quantity != null ? card.quantity : 1);
        const qty = Math.max(0, Math.floor(Number(qtySource) || 0));
        if (qty <= 0) continue;
        const price = mtgDeckPriceEur(card, settings.exchangeRate);
        if (settings.maxCardPriceEur > 0 && price > settings.maxCardPriceEur) {
            excludedByPrice += qty;
            continue;
        }
        const key = name.toLowerCase();
        const existing = byName.get(key);
        if (existing) {
            existing.quantity += qty;
            if ((!existing.card.imageUri && card.imageUri) ||
                ((existing.card.manaValue == null || existing.card.manaValue === undefined) && card.manaValue != null) ||
                (!existing.card.oracleText && card.oracleText)) {
                existing.card = card;
            }
        } else {
            byName.set(key, { card, quantity: qty });
        }
    }
    if (excludedByPrice > 0) {
        addWarning(`Kvôli limitu ceny karty (${limitLabel}) sa vynechalo ${excludedByPrice} kópií.`);
    }

    const entries = [];
    for (const item of byName.values()) {
        const profile = mtgDeckCardProfile(item.card);
        entries.push({
            card: item.card,
            quantity: item.quantity,
            name: String(item.card.name || ''),
            nameKey: String(item.card.name || '').toLowerCase(),
            identity: mtgDeckColorIdentity(item.card),
            mv: mtgDeckManaValue(item.card),
            price: mtgDeckPriceEur(item.card, settings.exchangeRate),
            profile
        });
    }
    if (entries.length === 0) {
        return { ok: false, error: 'V zbierke nie sú žiadne MTG karty (alebo ich vyradil limit ceny).', warnings, options: settings };
    }

    let commander = null;
    let palette = [];
    if (format.id === 'commander') {
        const preferred = settings.colors;
        const candidates = entries.filter(entry =>
            entry.profile.isCreature &&
            entry.profile.isLegendary &&
            mtgDeckCommanderAllowed(entry.card) &&
            (preferred.length === 0 || entry.identity.every(color => preferred.includes(color)))
        );
        if (candidates.length === 0) {
            return {
                ok: false,
                error: preferred.length
                    ? 'V zbierke nie je legendárny tvor (Commander) vo zvolených farbách.'
                    : 'Pre Commander potrebuješ v zbierke legendárneho tvora.',
                warnings,
                options: settings
            };
        }
        let best = null;
        for (const cmd of candidates) {
            const allowed = new Set(cmd.identity);
            let supportCount = 0;
            let supportScore = 0;
            for (const entry of entries) {
                if (entry === cmd || entry.profile.isLand) continue;
                if (!entry.identity.every(color => allowed.has(color))) continue;
                if (!mtgDeckCommanderAllowed(entry.card)) continue;
                supportCount += 1;
                supportScore += 1 + (entry.profile.isCreature ? 0.6 : 0) + (entry.profile.roles.size ? 0.4 : 0);
            }
            const score = mtgDeckCommanderScore(cmd) +
                Math.min(60, supportScore) * 0.45 +
                Math.min(80, supportCount) * 0.12 -
                cmd.identity.length * 0.35;
            if (!best || score > best.score) best = { entry: cmd, score };
        }
        commander = best.entry;
        palette = commander.identity.slice();
    } else if (settings.colors.length > 0) {
        palette = settings.colors.slice();
    } else {
        palette = mtgDeckChooseColors(entries, format, settings);
    }
    const paletteSet = new Set(palette);
    const baseAllowed = entry => entry.identity.every(color => paletteSet.has(color)) &&
        (format.id !== 'commander' || mtgDeckCommanderAllowed(entry.card));

    let archetype = settings.archetype;
    if (archetype === 'auto') {
        const probe = entries.filter(entry => !entry.profile.isLand && entry !== commander && baseAllowed(entry));
        archetype = mtgDeckChooseArchetype(probe);
    }

    const ctx = {
        formatId: format.id,
        archetype,
        palette: new Set(palette),
        seed,
        curveTargets: MTG_DECK_CURVE_TARGETS[archetype] || MTG_DECK_CURVE_TARGETS.midrange,
        curveCounts: [0, 0, 0, 0, 0, 0, 0],
        curveTotal: 0,
        tagCounts: {},
        topSubtype: null
    };
    const spellPool = entries.filter(entry => !entry.profile.isLand && entry !== commander && baseAllowed(entry));
    for (const entry of spellPool) {
        for (const tag of entry.profile.tags) ctx.tagCounts[tag] = (ctx.tagCounts[tag] || 0) + 1;
    }
    const subtypeCounts = {};
    for (const entry of spellPool) {
        for (const subtype of entry.profile.subtypes) subtypeCounts[subtype] = (subtypeCounts[subtype] || 0) + 1;
    }
    let topSubtype = null;
    for (const [name, count] of Object.entries(subtypeCounts)) {
        if (count >= 5 && (!topSubtype || count > topSubtype.count)) topSubtype = { name, count };
    }
    ctx.topSubtype = topSubtype;

    const slotsForSpells = Math.max(0, format.deckSize - format.lands - (commander ? 1 : 0));
    const baseQuotas = MTG_DECK_BASE_QUOTAS[archetype] || MTG_DECK_BASE_QUOTAS.midrange;
    const quotaScale = slotsForSpells / 36;
    const quotas = {};
    for (const [role, value] of Object.entries(baseQuotas)) {
        quotas[role] = Math.max(0, Math.round(value * quotaScale));
    }

    const selectedQty = new Map();
    const deckCards = [];
    const deckMap = new Map();
    let spellTotal = 0;

    if (commander) {
        const commanderCard = { ...commander.card, quantity: 1, deckRole: 'commander', isCommander: true, virtual: false };
        const wrapper = { card: commanderCard, nameKey: commander.nameKey, role: 'commander' };
        deckCards.push(wrapper);
        deckMap.set(commander.nameKey, wrapper);
        selectedQty.set(commander.nameKey, 1);
        const bucket = Math.min(6, Math.max(0, Math.floor(commander.mv)));
        ctx.curveCounts[bucket] += 1;
        ctx.curveTotal += 1;
    }

    function available(entry) {
        const max = Math.min(entry.quantity, format.maxCopies);
        return Math.max(0, max - (selectedQty.get(entry.nameKey) || 0));
    }

    function addSpell(entry, role) {
        const avail = available(entry);
        const take = Math.min(1, avail, slotsForSpells - spellTotal);
        if (take <= 0) return 0;
        selectedQty.set(entry.nameKey, (selectedQty.get(entry.nameKey) || 0) + take);
        spellTotal += take;
        const bucket = Math.min(6, Math.max(0, Math.floor(entry.mv)));
        ctx.curveCounts[bucket] += take;
        ctx.curveTotal += take;
        const existing = deckMap.get(entry.nameKey);
        if (existing) {
            existing.card.quantity += take;
        } else {
            const deckRole = role || entry.profile.primaryRole || 'other';
            const card = { ...entry.card, quantity: take, deckRole, virtual: false, isCommander: false };
            const wrapper = { card, nameKey: entry.nameKey, role: deckRole };
            deckCards.push(wrapper);
            deckMap.set(entry.nameKey, wrapper);
        }
        return take;
    }

    const roleOrder = ['removal', 'wipe', 'counter', 'draw', 'ramp', 'finisher', 'creature'];
    for (const role of roleOrder) {
        const target = quotas[role] || 0;
        let filled = 0;
        while (filled < target && spellTotal < slotsForSpells) {
            let best = null;
            for (const entry of spellPool) {
                if (available(entry) <= 0 || !mtgDeckEntryHasRole(entry, role)) continue;
                const score = mtgDeckEntryScore(entry, ctx) + (role === 'creature' ? 0.4 : 0);
                if (!best || score > best.score) best = { entry, score };
            }
            if (!best) break;
            const added = addSpell(best.entry, role);
            if (!added) break;
            filled += added;
        }
    }
    while (spellTotal < slotsForSpells) {
        let best = null;
        for (const entry of spellPool) {
            if (available(entry) <= 0) continue;
            const score = mtgDeckEntryScore(entry, ctx);
            if (!best || score > best.score) best = { entry, score };
        }
        if (!best) break;
        const role = best.entry.profile.primaryRole || (best.entry.profile.isCreature ? 'creature' : 'other');
        const added = addSpell(best.entry, role);
        if (!added) break;
    }
    const spellShortfall = Math.max(0, slotsForSpells - spellTotal);
    if (spellShortfall > 0) {
        addWarning(`V zbierke chýba ${spellShortfall} vhodných kúziel pre tento deck (nájdených ${spellTotal} z ${slotsForSpells}).`);
    }

    const landWrappers = [];
    let landTotal = 0;
    function addLand(card, key, qty) {
        const take = Math.max(0, Math.floor(Number(qty) || 0));
        if (take <= 0) return 0;
        const existing = landWrappers.find(item => item.nameKey === key);
        if (existing) {
            existing.card.quantity += take;
        } else {
            const landCard = { ...card, quantity: take, deckRole: 'land', virtual: card.virtual === true, isCommander: false };
            landWrappers.push({ card: landCard, nameKey: key });
        }
        landTotal += take;
        return take;
    }

    const nonbasicLands = entries.filter(entry =>
        entry.profile.isLand &&
        !mtgDeckIsBasicLand(entry.card) &&
        baseAllowed(entry)
    );
    const scoredLands = nonbasicLands
        .map(entry => ({ entry, score: mtgDeckLandScore(entry) }))
        .filter(item => item.score > 0)
        .sort((a, b) => b.score - a.score || a.entry.nameKey.localeCompare(b.entry.nameKey));
    const basicReserve = Math.max(2, palette.length || 1);
    const premiumLimit = Math.max(0, format.lands - Math.min(format.lands, basicReserve));
    for (const item of scoredLands) {
        if (landTotal >= premiumLimit) break;
        const avail = Math.min(item.entry.quantity, format.maxCopies);
        const take = Math.min(avail, premiumLimit - landTotal);
        if (take > 0) addLand(item.entry.card, item.entry.nameKey, take);
    }

    const pips = { W: 0, U: 0, B: 0, R: 0, G: 0 };
    for (const wrapper of deckCards) {
        if (wrapper.card.virtual) continue;
        const qty = Math.max(1, Number(wrapper.card.quantity) || 1);
        const cardPips = mtgDeckColoredPips(wrapper.card);
        for (const color of Object.keys(pips)) pips[color] += (cardPips[color] || 0) * qty;
    }
    const basicSlots = Math.max(0, format.lands - landTotal);
    const paletteColors = palette.length ? palette.slice() : ['C'];
    const totalPips = paletteColors.reduce((sum, color) => sum + (pips[color] || 0), 0);
    const rawAlloc = paletteColors.map(color => ({
        color,
        exact: basicSlots * (totalPips > 0 ? (pips[color] || 0) / totalPips : 1 / paletteColors.length)
    }));
    const alloc = {};
    let allocated = 0;
    for (const item of rawAlloc) {
        alloc[item.color] = Math.floor(item.exact);
        allocated += alloc[item.color];
    }
    let remainingAlloc = basicSlots - allocated;
    const fractionalOrder = rawAlloc.slice().sort((a, b) =>
        (b.exact - Math.floor(b.exact)) - (a.exact - Math.floor(a.exact)) ||
        paletteColors.indexOf(a.color) - paletteColors.indexOf(b.color)
    );
    for (let i = 0; i < fractionalOrder.length && remainingAlloc > 0; i++, remainingAlloc--) {
        alloc[fractionalOrder[i].color] += 1;
    }

    const ownedBasics = {};
    for (const entry of entries) {
        if (!mtgDeckIsBasicLand(entry.card)) continue;
        const color = mtgDeckBasicColorOf(entry.card);
        if (!color) continue;
        if (!ownedBasics[color]) ownedBasics[color] = { card: entry.card, quantity: 0, nameKey: entry.nameKey };
        ownedBasics[color].quantity += entry.quantity;
    }

    let virtualCount = 0;
    let landShortfall = 0;
    for (const color of paletteColors) {
        let need = alloc[color] || 0;
        if (need <= 0) continue;
        const owned = ownedBasics[color];
        if (owned && owned.quantity > 0) {
            const take = Math.min(need, owned.quantity);
            addLand(owned.card, owned.nameKey, take);
            need -= take;
        }
        if (need > 0) {
            if (settings.includeVirtualBasics) {
                const virtualCard = mtgDeckVirtualLand(color);
                addLand(virtualCard, `virtual:${color}`, need);
                virtualCount += need;
                need = 0;
            } else {
                landShortfall += need;
            }
        }
    }
    if (landShortfall > 0) {
        addWarning(`Chýba ${landShortfall} landov — v zbierke nie je dosť základných landov a virtuálne doplnenie je vypnuté.`);
    }
    if (virtualCount > 0) addWarning(mtgDeckVirtualLandsWarning(virtualCount));

    for (const wrapper of landWrappers) deckCards.push(wrapper);
    const mainCards = deckCards.map(wrapper => wrapper.card);
    const totalCards = mainCards.reduce((sum, card) => sum + Math.max(0, Number(card.quantity) || 1), 0);
    if (totalCards < format.deckSize && landShortfall === 0 && spellShortfall === 0) {
        addWarning(`Deck má ${totalCards} z ${format.deckSize} kariet (chýba ${format.deckSize - totalCards}).`);
    }

    const sideboardCards = [];
    if (settings.includeSideboard) {
        const sideTarget = format.sideboardSize;
        const candidates = [];
        for (const entry of spellPool) {
            const used = selectedQty.get(entry.nameKey) || 0;
            const remaining = Math.min(entry.quantity, format.maxCopies) - used;
            if (remaining > 0) candidates.push({ entry, remaining });
        }
        let sideTotal = 0;
        while (sideTotal < sideTarget) {
            let best = null;
            for (const candidate of candidates) {
                if (candidate.remaining <= 0) continue;
                const score = mtgDeckSideboardScore(candidate.entry, ctx);
                if (!best || score > best.score) best = { candidate, score };
            }
            if (!best) break;
            const take = Math.min(best.candidate.remaining, sideTarget - sideTotal);
            if (take <= 0) break;
            sideboardCards.push({
                ...best.candidate.entry.card,
                quantity: take,
                deckRole: 'sideboard',
                isCommander: false,
                virtual: false
            });
            sideTotal += take;
            best.candidate.remaining -= take;
        }
        if (sideTotal < sideTarget) {
            addWarning(`Sideboard má iba ${sideTotal} z ${sideTarget} kariet (v zbierke nie je dosť ďalších vhodných kariet).`);
        }
    }

    const stats = summarizeMtgDeck(mainCards, sideboardCards, format.id, settings.exchangeRate);
    return {
        ok: true,
        cards: mainCards,
        sideboard: sideboardCards,
        warnings,
        format: format.id,
        archetype,
        colors: palette.slice(),
        stats,
        autoName: mtgDeckAutoName(palette, archetype, format.id),
        commander: commander ? commander.card.name : '',
        options: settings
    };
}

function collectMtgCardsByGroup(cards) {
    const order = ['Creatures', 'Planeswalkers', 'Instants & Sorceries', 'Artifacts & Enchantments', 'Other', 'Lands'];
    const labels = {
        Creatures: 'Creatures',
        Planeswalkers: 'Planeswalkers',
        'Instants & Sorceries': 'Instants & Sorceries',
        'Artifacts & Enchantments': 'Artifacts & Enchantments',
        Other: 'Other',
        Lands: 'Lands'
    };
    const map = new Map(order.map(group => [group, []]));
    for (const card of Array.isArray(cards) ? cards : []) {
        const group = mtgDeckGroupName(card);
        if (!map.has(group)) map.set(group, []);
        map.get(group).push(card);
    }
    const groups = order.concat(Array.from(map.keys()).filter(group => !order.includes(group)));
    return groups
        .map(group => {
            const list = (map.get(group) || []).slice().sort((a, b) =>
                mtgDeckManaValue(a) - mtgDeckManaValue(b) ||
                String(a.name || '').localeCompare(String(b.name || ''), 'sk')
            );
            return {
                key: group,
                label: labels[group] || group,
                cards: list,
                count: list.reduce((sum, card) => sum + Math.max(0, Number(card.quantity) || 1), 0)
            };
        })
        .filter(group => group.cards.length > 0);
}

// --- State normalization / persistence hooks ---
function normalizeDeckCardList(rawList) {
    if (!Array.isArray(rawList)) return [];
    return rawList
        .filter(card => card && card.id)
        .map(card => {
            const normalized = normalizeCard(card);
            if (normalized.virtual) {
                normalized.source = 'virtual';
                normalized.virtual = true;
                normalized.currentPrice = 0;
                normalized.price = 0;
                normalized.priceCurrency = 'EUR';
                normalized.priceSource = '';
            }
            normalized.deckRole = String(card.deckRole || normalized.deckRole || '');
            normalized.isCommander = card.isCommander === true;
            return normalized;
        });
}

function normalizeDecks(rawDecks, rawCurrentId) {
    const list = Array.isArray(rawDecks) ? rawDecks.map((raw, index) => {
        if (!raw || typeof raw !== 'object') return null;
        const format = raw.format === 'commander' ? 'commander' : 'casual';
        const colors = mtgDeckColorsNormalize(raw.colors);
        const archetype = ['aggro', 'midrange', 'control', 'ramp'].includes(raw.archetype) ? raw.archetype : 'midrange';
        const cards = normalizeDeckCardList(raw.cards);
        const sideboard = normalizeDeckCardList(raw.sideboard);
        const now = new Date().toISOString();
        return {
            id: String(raw.id || `deck_${Date.now()}_${index}`),
            name: String(raw.name || '').trim() || mtgDeckAutoName(colors, archetype, format),
            format,
            archetype,
            colors,
            cards,
            sideboard,
            warnings: Array.isArray(raw.warnings) ? raw.warnings.map(item => String(item || '')).filter(Boolean) : [],
            createdAt: String(raw.createdAt || now),
            updatedAt: String(raw.updatedAt || raw.createdAt || now),
            generatedBy: String(raw.generatedBy || 'deck-builder')
        };
    }).filter(Boolean) : [];
    let currentDeckId = String(rawCurrentId || '');
    if (!list.some(deck => deck.id === currentDeckId)) {
        currentDeckId = list.length > 0 ? list[0].id : '';
    }
    return { decks: list, currentDeckId };
}

// --- UI: library view switch / deck view ---
function updateCollectionViewTabs() {
    const isDecks = libraryView === 'decks';
    const collectionTab = document.getElementById('view-tab-collection');
    const decksTab = document.getElementById('view-tab-decks');
    if (collectionTab) {
        collectionTab.classList.toggle('active', !isDecks);
        collectionTab.setAttribute('aria-selected', !isDecks ? 'true' : 'false');
    }
    if (decksTab) {
        decksTab.classList.toggle('active', isDecks);
        decksTab.setAttribute('aria-selected', isDecks ? 'true' : 'false');
    }
}

function syncLibraryPickerLayout() {
    const isDecks = libraryView === 'decks';
    const collectionTab = document.getElementById('view-tab-collection');
    const decksTab = document.getElementById('view-tab-decks');
    if (collectionTab) {
        collectionTab.classList.toggle('active', !isDecks);
        collectionTab.setAttribute('aria-selected', !isDecks ? 'true' : 'false');
    }
    if (decksTab) {
        decksTab.classList.toggle('active', isDecks);
        decksTab.setAttribute('aria-selected', isDecks ? 'true' : 'false');
    }
    const binderList = document.getElementById('binder-picker-content');
    const deckList = document.getElementById('deck-picker-content');
    const binderCreate = document.getElementById('binder-create-btn');
    const deckCreate = document.getElementById('deck-create-btn');
    if (binderList) binderList.classList.toggle('hidden', isDecks);
    if (deckList) deckList.classList.toggle('hidden', !isDecks);
    if (binderCreate) binderCreate.classList.toggle('hidden', isDecks);
    if (deckCreate) deckCreate.classList.toggle('hidden', !isDecks);
    if (isDecks) {
        const shared = document.getElementById('shared-binder-picker');
        if (shared) shared.classList.add('hidden');
    }
    const title = document.getElementById('library-picker-title');
    if (title) title.innerText = isDecks ? 'Decky na hranie' : 'Balíky';
    const label = document.getElementById('picker-current-label');
    if (label) {
        if (isDecks) {
            const deck = (state.decks || []).find(item => item.id === state.currentDeckId);
            label.innerText = deck ? deck.name : 'Žiadny deck';
        } else {
            const binder = typeof getCurrentBinder === 'function' ? getCurrentBinder() : null;
            label.innerText = binder ? binder.name : '—';
        }
    }
}

function hideDeckViewPanels() {
    const panel = document.getElementById('deck-panel');
    if (panel) {
        panel.classList.add('hidden');
        panel.innerHTML = '';
    }
    updateCollectionViewTabs();
}

function setLibraryView(view) {
    const next = view === 'decks' ? 'decks' : 'collection';
    if (libraryView === next) {
        renderBinderSelector();
        renderBinder();
        return;
    }
    libraryView = next;
    reorderMode = false;
    if (typeof clearTileDelete === 'function') clearTileDelete();
    if (next === 'collection' && typeof clearBinderFilter === 'function') clearBinderFilter(false);
    updateCollectionViewTabs();
    renderBinderSelector();
    renderBinder();
    updateNav('nav-binder');
    try { window.scrollTo(0, 0); } catch (_) {}
}

function mtgDeckExchangeRate() {
    return typeof usdEurRate === 'number' && usdEurRate > 0 ? usdEurRate : 0.92;
}

function mtgDeckTotalValue(deck) {
    const rate = mtgDeckExchangeRate();
    return (deck && Array.isArray(deck.cards) ? deck.cards : []).reduce((sum, card) => {
        if (!card || card.virtual) return sum;
        const qty = Math.max(0, Number(card.quantity) || 1);
        return sum + mtgDeckPriceEur(card, rate) * qty;
    }, 0);
}

function updateDeckTotal() {
    const totalElement = document.getElementById('total-value');
    if (!totalElement) return;
    const deck = (state.decks || []).find(item => item.id === state.currentDeckId);
    totalElement.innerText = formatEur(deck ? mtgDeckTotalValue(deck) : 0);
}

function deckColorDotsHtml(colors) {
    const palette = {
        W: { bg: '#f1e6c8', fg: '#4a3b12' },
        U: { bg: '#2563eb', fg: '#ffffff' },
        B: { bg: '#0b0b0d', fg: '#ffffff' },
        R: { bg: '#dc2626', fg: '#ffffff' },
        G: { bg: '#16a34a', fg: '#ffffff' },
        C: { bg: '#cbd5e1', fg: '#111827' }
    };
    const list = Array.isArray(colors) ? colors : [];
    if (list.length === 0) {
        return '<span class="deck-color-dot" style="background:#cbd5e1;color:#111827" title="Bezfarebný">C</span>';
    }
    return list.map(color => {
        const info = palette[color] || palette.C;
        return `<span class="deck-color-dot" style="background:${info.bg};color:${info.fg}" title="${escapeHtml(MTG_DECK_COLOR_NAMES[color] || color)}">${escapeHtml(color)}</span>`;
    }).join('');
}

function deckCurveHtml(stats) {
    const curve = Array.isArray(stats && stats.curve) ? stats.curve : [0, 0, 0, 0, 0, 0, 0];
    const max = Math.max(1, ...curve);
    return `<div class="deck-curve">${curve.map((value, index) =>
        `<div class="deck-curve-col" title="Mana value ${index === 6 ? '6+' : index}: ${value}"><i style="height:${Math.max(4, Math.round(value / max * 100))}%"></i>${index === 6 ? '6+' : index}</div>`
    ).join('')}</div>`;
}

function deckRolesHtml(stats) {
    const roles = stats && stats.roles ? stats.roles : {};
    const order = ['creature', 'removal', 'wipe', 'counter', 'draw', 'ramp', 'finisher', 'commander'];
    const chips = order
        .filter(role => Number(roles[role]) > 0)
        .map(role => `<span class="deck-role-chip">${Number(roles[role])}× ${escapeHtml(deckRoleLabel(role))}</span>`);
    return chips.length ? `<div class="deck-roles">${chips.join('')}</div>` : '';
}

function deckSideboardRowsHtml(sideboard) {
    return (Array.isArray(sideboard) ? sideboard : []).map(card => {
        const qty = Math.max(1, Number(card.quantity) || 1);
        return `<div class="deck-sideboard-row"><b>${qty > 1 ? `${qty}× ` : ''}${escapeHtml(card.name || '')}</b><span>${escapeHtml(deckRoleLabel(card.deckRole || ''))}</span></div>`;
    }).join('');
}

function renderDeckPanelHtml(deck) {
    const format = MTG_DECK_FORMATS[deck.format] || MTG_DECK_FORMATS.casual;
    const stats = summarizeMtgDeck(deck.cards, deck.sideboard, deck.format, mtgDeckExchangeRate());
    const warnings = (Array.isArray(deck.warnings) ? deck.warnings : []).filter(item => !/virtuál/i.test(String(item)));
    const sideboardRows = deckSideboardRowsHtml(deck.sideboard);
    return `
        <div class="deck-toolbar">
            <button class="deck-picker-button" type="button" onclick="showDeckPicker()" title="Vybrať deck">
                <span>🃏 ${escapeHtml(deck.name || 'Deck')}</span>
                <span aria-hidden="true">▾</span>
            </button>
            <button class="btn-primary" type="button" onclick="openDeckBuilder()">+ Zostaviť deck</button>
            <button class="icon-btn" type="button" onclick="openDeckActions(${jsString(deck.id)})" title="Spravovať deck" aria-label="Spravovať deck">⋯</button>
        </div>
        <div class="deck-summary">
            <div class="deck-summary-head">
                <div>
                    <div class="deck-summary-name">${escapeHtml(deck.name || 'Deck')} ${deckColorDotsHtml(deck.colors)}</div>
                    <div class="deck-summary-sub">${escapeHtml(mtgDeckFormatLabel(deck.format))} · ${escapeHtml(mtgDeckArchetypeLabel(deck.archetype))} · ${escapeHtml(mtgDeckColorLabel(deck.colors))}${deck.generatedBy === 'deck-builder' ? ' · navrhnuté automatikou' : ''}</div>
                </div>
                <span class="deck-format-pill">${escapeHtml(format.label)}</span>
            </div>
            <div class="deck-stats">
                <div class="deck-stat"><b>${stats.count}/${format.deckSize}</b><span>kariet</span></div>
                <div class="deck-stat"><b>${stats.lands}</b><span>landov</span></div>
                <div class="deck-stat"><b>${stats.spells}</b><span>kúziel</span></div>
                <div class="deck-stat"><b>${formatEur(stats.value)}</b><span>hodnota</span></div>
            </div>
            ${deckCurveHtml(stats)}
            ${deckRolesHtml(stats)}
            ${stats.virtual > 0 ? `<div class="deck-warning">Virtuálne základné landy: ${stats.virtual} ks — označené fialovým odznakom „Virtuálna“ a nerátajú sa do hodnoty decku.</div>` : ''}
            ${warnings.map(warning => `<div class="deck-warning">${escapeHtml(warning)}</div>`).join('')}
            ${sideboardRows ? `<details class="deck-sideboard"><summary>Sideboard — ${stats.sideboardCount} kariet</summary><div class="deck-sideboard-list">${sideboardRows}</div></details>` : ''}
        </div>
    `;
}

function renderDeckView(preserveScroll = false) {
    updateCollectionViewTabs();
    const grid = document.getElementById('card-grid');
    const emptyState = document.getElementById('empty-state');
    const controls = document.getElementById('binder-controls');
    const filterPanel = document.getElementById('binder-filter-panel');
    const panel = document.getElementById('deck-panel');
    if (!grid || !panel) return;
    const scrollY = preserveScroll ? window.scrollY : null;
    const restoreScroll = () => {
        if (preserveScroll) requestAnimationFrame(() => window.scrollTo(0, scrollY));
    };
    if (controls) controls.classList.add('hidden');
    if (filterPanel) filterPanel.classList.add('hidden');
    if (emptyState) emptyState.classList.add('hidden');
    reorderMode = false;
    cardNodes = new Map();
    if (typeof clearTileDelete === 'function') clearTileDelete();
    if (!Array.isArray(state.decks)) state.decks = [];
    let deck = state.decks.find(item => item.id === state.currentDeckId);
    if (!deck && state.decks.length > 0) {
        deck = state.decks[0];
        state.currentDeckId = deck.id;
    }
    panel.classList.remove('hidden');
    if (!deck) {
        panel.innerHTML = `
            <div class="deck-empty">
                <h3>Zatiaľ žiadny deck</h3>
                <p>Zostav hrateľný MTG deck zo všetkých naskenovaných kariet v zbierke. Vyber formát, štýl a farby — zvyšok navrhne algoritmus.</p>
                <button class="btn-primary" type="button" onclick="openDeckBuilder()">✨ Zostaviť prvý deck</button>
            </div>
        `;
        grid.innerHTML = '';
        grid.classList.add('hidden');
        updateDeckTotal();
        restoreScroll();
        return;
    }
    panel.innerHTML = renderDeckPanelHtml(deck);
    grid.classList.remove('hidden');
    const cards = Array.isArray(deck.cards) ? deck.cards : [];
    grid.innerHTML = cards.map((card, index) => cardTileHtml(card, {
        reorder: false,
        index,
        total: cards.length
    })).join('');
    indexCardNodes();
    setupLazyCardImages();
    updateDeckTotal();
    restoreScroll();
}

// --- Deck picker / actions / rename ---
function renderDeckPicker() {
    const container = document.getElementById('deck-picker-content');
    if (!container) return;
    const decks = Array.isArray(state.decks) ? state.decks : [];
    if (decks.length === 0) {
        container.innerHTML = '<p class="modal-subtitle" style="grid-column:1/-1;text-align:center;padding:18px 8px;">Zatiaľ žiadne decky. Zostav prvý deck z MTG zbierky.</p>';
        if (typeof syncLibraryPickerLayout === 'function') syncLibraryPickerLayout();
        return;
    }
    container.innerHTML = decks.map(deck => {
        const stats = summarizeMtgDeck(deck.cards, deck.sideboard, deck.format, mtgDeckExchangeRate());
        const isCurrent = deck.id === state.currentDeckId;
        const imageCards = (deck.cards || [])
            .filter(card => card && card.imageUri)
            .slice()
            .sort((a, b) => Number(a.virtual === true) - Number(b.virtual === true))
            .slice(0, 3);
        const images = imageCards.map(card => thumbnailImageSource(card.imageUri));
        const stack = Array.from({ length: 3 }, (_, index) => {
            if (images.length === 0) return '<span class="stack-placeholder"></span>';
            return `<img src="${images[index % images.length]}" alt="" loading="lazy" onerror="this.onerror=null;this.src=FALLBACK_IMAGE">`;
        }).join('');
        return `
            <div class="binder-card deck-picker-card ${isCurrent ? 'active' : ''}"
                 onclick="selectDeck(${jsString(deck.id)})"
                 role="button" tabindex="0"
                 onkeydown="if(event.key==='Enter'||event.key===' '){event.preventDefault();selectDeck(${jsString(deck.id)});}">
                <div class="binder-card-top">
                    <div class="binder-card-name" title="${escapeHtml(deck.name || 'Deck')}">${escapeHtml(deck.name || 'Deck')}</div>
                    <button class="binder-edit-btn" onclick="event.stopPropagation();openRenameDeck(${jsString(deck.id)})" title="Premenovať deck" aria-label="Premenovať deck">✎</button>
                </div>
                <div class="binder-card-meta">
                    <span>${stats.count}/${stats.format.deckSize} kariet</span>
                    ${isCurrent ? '<span class="binder-current-badge">Aktuálny</span>' : ''}
                </div>
                <div class="deck-picker-tags">
                    <span class="deck-picker-tag">${escapeHtml(mtgDeckFormatLabel(deck.format))}</span>
                    <span class="deck-picker-tag">${escapeHtml(mtgDeckArchetypeLabel(deck.archetype))}</span>
                    <span class="deck-picker-colors">${deckColorDotsHtml(deck.colors)}</span>
                </div>
                <div class="binder-card-stack">${stack}</div>
                <div class="binder-card-total">${formatEur(stats.value)}</div>
            </div>
        `;
    }).join('');
    if (typeof syncLibraryPickerLayout === 'function') syncLibraryPickerLayout();
}

function showDeckPicker() {
    if (libraryView !== 'decks') {
        libraryView = 'decks';
        if (typeof renderBinderSelector === 'function') renderBinderSelector();
    }
    if (typeof showBinderPicker === 'function') {
        showBinderPicker();
        return;
    }
    renderDeckPicker();
    syncLibraryPickerLayout();
    const modal = document.getElementById('binder-modal');
    if (modal) modal.classList.add('active');
}

function closeDeckPicker(event) {
    if (typeof closeBinderPicker === 'function') closeBinderPicker(event);
}

function renderDeckPickerIfOpen() {
    const modal = document.getElementById('binder-modal');
    if (modal && modal.classList.contains('active')) renderDeckPicker();
}

function selectDeck(deckId) {
    const deck = (state.decks || []).find(item => item.id === deckId);
    if (!deck) return;
    state.currentDeckId = deck.id;
    libraryView = 'decks';
    closeDeckPicker();
    saveState();
    updateCollectionViewTabs();
    renderBinderSelector();
    renderBinder();
    updateNav('nav-binder');
}

let deckActionsId = '';
let deckNameEditingId = '';

function openDeckActions(deckId) {
    const deck = (state.decks || []).find(item => item.id === (deckId || state.currentDeckId));
    if (!deck) return;
    deckActionsId = deck.id;
    renderDeckActions();
    const modal = document.getElementById('deck-actions-modal');
    if (modal) modal.classList.add('active');
}

function closeDeckActions(event) {
    if (event && event.target !== event.currentTarget) return;
    const modal = document.getElementById('deck-actions-modal');
    if (modal) modal.classList.remove('active');
    deckActionsId = '';
}

function renderDeckActions() {
    const deck = (state.decks || []).find(item => item.id === deckActionsId);
    const container = document.getElementById('deck-actions-content');
    if (!deck || !container) return;
    const stats = summarizeMtgDeck(deck.cards, deck.sideboard, deck.format, mtgDeckExchangeRate());
    container.innerHTML = `
        <div class="binder-actions-summary">
            <div class="binder-actions-name-row">
                <div class="binder-actions-name">${escapeHtml(deck.name || 'Deck')}</div>
                <button class="binder-actions-edit" onclick="openRenameDeck(${jsString(deck.id)})" title="Premenovať deck" aria-label="Premenovať deck">✎</button>
            </div>
            <div class="binder-actions-meta">${stats.count}/${stats.format.deckSize} kariet · ${escapeHtml(mtgDeckFormatLabel(deck.format))} · ${escapeHtml(mtgDeckColorLabel(deck.colors))}</div>
        </div>
        <div class="settings-section">
            <div class="settings-section-title">Upraviť</div>
            <button class="action-row" onclick="openRenameDeckFromActions()">
                <span class="action-icon">✎</span>
                <span><strong>Premenovať deck</strong><small>Zmeň názov decku.</small></span>
            </button>
            <button class="action-row" onclick="duplicateDeckFromActions()">
                <span class="action-icon">⧉</span>
                <span><strong>Duplikovať deck</strong><small>Vytvorí kópiu, ktorú môžeš upraviť.</small></span>
            </button>
        </div>
        <div class="settings-section danger-section">
            <div class="settings-section-title">Nebezpečné akcie</div>
            <button class="action-row danger" onclick="deleteDeckFromActions()">
                <span class="action-icon">✕</span>
                <span><strong>Zmazať deck</strong><small>Odstráni deck; karty v zbierke zostanú.</small></span>
            </button>
        </div>
    `;
}

function openRenameDeckFromActions() {
    if (!deckActionsId) return;
    const deckId = deckActionsId;
    closeDeckActions();
    openRenameDeck(deckId);
}

function duplicateDeckFromActions() {
    const deck = (state.decks || []).find(item => item.id === deckActionsId);
    if (!deck) return;
    const now = new Date().toISOString();
    const copy = JSON.parse(JSON.stringify(deck));
    copy.id = 'deck_' + Date.now();
    copy.name = `${deck.name || 'Deck'} (kópia)`;
    copy.createdAt = now;
    copy.updatedAt = now;
    state.decks.push(copy);
    state.currentDeckId = copy.id;
    saveState();
    closeDeckActions();
    libraryView = 'decks';
    updateCollectionViewTabs();
    renderBinderSelector();
    renderBinder();
    updateNav('nav-binder');
}

function deleteDeckFromActions() {
    const deck = (state.decks || []).find(item => item.id === deckActionsId);
    if (!deck) return;
    const deckId = deck.id;
    const name = deck.name || 'Deck';
    askConfirm(`Zmazať deck „${name}“? Karty v zbierke zostanú.`, () => {
        deleteDeckById(deckId);
    });
}

function deleteDeckById(deckId) {
    state.decks = (state.decks || []).filter(item => item.id !== deckId);
    if (state.currentDeckId === deckId) {
        state.currentDeckId = state.decks.length ? state.decks[0].id : '';
    }
    closeDeckActions();
    saveState();
    renderBinderSelector();
    renderBinder();
}

function openRenameDeck(deckId) {
    const deck = (state.decks || []).find(item => item.id === deckId);
    if (!deck) return;
    deckNameEditingId = deck.id;
    const title = document.getElementById('deck-name-title');
    const hint = document.getElementById('deck-name-hint');
    const input = document.getElementById('deck-name-input');
    if (title) title.innerText = 'Premenovať deck';
    if (hint) hint.innerText = 'Zadaj nový názov decku.';
    if (input) input.value = deck.name || '';
    const picker = document.getElementById('binder-modal');
    if (picker) picker.classList.remove('active');
    const modal = document.getElementById('deck-name-modal');
    if (modal) modal.classList.add('active');
    setTimeout(() => {
        if (input) {
            input.focus();
            input.select();
        }
    }, 80);
}

function closeDeckNameModal(event) {
    if (event && event.target !== event.currentTarget) return;
    const modal = document.getElementById('deck-name-modal');
    if (modal) modal.classList.remove('active');
    deckNameEditingId = '';
}

function saveDeckName() {
    const deck = (state.decks || []).find(item => item.id === deckNameEditingId);
    if (!deck) {
        closeDeckNameModal();
        return;
    }
    const input = document.getElementById('deck-name-input');
    const name = input ? input.value.trim() : '';
    if (!name) {
        showErrorToast('Zadaj názov decku.');
        if (input) input.focus();
        return;
    }
    deck.name = name;
    deck.updatedAt = new Date().toISOString();
    deckNameEditingId = '';
    const modal = document.getElementById('deck-name-modal');
    if (modal) modal.classList.remove('active');
    saveState();
    renderBinderSelector();
    renderBinder();
    renderDeckPickerIfOpen();
}

// --- Deck card detail modal ---
function collectionCopiesByName(name) {
    const wanted = String(name || '').trim().toLowerCase();
    if (!wanted) return 0;
    let count = 0;
    for (const binder of state.binders || []) {
        for (const card of binder.cards || []) {
            if (!card || String(card.game || '').toLowerCase() !== 'mtg' || card.virtual) continue;
            if (String(card.name || '').trim().toLowerCase() === wanted) count += cardQuantity(card);
        }
    }
    return count;
}

function deckCardMaxQuantity(card) {
    if (!card) return 1;
    const deck = (state.decks || []).find(item => item.id === state.currentDeckId);
    const format = MTG_DECK_FORMATS[deck && deck.format] || MTG_DECK_FORMATS.casual;
    if (card.virtual || mtgDeckIsBasicLand(card)) return 99;
    if (format.id === 'commander') return 1;
    const owned = collectionCopiesByName(card.name);
    return Math.max(1, Math.min(format.maxCopies, owned || 1));
}

function showDeckCardDetails(cardId, preserveScroll = false, entryKey = '') {
    const deck = (state.decks || []).find(item => item.id === state.currentDeckId);
    if (!deck) return;
    const pool = [...(deck.cards || []), ...(deck.sideboard || [])];
    let card = entryKey ? pool.find(item => item.id === cardId && cardEntryKey(item) === entryKey) : null;
    if (!card) card = pool.find(item => item.id === cardId);
    if (!card) return;
    const cardKeyValue = cardEntryKey(card);
    const inSideboard = (deck.sideboard || []).some(item => cardEntryKey(item) === cardKeyValue);
    const modal = document.getElementById('card-modal');
    const modalContent = modal ? modal.querySelector('.modal-content') : null;
    const wasActive = modal ? modal.classList.contains('active') : false;
    const previousScroll = preserveScroll && wasActive && modalContent ? modalContent.scrollTop : 0;
    const qty = cardQuantity(card);
    const maxQty = deckCardMaxQuantity(card);
    const role = card.deckRole || (inSideboard ? 'sideboard' : '');
    if (!card.virtual && !isMtgCard(card) && state.settings.priceCharting &&
        (!Array.isArray(card.gradePrices) || card.gradePrices.length === 0 || !card.priceChartingFull)) {
        requestPriceCharting(card);
    }
    const qtyButtonStyle = 'width:28px;height:28px;border-radius:8px;border:1px solid rgba(255,255,255,0.2);background:rgba(255,255,255,0.08);color:inherit;font-size:16px;font-weight:800;line-height:1;cursor:pointer;';
    const content = document.getElementById('card-detail-content');
    if (!content) return;
    content.innerHTML = `
        ${cardVisualHtml(card)}
        <button type="button" class="btn-secondary card-rules-btn"
                onclick="openCardRules(${jsString(card.id)}, ${jsString(cardKeyValue)})"
                style="width:100%;margin:8px 0 4px;display:flex;align-items:center;justify-content:center;gap:8px;">
            Popis karty
        </button>
        <div class="detail-heading">
            <div class="detail-name" role="button" tabindex="0"
                 title="Kliknutím skopíruješ názov karty" style="cursor:pointer;"
                 onclick="copyCardName(this.textContent)">${escapeHtml(card.name || '')}</div>
            <div class="detail-set">${escapeHtml(card.set || '-')}</div>
        </div>
        <div class="detail-grid">
            <div class="detail-card"><span class="detail-card-label">Deck</span><span class="detail-card-value">${escapeHtml(inSideboard ? 'Sideboard' : (card.isCommander ? 'Commander' : 'Hlavný deck'))}</span></div>
            ${role ? `<div class="detail-card"><span class="detail-card-label">Rola</span><span class="detail-card-value">${escapeHtml(deckRoleLabel(role))}</span></div>` : ''}
            <div class="detail-card detail-card-quantity">
                <span class="detail-card-label">Počet kusov</span>
                <span class="detail-card-value" style="display:flex;align-items:center;gap:8px;">
                    <button type="button" aria-label="Znížiť počet" style="${qtyButtonStyle}" onclick="adjustDeckCardQuantity(${jsString(card.id)}, ${jsString(cardKeyValue)}, -1)">−</button>
                    <strong>${qty}×</strong>
                    <button type="button" aria-label="Zvýšiť počet" style="${qtyButtonStyle}" ${qty >= maxQty ? 'disabled' : ''} onclick="adjustDeckCardQuantity(${jsString(card.id)}, ${jsString(cardKeyValue)}, 1)">+</button>
                </span>
            </div>
            <div class="detail-card"><span class="detail-card-label">Edícia</span><span class="detail-card-value">${escapeHtml(card.set || '-')}</span></div>
            <div class="detail-card"><span class="detail-card-label">Rarita</span><span class="detail-card-value">${escapeHtml(card.rarity || '-')}</span></div>
            <div class="detail-card"><span class="detail-card-label">Číslo</span><span class="detail-card-value">${escapeHtml(card.number || '-')}</span></div>
            <div class="detail-card"><span class="detail-card-label">Cena</span><span class="detail-card-value price" id="detail-price">${formatCardPrice(card)}</span></div>
            <div class="detail-card"><span class="detail-card-label">Zdroj ceny</span><span class="detail-card-value">${escapeHtml(priceSourceLabel(card))}</span></div>
            ${card.virtual ? '<div class="detail-card" style="grid-column:1/-1;"><span class="detail-card-label">Stav</span><span class="detail-card-value" style="color:#c4b5fd;font-weight:800;">Virtuálna karta — fyzicky ju nevlastníš</span></div>' : ''}
        </div>
        ${card.virtual ? '' : `<div id="price-history-container">${renderPriceHistory(card)}</div>`}
        <button class="btn-danger" onclick="removeDeckCardEntry(${jsString(card.id)}, ${jsString(cardKeyValue)})">Odstrániť z decku</button>
    `;
    cardModalReturnTo = null;
    previewCardId = card.id;
    previewCardKey = cardKeyValue;
    if (preserveScroll && wasActive) {
        if (modalContent) modalContent.scrollTop = previousScroll;
        requestAnimationFrame(() => {
            if (modalContent) modalContent.scrollTop = previousScroll;
            attachHoloTilt();
        });
    } else if (typeof openCardModal === 'function') {
        openCardModal();
        requestAnimationFrame(attachHoloTilt);
    }
}

function adjustDeckCardQuantity(cardId, entryKey, delta) {
    const deck = (state.decks || []).find(item => item.id === state.currentDeckId);
    if (!deck) return;
    const pool = [...(deck.cards || []), ...(deck.sideboard || [])];
    const card = entryKey
        ? pool.find(item => item.id === cardId && cardEntryKey(item) === entryKey)
        : pool.find(item => item.id === cardId);
    if (!card) return;
    const next = cardQuantity(card) + Number(delta);
    if (next < 1) {
        removeDeckCardEntry(cardId, entryKey);
        return;
    }
    const max = deckCardMaxQuantity(card);
    if (next > max) return;
    card.quantity = next;
    deck.updatedAt = new Date().toISOString();
    saveState();
    renderBinder();
    showDeckCardDetails(cardId, true, entryKey);
}

function removeDeckCardEntry(cardId, entryKey = '') {
    const deck = (state.decks || []).find(item => item.id === state.currentDeckId);
    if (!deck) return;
    const matches = card => card && card.id === cardId && (!entryKey || cardEntryKey(card) === entryKey);
    deck.cards = (deck.cards || []).filter(card => !matches(card));
    deck.sideboard = (deck.sideboard || []).filter(card => !matches(card));
    deck.updatedAt = new Date().toISOString();
    saveState();
    if (typeof closeCardModal === 'function') closeCardModal();
    renderBinderSelector();
    renderBinder();
}

// --- Deck builder wizard / enrichment / result ---
const deckInfoWaiters = new Map();
let deckWizard = {
    format: 'casual',
    archetype: 'auto',
    colors: [],
    includeVirtualBasics: true,
    includeSideboard: true
};
let deckBuilderState = {
    view: 'wizard',
    result: null,
    options: null,
    error: '',
    loading: false,
    seed: 0,
    requestId: 0
};

function openDeckBuilder() {
    closeDeckPicker();
    closeDeckActions();
    deckWizard = {
        format: 'casual',
        archetype: 'auto',
        colors: [],
        includeVirtualBasics: true,
        includeSideboard: true
    };
    deckBuilderState = {
        view: 'wizard',
        result: null,
        options: null,
        error: '',
        loading: false,
        seed: 0,
        requestId: (deckBuilderState.requestId || 0) + 1
    };
    renderDeckBuilderWizard();
    const modal = document.getElementById('deck-builder-modal');
    if (modal) modal.classList.add('active');
}

function closeDeckBuilderModal(event) {
    if (event && event.target !== event.currentTarget) return;
    deckBuilderState.requestId = (deckBuilderState.requestId || 0) + 1;
    deckBuilderState.loading = false;
    const modal = document.getElementById('deck-builder-modal');
    if (modal) modal.classList.remove('active');
}

function renderDeckBuilderWizard() {
    const content = document.getElementById('deck-builder-content');
    if (!content) return;
    const title = document.getElementById('deck-builder-title');
    const subtitle = document.getElementById('deck-builder-subtitle');
    if (title) title.innerText = 'Zostaviť MTG deck';
    if (subtitle) subtitle.innerText = 'Z kariet vo všetkých balíkoch tvojej zbierky.';
    const colors = deckWizard.colors || [];
    const format = MTG_DECK_FORMATS[deckWizard.format] || MTG_DECK_FORMATS.casual;
    const limit = Number(state.settings.deckMaxCardPrice) || 0;
    content.innerHTML = `
        <div class="deck-builder-label">Formát</div>
        <div class="deck-choice-grid">
            ${Object.values(MTG_DECK_FORMATS).map(item => `
                <button type="button" class="deck-choice-card ${item.id === format.id ? 'active' : ''}" onclick="deckWizardSetFormat('${item.id}')">
                    <strong>${escapeHtml(item.label)}</strong>
                    <small>${escapeHtml(item.description)}</small>
                </button>
            `).join('')}
        </div>
        <div class="deck-builder-label">Štýl hry</div>
        <div class="deck-chip-row">
            ${['auto', 'aggro', 'midrange', 'control', 'ramp'].map(id => `
                <button type="button" class="deck-chip ${deckWizard.archetype === id ? 'active' : ''}" onclick="deckWizardSetArchetype('${id}')">${escapeHtml(MTG_DECK_ARCHETYPES[id])}</button>
            `).join('')}
        </div>
        <div class="deck-builder-label">Farby ${colors.length ? '' : '(auto)'}</div>
        <div class="deck-color-row">
            <button type="button" class="deck-chip ${colors.length === 0 ? 'active' : ''}" onclick="deckWizardClearColors()">Auto</button>
            ${['W', 'U', 'B', 'R', 'G'].map(color => {
                const active = colors.includes(color);
                return `
                    <button type="button" class="deck-color-choice color-${color} ${active ? 'active' : ''}" title="${escapeHtml(MTG_DECK_COLOR_NAMES[color])}" aria-label="${escapeHtml(MTG_DECK_COLOR_NAMES[color])}" aria-pressed="${active ? 'true' : 'false'}" onclick="deckWizardToggleColor('${color}')">
                        <span class="deck-color-key">${color}</span>
                    </button>
                `;
            }).join('')}
        </div>
        <div style="font-size:0.68rem;color:var(--text-muted);margin-top:5px;">${colors.length ? 'Deck bude len z týchto farieb (max. 3).' : 'Algoritmus vyberie najsilnejšiu kombináciu farieb z tvojej zbierky.'}</div>
        <label class="deck-toggle-row">
            <span>
                <strong>Doplniť virtuálne základné landy</strong>
                <small>Chýbajúce Plains / Island / Swamp / Mountain / Forest doplní ako virtuálne — viditeľne označené „Virtuálna“.</small>
            </span>
            <input class="deck-toggle-input" type="checkbox" ${deckWizard.includeVirtualBasics ? 'checked' : ''} onchange="deckWizardSetOption('includeVirtualBasics', this.checked)">
        </label>
        <label class="deck-toggle-row">
            <span>
                <strong>Pridať sideboard</strong>
                <small>Automaticky navrhne ${format.sideboardSize}-kartový sideboard z ďalších kariet v zbierke.</small>
            </span>
            <input class="deck-toggle-input" type="checkbox" ${deckWizard.includeSideboard ? 'checked' : ''} onchange="deckWizardSetOption('includeSideboard', this.checked)">
        </label>
        <label class="deck-toggle-row deck-price-row" for="deck-wizard-price-limit">
            <span>
                <strong>Limit ceny karty</strong>
                <small>Karty z tvojej zbierky drahšie ako limit sa pri navrhovaní vynechajú. Prázdne alebo 0 = bez limitu.</small>
            </span>
            <span class="setting-number-wrap">
                <span>€</span>
                <input id="deck-wizard-price-limit" type="number" class="setting-number" min="0" max="100000" step="0.5" placeholder="Bez limitu" value="${limit > 0 ? escapeHtml(String(limit)) : ''}" oninput="deckWizardSetPriceLimit(this.value)">
            </span>
        </label>
        ${deckBuilderState.error ? `<div class="deck-warning" style="margin-top:10px;">${escapeHtml(deckBuilderState.error)}</div>` : ''}
        <div class="deck-builder-actions">
            <button type="button" class="btn-primary" onclick="deckWizardBuild()">✨ Navrhnúť deck</button>
            <button type="button" onclick="closeDeckBuilderModal()">Zrušiť</button>
        </div>
    `;
}

function deckWizardSetFormat(format) {
    if (!MTG_DECK_FORMATS[format]) return;
    deckWizard.format = format;
    deckBuilderState.error = '';
    renderDeckBuilderWizard();
}

function deckWizardSetArchetype(archetype) {
    if (!Object.prototype.hasOwnProperty.call(MTG_DECK_ARCHETYPES, archetype)) return;
    deckWizard.archetype = archetype;
    deckBuilderState.error = '';
    renderDeckBuilderWizard();
}

function deckWizardClearColors() {
    deckWizard.colors = [];
    deckBuilderState.error = '';
    renderDeckBuilderWizard();
}

function deckWizardToggleColor(color) {
    const value = String(color || '').toUpperCase();
    if (!'WUBRG'.includes(value) || value.length !== 1) return;
    const colors = Array.isArray(deckWizard.colors) ? deckWizard.colors.slice() : [];
    const index = colors.indexOf(value);
    if (index >= 0) {
        colors.splice(index, 1);
    } else {
        if (colors.length >= 3) {
            deckBuilderState.error = 'Vybrať môžeš najviac 3 farby.';
            renderDeckBuilderWizard();
            return;
        }
        colors.push(value);
    }
    deckWizard.colors = mtgDeckColorsNormalize(colors);
    deckBuilderState.error = '';
    renderDeckBuilderWizard();
}

function deckWizardSetOption(key, checked) {
    if (key !== 'includeVirtualBasics' && key !== 'includeSideboard') return;
    deckWizard[key] = checked === true;
    deckBuilderState.error = '';
}

function deckWizardSetPriceLimit(value) {
    const raw = String(value ?? '').trim().replace(',', '.');
    const limit = raw === '' ? 0 : Number(raw);
    if (!Number.isFinite(limit) || limit < 0) return;
    state.settings.deckMaxCardPrice = limit;
    saveStateDebounced();
}

function renderDeckBuilderLoading(message) {
    const content = document.getElementById('deck-builder-content');
    if (!content) return;
    content.innerHTML = `<div class="deck-builder-loading"><strong>${escapeHtml(message || 'Pripravujem deck…')}</strong>Počítam farby, mana curve, roly a synergie z tvojej zbierky.</div>`;
}

function collectMtgCollectionPool() {
    const byName = new Map();
    for (const binder of state.binders || []) {
        for (const card of binder.cards || []) {
            if (!card || String(card.game || '').toLowerCase() !== 'mtg' || card.virtual) continue;
            const name = String(card.name || '').trim();
            if (!name) continue;
            const key = name.toLowerCase();
            const qty = cardQuantity(card);
            const existing = byName.get(key);
            if (existing) {
                existing.quantity += qty;
                if ((!existing.card.imageUri && card.imageUri) ||
                    (existing.card.manaValue == null && card.manaValue != null)) {
                    existing.card = card;
                }
            } else {
                byName.set(key, { card, quantity: qty });
            }
        }
    }
    return Array.from(byName.values());
}

function requestMtgDeckInfo(ids) {
    return new Promise(resolve => {
        if (!Array.isArray(ids) || ids.length === 0 || !window.flutterBridge ||
            typeof window.flutterBridge.postMessage !== 'function') {
            resolve({});
            return;
        }
        const requestId = 'deckinfo_' + Date.now() + '_' + Math.floor(Math.random() * 100000);
        let done = false;
        const finish = info => {
            if (done) return;
            done = true;
            clearTimeout(timer);
            deckInfoWaiters.delete(requestId);
            resolve(info && typeof info === 'object' ? info : {});
        };
        const timer = setTimeout(() => finish({}), 15000);
        deckInfoWaiters.set(requestId, finish);
        try {
            window.flutterBridge.postMessage('mtgDeckInfo:' + JSON.stringify({ requestId, ids }));
        } catch (_) {
            finish({});
        }
    });
}

function handleMtgDeckInfo(requestId, info) {
    const waiter = deckInfoWaiters.get(String(requestId || ''));
    if (waiter) waiter(info || {});
}

function applyMtgDeckInfo(info) {
    if (!info || typeof info !== 'object') return 0;
    let changed = 0;
    const fields = ['manaValue', 'legalities', 'oracleId', 'typeLine', 'oracleText', 'manaCost', 'colors', 'colorIdentity', 'keywords', 'power', 'toughness', 'layout'];
    for (const binder of state.binders || []) {
        for (const card of binder.cards || []) {
            if (!card || String(card.game || '').toLowerCase() !== 'mtg' || card.virtual) continue;
            const data = info[card.id];
            if (!data || typeof data !== 'object') continue;
            let cardChanged = false;
            for (const field of fields) {
                const value = data[field];
                if (value === undefined || value === null || value === '') continue;
                if (field === 'legalities' && typeof value !== 'object') continue;
                card[field] = value;
                cardChanged = true;
            }
            if (cardChanged) changed += 1;
        }
    }
    return changed;
}

async function ensureMtgDeckInfo() {
    if (!window.flutterBridge || typeof window.flutterBridge.postMessage !== 'function') return;
    const ids = [];
    const seen = new Set();
    for (const binder of state.binders || []) {
        for (const card of binder.cards || []) {
            if (!card || String(card.game || '').toLowerCase() !== 'mtg' || card.virtual) continue;
            if (!card.id || seen.has(card.id)) continue;
            const needsInfo = card.manaValue === undefined || card.manaValue === null ||
                !card.legalities || typeof card.legalities !== 'object' ||
                !card.oracleId;
            if (needsInfo) {
                seen.add(card.id);
                ids.push(card.id);
            }
        }
    }
    if (ids.length === 0) return;
    const info = await requestMtgDeckInfo(ids);
    if (applyMtgDeckInfo(info) > 0) saveStateDebounced();
}

async function deckWizardBuild(anotherVariant = false) {
    if (deckBuilderState.loading) return;
    const requestId = (deckBuilderState.requestId || 0) + 1;
    deckBuilderState.requestId = requestId;
    deckBuilderState.loading = true;
    deckBuilderState.error = '';
    if (!anotherVariant) {
        deckBuilderState.seed = 0;
        deckBuilderState.result = null;
    }
    deckBuilderState.seed = (deckBuilderState.seed || 0) + 1;
    renderDeckBuilderLoading(anotherVariant ? 'Počítam iný variant…' : 'Pripravujem deck…');
    try {
        const pool = collectMtgCollectionPool();
        if (!pool.length) {
            if (deckBuilderState.requestId !== requestId) return;
            deckBuilderState.loading = false;
            deckBuilderState.error = 'V zbierke nie sú žiadne MTG karty. Naskenuj alebo pridaj MTG karty do balíkov.';
            renderDeckBuilderWizard();
            return;
        }
        await ensureMtgDeckInfo();
        if (deckBuilderState.requestId !== requestId) return;
        const freshPool = collectMtgCollectionPool();
        const options = {
            format: deckWizard.format,
            archetype: deckWizard.archetype,
            colors: deckWizard.colors.slice(),
            includeVirtualBasics: deckWizard.includeVirtualBasics,
            includeSideboard: deckWizard.includeSideboard,
            maxCardPriceEur: Number(state.settings.deckMaxCardPrice) || 0,
            exchangeRate: mtgDeckExchangeRate(),
            seed: deckBuilderState.seed
        };
        const result = generateMtgDeck(freshPool, options);
        if (deckBuilderState.requestId !== requestId) return;
        deckBuilderState.loading = false;
        if (!result.ok) {
            deckBuilderState.error = result.error || 'Deck sa nepodarilo zostaviť.';
            deckBuilderState.view = 'wizard';
            renderDeckBuilderWizard();
            return;
        }
        deckBuilderState.result = result;
        deckBuilderState.options = options;
        deckBuilderState.view = 'result';
        renderDeckBuilderResult();
    } catch (error) {
        if (deckBuilderState.requestId !== requestId) return;
        deckBuilderState.loading = false;
        deckBuilderState.error = 'Deck sa nepodarilo zostaviť: ' + (error && error.message ? error.message : String(error));
        renderDeckBuilderWizard();
    }
}

function deckWizardAnotherVariant() {
    deckWizardBuild(true);
}

function deckWizardBackToOptions() {
    deckBuilderState.result = null;
    deckBuilderState.error = '';
    deckBuilderState.view = 'wizard';
    renderDeckBuilderWizard();
}

function renderDeckBuilderResult() {
    const result = deckBuilderState.result;
    const content = document.getElementById('deck-builder-content');
    if (!result || !content) return;
    const title = document.getElementById('deck-builder-title');
    const subtitle = document.getElementById('deck-builder-subtitle');
    if (title) title.innerText = 'Navrhnutý deck';
    if (subtitle) subtitle.innerText = `${mtgDeckFormatLabel(result.format)} · ${mtgDeckArchetypeLabel(result.archetype)} · ${mtgDeckColorLabel(result.colors)}`;
    const stats = summarizeMtgDeck(result.cards, result.sideboard, result.format, mtgDeckExchangeRate());
    const groups = collectMtgCardsByGroup(result.cards);
    const groupsHtml = groups.map(group => `
        <div class="deck-result-group">${escapeHtml(group.label)} — ${group.count}</div>
        <div class="deck-result-list">
            ${group.cards.map(card => {
                const qty = Math.max(1, Number(card.quantity) || 1);
                return `<div class="deck-result-row">
                    <span>${qty > 1 ? `${qty}× ` : ''}${escapeHtml(card.name || '')}${card.virtual ? ' <span class="badge-virtual">Virtuálna</span>' : ''}${card.isCommander ? ' <span class="badge-commander">Commander</span>' : ''}</span>
                    <span>${escapeHtml(card.deckRole ? deckRoleLabel(card.deckRole) : '')}</span>
                </div>`;
            }).join('')}
        </div>
    `).join('');
    const sideboardRows = (result.sideboard || []).map(card => {
        const qty = Math.max(1, Number(card.quantity) || 1);
        return `<div class="deck-result-row"><span>${qty > 1 ? `${qty}× ` : ''}${escapeHtml(card.name || '')}</span><span>${escapeHtml(deckRoleLabel(card.deckRole || 'sideboard'))}</span></div>`;
    }).join('');
    content.innerHTML = `
        <input id="deck-builder-name-input" class="text-input deck-result-name-input" type="text" maxlength="50" value="${escapeHtml(result.autoName || 'Nový deck')}" aria-label="Názov decku">
        <div class="deck-result-summary">
            <div class="deck-summary-head">
                <div>
                    <div class="deck-summary-name">${escapeHtml(result.autoName || 'Nový deck')} ${deckColorDotsHtml(result.colors)}</div>
                    <div class="deck-summary-sub">${escapeHtml(mtgDeckFormatLabel(result.format))} · ${escapeHtml(mtgDeckArchetypeLabel(result.archetype))}</div>
                </div>
                <span class="deck-format-pill">${escapeHtml((MTG_DECK_FORMATS[result.format] || MTG_DECK_FORMATS.casual).label)}</span>
            </div>
            <div class="deck-stats">
                <div class="deck-stat"><b>${stats.count}/${stats.format.deckSize}</b><span>kariet</span></div>
                <div class="deck-stat"><b>${stats.lands}</b><span>landov</span></div>
                <div class="deck-stat"><b>${stats.spells}</b><span>kúziel</span></div>
                <div class="deck-stat"><b>${formatEur(stats.value)}</b><span>hodnota</span></div>
            </div>
            ${deckCurveHtml(stats)}
            ${deckRolesHtml(stats)}
            ${(result.warnings || []).map(warning => `<div class="deck-warning">${escapeHtml(warning)}</div>`).join('')}
            ${groupsHtml}
            ${sideboardRows ? `<details class="deck-sideboard" open><summary>Sideboard — ${stats.sideboardCount} kariet</summary><div class="deck-result-list">${sideboardRows}</div></details>` : ''}
        </div>
        <div class="deck-builder-actions">
            <button type="button" class="btn-primary" onclick="saveGeneratedDeck()">Uložiť deck</button>
            <button type="button" onclick="deckWizardAnotherVariant()">Iný variant</button>
            <button type="button" onclick="deckWizardBackToOptions()">Späť</button>
        </div>
    `;
}

function saveGeneratedDeck() {
    const result = deckBuilderState.result;
    if (!result) return;
    const input = document.getElementById('deck-builder-name-input');
    const name = String(input && input.value || '').trim() || result.autoName || 'Nový deck';
    const now = new Date().toISOString();
    const deck = {
        id: 'deck_' + Date.now(),
        name,
        format: result.format,
        archetype: result.archetype,
        colors: result.colors,
        cards: result.cards,
        sideboard: result.sideboard || [],
        warnings: result.warnings || [],
        createdAt: now,
        updatedAt: now,
        generatedBy: 'deck-builder'
    };
    if (!Array.isArray(state.decks)) state.decks = [];
    state.decks.push(deck);
    state.currentDeckId = deck.id;
    libraryView = 'decks';
    saveState();
    closeDeckBuilderModal();
    updateCollectionViewTabs();
    renderBinderSelector();
    renderBinder();
    updateNav('nav-binder');
    try { window.scrollTo(0, 0); } catch (_) {}
}
