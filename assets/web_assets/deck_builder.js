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
    return POKEMON_DECK_ROLE_LABELS[key] || MTG_DECK_ROLE_LABELS[key] || String(role || '');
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

// --- Pokémon Deck Builder (pure logic) ---
const POKEMON_DECK_FORMAT = {
    id: 'casual',
    label: 'Pokémon Casual 60',
    description: '60-kartový deck pre hru s kamošmi. Max. 4 kópie karty (základné energie bez limitu), aspoň 1 Základný Pokémon.',
    deckSize: 60,
    maxCopies: 4,
    sideboardSize: 0
};

const POKEMON_DECK_STYLES = {
    auto: { id: 'auto', label: 'Auto', description: 'Vyberie štýl podľa tvojej zbierky.' },
    fast: { id: 'fast', label: 'Rýchly', description: 'Rýchle základné Pokémoni s lacnými útokmi, veľa vyhľadávania a dobierania.' },
    evolution: { id: 'evolution', label: 'Evolučný', description: 'Stavia ucelené evolučné línie od Základného Pokémona až po Stage 2.' },
    control: { id: 'control', label: 'Control', description: 'Vytiahnutie súperových Pokémonov, narušenie ruky a energie, obrana.' },
    type: { id: 'type', label: 'Typ', description: 'Mono-typový deck postavený okolo jedného energetického typu.' }
};

const POKEMON_TYPES = ['Grass', 'Fire', 'Water', 'Lightning', 'Psychic', 'Fighting', 'Darkness', 'Metal', 'Fairy', 'Dragon', 'Colorless'];
const POKEMON_ENERGY_TYPES = ['Grass', 'Fire', 'Water', 'Lightning', 'Psychic', 'Fighting', 'Darkness', 'Metal', 'Fairy'];
const POKEMON_TYPE_LABELS = {
    Grass: 'Travná', Fire: 'Ohnivá', Water: 'Vodná', Lightning: 'Elektrická', Psychic: 'Psychická',
    Fighting: 'Bojová', Darkness: 'Temná', Metal: 'Kovová', Fairy: 'Vílí', Dragon: 'Dračia', Colorless: 'Bezfarebná'
};
const POKEMON_TYPE_ADJECTIVES = {
    Grass: 'Travný', Fire: 'Ohnivý', Water: 'Vodný', Lightning: 'Elektrický', Psychic: 'Psychický',
    Fighting: 'Bojový', Darkness: 'Temný', Metal: 'Kovový', Fairy: 'Vílí', Dragon: 'Dračí', Colorless: 'Bezfarebný'
};
const POKEMON_TYPE_COLORS = {
    Grass: { bg: '#3fa34d', fg: '#ffffff' },
    Fire: { bg: '#ef4444', fg: '#ffffff' },
    Water: { bg: '#3b82f6', fg: '#ffffff' },
    Lightning: { bg: '#eab308', fg: '#1f1600' },
    Psychic: { bg: '#a855f7', fg: '#ffffff' },
    Fighting: { bg: '#c2410c', fg: '#ffffff' },
    Darkness: { bg: '#1f2937', fg: '#ffffff' },
    Metal: { bg: '#94a3b8', fg: '#0f172a' },
    Fairy: { bg: '#ec4899', fg: '#ffffff' },
    Dragon: { bg: '#b8860b', fg: '#ffffff' },
    Colorless: { bg: '#cbd5e1', fg: '#0f172a' }
};
const POKEMON_BASIC_ENERGY = {
    Grass: { name: 'Travná energia', slug: 'grass', glyph: 'G' },
    Fire: { name: 'Ohnivá energia', slug: 'fire', glyph: 'R' },
    Water: { name: 'Vodná energia', slug: 'water', glyph: 'W' },
    Lightning: { name: 'Elektrická energia', slug: 'lightning', glyph: 'L' },
    Psychic: { name: 'Psychická energia', slug: 'psychic', glyph: 'P' },
    Fighting: { name: 'Bojová energia', slug: 'fighting', glyph: 'F' },
    Darkness: { name: 'Temná energia', slug: 'darkness', glyph: 'D' },
    Metal: { name: 'Kovová energia', slug: 'metal', glyph: 'M' },
    Fairy: { name: 'Vílí energia', slug: 'fairy', glyph: 'Y' }
};
const POKEMON_DECK_ROLE_LABELS = {
    p_attacker: 'Útočník',
    p_engine: 'Engine',
    p_evolution: 'Evolúcia',
    p_support: 'Podpora',
    p_draw: 'Dobratie',
    p_search: 'Hľadanie',
    p_gust: 'Vytiahnutie',
    p_disruption: 'Narušenie',
    p_recovery: 'Obnova',
    p_switch: 'Prepnutie',
    p_energy_accel: 'Zrýchlenie energie',
    p_heal: 'Liečenie',
    p_damage: 'Poškodenie',
    p_tool: 'Nástroj',
    p_stadium: 'Štadión',
    p_supporter: 'Supporter',
    p_item: 'Item',
    p_trainer: 'Tréner',
    basic_energy: 'Základná energia',
    special_energy: 'Špeciálna energia'
};

function pokemonNormalizeText(value) {
    return String(value || '')
        .normalize('NFD')
        .replace(/[\u0300-\u036f]/g, '')
        .toLowerCase()
        .replace(/[’']/g, '')
        .replace(/[^\p{L}\p{N}]+/gu, ' ')
        .trim();
}

function pokemonTypeKey(value) {
    const raw = String(value || '').trim().toLowerCase();
    if (!raw) return '';
    const found = POKEMON_TYPES.find(type => type.toLowerCase() === raw);
    if (found) return found;
    if (raw.includes('grass') || raw.includes('trav')) return 'Grass';
    if (raw.includes('fire') || raw.includes('ohn')) return 'Fire';
    if (raw.includes('water') || raw.includes('vod')) return 'Water';
    if (raw.includes('lightning') || raw.includes('elekt')) return 'Lightning';
    if (raw.includes('psychic') || raw.includes('psych')) return 'Psychic';
    if (raw.includes('fighting') || raw.includes('boj')) return 'Fighting';
    if (raw.includes('dark')) return 'Darkness';
    if (raw.includes('metal') || raw.includes('kov')) return 'Metal';
    if (raw.includes('fairy') || raw.includes('vil')) return 'Fairy';
    if (raw.includes('dragon') || raw.includes('drac')) return 'Dragon';
    if (raw.includes('colorless') || raw.includes('colourless') || raw.includes('bezfar')) return 'Colorless';
    return raw.charAt(0).toUpperCase() + raw.slice(1);
}

function pokemonCardRules(card) {
    return card && card.pokemonRules && typeof card.pokemonRules === 'object' ? card.pokemonRules : {};
}

function pokemonCardCategory(card) {
    const pr = pokemonCardRules(card);
    const raw = String(pr.category || card.cardType || card.supertype || '').toLowerCase();
    if (raw.includes('trainer')) return 'trainer';
    if (raw.includes('energy')) return 'energy';
    if (raw.includes('pok')) return 'pokemon';
    if (pr.trainerType) return 'trainer';
    if (pr.energyType) return 'energy';
    if (Array.isArray(pr.attacks) || Array.isArray(pr.abilities) || pr.hp) return 'pokemon';
    return '';
}

function pokemonBasicEnergyType(card) {
    if (!card || pokemonCardCategory(card) !== 'energy') return '';
    const pr = pokemonCardRules(card);
    const energyKind = String(pr.energyType || '').toLowerCase();
    const isBasic = energyKind.includes('basic') ||
        (!energyKind && /basic/.test(String(card.name || '').toLowerCase()));
    if (!isBasic) return '';
    const typeList = Array.isArray(pr.types) ? pr.types : [];
    for (const rawType of typeList) {
        const key = pokemonTypeKey(rawType);
        if (POKEMON_ENERGY_TYPES.includes(key)) return key;
    }
    const haystack = [card.name, pr.effect, card.effect, ...(Array.isArray(pr.rules) ? pr.rules : [])]
        .map(value => String(value || '').toLowerCase()).join(' ');
    for (const type of POKEMON_ENERGY_TYPES) {
        const tokens = [type.toLowerCase()];
        const label = (POKEMON_TYPE_LABELS[type] || '').toLowerCase();
        if (label) tokens.push(label);
        if (tokens.some(token => haystack.includes(token))) return type;
    }
    return '';
}

function pokemonParseNumber(value) {
    const match = String(value ?? '').replace(/,/g, '.').match(/\d+(?:\.\d+)?/);
    return match ? Number(match[0]) : 0;
}

function pokemonCardProfile(card) {
    const pr = pokemonCardRules(card);
    const category = pokemonCardCategory(card);
    const stageRaw = String(pr.stage || '').toLowerCase();
    const evolveFrom = String(pr.evolveFrom || pr.evolvesFrom || card.evolveFrom || '').trim();
    const isStage2 = /stage\s*2|stage2|vmax|vstar|v-?union|mega|break/.test(stageRaw);
    const isStage1 = /stage\s*1|stage1/.test(stageRaw) || (!!evolveFrom && !isStage2 && !/stage\s*2/.test(stageRaw) && !/vmax|vstar/.test(stageRaw));
    const isBasic = category === 'pokemon' && (stageRaw.includes('basic') || (!stageRaw && !evolveFrom) || (!isStage1 && !isStage2 && !evolveFrom && !stageRaw));
    const trainerTypeRaw = String(pr.trainerType || '').toLowerCase();
    const trainerType = trainerTypeRaw.includes('supporter') ? 'supporter'
        : trainerTypeRaw.includes('stadium') ? 'stadium'
        : trainerTypeRaw.includes('tool') ? 'tool'
        : trainerTypeRaw.includes('item') ? 'item'
        : trainerTypeRaw;
    const basicEnergyType = category === 'energy' ? pokemonBasicEnergyType(card) : '';
    const types = [];
    for (const rawType of Array.isArray(pr.types) ? pr.types : []) {
        const key = pokemonTypeKey(rawType);
        if (key && !types.includes(key)) types.push(key);
    }
    const attacks = [];
    for (const rawAttack of Array.isArray(pr.attacks) ? pr.attacks : []) {
        if (!rawAttack || typeof rawAttack !== 'object') continue;
        const cost = (Array.isArray(rawAttack.cost) ? rawAttack.cost : [])
            .map(entry => pokemonTypeKey(entry))
            .filter(Boolean);
        const damage = pokemonParseNumber(rawAttack.damage);
        const effect = String(rawAttack.effect || rawAttack.text || '').trim();
        const name = String(rawAttack.name || '').trim();
        attacks.push({
            name,
            cost,
            costTotal: cost.length,
            coloredCost: cost.filter(type => type !== 'Colorless'),
            damage,
            effect,
            text: `${name} ${effect}`.trim()
        });
        for (const type of cost) {
            if (type !== 'Colorless' && POKEMON_TYPES.includes(type) && !types.includes(type)) types.push(type);
        }
    }
    const abilities = [];
    for (const rawAbility of Array.isArray(pr.abilities) ? pr.abilities : []) {
        if (!rawAbility || typeof rawAbility !== 'object') continue;
        abilities.push({
            name: String(rawAbility.name || '').trim(),
            text: String(rawAbility.effect || rawAbility.text || '').trim()
        });
    }
    const attackText = attacks.map(attack => `${attack.name} ${attack.effect}`).join(' ');
    const abilityText = abilities.map(ability => `${ability.name} ${ability.text}`).join(' ');
    const rulesText = [...(Array.isArray(pr.rules) ? pr.rules : []), pr.effect || '', card.effect || ''].join(' ');
    const text = `${attackText} ${abilityText} ${rulesText}`.toLowerCase();
    const maxDamage = attacks.reduce((best, attack) => Math.max(best, attack.damage), 0);
    const hasDamage = attacks.some(attack => attack.damage > 0 || /damage/i.test(attack.effect));
    const minAttackCost = attacks.length ? attacks.reduce((best, attack) => Math.min(best, attack.costTotal), 99) : 0;
    const hasAttackEffect = attacks.some(attack => attack.effect.trim().length > 0);
    const hp = pokemonParseNumber(pr.hp);
    const retreat = pokemonParseNumber(pr.retreat);
    const tags = {};
    if (category === 'trainer') {
        if (/\bdraw\b[^.]{0,40}\bcard/.test(text) || /\bdraw (a|two|three|four|five|\d+) cards?\b/.test(text)) tags.draw = 1;
        if (/search your deck/.test(text) || /search (your|the) deck/.test(text) || /look at the top \d+ cards of your deck/.test(text)) tags.search = 1;
        if (/\bevolv/.test(text) || /rare candy/.test(text)) tags.evolution = 1;
        if (/(switch|choose)[^.]{0,45}opponent'?s? benched/.test(text) || /opponent'?s? benched[^.]{0,30}(switch|active)/.test(text) || /switch (1 of )?your opponent'?s? benched/.test(text)) tags.gust = 1;
        if (/switch your active/.test(text) || /switch (1 of )?your [^.]{0,20}benched/.test(text)) tags.switch = 1;
        if (/(shuffle (their|your opponent'?s?|one of your opponent'?s?) hand|opponent[^.]{0,45}(discard|shuffle[^.]{0,18}hand|can'?t play|can'?t attack)|discard (a card|an energy) from your opponent)/.test(text)) tags.disruption = 1;
        if (/from your discard pile/.test(text) || /put[^.]{0,30}discard pile[^.]{0,20}(deck|hand)/.test(text)) tags.recovery = 1;
        if (/attach[^.]{0,35}energy/.test(text)) tags.energy_accel = 1;
        if (/heal[^.]{0,20}damage/.test(text)) tags.heal = 1;
        if (/(put|place) \d+ damage counters?/.test(text)) tags.damage = 1;
    }
    let primaryRole = '';
    if (category === 'pokemon') {
        if (maxDamage >= 30 || hasDamage) primaryRole = 'p_attacker';
        else if (abilities.length || hasAttackEffect) primaryRole = 'p_engine';
        else if (isStage1 || isStage2) primaryRole = 'p_evolution';
        else primaryRole = 'p_support';
    } else if (category === 'trainer') {
        if (tags.gust) primaryRole = 'p_gust';
        else if (tags.disruption) primaryRole = 'p_disruption';
        else if (tags.search) primaryRole = 'p_search';
        else if (tags.draw) primaryRole = 'p_draw';
        else if (tags.recovery) primaryRole = 'p_recovery';
        else if (tags.energy_accel) primaryRole = 'p_energy_accel';
        else if (tags.switch) primaryRole = 'p_switch';
        else if (tags.evolution) primaryRole = 'p_evolution';
        else if (tags.heal) primaryRole = 'p_heal';
        else if (tags.damage) primaryRole = 'p_damage';
        else if (trainerType === 'tool') primaryRole = 'p_tool';
        else if (trainerType === 'stadium') primaryRole = 'p_stadium';
        else if (trainerType === 'supporter') primaryRole = 'p_supporter';
        else if (trainerType === 'item') primaryRole = 'p_item';
        else primaryRole = 'p_trainer';
    } else if (category === 'energy') {
        primaryRole = basicEnergyType ? 'basic_energy' : 'special_energy';
    }
    return {
        category,
        isPokemon: category === 'pokemon',
        isTrainer: category === 'trainer',
        isEnergy: category === 'energy',
        isBasicEnergy: !!basicEnergyType,
        basicEnergyType,
        isSpecialEnergy: category === 'energy' && !basicEnergyType,
        energyKind: String(pr.energyType || '').toLowerCase(),
        isBasic: category === 'pokemon' && isBasic,
        isStage1: category === 'pokemon' && isStage1,
        isStage2: category === 'pokemon' && isStage2,
        isEvolution: category === 'pokemon' && (isStage1 || isStage2),
        evolveFrom,
        stage: String(pr.stage || ''),
        types,
        type: types.find(type => type !== 'Colorless') || types[0] || '',
        attacks,
        abilities,
        hp,
        retreat,
        maxDamage,
        minAttackCost,
        hasDamage,
        hasAttackEffect,
        text,
        trainerType,
        isSupporter: trainerType === 'supporter',
        isItem: trainerType === 'item',
        isStadium: trainerType === 'stadium',
        isTool: trainerType === 'tool',
        tags,
        primaryRole
    };
}

function pokemonIdentityKeys(card, profile) {
    const keys = [];
    const id = String(card && card.id || '').trim().toLowerCase();
    if (id) keys.push('id:' + id);
    const name = pokemonNormalizeText(card && card.name);
    if (name) keys.push('name:' + name);
    const basicType = profile && profile.basicEnergyType;
    if (basicType) keys.push('energy:' + basicType);
    return keys;
}

function pokemonPriceEur(card, exchangeRate = 0.92) {
    return mtgDeckPriceEur(card, exchangeRate);
}

function pokemonAggregatePool(pool, settings) {
    const items = [];
    let excludedByPrice = 0;
    for (const raw of Array.isArray(pool) ? pool : []) {
        const card = raw && raw.card ? raw.card : raw;
        if (!card || String(card.game || 'pokemon').toLowerCase() !== 'pokemon' || card.virtual) continue;
        const name = String(card.name || '').trim();
        if (!name) continue;
        const qtySource = raw && raw.card ? raw.quantity : (card.quantity != null ? card.quantity : 1);
        const qty = Math.max(0, Math.floor(Number(qtySource) || 0));
        if (qty <= 0) continue;
        const price = pokemonPriceEur(card, settings.exchangeRate);
        if (settings.maxCardPriceEur > 0 && price > settings.maxCardPriceEur) {
            excludedByPrice += qty;
            continue;
        }
        const profile = pokemonCardProfile(card);
        if (!profile.category) continue;
        items.push({ card, quantity: qty, price, profile, keys: pokemonIdentityKeys(card, profile) });
    }

    // Union cards that are copies of the same card: same TCGdex id across
    // languages, or the same normalised name across printings/sets. Basic
    // energies are grouped by energy type and are not subject to the 4-copy cap.
    const parent = items.map((_, index) => index);
    const find = index => {
        let root = index;
        while (parent[root] !== root) root = parent[root];
        while (parent[index] !== index) {
            const next = parent[index];
            parent[index] = root;
            index = next;
        }
        return root;
    };
    const union = (a, b) => {
        const ra = find(a);
        const rb = find(b);
        if (ra !== rb) parent[rb] = ra;
    };
    const firstByKey = new Map();
    items.forEach((item, index) => {
        for (const key of item.keys) {
            if (firstByKey.has(key)) union(firstByKey.get(key), index);
            else firstByKey.set(key, index);
        }
    });
    const buckets = new Map();
    items.forEach((item, index) => {
        const root = find(index);
        if (!buckets.has(root)) buckets.set(root, []);
        buckets.get(root).push(item);
    });

    const groups = [];
    for (const bucket of buckets.values()) {
        const basicTypes = bucket.map(item => item.profile.basicEnergyType).filter(Boolean);
        const isBasicEnergy = bucket.every(item => item.profile.isBasicEnergy) && basicTypes.length > 0;
        const scoreOf = item => (item.profile.category ? 3 : 0)
            + (item.card.pokemonRules ? 2 : 0)
            + (item.card.detailsLoaded ? 1 : 0)
            + (item.card.imageUri ? 1 : 0)
            - Math.min(item.price, 10) * 0.01;
        const rep = bucket.slice().sort((a, b) => {
            const diff = scoreOf(b) - scoreOf(a);
            if (Math.abs(diff) > 0.001) return diff;
            return String(a.card.name || '').localeCompare(String(b.card.name || ''), 'sk');
        })[0];
        const profile = rep.profile;
        const names = new Set();
        const evolveNames = new Set();
        for (const item of bucket) {
            const normalized = pokemonNormalizeText(item.card.name);
            if (normalized) names.add(normalized);
            const evolveNorm = pokemonNormalizeText(item.profile.evolveFrom);
            if (evolveNorm) evolveNames.add(evolveNorm);
        }
        const sources = bucket.slice()
            .sort((a, b) => (Number(a.price) - Number(b.price)) ||
                (String(a.card.language || 'en').localeCompare(String(b.card.language || 'en'))) ||
                String(a.card.name || '').localeCompare(String(b.card.name || ''), 'sk'))
            .map(item => ({
                card: item.card,
                available: item.quantity,
                price: item.price
            }));
        const totalOwned = bucket.reduce((sum, item) => sum + item.quantity, 0);
        const maxQuantity = isBasicEnergy
            ? totalOwned
            : Math.min(POKEMON_DECK_FORMAT.maxCopies, totalOwned);
        const id = String(rep.card.id || '').trim().toLowerCase();
        groups.push({
            key: isBasicEnergy ? 'energy:' + basicTypes[0] : (id ? 'id:' + id : 'name:' + (Array.from(names)[0] || '')),
            id,
            name: String(rep.card.name || ''),
            nameKey: pokemonNormalizeText(rep.card.name),
            names,
            evolveNames,
            category: profile.category,
            profile,
            repCard: rep.card,
            price: sources.length ? sources[0].price : 0,
            sources,
            quantity: maxQuantity,
            maxQuantity,
            isBasicEnergy,
            basicEnergyType: isBasicEnergy ? basicTypes[0] : '',
            parent: null,
            chain: null,
            chainOk: false
        });
    }

    // Resolve evolution chains through `evolveFrom` (localised names match
    // the names of the parent group in the same language).
    const byName = new Map();
    for (const group of groups) {
        for (const name of group.names) {
            if (!byName.has(name)) byName.set(name, []);
            byName.get(name).push(group);
        }
    }
    const resolveParent = group => {
        for (const name of group.evolveNames) {
            const candidates = (byName.get(name) || []).filter(candidate => candidate !== group && candidate.category === 'pokemon');
            if (candidates.length > 0) return candidates[0];
        }
        return null;
    };
    for (const group of groups) {
        if (group.category !== 'pokemon') continue;
        if (group.evolveNames.size > 0) group.parent = resolveParent(group);
        const chain = [group];
        const seen = new Set([group.key]);
        let current = group;
        while (current.parent && !seen.has(current.parent.key) && chain.length < 5) {
            current = current.parent;
            seen.add(current.key);
            chain.unshift(current);
        }
        const root = chain[0];
        let ok = true;
        if (group.profile.isEvolution) {
            if (!group.parent || !root.profile.isBasic) ok = false;
        }
        group.chain = chain;
        group.chainOk = ok && root.profile.isBasic;
    }
    return { groups, excludedByPrice };
}

function pokemonEnergyImage(type) {
    const colors = POKEMON_TYPE_COLORS[type] || POKEMON_TYPE_COLORS.Grass;
    const glyph = (POKEMON_BASIC_ENERGY[type] || { glyph: 'E' }).glyph;
    const label = POKEMON_TYPE_LABELS[type] || type;
    const svg = '<svg xmlns="http://www.w3.org/2000/svg" width="300" height="420" viewBox="0 0 300 420">' +
        `<defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="${colors.bg}"/><stop offset="1" stop-color="#0b1020"/></linearGradient></defs>` +
        '<rect width="300" height="420" rx="20" fill="url(#g)"/>' +
        '<rect x="14" y="14" width="272" height="392" rx="14" fill="none" stroke="rgba(255,255,255,0.38)" stroke-width="3"/>' +
        `<circle cx="150" cy="178" r="68" fill="rgba(0,0,0,0.28)" stroke="${colors.fg}" stroke-opacity="0.6" stroke-width="4"/>` +
        `<text x="150" y="206" text-anchor="middle" font-family="Arial, Helvetica, sans-serif" font-size="84" font-weight="900" fill="${colors.fg}">${glyph}</text>` +
        `<text x="150" y="304" text-anchor="middle" font-family="Arial, Helvetica, sans-serif" font-size="26" font-weight="900" fill="${colors.fg}">${label}</text>` +
        `<text x="150" y="342" text-anchor="middle" font-family="Arial, Helvetica, sans-serif" font-size="19" font-weight="700" fill="${colors.fg}" fill-opacity="0.86">Základná energia</text>` +
        '</svg>';
    return 'data:image/svg+xml;charset=UTF-8,' + encodeURIComponent(svg);
}

function pokemonVirtualEnergyCard(type) {
    const energy = POKEMON_BASIC_ENERGY[type] || POKEMON_BASIC_ENERGY.Grass;
    return {
        id: 'virtual-energy-' + energy.slug,
        name: energy.name,
        game: 'pokemon',
        set: 'Základná energia',
        setId: 'energy',
        number: '',
        rarity: 'Common',
        finish: 'normal',
        finishes: ['normal'],
        foil: false,
        language: 'sk',
        imageUri: pokemonEnergyImage(type),
        currentPrice: 0,
        price: 0,
        priceCurrency: 'EUR',
        priceSource: '',
        source: 'virtual',
        variants: [],
        variantId: '',
        variantLabel: '',
        quantity: 1,
        virtual: true,
        deckRole: 'basic_energy',
        detailsLoaded: true,
        pokemonRules: {
            category: 'Energy',
            energyType: 'Basic',
            types: [type],
            rulesLoaded: true,
            rules: []
        }
    };
}

function pokemonTypeLabel(type) {
    const key = pokemonTypeKey(type);
    return POKEMON_TYPE_LABELS[key] || key || '';
}

function pokemonTypeColors(type) {
    return POKEMON_TYPE_COLORS[pokemonTypeKey(type)] || { bg: '#64748b', fg: '#ffffff' };
}

function pokemonTypeDotHtml(type, extraClass = '') {
    const key = pokemonTypeKey(type);
    if (!key) return '';
    const colors = pokemonTypeColors(key);
    const short = (POKEMON_BASIC_ENERGY[key] || {}).glyph || (key === 'Dragon' ? 'DR' : key === 'Colorless' ? 'C' : key.charAt(0));
    return `<span class="pokemon-type-dot ${extraClass}" style="background:${colors.bg};color:${colors.fg}" title="${escapeHtml(pokemonTypeLabel(key))}">${escapeHtml(short)}</span>`;
}

function pokemonTypeDotsHtml(types, extraClass = '') {
    const list = Array.isArray(types) ? types : [];
    return list.map(type => pokemonTypeDotHtml(type, extraClass)).join('');
}

function pokemonStyleLabel(style) {
    const key = String(style || '').trim().toLowerCase();
    return (POKEMON_DECK_STYLES[key] || POKEMON_DECK_STYLES.auto).label;
}

function pokemonDeckAutoName(types, style) {
    const list = (Array.isArray(types) ? types : []).map(pokemonTypeKey).filter(type => type && type !== 'Colorless');
    const primary = list[0] || 'Colorless';
    const adj = POKEMON_TYPE_ADJECTIVES[primary] || primary;
    const suffix = { fast: 'rýchly', evolution: 'evolučný', control: 'control', type: 'mono-typ', auto: 'vyvážený' }[style] || 'deck';
    return `${adj} ${suffix} deck`;
}

function summarizePokemonDeck(cards, exchangeRate = 0.92) {
    const types = {};
    const roles = {};
    const trainerTypes = {};
    let count = 0;
    let pokemon = 0;
    let trainers = 0;
    let energy = 0;
    let basicEnergy = 0;
    let specialEnergy = 0;
    let virtualCount = 0;
    let owned = 0;
    let value = 0;
    let basicPokemon = 0;
    for (const card of Array.isArray(cards) ? cards : []) {
        if (!card) continue;
        const qty = Math.max(0, Number(card.quantity) || 1);
        const profile = pokemonCardProfile(card);
        count += qty;
        if (card.virtual) virtualCount += qty;
        else owned += qty;
        value += pokemonPriceEur(card, exchangeRate) * qty;
        const role = String(card.deckRole || profile.primaryRole || '').toLowerCase();
        if (role) roles[role] = (roles[role] || 0) + qty;
        if (profile.category === 'pokemon') {
            pokemon += qty;
            if (profile.isBasic) basicPokemon += qty;
            for (const type of profile.types) types[type] = (types[type] || 0) + qty;
            if (profile.types.length === 0) types.Colorless = (types.Colorless || 0) + qty;
        } else if (profile.category === 'trainer') {
            trainers += qty;
            const kind = profile.trainerType || 'other';
            trainerTypes[kind] = (trainerTypes[kind] || 0) + qty;
        } else if (profile.category === 'energy') {
            energy += qty;
            if (profile.isBasicEnergy) basicEnergy += qty;
            else specialEnergy += qty;
        }
    }
    const typeList = Object.keys(types).filter(type => types[type] > 0)
        .sort((a, b) => types[b] - types[a] || POKEMON_TYPES.indexOf(a) - POKEMON_TYPES.indexOf(b));
    return {
        format: { ...POKEMON_DECK_FORMAT },
        count,
        pokemon,
        trainers,
        energy,
        basicEnergy,
        specialEnergy,
        basicPokemon,
        virtual: virtualCount,
        owned,
        value,
        types,
        typeList,
        roles,
        trainerTypes,
        sideboardCount: 0,
        shortfall: Math.max(0, POKEMON_DECK_FORMAT.deckSize - count)
    };
}

function generatePokemonDeck(pool, options = {}) {
    const requestedStyle = Object.prototype.hasOwnProperty.call(POKEMON_DECK_STYLES, options.style) ? options.style : 'auto';
    const seed = Number.isFinite(Number(options.seed)) ? Number(options.seed) : 1;
    const settings = {
        style: requestedStyle,
        type: pokemonTypeKey(options.type),
        includeVirtualBasics: options.includeVirtualBasics !== false,
        maxCardPriceEur: Number(options.maxCardPriceEur) > 0 ? Number(options.maxCardPriceEur) : 0,
        exchangeRate: Number(options.exchangeRate) > 0 ? Number(options.exchangeRate) : 0.92,
        seed
    };
    const warnings = [];
    const addWarning = text => {
        if (text && !warnings.includes(text)) warnings.push(text);
    };
    const limitLabel = mtgDeckFormatMoney(settings.maxCardPriceEur);
    const aggregated = pokemonAggregatePool(pool, settings);
    const groups = aggregated.groups;
    if (aggregated.excludedByPrice > 0) {
        addWarning(`Kvôli limitu ceny karty (${limitLabel}) sa vynechalo ${aggregated.excludedByPrice} kópií.`);
    }
    if (!groups.length) {
        return { ok: false, game: 'pokemon', error: 'V zbierke nie sú žiadne Pokémon karty (alebo ich vyradil limit ceny).', warnings, options: settings };
    }

    const pokemonGroups = groups.filter(group => group.category === 'pokemon');
    const basicGroups = pokemonGroups.filter(group => group.chainOk && group.profile.isBasic);
    if (!basicGroups.length) {
        return { ok: false, game: 'pokemon', error: 'Na Pokémon deck potrebuješ aspoň jedného Základného Pokémona v zbierke (s načítanými pravidlami karty).', warnings, options: settings };
    }
    const eligiblePokemon = pokemonGroups.filter(group => group.chainOk);
    const trainerGroups = groups.filter(group => group.category === 'trainer');

    const typeScores = {};
    for (const group of eligiblePokemon) {
        const types = group.profile.types.filter(type => type !== 'Colorless');
        const weight = Math.min(group.maxQuantity, 4) + Math.min(2, group.profile.maxDamage / 100) + (group.profile.isBasic ? 0.8 : 0.4);
        for (const type of types) typeScores[type] = (typeScores[type] || 0) + weight;
    }
    let topType = Object.keys(typeScores).sort((a, b) => typeScores[b] - typeScores[a] || POKEMON_TYPES.indexOf(a) - POKEMON_TYPES.indexOf(b))[0] || '';
    if (settings.type && POKEMON_TYPES.includes(settings.type)) topType = settings.type;

    // Resolve "Auto" to one of the four concrete styles using the collection.
    let style = requestedStyle;
    if (style === 'auto') {
        const evolutionLines = eligiblePokemon.filter(group => group.profile.isStage2 || group.profile.isStage1).length;
        const fastBasics = eligiblePokemon.filter(group => group.profile.isBasic && group.profile.minAttackCost > 0 && group.profile.minAttackCost <= 2 && group.profile.maxDamage >= 20).length;
        const controlTrainers = trainerGroups.filter(group => group.profile.tags.gust || group.profile.tags.disruption).length;
        if (evolutionLines >= 2 && eligiblePokemon.length >= 5) style = 'evolution';
        else if (controlTrainers >= 2 && trainerGroups.length >= 6) style = 'control';
        else if (fastBasics >= 3) style = 'fast';
        else style = 'type';
    }
    const budgets = {
        fast: { pokemon: 14, trainers: 34 },
        evolution: { pokemon: 20, trainers: 32 },
        control: { pokemon: 12, trainers: 40 },
        type: { pokemon: 15, trainers: 36 }
    };
    const budget = budgets[style] || budgets.fast;

    let palette = [];
    if (settings.type || style === 'type') {
        palette = topType ? [topType] : [];
    } else {
        palette = Object.keys(typeScores)
            .filter(type => !topType || type === topType || typeScores[type] >= (typeScores[topType] || 0) * 0.45)
            .sort((a, b) => (typeScores[b] - typeScores[a]) || POKEMON_TYPES.indexOf(a) - POKEMON_TYPES.indexOf(b))
            .slice(0, 2);
        if (topType && !palette.includes(topType)) palette.unshift(topType);
    }
    if (!palette.length && topType) palette = [topType];
    const primaryType = palette[0] || topType || '';

    const selected = new Map();
    const rolesByGroup = new Map();
    let pokemonUsed = 0;
    let trainerUsed = 0;
    const selectedQty = group => selected.get(group.key) || 0;
    const groupAvailable = group => Math.max(0, group.maxQuantity - selectedQty(group));
    function addCopies(group, count, role) {
        const take = Math.min(Math.max(0, Math.floor(count)), groupAvailable(group));
        if (take <= 0) return 0;
        selected.set(group.key, selectedQty(group) + take);
        if (role) rolesByGroup.set(group.key, role);
        return take;
    }

    const typeAllowedForPokemon = group => {
        if (!settings.type && style !== 'type') return true;
        if (!primaryType) return true;
        const types = group.profile.types;
        return types.length === 0 || types.includes(primaryType) || types.every(type => type === 'Colorless');
    };

    const pokemonCandidates = eligiblePokemon.filter(typeAllowedForPokemon);
    if (!pokemonCandidates.some(group => group.profile.isBasic)) {
        return {
            ok: false,
            game: 'pokemon',
            error: primaryType
                ? `V zbierke nie je Základný Pokémon typu ${pokemonTypeLabel(primaryType)} pre tento deck.`
                : 'V zbierke nie sú vhodné Pokémoni pre tento deck.',
            warnings,
            options: settings
        };
    }

    function pokemonScore(group, ctx) {
        const profile = group.profile;
        const rarity = String(group.repCard.rarity || '').toLowerCase();
        let score = /secret|special illustration|hyper|rainbow/.test(rarity) ? 3.4
            : /ultra|illustration|gold|shiny/.test(rarity) ? 2.8
            : /double rare|ex\b|v\b|vmax|vstar/.test(rarity) ? 2.5
            : /rare/.test(rarity) ? 2.0
            : /uncommon/.test(rarity) ? 1.3 : 0.8;
        score += Math.min(5, profile.hp / 60);
        score += Math.min(7.5, profile.maxDamage / 45);
        if (profile.minAttackCost > 0) {
            score -= Math.max(0, profile.minAttackCost - 1) * (ctx.style === 'fast' ? 1.5 : 0.85);
            if (ctx.style === 'fast' && profile.minAttackCost <= 1) score += 1.6;
        }
        if (profile.isBasic) {
            score += ctx.style === 'fast' ? 5.5 : ctx.style === 'evolution' ? 1.4 : ctx.style === 'control' ? 2.4 : 2.6;
        } else if (profile.isStage1) {
            score += ctx.style === 'evolution' ? 3.2 : 0.7;
            if (ctx.style === 'fast') score -= 1.2;
        } else if (profile.isStage2) {
            score += ctx.style === 'evolution' ? 5.8 : 1.1;
            if (ctx.style === 'fast') score -= 2.2;
        }
        if (profile.abilities.length) score += ctx.style === 'control' ? 2.3 : 1.3;
        if (profile.hasAttackEffect) score += 0.5;
        if (/\b(poison|burn|paralyz|asleep|confus|discard|shuffle|switch|search|draw)\b/.test(profile.text)) score += ctx.style === 'control' ? 1.4 : 0.7;
        if (ctx.style === 'control' && profile.hp >= 120) score += 2.0;
        if (ctx.style === 'control' && profile.isBasic && profile.hp >= 100) score += 1.2;
        if (ctx.style === 'fast' && profile.retreat >= 2) score -= 0.6;
        const coloredTypes = profile.types.filter(type => type !== 'Colorless');
        if (ctx.primaryType && coloredTypes.includes(ctx.primaryType)) {
            score += ctx.style === 'type' ? 4.2 : 2.0;
        } else if (coloredTypes.some(type => ctx.palette.includes(type))) {
            score += 1.0;
        } else if (coloredTypes.length && ctx.style === 'type') {
            score -= 99;
        }
        score += mtgDeckJitter(group.name, ctx.seed) * 0.8;
        return score;
    }

    function planEvolutionAdd(group, ctx) {
        // Required earlier stages: 2 copies for evolution decks, at least 1
        // copy otherwise so every deck with Stage 1/Stage 2 stays legal.
        const chain = Array.isArray(group.chain) ? group.chain : [group];
        const prereqs = [];
        let total = 1;
        for (let index = 0; index < chain.length - 1; index++) {
            const stage = chain[index];
            const desired = ctx.style === 'evolution' ? Math.min(2, stage.maxQuantity) : 1;
            const missing = Math.max(0, desired - selectedQty(stage));
            if (missing > groupAvailable(stage)) return { ok: false, total: 999, prereqs: [] };
            if (missing > 0) {
                prereqs.push({ group: stage, count: missing });
                total += missing;
            }
        }
        if (groupAvailable(group) <= 0) return { ok: false, total: 999, prereqs: [] };
        return { ok: true, total, prereqs };
    }

    // 1) Pokémon: greedily fill the Pokémon budget, always bringing needed
    // pre-evolutions along and guaranteeing at least one Basic Pokémon.
    const pokemonCtx = { style, primaryType, palette: palette.slice(), seed };
    let guard = 0;
    while (pokemonUsed < budget.pokemon && guard++ < 120) {
        let best = null;
        for (const group of pokemonCandidates) {
            if (groupAvailable(group) <= 0) continue;
            const plan = planEvolutionAdd(group, pokemonCtx);
            if (!plan.ok || pokemonUsed + plan.total > budget.pokemon) continue;
            let score = pokemonScore(group, pokemonCtx);
            const already = selectedQty(group);
            if (already > 0) score -= 0.35 * already;
            if (!best || score > best.score) best = { group, score, plan };
        }
        if (!best) break;
        for (const prereq of best.plan.prereqs) {
            const added = addCopies(prereq.group, prereq.count, prereq.group.profile.primaryRole);
            pokemonUsed += added;
        }
        const added = addCopies(best.group, 1, best.group.profile.primaryRole);
        if (!added) break;
        pokemonUsed += added;
    }
    if (!Array.from(selected.keys()).some(key => {
        const group = groups.find(item => item.key === key);
        return group && group.profile.isBasic;
    })) {
        const fallback = pokemonCandidates.filter(group => group.profile.isBasic && groupAvailable(group) > 0)
            .sort((a, b) => pokemonScore(b, pokemonCtx) - pokemonScore(a, pokemonCtx))[0];
        if (fallback) pokemonUsed += addCopies(fallback, 1, fallback.profile.primaryRole);
    }

    // 2) Trainers: fill the Trainer budget with the best style-suited cards,
    // up to 4 copies of the same card name across all languages/printings.
    const trainerCtx = { style, primaryType, palette: palette.slice(), seed };
    const styleWeights = {
        fast: { draw: 2.8, search: 3.0, evolution: 0.7, gust: 2.0, switch: 1.5, disruption: 0.7, recovery: 1.0, energy_accel: 1.3, heal: 0.5, damage: 0.4 },
        evolution: { draw: 2.5, search: 3.3, evolution: 3.9, gust: 1.5, switch: 1.1, disruption: 0.8, recovery: 1.4, energy_accel: 1.4, heal: 0.3, damage: 0.3 },
        control: { draw: 2.3, search: 2.1, evolution: 0.5, gust: 3.6, switch: 1.3, disruption: 3.6, recovery: 1.7, energy_accel: 1.0, heal: 0.8, damage: 1.3 },
        type: { draw: 2.6, search: 2.8, evolution: 1.2, gust: 2.0, switch: 1.3, disruption: 1.2, recovery: 1.2, energy_accel: 1.5, heal: 0.6, damage: 0.4 }
    }[style] || {};
    function trainerScore(group) {
        const profile = group.profile;
        let score = 0.25;
        for (const [tag, weight] of Object.entries(styleWeights)) {
            if (profile.tags[tag]) score += weight * profile.tags[tag];
        }
        if (profile.isSupporter) score += style === 'control' ? 1.0 : 0.45;
        if (profile.isItem) score += 0.65;
        if (profile.isTool) score += 0.35;
        if (profile.isStadium) score += style === 'control' ? 0.9 : 0.15;
        const rarity = String(group.repCard.rarity || '').toLowerCase();
        if (/rare|ultra|special/.test(rarity)) score += 0.3;
        score += mtgDeckJitter(group.name, trainerCtx.seed) * 0.45;
        const already = selectedQty(group);
        if (already > 0) score += 0.22;
        return score;
    }
    guard = 0;
    while (trainerUsed < budget.trainers && guard++ < 120) {
        let best = null;
        for (const group of trainerGroups) {
            if (groupAvailable(group) <= 0) continue;
            const score = trainerScore(group);
            if (!best || score > best.score) best = { group, score };
        }
        if (!best) break;
        const added = addCopies(best.group, 1, best.group.profile.primaryRole);
        if (!added) break;
        trainerUsed += added;
    }

    // 3) Energy: compute required energy types from attack costs of the
    // chosen Pokémon; use owned basic energy first, then virtual basics.
    const pips = {};
    for (const [key, qty] of selected.entries()) {
        const group = groups.find(item => item.key === key);
        if (!group || group.category !== 'pokemon') continue;
        for (const attack of group.profile.attacks) {
            for (const type of attack.coloredCost) {
                if (POKEMON_ENERGY_TYPES.includes(type)) pips[type] = (pips[type] || 0) + qty;
            }
        }
    }
    if (Object.keys(pips).length === 0) {
        for (const [key, qty] of selected.entries()) {
            const group = groups.find(item => item.key === key);
            if (!group || group.category !== 'pokemon') continue;
            for (const type of group.profile.types) {
                if (POKEMON_ENERGY_TYPES.includes(type)) pips[type] = (pips[type] || 0) + qty;
            }
        }
    }
    let energyTypes = Object.keys(pips).sort((a, b) => pips[b] - pips[a] || POKEMON_ENERGY_TYPES.indexOf(a) - POKEMON_ENERGY_TYPES.indexOf(b));
    if (settings.type || style === 'type') {
        if (primaryType && POKEMON_ENERGY_TYPES.includes(primaryType)) energyTypes = [primaryType];
    } else {
        energyTypes = energyTypes.slice(0, 2);
    }
    if (!energyTypes.length) {
        const fallback = (primaryType && POKEMON_ENERGY_TYPES.includes(primaryType)) ? primaryType
            : POKEMON_ENERGY_TYPES.find(type => palette.includes(type)) || 'Grass';
        energyTypes = [fallback];
    }
    const energySlots = Math.max(0, POKEMON_DECK_FORMAT.deckSize - pokemonUsed - trainerUsed);
    const energyTotalPips = energyTypes.reduce((sum, type) => sum + (pips[type] || 0), 0);
    const energyAlloc = {};
    let energyAllocated = 0;
    for (const type of energyTypes) {
        const exact = energySlots * (energyTotalPips > 0 ? (pips[type] || 0) / energyTotalPips : 1 / energyTypes.length);
        energyAlloc[type] = Math.floor(exact);
        energyAllocated += energyAlloc[type];
    }
    // Guarantee at least 1 energy of each chosen type while slots allow.
    for (const type of energyTypes) {
        if (energyAlloc[type] === 0 && energySlots >= energyTypes.length) {
            energyAlloc[type] = 1;
            energyAllocated += 1;
        }
    }
    let leftover = Math.max(0, energySlots - energyAllocated);
    const fracOrder = energyTypes.slice().sort((a, b) => {
        const exactOf = type => energySlots * (energyTotalPips > 0 ? (pips[type] || 0) / energyTotalPips : 1 / energyTypes.length);
        const fa = exactOf(a) - Math.floor(exactOf(a));
        const fb = exactOf(b) - Math.floor(exactOf(b));
        return fb - fa || POKEMON_ENERGY_TYPES.indexOf(a) - POKEMON_ENERGY_TYPES.indexOf(b);
    });
    let fracIndex = 0;
    while (leftover > 0) {
        energyAlloc[fracOrder[fracIndex % fracOrder.length]] += 1;
        fracIndex += 1;
        leftover -= 1;
    }

    const energyGroups = groups.filter(group => group.category === 'energy');
    const energyCards = [];
    let virtualCount = 0;
    let energyShortfall = 0;
    for (const type of energyTypes) {
        let need = energyAlloc[type] || 0;
        if (need <= 0) continue;
        const owned = energyGroups.find(group => group.isBasicEnergy && group.basicEnergyType === type);
        if (owned && owned.maxQuantity > 0) {
            const take = Math.min(need, owned.maxQuantity);
            if (take > 0) {
                energyCards.push({ group: owned, quantity: take, role: 'basic_energy', virtual: false });
                need -= take;
            }
        }
        if (need > 0) {
            if (settings.includeVirtualBasics) {
                energyCards.push({ group: null, type, quantity: need, role: 'basic_energy', virtual: true });
                virtualCount += need;
                need = 0;
            } else {
                energyShortfall += need;
            }
        }
    }
    if (energyShortfall > 0) {
        // With virtual basics disabled, try owned special energies first.
        let remainingSpecial = energyShortfall;
        const specialGroups = energyGroups.filter(group => group.isSpecialEnergy && group.maxQuantity > 0)
            .sort((a, b) => b.maxQuantity - a.maxQuantity || a.name.localeCompare(b.name, 'sk'));
        for (const group of specialGroups) {
            if (remainingSpecial <= 0) break;
            const take = Math.min(remainingSpecial, group.maxQuantity);
            if (take <= 0) continue;
            selected.set(group.key, take);
            rolesByGroup.set(group.key, 'special_energy');
            energyCards.push({ group, quantity: take, role: 'special_energy', virtual: false });
            remainingSpecial -= take;
        }
        if (remainingSpecial > 0) {
            // Fill the rest with non-basic cards still available in the
            // collection rather than leaving dead slots.
            const fillGroups = groups.filter(group => groupAvailable(group) > 0 && (group.category === 'trainer' || (group.category === 'pokemon' && group.chainOk)));
            for (const group of fillGroups) {
                if (remainingSpecial <= 0) break;
                const plan = group.category === 'pokemon' ? planEvolutionAdd(group, pokemonCtx) : { ok: true, total: 1, prereqs: [] };
                if (!plan.ok) continue;
                for (const prereq of plan.prereqs) {
                    if (remainingSpecial <= 0) break;
                    const added = addCopies(prereq.group, prereq.count, prereq.group.profile.primaryRole);
                    remainingSpecial -= added;
                }
                if (remainingSpecial > 0) {
                    const canAdd = Math.min(remainingSpecial, groupAvailable(group));
                    const added = addCopies(group, canAdd, group.profile.primaryRole);
                    remainingSpecial -= added;
                }
            }
        }
        if (remainingSpecial > 0) {
            addWarning(`Chýba ${remainingSpecial} základných energií — v zbierke nie je dosť energie a virtuálne doplnenie je vypnuté.`);
        } else if (energyShortfall > 0) {
            addWarning(`Chýbalo ${energyShortfall} základných energií — doplnené z vlastných špeciálnych/ďalších kariet.`);
        }
    }
    if (virtualCount > 0) {
        addWarning(`Virtuálne základné energie: ${virtualCount} ks — označené fialovým odznakom „Virtuálna“ a nerátajú sa do hodnoty decku.`);
    }

    // Materialise deck entries. Each collection card (language/printing) is
    // kept as its own entry so multi-language copies stay editable.
    const orderedGroups = [];
    for (const category of ['pokemon', 'trainer']) {
        for (const [key, qty] of selected.entries()) {
            const group = groups.find(item => item.key === key);
            if (!group || group.category !== category || qty <= 0) continue;
            orderedGroups.push({ group, quantity: qty, role: rolesByGroup.get(key) || group.profile.primaryRole });
        }
    }
    const deckCards = [];
    for (const entry of orderedGroups) {
        let remaining = entry.quantity;
        for (const source of entry.group.sources) {
            if (remaining <= 0) break;
            const take = Math.min(source.available, remaining);
            if (take <= 0) continue;
            deckCards.push({
                ...source.card,
                quantity: take,
                deckRole: entry.role,
                isCommander: false,
                virtual: false
            });
            remaining -= take;
        }
    }
    for (const energyEntry of energyCards) {
        if (energyEntry.virtual) {
            deckCards.push({
                ...pokemonVirtualEnergyCard(energyEntry.type),
                quantity: energyEntry.quantity,
                deckRole: energyEntry.role
            });
        } else {
            let remaining = energyEntry.quantity;
            for (const source of energyEntry.group.sources) {
                if (remaining <= 0) break;
                const take = Math.min(source.available, remaining);
                if (take <= 0) continue;
                deckCards.push({
                    ...source.card,
                    quantity: take,
                    deckRole: energyEntry.role,
                    isCommander: false,
                    virtual: false
                });
                remaining -= take;
            }
        }
    }

    const totalCards = deckCards.reduce((sum, card) => sum + Math.max(0, Number(card.quantity) || 1), 0);
    if (totalCards < POKEMON_DECK_FORMAT.deckSize) {
        addWarning(`Deck má ${totalCards} z ${POKEMON_DECK_FORMAT.deckSize} kariet (chýba ${POKEMON_DECK_FORMAT.deckSize - totalCards}).`);
    }
    const stats = summarizePokemonDeck(deckCards, settings.exchangeRate);
    if (stats.basicPokemon <= 0) {
        return {
            ok: false,
            game: 'pokemon',
            error: 'Nepodarilo sa vybrať Základného Pokémona — skontroluj pravidlá kariet v zbierke.',
            warnings,
            options: settings
        };
    }
    return {
        ok: true,
        game: 'pokemon',
        cards: deckCards,
        sideboard: [],
        warnings,
        format: POKEMON_DECK_FORMAT.id,
        style,
        archetype: style,
        types: palette,
        colors: [],
        energyTypes: energyTypes.slice(),
        stats,
        autoName: pokemonDeckAutoName(palette, style),
        options: settings
    };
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
        const game = raw.game === 'pokemon' ? 'pokemon' : 'mtg';
        const format = game === 'pokemon' ? 'casual' : (raw.format === 'commander' ? 'commander' : 'casual');
        const colors = mtgDeckColorsNormalize(raw.colors);
        const rawStyle = String(raw.style || raw.archetype || '').toLowerCase();
        const evolutionStyle = ['auto', 'fast', 'evolution', 'control', 'type'].includes(rawStyle) ? rawStyle : 'auto';
        const archetype = game === 'pokemon'
            ? evolutionStyle
            : (['aggro', 'midrange', 'control', 'ramp'].includes(raw.archetype) ? raw.archetype : 'midrange');
        const types = game === 'pokemon' && Array.isArray(raw.types)
            ? Array.from(new Set(raw.types.map(pokemonTypeKey).filter(type => POKEMON_TYPES.includes(type))))
            : [];
        const energyTypes = game === 'pokemon' && Array.isArray(raw.energyTypes)
            ? Array.from(new Set(raw.energyTypes.map(pokemonTypeKey).filter(type => POKEMON_ENERGY_TYPES.includes(type))))
            : [];
        const cards = normalizeDeckCardList(raw.cards);
        const sideboard = game === 'pokemon' ? [] : normalizeDeckCardList(raw.sideboard);
        const now = new Date().toISOString();
        const normalized = {
            id: String(raw.id || `deck_${Date.now()}_${index}`),
            name: String(raw.name || '').trim() || (game === 'pokemon' ? pokemonDeckAutoName(types, evolutionStyle) : mtgDeckAutoName(colors, archetype, format)),
            game,
            format,
            archetype,
            style: game === 'pokemon' ? evolutionStyle : '',
            colors,
            types,
            energyTypes,
            cards,
            sideboard,
            warnings: Array.isArray(raw.warnings) ? raw.warnings.map(item => String(item || '')).filter(Boolean) : [],
            createdAt: String(raw.createdAt || now),
            updatedAt: String(raw.updatedAt || raw.createdAt || now),
            generatedBy: String(raw.generatedBy || 'deck-builder')
        };
        return normalized;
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
    const receiveBinder = document.getElementById('receive-binder-btn');
    if (binderList) binderList.classList.toggle('hidden', isDecks);
    if (deckList) deckList.classList.toggle('hidden', !isDecks);
    if (binderCreate) binderCreate.classList.toggle('hidden', isDecks);
    if (deckCreate) deckCreate.classList.toggle('hidden', !isDecks);
    if (receiveBinder) receiveBinder.classList.toggle('hidden', isDecks);
    if (isDecks) {
        const shared = document.getElementById('shared-binder-picker');
        if (shared) shared.classList.add('hidden');
    }
    const title = document.getElementById('library-picker-title-text') || document.getElementById('library-picker-title');
    if (title) title.innerText = isDecks ? 'Decky na hranie' : 'Balíky';
    const label = document.getElementById('picker-current-label');
    if (label) {
        if (isDecks) {
            const deck = (state.decks || []).find(item => item.id === state.currentDeckId);
            if (deck && typeof deckDisplayNameHtml === 'function') label.innerHTML = deckDisplayNameHtml(deck);
            else label.innerText = deck ? deck.name : 'Žiadny deck';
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

function maybeShowDeckIntro() {
    if (!state || !state.settings || state.settings.deckIntroSeen === true) return;
    const modal = document.getElementById('deck-intro-modal');
    if (!modal) return;
    state.settings.deckIntroSeen = true;
    if (typeof saveState === 'function') saveState();
    modal.classList.add('active');
}

function closeDeckIntro(event) {
    if (event && event.target !== event.currentTarget) return;
    const modal = document.getElementById('deck-intro-modal');
    if (modal) modal.classList.remove('active');
}

function setLibraryView(view) {
    const next = view === 'decks' ? 'decks' : 'collection';
    if (typeof exitCardSelection === 'function') exitCardSelection(false);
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
    if (next === 'decks') maybeShowDeckIntro();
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
        .map(role => `<span class="deck-role-chip">${Number(roles[role])}× <span>${escapeHtml(deckRoleLabel(role))}</span></span>`);
    return chips.length ? `<div class="deck-roles">${chips.join('')}</div>` : '';
}

function deckSideboardRowsHtml(sideboard) {
    return (Array.isArray(sideboard) ? sideboard : []).map(card => {
        const qty = Math.max(1, Number(card.quantity) || 1);
        return `<div class="deck-sideboard-row"><b>${qty > 1 ? `${qty}× ` : ''}<span>${escapeHtml(card.name || '')}</span></b><span>${escapeHtml(deckRoleLabel(card.deckRole || ''))}</span></div>`;
    }).join('');
}

function deckSubtitlePart(text) {
    return `<span>${escapeHtml(text)}</span>`;
}

function deckColorSubtitleHtml(colors) {
    const list = Array.isArray(colors) ? colors : [];
    if (!list.length) return deckSubtitlePart('Bezfarebný');
    return list.map(color => deckSubtitlePart(MTG_DECK_COLOR_NAMES[color] || color)).join(' + ');
}

function deckTypeSubtitleHtml(types) {
    const list = Array.isArray(types) ? types : [];
    if (!list.length) return deckSubtitlePart('Bez typu');
    return list.map(type => deckSubtitlePart(pokemonTypeLabel(type))).join(' / ');
}

function deckDisplayNameHtml(deck) {
    const name = String(deck && deck.name || 'Deck');
    if (deck && deck.game === 'pokemon') {
        const types = Array.isArray(deck.types) ? deck.types : [];
        const style = deck.style || deck.archetype || 'auto';
        if (name === pokemonDeckAutoName(types, style)) {
            const list = types.map(pokemonTypeKey).filter(type => type && type !== 'Colorless');
            const primary = list[0] || 'Colorless';
            const adj = POKEMON_TYPE_ADJECTIVES[primary] || primary;
            const suffix = { fast: 'rýchly', evolution: 'evolučný', control: 'control', type: 'mono-typ', auto: 'vyvážený' }[style] || 'deck';
            return `${deckSubtitlePart(adj)} ${deckSubtitlePart(suffix)} ${deckSubtitlePart('deck')}`;
        }
    } else if (deck) {
        const colors = Array.isArray(deck.colors) ? deck.colors : [];
        const archetype = deck.archetype || 'midrange';
        const format = deck.format || 'casual';
        if (name === mtgDeckAutoName(colors, archetype, format)) {
            return `${deckColorSubtitleHtml(colors)} ${deckSubtitlePart(mtgDeckArchetypeLabel(archetype))}${format === 'commander' ? ' Commander' : ''}`;
        }
    }
    return escapeHtml(name);
}

function renderDeckPanelHtml(deck) {
    if (deck && deck.game === 'pokemon') return renderPokemonDeckPanelHtml(deck);
    const format = MTG_DECK_FORMATS[deck.format] || MTG_DECK_FORMATS.casual;
    const stats = summarizeMtgDeck(deck.cards, deck.sideboard, deck.format, mtgDeckExchangeRate());
    const warnings = (Array.isArray(deck.warnings) ? deck.warnings : []).filter(item => !/virtuál/i.test(String(item)));
    const sideboardRows = deckSideboardRowsHtml(deck.sideboard);
    return `
        <div class="deck-toolbar">
            <button class="deck-picker-button" type="button" onclick="showDeckPicker()" title="Vybrať deck">
                <span>🃏 ${deckDisplayNameHtml(deck)}</span>
                <span aria-hidden="true">▾</span>
            </button>
            <button class="btn-primary" type="button" onclick="openDeckBuilder()">+ Zostaviť deck</button>
            <button class="icon-btn" type="button" onclick="openDeckActions(${jsString(deck.id)})" title="Spravovať deck" aria-label="Spravovať deck">⋯</button>
        </div>
        <div class="deck-summary">
            <div class="deck-summary-head">
                <div>
                    <div class="deck-summary-name">${deckDisplayNameHtml(deck)} ${deckColorDotsHtml(deck.colors)}</div>
                    <div class="deck-summary-sub">${deckSubtitlePart(mtgDeckFormatLabel(deck.format))} · ${deckSubtitlePart(mtgDeckArchetypeLabel(deck.archetype))} · ${deckColorSubtitleHtml(deck.colors)}${deck.generatedBy === 'deck-builder' ? ' ' + deckSubtitlePart('· navrhnuté automatikou') : ''}</div>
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

function renderPokemonDeckPanelHtml(deck) {
    const stats = summarizePokemonDeck(deck.cards, mtgDeckExchangeRate());
    const warnings = (Array.isArray(deck.warnings) ? deck.warnings : []).filter(item => !/virtuál/i.test(String(item)));
    const style = deck.style || deck.archetype || 'auto';
    const types = (Array.isArray(deck.types) && deck.types.length ? deck.types : stats.typeList);
    const typeText = types.length ? types.map(pokemonTypeLabel).join(' / ') : 'Bez typu';
    return `
        <div class="deck-toolbar">
            <button class="deck-picker-button" type="button" onclick="showDeckPicker()" title="Vybrať deck">
                <span>🃏 ${deckDisplayNameHtml(deck)}</span>
                <span aria-hidden="true">▾</span>
            </button>
            <button class="btn-primary" type="button" onclick="openDeckBuilder()">+ Zostaviť deck</button>
            <button class="icon-btn" type="button" onclick="openDeckActions(${jsString(deck.id)})" title="Spravovať deck" aria-label="Spravovať deck">⋯</button>
        </div>
        <div class="deck-summary game-pokemon">
            <div class="deck-summary-head">
                <div>
                    <div class="deck-summary-name">${deckDisplayNameHtml(deck)} ${pokemonTypeDotsHtml(types)} ${gameBadgeHtml('pokemon', 'game-identity')}</div>
                    <div class="deck-summary-sub">${deckSubtitlePart(POKEMON_DECK_FORMAT.label)} · ${deckSubtitlePart(pokemonStyleLabel(style))} · ${deckTypeSubtitleHtml(types)}${deck.generatedBy === 'deck-builder' ? ' ' + deckSubtitlePart('· navrhnuté automatikou') : ''}</div>
                </div>
                <span class="deck-format-pill">Pokémon</span>
            </div>
            <div class="deck-stats">
                <div class="deck-stat"><b>${stats.count}/${POKEMON_DECK_FORMAT.deckSize}</b><span>kariet</span></div>
                <div class="deck-stat"><b>${stats.pokemon}</b><span>Pokémon</span></div>
                <div class="deck-stat"><b>${stats.trainers}</b><span>tréneri</span></div>
                <div class="deck-stat"><b>${formatEur(stats.value)}</b><span>hodnota</span></div>
            </div>
            ${pokemonTypeBarsHtml(stats)}
            ${deckPokemonRolesHtml(stats)}
            ${stats.virtual > 0 ? `<div class="deck-warning">Virtuálne základné energie: ${stats.virtual} ks — označené fialovým odznakom „Virtuálna“ a nerátajú sa do hodnoty decku.</div>` : ''}
            ${warnings.map(warning => `<div class="deck-warning">${escapeHtml(warning)}</div>`).join('')}
        </div>
    `;
}

function pokemonTypeBarsHtml(stats) {
    const entries = Object.entries(stats && stats.types ? stats.types : {})
        .filter(([, count]) => Number(count) > 0)
        .sort((a, b) => b[1] - a[1] || POKEMON_TYPES.indexOf(a[0]) - POKEMON_TYPES.indexOf(b[0]));
    if (entries.length === 0) return '';
    const max = Math.max(1, ...entries.map(([, count]) => Number(count) || 0));
    return `<div class="deck-type-bars" aria-label="Rozloženie typov Pokémonov">${entries.map(([type, count]) => {
        const colors = pokemonTypeColors(type);
        return `<div class="deck-type-col" title="${escapeHtml(pokemonTypeLabel(type))}: ${count}">
            <i style="height:${Math.max(6, Math.round(count / max * 100))}%;--bar-color:${colors.bg};"></i>
            <span>${escapeHtml((POKEMON_BASIC_ENERGY[type] || {}).glyph || (POKEMON_TYPE_LABELS[type] || type).slice(0, 4))}</span>
        </div>`;
    }).join('')}</div>`;
}

function deckPokemonRolesHtml(stats) {
    const roles = stats && stats.roles ? stats.roles : {};
    const order = [
        'p_attacker', 'p_engine', 'p_evolution', 'p_support', 'p_draw', 'p_search', 'p_gust',
        'p_disruption', 'p_recovery', 'p_switch', 'p_energy_accel', 'p_heal', 'p_damage',
        'p_tool', 'p_stadium', 'p_supporter', 'p_item', 'p_trainer', 'basic_energy', 'special_energy'
    ];
    const chips = order
        .filter(role => Number(roles[role]) > 0)
        .map(role => `<span class="deck-role-chip">${Number(roles[role])}× <span>${escapeHtml(deckRoleLabel(role))}</span></span>`);
    return chips.length ? `<div class="deck-roles">${chips.join('')}</div>` : '';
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
                <p>Zostav hrateľný MTG alebo Pokémon deck zo všetkých naskenovaných kariet v zbierke. Vyber hru, štýl a farby/typ — zvyšok navrhne algoritmus.</p>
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
        container.innerHTML = '<p class="modal-subtitle" style="grid-column:1/-1;text-align:center;padding:18px 8px;">Zatiaľ žiadne decky. Zostav prvý MTG alebo Pokémon deck zo zbierky.</p>';
        if (typeof syncLibraryPickerLayout === 'function') syncLibraryPickerLayout();
        if (typeof syncPickerGameIdentity === 'function') syncPickerGameIdentity();
        return;
    }
    container.innerHTML = decks.map(deck => {
        const isPokemon = deck.game === 'pokemon';
        const game = isPokemon ? 'pokemon' : 'mtg';
        const stats = isPokemon
            ? summarizePokemonDeck(deck.cards, mtgDeckExchangeRate())
            : summarizeMtgDeck(deck.cards, deck.sideboard, deck.format, mtgDeckExchangeRate());
        const isCurrent = deck.id === state.currentDeckId;
        const imageCards = (deck.cards || [])
            .filter(card => card && card.imageUri)
            .slice()
            .sort((a, b) => Number(a.virtual === true) - Number(b.virtual === true))
            .slice(0, 3);
        const images = imageCards.map(card => thumbnailImageSource(card.imageUri));
        const stack = Array.from({ length: 3 }, (_, index) => {
            if (images.length === 0) return '<span class="stack-placeholder"></span>';
            const src = images[index % images.length];
            return typeof stackThumbnailHtml === 'function'
                ? stackThumbnailHtml(src)
                : `<img src="${src}" alt="" decoding="async" onerror="handleCardImageError(this)">`;
        }).join('');
        const tags = isPokemon
            ? `<span class="deck-picker-tag">${escapeHtml(POKEMON_DECK_FORMAT.label)}</span>
               <span class="deck-picker-tag">${escapeHtml(pokemonStyleLabel(deck.style || deck.archetype || 'auto'))}</span>
               <span class="deck-picker-colors">${pokemonTypeDotsHtml(Array.isArray(deck.types) && deck.types.length ? deck.types : stats.typeList)}</span>`
            : `<span class="deck-picker-tag">${escapeHtml(mtgDeckFormatLabel(deck.format))}</span>
               <span class="deck-picker-tag">${escapeHtml(mtgDeckArchetypeLabel(deck.archetype))}</span>
               <span class="deck-picker-colors">${deckColorDotsHtml(deck.colors)}</span>`;
        return `
            <div class="binder-card deck-picker-card game-card game-${game} ${isCurrent ? 'active' : ''}"
                 data-game="${game}"
                 onclick="selectDeck(${jsString(deck.id)})"
                 role="button" tabindex="0"
                 onkeydown="if(event.key==='Enter'||event.key===' '){event.preventDefault();selectDeck(${jsString(deck.id)});}">
                <div class="binder-card-top">
                    <div class="binder-card-name" title="${escapeHtml(deck.name || 'Deck')}">${deckDisplayNameHtml(deck)}</div>
                    <button class="binder-edit-btn" onclick="event.stopPropagation();openRenameDeck(${jsString(deck.id)})" title="Premenovať deck" aria-label="Premenovať deck">✎</button>
                </div>
                <div class="binder-card-meta">
                    <span class="binder-card-count">${stats.count}/${isPokemon ? POKEMON_DECK_FORMAT.deckSize : stats.format.deckSize} kariet</span>
                    ${isCurrent ? '<span class="binder-current-badge">Aktuálny</span>' : ''}
                </div>
                <div class="binder-card-game-row">${gameIdentityTagHtml(game)}</div>
                <div class="deck-picker-tags">
                    ${tags}
                </div>
                <div class="binder-card-stack">${stack}</div>
                <div class="binder-card-total">${formatEur(stats.value)}</div>
            </div>
        `;
    }).join('');
    if (typeof syncLibraryPickerLayout === 'function') syncLibraryPickerLayout();
    if (typeof syncPickerGameIdentity === 'function') syncPickerGameIdentity();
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
    if (typeof pendingBinderRenderAfterPicker !== 'undefined') pendingBinderRenderAfterPicker = false;
    closeDeckPicker();
    saveStateDebounced();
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
    const isPokemon = deck.game === 'pokemon';
    const stats = isPokemon
        ? summarizePokemonDeck(deck.cards, mtgDeckExchangeRate())
        : summarizeMtgDeck(deck.cards, deck.sideboard, deck.format, mtgDeckExchangeRate());
    const deckSize = isPokemon ? POKEMON_DECK_FORMAT.deckSize : stats.format.deckSize;
    const metaHtml = isPokemon
        ? `${deckSubtitlePart(POKEMON_DECK_FORMAT.label)} · ${deckSubtitlePart(pokemonStyleLabel(deck.style || deck.archetype || 'auto'))} · ${deckTypeSubtitleHtml(Array.isArray(deck.types) && deck.types.length ? deck.types : stats.typeList)}`
        : `${deckSubtitlePart(mtgDeckFormatLabel(deck.format))} · ${deckColorSubtitleHtml(deck.colors)}`;
    container.innerHTML = `
        <div class="binder-actions-summary">
            <div class="binder-actions-name-row">
                <div class="binder-actions-name">${deckDisplayNameHtml(deck)}</div>
                <button class="binder-actions-edit" onclick="openRenameDeck(${jsString(deck.id)})" title="Premenovať deck" aria-label="Premenovať deck">✎</button>
            </div>
            <div class="binder-actions-meta">${deckSubtitlePart(`${stats.count}/${deckSize} kariet`)} · ${metaHtml}</div>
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

function pokemonCollectionCopies(card) {
    if (!card) return 0;
    const profile = pokemonCardProfile(card);
    const wanted = pokemonIdentityKeys(card, profile);
    if (!wanted.length) return 0;
    let count = 0;
    for (const binder of state.binders || []) {
        for (const entry of binder.cards || []) {
            if (!entry || String(entry.game || 'pokemon').toLowerCase() !== 'pokemon' || entry.virtual) continue;
            const keys = pokemonIdentityKeys(entry, pokemonCardProfile(entry));
            if (keys.some(key => wanted.includes(key))) count += cardQuantity(entry);
        }
    }
    return count;
}

function deckCardMaxQuantity(card) {
    if (!card) return 1;
    const deck = (state.decks || []).find(item => item.id === state.currentDeckId);
    if (deck && deck.game === 'pokemon') {
        const profile = pokemonCardProfile(card);
        if (card.virtual || profile.isBasicEnergy) return 99;
        const owned = pokemonCollectionCopies(card);
        return Math.max(1, Math.min(POKEMON_DECK_FORMAT.maxCopies, owned || 1));
    }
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
const pokemonDeckInfoWaiters = new Map();
let deckWizard = {
    game: 'mtg',
    format: 'casual',
    archetype: 'auto',
    style: 'auto',
    type: '',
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

function defaultDeckWizardGame() {
    const current = (state.decks || []).find(item => item.id === state.currentDeckId);
    if (current && current.game === 'pokemon') return 'pokemon';
    let pokemon = 0;
    let mtg = 0;
    for (const binder of state.binders || []) {
        for (const card of binder.cards || []) {
            if (!card || card.virtual) continue;
            const qty = Math.max(1, Number(card.quantity) || 1);
            if (String(card.game || 'pokemon').toLowerCase() === 'mtg') mtg += qty;
            else pokemon += qty;
        }
    }
    return pokemon > mtg ? 'pokemon' : 'mtg';
}

function openDeckBuilder(game = '') {
    closeDeckPicker();
    closeDeckActions();
    const wantedGame = game === 'pokemon' || game === 'mtg' ? game : defaultDeckWizardGame();
    deckWizard = {
        game: wantedGame,
        format: 'casual',
        archetype: 'auto',
        style: 'auto',
        type: '',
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
    const sheet = modal ? modal.querySelector('.deck-builder-sheet') : null;
    if (sheet) delete sheet.dataset.game;
}

function deckGameChoiceHtml() {
    const game = deckWizard.game === 'pokemon' ? 'pokemon' : 'mtg';
    return `
        <div class="deck-builder-label">Hra</div>
        <div class="deck-game-choice" role="group" aria-label="Hra decku">
            <button type="button" class="deck-choice-card game-mtg ${game === 'mtg' ? 'active' : ''}" onclick="deckWizardSetGame('mtg')">
                <span>${gameBadgeHtml('mtg')}</span>
                <strong>Magic: The Gathering</strong>
                <small>60 alebo 100 kariet, farby, landy, mana curve.</small>
            </button>
            <button type="button" class="deck-choice-card game-pokemon ${game === 'pokemon' ? 'active' : ''}" onclick="deckWizardSetGame('pokemon')">
                <span>${gameBadgeHtml('pokemon')}</span>
                <strong>Pokémon TCG</strong>
                <small>60 kariet, max. 4 kópie, typy, tréneri a základné energie.</small>
            </button>
        </div>
    `;
}

function renderDeckBuilderWizard() {
    const content = document.getElementById('deck-builder-content');
    if (!content) return;
    const modal = document.getElementById('deck-builder-modal');
    const sheet = modal ? modal.querySelector('.deck-builder-sheet') : null;
    const isPokemon = deckWizard.game === 'pokemon';
    if (sheet) sheet.dataset.game = isPokemon ? 'pokemon' : 'mtg';
    const title = document.getElementById('deck-builder-title');
    const subtitle = document.getElementById('deck-builder-subtitle');
    if (title) title.innerText = isPokemon ? 'Zostaviť Pokémon deck' : 'Zostaviť MTG deck';
    if (subtitle) subtitle.innerText = isPokemon
        ? 'Z kariet vo všetkých balíkoch tvojej zbierky. Casual 60, bez sideboardu.'
        : 'Z kariet vo všetkých balíkoch tvojej zbierky.';
    const gamePicker = deckGameChoiceHtml();
    const limit = Number(state.settings.deckMaxCardPrice) || 0;
    if (isPokemon) {
        const style = POKEMON_DECK_STYLES[deckWizard.style] || POKEMON_DECK_STYLES.auto;
        const selectedType = deckWizard.type && POKEMON_TYPES.includes(deckWizard.type) ? deckWizard.type : '';
        content.innerHTML = `
            ${gamePicker}
            <div class="deck-builder-label">Formát</div>
            <div class="deck-choice-grid" style="grid-template-columns:1fr;">
                <div class="deck-choice-card active">
                    <strong>${escapeHtml(POKEMON_DECK_FORMAT.label)}</strong>
                    <small>${escapeHtml(POKEMON_DECK_FORMAT.description)}</small>
                </div>
            </div>
            <div class="deck-builder-label">Štýl hry</div>
            <div class="deck-chip-row" id="pokemon-deck-style-row">
                ${Object.values(POKEMON_DECK_STYLES).map(item => `
                    <button type="button" class="deck-chip ${style.id === item.id ? 'active' : ''}" title="${escapeHtml(item.description)}" onclick="deckWizardSetStyle('${item.id}')">${escapeHtml(item.label)}</button>
                `).join('')}
            </div>
            <div style="font-size:0.68rem;color:var(--text-muted);margin-top:5px;">${escapeHtml(style.description)}</div>
            <div class="deck-builder-label">Typ ${selectedType ? `(${escapeHtml(pokemonTypeLabel(selectedType))})` : '(auto)'}</div>
            <div class="deck-chip-row" id="pokemon-deck-type-row">
                <button type="button" class="deck-chip ${!selectedType ? 'active' : ''}" onclick="deckWizardSetType('')">Auto</button>
                ${POKEMON_TYPES.map(type => {
                    const colors = pokemonTypeColors(type);
                    const active = selectedType === type;
                    return `<button type="button" class="deck-chip deck-type-chip ${active ? 'active' : ''}" style="--type-color:${colors.bg};--type-fg:${colors.fg}" aria-pressed="${active ? 'true' : 'false'}" title="${escapeHtml(pokemonTypeLabel(type))}" onclick="deckWizardSetType('${type}')">${pokemonTypeDotHtml(type)}${escapeHtml(pokemonTypeLabel(type))}</button>`;
                }).join('')}
            </div>
            <div style="font-size:0.68rem;color:var(--text-muted);margin-top:5px;">${selectedType ? `Deck bude len z Pokémonov typu ${escapeHtml(pokemonTypeLabel(selectedType))} (a bezfarebných).` : 'Algoritmus vyberie typ podľa najsilnejších kariet v zbierke.'}</div>
            <label class="deck-toggle-row">
                <span>
                    <strong>Doplniť virtuálne základné energie</strong>
                    <small>Chýbajúce základné energie doplní ako virtuálne — viditeľne označené „Virtuálna“ a nerátajú sa do hodnoty decku.</small>
                </span>
                <input class="deck-toggle-input" type="checkbox" ${deckWizard.includeVirtualBasics ? 'checked' : ''} onchange="deckWizardSetOption('includeVirtualBasics', this.checked)">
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
                <button type="button" class="btn-primary" onclick="deckWizardBuild()">✨ Navrhnúť Pokémon deck</button>
                <button type="button" onclick="closeDeckBuilderModal()">Zrušiť</button>
            </div>
        `;
        return;
    }
    const colors = deckWizard.colors || [];
    const format = MTG_DECK_FORMATS[deckWizard.format] || MTG_DECK_FORMATS.casual;
    content.innerHTML = `
        ${gamePicker}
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

function deckWizardSetGame(game) {
    const next = game === 'pokemon' ? 'pokemon' : 'mtg';
    if (deckWizard.game === next) return;
    deckWizard.game = next;
    deckBuilderState.error = '';
    renderDeckBuilderWizard();
}

function deckWizardSetStyle(style) {
    if (!Object.prototype.hasOwnProperty.call(POKEMON_DECK_STYLES, style)) return;
    deckWizard.style = style;
    if (style === 'type' && deckWizard.type === '' && deckWizard.game === 'pokemon') {
        // Type is picked automatically when left on Auto.
    }
    deckBuilderState.error = '';
    renderDeckBuilderWizard();
}

function deckWizardSetType(type) {
    const key = pokemonTypeKey(type);
    deckWizard.type = POKEMON_TYPES.includes(key) ? key : '';
    deckBuilderState.error = '';
    renderDeckBuilderWizard();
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
    const isPokemon = deckWizard.game === 'pokemon';
    content.innerHTML = `<div class="deck-builder-loading"><strong>${escapeHtml(message || 'Pripravujem deck…')}</strong>${isPokemon ? 'Počítam typy, evolučné línie, trénerov a energie z tvojej zbierky.' : 'Počítam farby, mana curve, roly a synergie z tvojej zbierky.'}</div>`;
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

function collectPokemonCollectionPool() {
    const pool = [];
    for (const binder of state.binders || []) {
        for (const card of binder.cards || []) {
            if (!card || String(card.game || 'pokemon').toLowerCase() !== 'pokemon' || card.virtual) continue;
            if (!String(card.name || '').trim()) continue;
            const qty = cardQuantity(card);
            if (qty <= 0) continue;
            pool.push({ card, quantity: qty });
        }
    }
    return pool;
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

function requestPokemonDeckInfo(items) {
    return new Promise(resolve => {
        if (!Array.isArray(items) || items.length === 0 || !window.flutterBridge ||
            typeof window.flutterBridge.postMessage !== 'function') {
            resolve({});
            return;
        }
        const requestId = 'pokedeckinfo_' + Date.now() + '_' + Math.floor(Math.random() * 100000);
        let done = false;
        const finish = info => {
            if (done) return;
            done = true;
            clearTimeout(timer);
            pokemonDeckInfoWaiters.delete(requestId);
            resolve(info && typeof info === 'object' ? info : {});
        };
        const timer = setTimeout(() => finish({}), 20000);
        pokemonDeckInfoWaiters.set(requestId, finish);
        try {
            window.flutterBridge.postMessage('pokemonDeckInfo:' + JSON.stringify({ requestId, items }));
        } catch (_) {
            finish({});
        }
    });
}

function handlePokemonDeckInfo(requestId, info) {
    const waiter = pokemonDeckInfoWaiters.get(String(requestId || ''));
    if (waiter) waiter(info || {});
}

function applyPokemonDeckInfo(info) {
    if (!info || typeof info !== 'object') return 0;
    let changed = 0;
    const fields = [
        'pokemonRules', 'cardType', 'name', 'rarity', 'set', 'setId', 'number', 'imageUri',
        'artist', 'finish', 'finishes', 'variants', 'variantId', 'variantLabel', 'source',
        'priceSource', 'priceHistory'
    ];
    for (const binder of state.binders || []) {
        for (const card of binder.cards || []) {
            if (!card || String(card.game || 'pokemon').toLowerCase() !== 'pokemon' || card.virtual) continue;
            const key = cardEntryKey(card);
            const data = info[key];
            if (!data || typeof data !== 'object') continue;
            let cardChanged = false;
            for (const field of fields) {
                const value = data[field];
                if (value === undefined || value === null) continue;
                if ((field === 'finishes' || field === 'variants' || field === 'priceHistory') && !Array.isArray(value)) continue;
                if (field === 'pokemonRules' && (typeof value !== 'object' || Array.isArray(value))) continue;
                card[field] = value;
                cardChanged = true;
                if (field === 'pokemonRules') card.detailsLoaded = true;
            }
            if (data.price !== undefined && data.price !== null && Number.isFinite(Number(data.price))) {
                card.currentPrice = Number(data.price) || 0;
                if (data.priceCurrency) card.priceCurrency = String(data.priceCurrency);
                cardChanged = true;
            }
            if (data.detailsLoaded === true) {
                card.detailsLoaded = true;
                cardChanged = true;
            }
            if (cardChanged) changed += 1;
        }
    }
    return changed;
}

async function ensurePokemonDeckInfo() {
    if (!window.flutterBridge || typeof window.flutterBridge.postMessage !== 'function') return;
    const items = [];
    const seen = new Set();
    for (const binder of state.binders || []) {
        for (const card of binder.cards || []) {
            if (!card || String(card.game || 'pokemon').toLowerCase() !== 'pokemon' || card.virtual) continue;
            if (!card.id) continue;
            const key = cardEntryKey(card);
            if (seen.has(key)) continue;
            const rules = card.pokemonRules;
            const needsInfo = !rules || typeof rules !== 'object' || !rules.category ||
                rules.rulesLoaded === false || card.detailsLoaded === false;
            if (!needsInfo) continue;
            seen.add(key);
            items.push({ key, id: String(card.id), language: normalizeLanguage(card.language) });
        }
    }
    if (items.length === 0) return;
    const info = await requestPokemonDeckInfo(items);
    if (applyPokemonDeckInfo(info) > 0) saveStateDebounced();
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
    const isPokemon = deckWizard.game === 'pokemon';
    renderDeckBuilderLoading(anotherVariant ? 'Počítam iný variant…' : 'Pripravujem deck…');
    try {
        if (isPokemon) {
            const pool = collectPokemonCollectionPool();
            if (!pool.length) {
                if (deckBuilderState.requestId !== requestId) return;
                deckBuilderState.loading = false;
                deckBuilderState.error = 'V zbierke nie sú žiadne Pokémon karty. Naskenuj alebo pridaj Pokémon karty do balíkov.';
                renderDeckBuilderWizard();
                return;
            }
            await ensurePokemonDeckInfo();
            if (deckBuilderState.requestId !== requestId) return;
            const freshPool = collectPokemonCollectionPool();
            const options = {
                style: deckWizard.style || 'auto',
                type: deckWizard.type || '',
                includeVirtualBasics: deckWizard.includeVirtualBasics !== false,
                maxCardPriceEur: Number(state.settings.deckMaxCardPrice) || 0,
                exchangeRate: mtgDeckExchangeRate(),
                seed: deckBuilderState.seed
            };
            const result = generatePokemonDeck(freshPool, options);
            if (deckBuilderState.requestId !== requestId) return;
            deckBuilderState.loading = false;
            if (!result.ok) {
                deckBuilderState.error = result.error || 'Pokémon deck sa nepodarilo zostaviť.';
                deckBuilderState.view = 'wizard';
                renderDeckBuilderWizard();
                return;
            }
            deckBuilderState.result = result;
            deckBuilderState.options = options;
            deckBuilderState.view = 'result';
            renderDeckBuilderResult();
            return;
        }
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

function collectPokemonCardsByGroup(cards) {
    const order = ['pokemon', 'trainer', 'energy'];
    const labels = { pokemon: 'Pokémon', trainer: 'Tréneri', energy: 'Energie' };
    const map = new Map(order.map(group => [group, []]));
    for (const card of Array.isArray(cards) ? cards : []) {
        const category = pokemonCardProfile(card).category || 'energy';
        if (!map.has(category)) map.set(category, []);
        map.get(category).push(card);
    }
    return order
        .map(group => {
            const list = (map.get(group) || []).slice().sort((a, b) => {
                const pa = pokemonCardProfile(a);
                const pb = pokemonCardProfile(b);
                const stageWeight = profile => profile.isBasic ? 0 : profile.isStage1 ? 1 : profile.isStage2 ? 2 : 0;
                return stageWeight(pa) - stageWeight(pb) ||
                    pa.minAttackCost - pb.minAttackCost ||
                    (Number(pb.maxDamage) || 0) - (Number(pa.maxDamage) || 0) ||
                    String(a.name || '').localeCompare(String(b.name || ''), 'sk');
            });
            return {
                key: group,
                label: labels[group] || group,
                cards: list,
                count: list.reduce((sum, card) => sum + Math.max(0, Number(card.quantity) || 1), 0)
            };
        })
        .filter(group => group.cards.length > 0);
}

function renderPokemonDeckBuilderResult(result) {
    const content = document.getElementById('deck-builder-content');
    if (!result || !content) return;
    const title = document.getElementById('deck-builder-title');
    const subtitle = document.getElementById('deck-builder-subtitle');
    const types = Array.isArray(result.types) ? result.types : [];
    const typeText = types.length ? types.map(pokemonTypeLabel).join(' / ') : 'Bez typu';
    if (title) title.innerText = 'Navrhnutý Pokémon deck';
    if (subtitle) subtitle.innerHTML = `${deckSubtitlePart(POKEMON_DECK_FORMAT.label)} · ${deckSubtitlePart(pokemonStyleLabel(result.style))} · ${deckTypeSubtitleHtml(types)}`;
    const stats = summarizePokemonDeck(result.cards, mtgDeckExchangeRate());
    const groups = collectPokemonCardsByGroup(result.cards);
    const groupsHtml = groups.map(group => `
        <div class="deck-result-group"><span>${escapeHtml(group.label)}</span> — ${group.count}</div>
        <div class="deck-result-list">
            ${group.cards.map(card => {
                const qty = Math.max(1, Number(card.quantity) || 1);
                const profile = pokemonCardProfile(card);
                const role = card.deckRole || profile.primaryRole;
                return `<div class="deck-result-row">
                    <span>${qty > 1 ? `${qty}× ` : ''}<span>${escapeHtml(card.name || '')}</span>${card.virtual ? ' <span class="badge-virtual">Virtuálna</span>' : ''}${profile.types.length ? `<span class="deck-result-tag">${pokemonTypeDotsHtml(profile.types.slice(0, 2))}</span>` : ''}</span>
                    <span>${escapeHtml(role ? deckRoleLabel(role) : '')}</span>
                </div>`;
            }).join('')}
        </div>
    `).join('');
    const warnings = Array.isArray(result.warnings) ? result.warnings : [];
    content.innerHTML = `
        <input id="deck-builder-name-input" class="text-input deck-result-name-input" type="text" maxlength="50" value="${escapeHtml(result.autoName || 'Nový Pokémon deck')}" aria-label="Názov decku">
        <div class="deck-result-summary game-pokemon">
            <div class="deck-summary-head">
                <div>
                    <div class="deck-summary-name">${deckDisplayNameHtml({ ...result, game: 'pokemon', name: result.autoName || 'Nový Pokémon deck', style: result.style, types })} ${pokemonTypeDotsHtml(types)} ${gameBadgeHtml('pokemon', 'game-identity')}</div>
                    <div class="deck-summary-sub">${deckSubtitlePart(POKEMON_DECK_FORMAT.label)} · ${deckSubtitlePart(pokemonStyleLabel(result.style))} · ${deckTypeSubtitleHtml(types)}</div>
                </div>
                <span class="deck-format-pill">Pokémon</span>
            </div>
            <div class="deck-stats">
                <div class="deck-stat"><b>${stats.count}/${POKEMON_DECK_FORMAT.deckSize}</b><span>kariet</span></div>
                <div class="deck-stat"><b>${stats.pokemon}</b><span>Pokémon</span></div>
                <div class="deck-stat"><b>${stats.trainers}</b><span>tréneri</span></div>
                <div class="deck-stat"><b>${formatEur(stats.value)}</b><span>hodnota</span></div>
            </div>
            ${pokemonTypeBarsHtml(stats)}
            ${deckPokemonRolesHtml(stats)}
            ${warnings.map(warning => `<div class="deck-warning">${escapeHtml(warning)}</div>`).join('')}
            ${groupsHtml}
        </div>
        <div class="deck-builder-actions">
            <button type="button" class="btn-primary" onclick="saveGeneratedDeck()">Uložiť deck</button>
            <button type="button" onclick="deckWizardAnotherVariant()">Iný variant</button>
            <button type="button" onclick="deckWizardBackToOptions()">Späť</button>
        </div>
    `;
}

function renderDeckBuilderResult() {
    const result = deckBuilderState.result;
    if (!result) return;
    if (result.game === 'pokemon') {
        renderPokemonDeckBuilderResult(result);
        return;
    }
    const content = document.getElementById('deck-builder-content');
    if (!content) return;
    const title = document.getElementById('deck-builder-title');
    const subtitle = document.getElementById('deck-builder-subtitle');
    if (title) title.innerText = 'Navrhnutý deck';
    if (subtitle) subtitle.innerHTML = `${deckSubtitlePart(mtgDeckFormatLabel(result.format))} · ${deckSubtitlePart(mtgDeckArchetypeLabel(result.archetype))} · ${deckColorSubtitleHtml(result.colors)}`;
    const stats = summarizeMtgDeck(result.cards, result.sideboard, result.format, mtgDeckExchangeRate());
    const groups = collectMtgCardsByGroup(result.cards);
    const groupsHtml = groups.map(group => `
        <div class="deck-result-group"><span>${escapeHtml(group.label)}</span> — ${group.count}</div>
        <div class="deck-result-list">
            ${group.cards.map(card => {
                const qty = Math.max(1, Number(card.quantity) || 1);
                return `<div class="deck-result-row">
                    <span>${qty > 1 ? `${qty}× ` : ''}<span>${escapeHtml(card.name || '')}</span>${card.virtual ? ' <span class="badge-virtual">Virtuálna</span>' : ''}${card.isCommander ? ' <span class="badge-commander">Commander</span>' : ''}</span>
                    <span>${escapeHtml(card.deckRole ? deckRoleLabel(card.deckRole) : '')}</span>
                </div>`;
            }).join('')}
        </div>
    `).join('');
    const sideboardRows = (result.sideboard || []).map(card => {
        const qty = Math.max(1, Number(card.quantity) || 1);
        return `<div class="deck-result-row"><span>${qty > 1 ? `${qty}× ` : ''}<span>${escapeHtml(card.name || '')}</span></span><span>${escapeHtml(deckRoleLabel(card.deckRole || 'sideboard'))}</span></div>`;
    }).join('');
    content.innerHTML = `
        <input id="deck-builder-name-input" class="text-input deck-result-name-input" type="text" maxlength="50" value="${escapeHtml(result.autoName || 'Nový deck')}" aria-label="Názov decku">
        <div class="deck-result-summary">
            <div class="deck-summary-head">
                <div>
                    <div class="deck-summary-name">${deckDisplayNameHtml({ ...result, name: result.autoName || 'Nový deck' })} ${deckColorDotsHtml(result.colors)}</div>
                    <div class="deck-summary-sub">${deckSubtitlePart(mtgDeckFormatLabel(result.format))} · ${deckSubtitlePart(mtgDeckArchetypeLabel(result.archetype))} · ${deckColorSubtitleHtml(result.colors)}</div>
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
    const isPokemon = result.game === 'pokemon';
    const deck = isPokemon ? {
        id: 'deck_' + Date.now(),
        name,
        game: 'pokemon',
        format: POKEMON_DECK_FORMAT.id,
        archetype: result.style,
        style: result.style,
        colors: [],
        types: Array.isArray(result.types) ? result.types.slice() : [],
        energyTypes: Array.isArray(result.energyTypes) ? result.energyTypes.slice() : [],
        cards: result.cards,
        sideboard: [],
        warnings: result.warnings || [],
        createdAt: now,
        updatedAt: now,
        generatedBy: 'deck-builder'
    } : {
        id: 'deck_' + Date.now(),
        name,
        game: 'mtg',
        format: result.format,
        archetype: result.archetype,
        style: '',
        colors: result.colors,
        types: [],
        energyTypes: [],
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
