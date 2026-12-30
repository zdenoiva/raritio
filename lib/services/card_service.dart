import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'package:raritio/utils/card_match.dart';
import 'package:raritio/utils/request_throttle.dart';

double _priceNumber(dynamic value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0;
}

bool _isSpecialFoilPattern(String foil) {
  final value = foil.trim().toLowerCase();
  return value.isNotEmpty &&
      !const {
        'normal',
        'nonfoil',
        'non-foil',
        'holo',
        'holofoil',
        'reverse',
        'reverse holo',
        'reverseholofoil',
        'foil',
      }.contains(value);
}

double _tcgplayerCardPrice(dynamic tcgplayer, String finish, String foil) {
  if (tcgplayer is! Map) return 0;
  final normalized = finish.trim().toLowerCase();
  final foilKey = foil.trim().toLowerCase();

  double fromEntry(dynamic entry) {
    if (entry is! Map) return 0;
    final market = _priceNumber(entry['marketPrice'] ?? entry['market']);
    if (market > 0) return market;
    final mid = _priceNumber(entry['midPrice'] ?? entry['mid']);
    if (mid > 0) return mid;
    final low = _priceNumber(entry['lowPrice'] ?? entry['low']);
    return low;
  }

  // Newer TCGdex payloads expose per-finish objects inside tcgplayer:
  // { "normal": { "marketPrice": ... }, "reverse-holofoil": {...}, ... }.
  Map? bestNested;
  var bestRank = 0;
  for (final entry in tcgplayer.entries) {
    final value = entry.value;
    if (value is! Map) continue;
    if (!value.containsKey('marketPrice') &&
        !value.containsKey('midPrice') &&
        !value.containsKey('lowPrice') &&
        !value.containsKey('market')) {
      continue;
    }
    final key = entry.key.toString().toLowerCase();
    var rank = 1;
    if (foilKey.isNotEmpty &&
        _isSpecialFoilPattern(foilKey) &&
        key.contains(foilKey)) {
      rank = 5;
    } else if (normalized == 'normal' && key == 'normal') {
      rank = 4;
    } else if (normalized == 'reverse' && key.contains('reverse')) {
      rank = 4;
    } else if (normalized == 'holo' &&
        key.contains('holo') &&
        !key.contains('reverse')) {
      rank = 4;
    } else if ((normalized == 'firstedition' ||
            normalized == 'first edition') &&
        (key.contains('1st') || key.contains('first'))) {
      rank = 4;
    } else if (normalized == 'foil' && key.contains('foil')) {
      rank = 4;
    }
    if (rank > bestRank) {
      bestRank = rank;
      bestNested = value;
    }
  }
  final nestedPrice = fromEntry(bestNested);
  if (nestedPrice > 0) return nestedPrice;

  // Older TCGdex payloads had flat avg / market / low fields.
  final average = _priceNumber(tcgplayer['avg']);
  if (average > 0) return average;
  final market = _priceNumber(tcgplayer['market']);
  if (market > 0) return market;
  return _priceNumber(tcgplayer['low']);
}

/// Price of a TCGdex printing for the requested finish, using the card's
/// top-level `pricing` object (Cardmarket first, then TCGplayer).
double tcgdexPriceFromPricing(
  dynamic pricing,
  String finish, {
  String foil = '',
  bool preferBaseForHolo = false,
}) {
  if (pricing is! Map) return 0;
  final normalized = finish.trim().toLowerCase();
  final special = _isSpecialFoilPattern(foil);
  // Some older sets (e.g. Legendary Collection) have a Holo base printing and
  // a separate Reverse Holo printing. Cardmarket stores the base Holo under
  // avg/trend and the Reverse Holo under avg-holo/trend-holo, so a Holo
  // request must not blindly prefer the *-holo fields on those cards.
  final useHolo =
      normalized.isNotEmpty &&
      normalized != 'normal' &&
      normalized != 'firstedition' &&
      !special &&
      !(preferBaseForHolo && normalized == 'holo');

  final cardmarket = pricing['cardmarket'];
  if (cardmarket is Map) {
    double family(bool holo) {
      final suffix = holo ? '-holo' : '';
      final average = _priceNumber(cardmarket['avg$suffix']);
      if (average > 0) return average;
      final trend = _priceNumber(cardmarket['trend$suffix']);
      if (trend > 0) return trend;
      final low = _priceNumber(cardmarket['low$suffix']);
      return low;
    }

    final primary = family(useHolo);
    if (primary > 0) return primary;
    final fallback = family(!useHolo);
    if (fallback > 0) return fallback;
  }
  return _tcgplayerCardPrice(pricing['tcgplayer'], normalized, foil);
}

/// Finishes that are clearly present in the pricing payload even when TCGdex
/// omits them from `variants` / `variants_detailed` (e.g. the whole Sun & Moon
/// base set reports reverse=false despite TCGplayer having reverse-holofoil).
List<String> tcgdexPricingFinishHints(dynamic pricing) {
  if (pricing is! Map) return const <String>[];
  final finishing = <String>[];
  void add(String finish) {
    if (!finishing.contains(finish)) finishing.add(finish);
  }

  final tcgplayer = pricing['tcgplayer'];
  if (tcgplayer is Map) {
    for (final entry in tcgplayer.entries) {
      final value = entry.value;
      if (value is! Map) continue;
      final price = _priceNumber(
        value['marketPrice'] ??
            value['market'] ??
            value['midPrice'] ??
            value['mid'] ??
            value['lowPrice'] ??
            value['low'],
      );
      if (price <= 0) continue;
      final key = entry.key.toString().toLowerCase();
      if (key.contains('reverse')) {
        add('reverse');
      } else if (key.contains('holo') || key.contains('foil')) {
        add('holo');
      } else if (key == 'normal' ||
          key.contains('nonfoil') ||
          key.contains('non-foil')) {
        add('normal');
      } else if (key.contains('first') || key.contains('1st')) {
        add('firstEdition');
      }
    }
  }
  return finishing;
}

/// Parses Scryfall `/cards/collection` records into the compact MTG metadata
/// fields consumed by the deck builder. Kept top-level for unit tests.
Map<String, Map<String, dynamic>> mtgCollectionInfoFromScryfall(
  List<dynamic> cards,
) {
  final result = <String, Map<String, dynamic>>{};
  for (final raw in cards) {
    if (raw is! Map) continue;
    final id = (raw['id'] ?? '').toString();
    if (id.isEmpty) continue;
    final legalities = raw['legalities'];
    final colors = raw['colors'];
    final colorIdentity = raw['color_identity'];
    final keywords = raw['keywords'];
    result[id] = <String, dynamic>{
      'id': id,
      'manaValue': raw['cmc'] is num
          ? (raw['cmc'] as num).toDouble()
          : double.tryParse((raw['cmc'] ?? '').toString()) ?? 0.0,
      'legalities': legalities is Map
          ? Map<String, dynamic>.from(legalities)
          : <String, dynamic>{},
      'oracleId': (raw['oracle_id'] ?? '').toString(),
      'typeLine': (raw['type_line'] ?? '').toString(),
      'oracleText': (raw['oracle_text'] ?? '').toString(),
      'manaCost': (raw['mana_cost'] ?? '').toString(),
      'colors': colors is List
          ? colors.map((e) => e.toString().toUpperCase()).toList()
          : <String>[],
      'colorIdentity': colorIdentity is List
          ? colorIdentity.map((e) => e.toString().toUpperCase()).toList()
          : <String>[],
      'keywords': keywords is List
          ? keywords.map((e) => e.toString()).toList()
          : <String>[],
      'power': (raw['power'] ?? '').toString(),
      'toughness': (raw['toughness'] ?? '').toString(),
      'layout': (raw['layout'] ?? '').toString(),
    };
  }
  return result;
}

/// True for cards whose base printing is Holo (no Normal printing exists),
/// for example Legendary Collection holos and Base Set holos.
bool tcgdexCardBaseIsHolo(dynamic card) {
  if (card is! Map) return false;
  final variants = card['variants'];
  if (variants is Map && variants['normal'] == true) return false;
  final detailed = card['variants_detailed'];
  var hasHolo = variants is Map && variants['holo'] == true;
  if (detailed is List) {
    for (final item in detailed) {
      if (item is! Map) continue;
      final type = (item['type'] ?? '').toString().trim().toLowerCase();
      if (type == 'normal') return false;
      if (type == 'holo') hasHolo = true;
    }
  }
  return hasHolo;
}

/// Convenience helper for a complete TCGdex card JSON payload.
double tcgdexPriceFromCardData(
  Map<String, dynamic> cardData, {
  String finish = 'normal',
}) {
  return tcgdexPriceFromPricing(
    cardData['pricing'],
    finish,
    preferBaseForHolo: tcgdexCardBaseIsHolo(cardData),
  );
}

/// TCGdex and the Pokémon TCG API use different set ids for the same set.
/// Dotted TCGdex ids need an override because the public image CDN follows
/// Pokémon TCG API ids (e.g. Dragon Majesty is `sm7.5` in TCGdex but `sm75`
/// on images.pokemontcg.io).
const Map<String, String> _pokemonTcgSetIdOverrides = {
  '2011bw': 'mcd11',
  '2012bw': 'mcd12',
  '2016xy': 'mcd16',
  '2019sm': 'mcd19',
  '2021swsh': 'mcd21',
  '2022swsh': 'mcd22',
  'sm3.5': 'sm35',
  'sm7.5': 'sm75',
  'swsh3.5': 'swsh35',
  'swsh4.5': 'swsh45',
  'swsh4.5sv': 'swsh45sv',
  'swsh10.5': 'pgo',
  'swsh12.5': 'swsh12pt5',
  'swsh12.5gg': 'swsh12pt5gg',
  'sv03.5': 'sv3pt5',
  'sv04.5': 'sv4pt5',
  'sv06.5': 'sv6pt5',
  'sv08.5': 'sv8pt5',
};

String pokemonTcgApiSetId(String tcgdexSetId, {String abbreviation = ''}) {
  final normalized = tcgdexSetId.trim().toLowerCase();
  if (normalized.isEmpty) return '';
  final override = _pokemonTcgSetIdOverrides[normalized];
  if (override != null) return override;
  if (!normalized.contains('.')) return tcgdexSetId.trim();
  // Generic fallback for future dotted ids: strip leading zeros in numbers and
  // try both the compact id and the `.5` -> `pt5` form.
  final compactNumber = normalized.replaceAllMapped(
    RegExp(r'(?<=[a-z])0+(\d)'),
    (m) => m.group(1)!,
  );
  final compact = compactNumber.replaceAll('.', '');
  if (compact.isNotEmpty) return compact;
  if (abbreviation.trim().isNotEmpty) return abbreviation.trim().toLowerCase();
  return tcgdexSetId.trim();
}

class CardService {
  static const String mtgApiBase = 'https://api.scryfall.com';

  /// Set metadata (name, release date, printed abbreviation such as "PRE")
  /// cached per TCGdex language.
  final Map<String, Map<String, Map<String, String>>> _setInfoCaches = {};
  static const Duration _setInfoTtl = Duration(days: 7);

  // Short in-memory cache for catalogue GETs (repeated scans / search variants
  // should not hammer TCGdex or Scryfall) and a small per-host backoff so a
  // 429 rate limit does not turn every search variant into another timeout.
  final Map<String, ({DateTime at, int status, String body})> _getCache = {};
  final Map<String, DateTime> _backoffUntil = {};
  final RequestThrottle _scryfallThrottle = RequestThrottle(
    interval: const Duration(milliseconds: 130),
  );
  final RequestThrottle _tcgdexThrottle = RequestThrottle(
    interval: const Duration(milliseconds: 60),
  );
  static const Duration _getCacheTtl = Duration(minutes: 10);
  bool _mtgRateLimited = false;

  /// True when the last MTG lookup hit Scryfall's 429 rate limit. The caller
  /// should stop trying more query variants in the same scan.
  bool get mtgRateLimited => _mtgRateLimited;

  String _apiBase(String language) => 'https://api.tcgdex.net/v2/$language';

  bool _isBackedOff(Uri uri) {
    final until = _backoffUntil[uri.host];
    if (until == null) return false;
    if (until.isAfter(DateTime.now())) return true;
    _backoffUntil.remove(uri.host);
    return false;
  }

  Future<void> _throttle(Uri uri) {
    return uri.host.contains('scryfall')
        ? _scryfallThrottle.wait()
        : _tcgdexThrottle.wait();
  }

  Duration _retryDelay(http.Response response, int attempt) {
    var wait = Duration(milliseconds: 700 * (attempt + 1));
    final raw = response.headers['retry-after']?.trim() ?? '';
    if (raw.isNotEmpty) {
      final seconds = int.tryParse(raw);
      if (seconds != null && seconds > 0) {
        wait = Duration(seconds: seconds.clamp(1, 8));
      } else {
        try {
          final diff = HttpDate.parse(raw).difference(DateTime.now().toUtc());
          if (!diff.isNegative) wait = diff;
        } catch (_) {}
      }
    }
    if (wait > const Duration(seconds: 8)) wait = const Duration(seconds: 8);
    if (wait < const Duration(milliseconds: 300)) {
      wait = const Duration(milliseconds: 300);
    }
    return wait;
  }

  /// Retries transient 5xx errors (TCGdex occasionally answers "no available
  /// server"), network timeouts and 429 rate limits (honouring Retry-After).
  Future<http.Response> _getWithRetry(
    Uri uri, {
    Map<String, String>? headers,
  }) async {
    final cacheKey = uri.toString();
    final cached = _getCache[cacheKey];
    if (cached != null && DateTime.now().difference(cached.at) < _getCacheTtl) {
      return http.Response(
        cached.body,
        cached.status,
        headers: const {'content-type': 'application/json; charset=utf-8'},
      );
    }

    final host = uri.host;
    if (_isBackedOff(uri)) return http.Response('', 429);
    http.Response? lastResponse;
    for (var attempt = 0; attempt < 3; attempt++) {
      await _throttle(uri);
      try {
        lastResponse = await http
            .get(uri, headers: headers)
            .timeout(const Duration(seconds: 4));
      } catch (_) {
        if (attempt >= 2) rethrow;
        await Future.delayed(Duration(milliseconds: 500 * (attempt + 1)));
        continue;
      }
      final status = lastResponse.statusCode;
      if (status == 200) {
        _backoffUntil.remove(host);
        _getCache[cacheKey] = (
          at: DateTime.now(),
          status: status,
          body: lastResponse.body,
        );
        return lastResponse;
      }
      if (status < 500 && status != 429) return lastResponse;
      final delay = status == 429
          ? _retryDelay(lastResponse, attempt)
          : Duration(milliseconds: 600 * (attempt + 1));
      if (status == 429) {
        _backoffUntil[host] = DateTime.now().add(delay);
      }
      if (attempt < 2) {
        await Future.delayed(delay);
      }
    }
    return lastResponse!;
  }

  /// Loads set id -> {name, releaseDate, abbreviation} once per language.
  ///
  /// The set list endpoint has no printed abbreviation and no release date, so
  /// each set's detail is fetched once and cached (memory + a JSON file valid
  /// for a week). Used to filter by the printed set code like "PRE" and to
  /// prefer recent printings when the collector number cannot be read.
  Future<Map<String, Map<String, String>>> _getSetInfo(String language) async {
    final cached = _setInfoCaches[language];
    if (cached != null) return cached;

    final fromDisk = await _readSetInfoCache(language);
    if (fromDisk != null) {
      // Migrate caches written before set card-counts were stored. One /sets
      // request fills the counts for every set while preserving the cached
      // release dates and abbreviations.
      final needsCounts = fromDisk.values.any(
        (entry) =>
            (entry['officialCount'] ?? '').isEmpty &&
            (entry['totalCount'] ?? '').isEmpty,
      );
      if (needsCounts) {
        try {
          final r = await _getWithRetry(
            Uri.parse('${_apiBase(language)}/sets'),
          );
          if (r.statusCode == 200) {
            final sets = jsonDecode(r.body);
            if (sets is List) {
              for (final set in sets) {
                if (set is! Map) continue;
                final id = set['id']?.toString() ?? '';
                final entry = fromDisk[id];
                final counts = set['cardCount'];
                if (entry == null || counts is! Map) continue;
                entry['officialCount'] = (counts['official'] ?? '').toString();
                entry['totalCount'] = (counts['total'] ?? '').toString();
              }
            }
          }
        } catch (_) {}
        unawaited(_writeSetInfoCache(language, fromDisk));
      }
      _setInfoCaches[language] = fromDisk;
      return fromDisk;
    }

    final info = <String, Map<String, String>>{};
    try {
      final response = await _getWithRetry(
        Uri.parse('${_apiBase(language)}/sets'),
      );
      if (response.statusCode == 200) {
        final List<dynamic> sets = jsonDecode(response.body);
        final ids = <String>[];
        for (final set in sets) {
          if (set is! Map) continue;
          final id = set['id']?.toString() ?? '';
          if (id.isEmpty) continue;
          ids.add(id);
          final counts = set['cardCount'];
          info[id] = {
            'name': set['name']?.toString() ?? '',
            'releaseDate': '',
            'abbreviation': '',
            'officialCount': counts is Map
                ? (counts['official'] ?? '').toString()
                : '',
            'totalCount': counts is Map
                ? (counts['total'] ?? '').toString()
                : '',
          };
        }
        for (var i = 0; i < ids.length; i += 20) {
          final batch = ids.sublist(
            i,
            i + 20 > ids.length ? ids.length : i + 20,
          );
          await Future.wait(
            batch.map((id) async {
              try {
                final r = await _getWithRetry(
                  Uri.parse('${_apiBase(language)}/sets/$id'),
                );
                if (r.statusCode != 200) return;
                final detail = jsonDecode(r.body);
                if (detail is! Map) return;
                info[id]!['releaseDate'] =
                    detail['releaseDate']?.toString() ?? '';
                final detailCounts = detail['cardCount'];
                if (detailCounts is Map) {
                  final official = (detailCounts['official'] ?? '').toString();
                  final total = (detailCounts['total'] ?? '').toString();
                  if (official.isNotEmpty) {
                    info[id]!['officialCount'] = official;
                  }
                  if (total.isNotEmpty) {
                    info[id]!['totalCount'] = total;
                  }
                }
                final abbr = detail['abbreviation'];
                if (abbr is Map) {
                  info[id]!['abbreviation'] = (abbr['official'] ?? '')
                      .toString()
                      .toUpperCase();
                } else if (abbr != null) {
                  info[id]!['abbreviation'] = abbr.toString().toUpperCase();
                }
              } catch (_) {}
            }),
          );
        }
      }
    } catch (e) {
      print("Set list error ($language): $e");
    }
    _setInfoCaches[language] = info;
    if (info.isNotEmpty) {
      unawaited(_writeSetInfoCache(language, info));
    }
    return info;
  }

  /// Warms the set metadata in the background so the first scan does not wait
  /// for the 200+ set detail requests.
  Future<void> warmUpSets({String language = 'en'}) async {
    await _getSetInfo(language);
  }

  /// Maps the printed set code ("PRE", "SVI", "SVP", ...) to a TCGdex set id.
  Future<String?> resolveSetId(String code, {String language = 'en'}) async {
    final wanted = code.trim().toUpperCase();
    if (wanted.isEmpty) return null;
    final info = await _getSetInfo(language);
    for (final entry in info.entries) {
      if ((entry.value['abbreviation'] ?? '') == wanted) return entry.key;
    }
    // Some sets (e.g. SVE or Japanese SV6a) use their printed code as the
    // TCGdex id; match the id case-insensitively because OCR uppercases it.
    final lower = wanted.toLowerCase();
    for (final entry in info.entries) {
      if (entry.key.toLowerCase() == lower) return entry.key;
    }
    if (info.containsKey(lower)) return lower;
    if (info.isEmpty && RegExp(r'^[a-z0-9]{2,5}$').hasMatch(lower)) {
      return lower;
    }
    return null;
  }

  Future<File?> _setInfoCacheFile(String language) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      return File('${dir.path}/card_set_info_$language.json');
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, Map<String, String>>?> _readSetInfoCache(
    String language,
  ) async {
    try {
      final file = await _setInfoCacheFile(language);
      if (file == null || !await file.exists()) return null;
      final data = jsonDecode(await file.readAsString());
      if (data is! Map) return null;
      final at = int.tryParse(data['at']?.toString() ?? '') ?? 0;
      if (DateTime.now().millisecondsSinceEpoch - at >
          _setInfoTtl.inMilliseconds) {
        return null;
      }
      final sets = data['sets'];
      if (sets is! Map) return null;
      final result = <String, Map<String, String>>{};
      for (final entry in sets.entries) {
        if (entry.value is! Map) continue;
        result[entry.key.toString()] = {
          for (final field in (entry.value as Map).entries)
            field.key.toString(): field.value?.toString() ?? '',
        };
      }
      return result.isEmpty ? null : result;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeSetInfoCache(
    String language,
    Map<String, Map<String, String>> info,
  ) async {
    try {
      final file = await _setInfoCacheFile(language);
      if (file == null) return;
      await file.writeAsString(
        jsonEncode({
          'v': 2,
          'at': DateTime.now().millisecondsSinceEpoch,
          'sets': info,
        }),
      );
    } catch (_) {}
  }

  String _setIdFromCardId(String cardId) {
    final index = cardId.lastIndexOf('-');
    return index > 0 ? cardId.substring(0, index) : '';
  }

  /// Searches Pokemon cards by name, optionally with a card number.
  /// Supports queries like "Gyarados 049/182", "Gyarados 49", "リザードン
  /// 001/165" and "喷火龙GX 002/176".
  Future<List<Map<String, dynamic>>> searchPokemon(
    String query, {
    String language = 'en',
    String? setCode,
    String collectorNumber = '',
    int? printedTotal,
  }) async {
    try {
      if (_isBackedOff(Uri.parse(_apiBase(language)))) return [];
      String name = query.trim();
      String? number;

      // Match "Name 123/456", "Name 123", "Name TG01/TG30", "Name 001/S-P"
      // or "123/456 Name". The part after the slash may be a total or a promo
      // suffix such as "S-P"/"SV-P".
      final trailingNumber = RegExp(
        r'^(.+?)\s+#?([A-Za-z]*\d+)(?:\s*/\s*[A-Za-z0-9-]+)?$',
      ).firstMatch(name);
      final leadingNumber = RegExp(
        r'^#?([A-Za-z]*\d+)(?:\s*/\s*[A-Za-z0-9-]+)?\s+(.+)$',
      ).firstMatch(name);
      if (trailingNumber != null) {
        name = trailingNumber.group(1)!.trim();
        number = trailingNumber.group(2)!.trim();
      } else if (leadingNumber != null) {
        number = leadingNumber.group(1)!.trim();
        name = leadingNumber.group(2)!.trim();
      } else {
        // A scan sometimes yields only the collector number.
        final numberOnly = RegExp(
          r'^#?([A-Za-z]{0,4}\d{1,4})(?:\s*/\s*[A-Za-z0-9-]+)?$',
        ).firstMatch(name);
        if (numberOnly != null) {
          number = numberOnly.group(1)!.trim();
          name = '';
        }
      }

      // The bottom strip OCR is more reliable than the title; keep its printed
      // collector number even when a query variant dropped the number
      // ("BasicEnergy" / "Basic Energy").
      final explicitNumber = collectorNumber.trim().split('/').first.trim();
      final numberFromStrip = explicitNumber.replaceAll(
        RegExp(r'[^A-Za-z0-9]'),
        '',
      );
      if (numberFromStrip.isNotEmpty &&
          RegExp(r'\d').hasMatch(numberFromStrip)) {
        number = numberFromStrip;
      }
      number = number?.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
      final hasNumber = number != null && number.isNotEmpty;

      if (name.isEmpty && !hasNumber) return [];

      final base = _apiBase(language);
      String cardsUrl({String? cardName, String? localId, String? setId}) {
        final params = <String>[];
        if (cardName != null && cardName.isNotEmpty) {
          params.add('name=${Uri.encodeComponent(cardName)}');
        }
        if (localId != null && localId.isNotEmpty) {
          params.add('localId=${Uri.encodeComponent(localId)}');
        }
        if (setId != null && setId.isNotEmpty) {
          params.add('set=${Uri.encodeComponent(setId)}');
        }
        return '$base/cards?${params.join('&')}';
      }

      final resolvedSetId = setCode != null && setCode.trim().isNotEmpty
          ? await resolveSetId(setCode, language: language) ?? ''
          : '';

      var summaries = <dynamic>[];

      // Fetches one combination and keeps only exact collector-number hits
      // when a number was requested (TCGdex localId is a substring match:
      // "030" also returns "130").
      Future<bool> tryFetch({
        String? cardName,
        String? localId,
        String? setId,
      }) async {
        final cleanName = (cardName ?? '').trim();
        final cleanLocal = (localId ?? '').trim();
        final cleanSet = (setId ?? '').trim();
        if (cleanName.isEmpty && cleanLocal.isEmpty) return false;
        var found = await _fetchCards(
          cardsUrl(
            cardName: cleanName.isEmpty ? null : cleanName,
            localId: cleanLocal.isEmpty ? null : cleanLocal,
            setId: cleanSet.isEmpty ? null : cleanSet,
          ),
        );
        if (found.isEmpty) return false;
        if (cleanLocal.isNotEmpty) {
          final wanted = _normalizeLocalId(cleanLocal);
          final exact = found
              .where(
                (item) =>
                    item is Map &&
                    _normalizeLocalId((item['localId'] ?? '').toString()) ==
                        wanted,
              )
              .toList();
          if (exact.isEmpty) return false;
          found = exact;
        }
        summaries = found;
        return true;
      }

      if (hasNumber) {
        // 1. Exact printed name + collector number (+ set hint).
        if (name.isNotEmpty) {
          await tryFetch(
            cardName: name,
            localId: number,
            setId: resolvedSetId.isNotEmpty ? resolvedSetId : null,
          );
        } else {
          await tryFetch(
            localId: number,
            setId: resolvedSetId.isNotEmpty ? resolvedSetId : null,
          );
        }
        // 2. The printed title often differs from the catalogue name ("Basic
        // Energy" vs "Fighting Energy"), while the printed set code + number
        // identify the exact printing. This is safe because set+number is
        // unique; never drop the name for a number-only search across sets.
        if (summaries.isEmpty && resolvedSetId.isNotEmpty) {
          await tryFetch(localId: number, setId: resolvedSetId);
        }
        // 3. Set code may be misread; retry just name + number.
        if (summaries.isEmpty && name.isNotEmpty) {
          await tryFetch(cardName: name, localId: number);
        }
        // 4. Zero-padded / stripped number variants, always keeping the name.
        if (summaries.isEmpty && RegExp(r'^\d+$').hasMatch(number)) {
          final variants = <String>{
            number.padLeft(3, '0'),
            number.replaceFirst(RegExp(r'^0+'), ''),
            _normalizeLocalId(number),
          };
          variants.remove(number);
          variants.remove('');
          for (final variant in variants) {
            if (name.isNotEmpty) {
              if (resolvedSetId.isNotEmpty &&
                  await tryFetch(
                    cardName: name,
                    localId: variant,
                    setId: resolvedSetId,
                  )) {
                break;
              }
              if (await tryFetch(cardName: name, localId: variant)) break;
            } else {
              if (resolvedSetId.isNotEmpty &&
                  await tryFetch(localId: variant, setId: resolvedSetId)) {
                break;
              }
              if (await tryFetch(localId: variant)) break;
            }
          }
        }
      } else if (name.isNotEmpty) {
        await tryFetch(cardName: name);
      }

      // 5. The card exists but the collector number was misread, missing, or
      // belongs to a non-English printing (e.g. Palossand S2 043/096). Return
      // all printings of the scanned name instead of unrelated localId hits;
      // the caller ranks them and can pick the closest equivalent printing.
      if (summaries.isEmpty && name.isNotEmpty) {
        await tryFetch(cardName: name);
      }

      // 6. OCR-garbled name ("Skelp"/"Skreip"): look up catalogue names via a
      // short prefix search and retry with the closest repaired spelling.
      if (summaries.isEmpty && name.isNotEmpty) {
        final repairedNames = await _closestPokemonNames(name, language);
        for (final repaired in repairedNames) {
          if (hasNumber) {
            if (resolvedSetId.isNotEmpty &&
                await tryFetch(
                  cardName: repaired,
                  localId: number,
                  setId: resolvedSetId,
                )) {
              break;
            }
            if (await tryFetch(cardName: repaired, localId: number)) break;
          }
          if (await tryFetch(cardName: repaired)) break;
        }
      }

      // 7. Number-only lookup is the absolute last resort and only when no
      // name was read at all. Dropping a real name used to return hundreds of
      // unrelated cards with the same collector number.
      if (summaries.isEmpty && hasNumber && name.isEmpty) {
        await tryFetch(
          localId: number,
          setId: resolvedSetId.isNotEmpty ? resolvedSetId : null,
        );
      }

      if (summaries.isEmpty) return [];

      final setInfo = await _getSetInfo(language);

      // The printed denominator (e.g. 129/203) identifies the set size. When
      // the card title was unreadable, or the numerator was misread, prefer
      // candidates whose set really has that many cards instead of returning
      // every card with the same local number from the newest sets.
      if (printedTotal != null && printedTotal > 0 && summaries.isNotEmpty) {
        bool matchesCount(dynamic item, String field) {
          if (item is! Map) return false;
          final id = item['id']?.toString() ?? '';
          final info = setInfo[_setIdFromCardId(id)];
          if (info == null) return false;
          return int.tryParse(info[field] ?? '') == printedTotal;
        }

        // The printed denominator is the official set size ("129/203" on
        // Slakoth, Evolving Skies). Prefer official matches first; only if
        // none exist fall back to the broader total count (which includes
        // secret rares and can coincidentally match another set).
        var matching = summaries
            .where((item) => matchesCount(item, 'officialCount'))
            .toList();
        if (matching.isEmpty) {
          matching = summaries
              .where((item) => matchesCount(item, 'totalCount'))
              .toList();
        }
        if (matching.isNotEmpty) summaries = matching;
      }

      // A number-only search can return hundreds of printings. Keep the list
      // manageable and put the most recent sets first.
      if (name.isEmpty) {
        summaries.sort((a, b) {
          final aId = a is Map ? (a['id'] as String? ?? '') : '';
          final bId = b is Map ? (b['id'] as String? ?? '') : '';
          return bId.compareTo(aId);
        });
        if (summaries.length > 80) {
          summaries.removeRange(80, summaries.length);
        }
      }

      // Return every summary (no detail requests here). Full details are fetched
      // lazily when the user taps a result, so all printings are findable.
      final mapped = summaries.whereType<Map>().map((s) {
        final image = s['image'] as String?;
        final id = s['id'] as String? ?? '';
        final setId = _setIdFromCardId(id);
        final info = setInfo[setId];
        return <String, dynamic>{
          'id': id,
          'name': s['name'],
          'game': 'pokemon',
          'language': language,
          'set': info?['name'] ?? setId,
          'setId': setId,
          'setRelease': info?['releaseDate'] ?? '',
          'setOfficialCount': info?['officialCount'] ?? '',
          'setTotalCount': info?['totalCount'] ?? '',
          'imageUri': image != null ? '$image/low.webp' : '',
          'price': 0.0,
          'rarity': '',
          'foil': false,
          'finishes': <String>[],
          'finish': '',
          'priceSource': '',
          'number': s['localId'] ?? '',
          'artist': '',
          'detailsLoaded': false,
        };
      }).toList();

      // Without a collector number the catalogue order is arbitrary (and
      // usually starts with the oldest set). Put recent printings first.
      if (!hasNumber) {
        mapped.sort(
          (a, b) =>
              (b['setRelease'] as String).compareTo(a['setRelease'] as String),
        );
      }
      return mapped;
    } catch (e) {
      print("Pokemon search error ($language): $e");
    }
    return [];
  }

  final Map<String, List<String>> _fuzzyNameCache = {};

  /// Finds catalogue spellings close to an OCR-garbled Latin card name.
  /// TCGdex name search is prefix based, so the first 4/3/2 letters are tried
  /// and the returned catalogue names are ranked by edit distance. Runs only
  /// after the exact name lookup returned nothing.
  Future<List<String>> _closestPokemonNames(
    String name,
    String language,
  ) async {
    final cacheKey = '$language|${name.toLowerCase()}';
    final cached = _fuzzyNameCache[cacheKey];
    if (cached != null) return cached;
    final letters = name.replaceAll(RegExp(r'[^A-Za-zÀ-ž]'), '');
    if (letters.length < 4 ||
        RegExp(
          r'[\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\uac00-\ud7a3]',
        ).hasMatch(name)) {
      return const <String>[];
    }
    final prefixes = <String>[];
    for (final length in const [4, 3, 2]) {
      if (letters.length >= length) {
        final prefix = letters.substring(0, length);
        if (!prefixes.contains(prefix)) prefixes.add(prefix);
      }
    }
    final names = <String>{};
    for (final prefix in prefixes) {
      final items = await _fetchCards(
        '${_apiBase(language)}/cards?name=${Uri.encodeComponent(prefix)}',
      );
      for (final item in items) {
        if (item is Map && item['name'] is String) {
          names.add((item['name'] as String).trim());
        }
      }
    }
    final result = closestCatalogNames(name, names, limit: 2);
    _fuzzyNameCache[cacheKey] = result;
    return result;
  }

  Future<List<dynamic>> _fetchCards(String url) async {
    final response = await _getWithRetry(Uri.parse(url));
    if (response.statusCode != 200) return <dynamic>[];
    final decoded = jsonDecode(response.body);
    return decoded is List ? decoded : <dynamic>[];
  }

  /// "030" and "30" are the same printed number; "TG04" stays "TG04".
  String _normalizeLocalId(String value) => normalizeLocalId(value);

  /// Fetches full details for a single Pokemon card in the given language.
  Future<Map<String, dynamic>?> getPokemonDetails(
    String id, {
    String language = 'en',
  }) async {
    try {
      final response = await _getWithRetry(
        Uri.parse('${_apiBase(language)}/cards/$id'),
      );
      if (response.statusCode != 200) return null;

      final card = jsonDecode(response.body);

      final localId = card['localId'] ?? '';
      final setCount =
          card['set']?['cardCount']?['official'] ??
          card['set']?['cardCount']?['total'];
      final number = (localId.isNotEmpty && setCount != null)
          ? '$localId/$setCount'
          : localId;

      final rawRarity = (card['rarity'] as String? ?? '').trim();
      final rarity =
          (rawRarity.isEmpty ||
              rawRarity.toLowerCase() == 'none' ||
              rawRarity.toLowerCase() == 'unknown')
          ? 'Neznáma'
          : rawRarity;

      final variants = card['variants'];
      final variantsDetailed = card['variants_detailed'];
      final pricing = card['pricing'];
      final finishes = _finishesFromVariants(
        variants,
        variantsDetailed,
        pricing,
      );
      final imageUri = await _resolveImage(card, language);
      final availableVariants = _variantsFromDetailed(card, imageUri);
      final legacyFinish = _primaryFinish(variants, variantsDetailed, pricing);
      final primaryVariant = _primaryVariant(availableVariants, legacyFinish);
      final primaryFinish =
          primaryVariant?['finish']?.toString() ?? legacyFinish;
      var price = (primaryVariant?['price'] as num?)?.toDouble() ?? 0;
      var priceSource = primaryVariant?['priceSource']?.toString() ?? '';
      if (priceSource.isEmpty) priceSource = _priceSourceForCard(card);
      if (priceSource.isEmpty && price > 0) priceSource = 'cardmarket';
      var priceCurrency =
          primaryVariant?['priceCurrency']?.toString() ??
          (priceSource == 'cardmarket' ? 'EUR' : 'USD');
      final primaryImage = primaryVariant?['image']?.toString() ?? '';
      final rawPriceHistory = primaryVariant?['priceHistory'];
      var priceHistory = rawPriceHistory is List
          ? rawPriceHistory
                .whereType<Map>()
                .map((point) => Map<String, dynamic>.from(point))
                .toList()
          : _priceHistoryFromCardmarket(_bestCardmarketPricing(card));

      // TCGdex now publishes prices only in the top-level `pricing` object of
      // many cards (variants_detailed entries have no `pricing` of their own).
      // Keep the card's initial price populated instead of showing 0.00 €
      // until a manual refresh.
      if (price <= 0) {
        final fallbackFinish = primaryFinish.isEmpty ? 'normal' : primaryFinish;
        price = tcgdexPriceFromCardData(card, finish: fallbackFinish);
        if (price > 0) {
          priceSource = _priceSourceForCard(card);
          if (priceSource.isEmpty) priceSource = 'cardmarket';
          priceCurrency = priceSource == 'tcgplayer' ? 'USD' : 'EUR';
          final cardmarket = card is Map && card['pricing'] is Map
              ? (card['pricing'] as Map)['cardmarket']
              : null;
          priceHistory = _variantHistory(cardmarket, fallbackFinish);
          if (priceHistory.isEmpty) {
            priceHistory = _priceHistoryFromCardmarket(
              _bestCardmarketPricing(card),
            );
          }
        }
      }

      return <String, dynamic>{
        'id': card['id'],
        'name': card['name'],
        'game': 'pokemon',
        'language': language,
        'set': card['set']?['name'] ?? '',
        'setId': card['set']?['id'] ?? '',
        'setOfficialCount': (card['set']?['cardCount']?['official'] ?? '')
            .toString(),
        'setTotalCount': (card['set']?['cardCount']?['total'] ?? '').toString(),
        'imageUri': primaryImage.isNotEmpty ? primaryImage : imageUri,
        'price': price,
        'priceSource': priceSource,
        'priceCurrency': priceCurrency,
        'rarity': rarity,
        'foil': finishes.any((finish) => finish != 'normal'),
        'finish': primaryFinish,
        'finishes': finishes,
        'variantId': primaryVariant?['id']?.toString() ?? '',
        'variantLabel': primaryVariant?['label']?.toString() ?? '',
        'variants': availableVariants,
        'number': number,
        'artist': card['illustrator'] ?? '',
        'priceHistory': priceHistory,
        'cardType': _categoryFromApi(card['category']),
        'pokemonRules': _pokemonRulesFields(card),
        'detailsLoaded': true,
      };
    } catch (e) {
      print("Pokemon detail error ($language): $e");
      return null;
    }
  }

  /// Batch metadata for the Pokémon deck builder. Each item carries the
  /// collection key, card id and language; returns TCGdex rules + price data
  /// keyed by that collection key. Sequential to respect the TCGdex throttle.
  Future<Map<String, Map<String, dynamic>>> getPokemonCollectionInfo(
    List<Map<String, String>> items,
  ) async {
    final result = <String, Map<String, dynamic>>{};
    final seen = <String, Map<String, dynamic>?>{};
    for (final item in items) {
      final key = (item['key'] ?? '').trim();
      final id = (item['id'] ?? '').trim();
      final language = (item['language'] ?? 'en').trim().isEmpty
          ? 'en'
          : (item['language'] as String).trim();
      if (key.isEmpty || id.isEmpty) continue;
      final cacheKey = '$language|$id';
      final details = seen.containsKey(cacheKey)
          ? seen[cacheKey]
          : await getPokemonDetails(id, language: language);
      seen[cacheKey] = details;
      if (details == null) continue;
      result[key] = <String, dynamic>{
        'name': details['name'],
        'language': details['language'],
        'cardType': details['cardType'],
        'pokemonRules': details['pokemonRules'],
        'rarity': details['rarity'],
        'set': details['set'],
        'setId': details['setId'],
        'number': details['number'],
        'imageUri': details['imageUri'],
        'artist': details['artist'],
        'price': details['price'],
        'priceSource': details['priceSource'],
        'priceCurrency': details['priceCurrency'],
        'finish': details['finish'],
        'finishes': details['finishes'],
        'variants': details['variants'],
        'variantId': details['variantId'],
        'variantLabel': details['variantLabel'],
        'priceHistory': details['priceHistory'],
        'source': 'tcgdex',
        'detailsLoaded': true,
      };
    }
    return result;
  }

  Map<String, dynamic> _pokemonRulesFields(dynamic card) {
    if (card is! Map) return const <String, dynamic>{};
    List<Map<String, dynamic>> maps(dynamic value) {
      if (value is! List) return const <Map<String, dynamic>>[];
      return value
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    }

    return <String, dynamic>{
      'category': card['category']?.toString() ?? '',
      'stage': card['stage']?.toString() ?? '',
      'hp': card['hp']?.toString() ?? '',
      'types': card['types'] is List
          ? (card['types'] as List).map((e) => e.toString()).toList()
          : const <String>[],
      'evolveFrom':
          (card['evolveFrom'] ?? card['evolvesFrom'])?.toString() ?? '',
      'attacks': maps(card['attacks']),
      'abilities': maps(card['abilities']),
      'rules': card['rules'] is List
          ? (card['rules'] as List).map((e) => e.toString()).toList()
          : const <String>[],
      'effect': card['effect']?.toString() ?? '',
      'description': card['description']?.toString() ?? '',
      'trainerType': card['trainerType']?.toString() ?? '',
      'energyType': card['energyType']?.toString() ?? '',
      'regulationMark': card['regulationMark']?.toString() ?? '',
      'suffix': card['suffix']?.toString() ?? '',
      'retreat': card['retreat']?.toString() ?? '',
      'weaknesses': maps(card['weaknesses']),
      'resistances': maps(card['resistances']),
      'ancientTrait': card['ancientTrait'] is Map
          ? Map<String, dynamic>.from(card['ancientTrait'] as Map)
          : null,
      'rulesLoaded': true,
    };
  }

  /// Fetches the printed text / rules fields for an existing Pokémon card.
  Future<Map<String, dynamic>?> getPokemonRules(
    String id, {
    String language = 'en',
  }) async {
    if (id.trim().isEmpty) return null;
    try {
      final response = await _getWithRetry(
        Uri.parse('${_apiBase(language)}/cards/$id'),
      );
      if (response.statusCode != 200) return null;
      final card = jsonDecode(response.body);
      if (card is! Map) return null;
      return <String, dynamic>{
        'id': card['id'] ?? id,
        'name': card['name'] ?? '',
        'game': 'pokemon',
        'language': language,
        'pokemonRules': _pokemonRulesFields(card),
      };
    } catch (e) {
      print('Pokemon rules error ($language): $e');
      return null;
    }
  }

  List<Map<String, dynamic>> _variantsFromDetailed(
    dynamic card,
    String baseImage,
  ) {
    if (card is! Map) return <Map<String, dynamic>>[];
    final result = <Map<String, dynamic>>[];
    final seen = <String>{};
    final detailed = card['variants_detailed'];
    final baseIsHolo = tcgdexCardBaseIsHolo(card);

    if (detailed is List) {
      for (final raw in detailed) {
        if (raw is! Map) continue;
        final type = (raw['type'] ?? '').toString().trim().toLowerCase();
        if (type.isEmpty) continue;
        final foil = (raw['foil'] ?? '').toString().trim().toLowerCase();
        final stamps = raw['stamp'] is List
            ? (raw['stamp'] as List).map((stamp) => stamp.toString()).toList()
            : <String>[];
        final finish = _variantFinish(type, foil);
        if (finish.isEmpty) continue;
        final id = (raw['variantId'] ?? '${type}_${foil}_${stamps.join('_')}')
            .toString();
        if (!seen.add(id)) continue;

        final rawPricing = raw['pricing'];
        // Variants sometimes have no pricing object of their own; use the
        // card's top-level pricing so the finish picker still shows prices.
        var pricing = rawPricing is Map && rawPricing.isNotEmpty
            ? rawPricing
            : card['pricing'];
        var price = _variantPrice(
          pricing,
          finish,
          foil: foil,
          preferBaseForHolo: baseIsHolo,
        );
        // A variant pricing object can contain only null values (common for
        // alternate foils such as Cracked Ice); fall back to the card's base
        // pricing instead of showing "price unknown".
        final topPricing = card['pricing'];
        if (price <= 0 &&
            topPricing is Map &&
            !identical(topPricing, pricing)) {
          final topPrice = _variantPrice(
            topPricing,
            finish,
            foil: foil,
            preferBaseForHolo: baseIsHolo,
          );
          if (topPrice > 0) {
            pricing = topPricing;
            price = topPrice;
          }
        }
        final cardmarket = pricing is Map ? pricing['cardmarket'] : null;
        final tcgplayer = pricing is Map ? pricing['tcgplayer'] : null;
        final tcgplayerId = raw['thirdParty'] is Map
            ? (raw['thirdParty'] as Map)['tcgplayer']
            : null;
        // Every finish of a card shares its artwork. TCGplayer variant product
        // ids can point to a different card for alternate foils (for example
        // Cracked Ice Alolan Ninetales -> a Lycanroc image), so keep the
        // canonical TCGdex image and only use TCGplayer as a fallback when the
        // base image is missing.
        final base = baseImage.trim();
        final fallbackImage = type != 'normal' && tcgplayerId != null
            ? 'https://product-images.tcgplayer.com/fit-in/600x600/$tcgplayerId.jpg'
            : '';
        final image = base.isNotEmpty ? base : fallbackImage;

        result.add(<String, dynamic>{
          'id': id,
          'finish': finish,
          'label': _variantLabel(finish, stamps, foil),
          'price': price,
          'priceSource': cardmarket is Map && price > 0
              ? 'cardmarket'
              : (tcgplayer is Map && price > 0 ? 'tcgplayer' : ''),
          'priceCurrency': cardmarket is Map
              ? (cardmarket['unit'] ?? 'EUR').toString()
              : 'USD',
          'image': image,
          'type': type,
          'foil': foil,
          'stamp': stamps,
          'priceHistory': _variantHistory(cardmarket, type),
        });
      }
    }

    // Some cards only expose the simple variants flags.
    if (result.isEmpty) {
      final flags = card['variants'];
      if (flags is Map) {
        for (final entry in const <List<String>>[
          ['normal', 'normal'],
          ['reverse', 'reverse'],
          ['holo', 'holo'],
          ['firstEdition', 'firstEdition'],
        ]) {
          if (flags[entry[0]] != true) continue;
          final finish = entry[1];
          final price = _variantPrice(
            card['pricing'],
            finish,
            preferBaseForHolo: baseIsHolo,
          );
          final pricing = card['pricing'];
          final cardmarket = pricing is Map ? pricing['cardmarket'] : null;
          result.add(<String, dynamic>{
            'id': 'legacy_$finish',
            'finish': finish,
            'label': _variantLabel(finish, const <String>[]),
            'price': price,
            'priceSource': price > 0 ? 'cardmarket' : '',
            'priceCurrency': cardmarket is Map
                ? (cardmarket['unit'] ?? 'EUR').toString()
                : 'USD',
            'image': baseImage,
            'type': finish,
            'foil': '',
            'stamp': const <String>[],
            'priceHistory': _variantHistory(cardmarket, finish),
          });
        }
      }
    }

    // Pricing data often knows about foil printings that TCGdex forgot to
    // list in variants/variants_detailed (Sun & Moon base set reports
    // reverse=false even though TCGplayer sells reverse-holofoil).
    final pricing = card['pricing'];
    for (final finish in tcgdexPricingFinishHints(pricing)) {
      if (result.any((variant) => variant['finish'] == finish)) continue;
      final price = _variantPrice(pricing, finish);
      final cardmarket = pricing is Map ? pricing['cardmarket'] : null;
      final tcgplayer = pricing is Map ? pricing['tcgplayer'] : null;
      final hasCardmarketPrice =
          cardmarket is Map &&
          _priceFromPricing(<String, dynamic>{'cardmarket': cardmarket}) > 0 &&
          (finish == 'normal' ||
              _priceNumber(cardmarket['avg-holo']) > 0 ||
              _priceNumber(cardmarket['trend-holo']) > 0 ||
              _priceNumber(cardmarket['low-holo']) > 0 ||
              _priceNumber(cardmarket['avg1-holo']) > 0 ||
              _priceNumber(cardmarket['avg7-holo']) > 0 ||
              _priceNumber(cardmarket['avg30-holo']) > 0);
      result.add(<String, dynamic>{
        'id': 'pricing_$finish',
        'finish': finish,
        'label': _variantLabel(finish, const <String>[]),
        'price': price,
        'priceSource': hasCardmarketPrice && price > 0
            ? 'cardmarket'
            : (tcgplayer is Map && price > 0 ? 'tcgplayer' : ''),
        'priceCurrency': hasCardmarketPrice
            ? (cardmarket['unit'] ?? 'EUR').toString()
            : 'USD',
        'image': baseImage,
        'type': finish,
        'foil': '',
        'stamp': const <String>[],
        'priceHistory': _variantHistory(
          hasCardmarketPrice ? cardmarket : null,
          finish,
        ),
      });
    }
    return result;
  }

  Map<String, dynamic>? _primaryVariant(
    List<Map<String, dynamic>> variants,
    String finish,
  ) {
    if (variants.isEmpty) return null;

    // Prefer the base printing. A "cosmos" or "set logo" variant is an
    // alternate version, not the default card someone scans.
    for (final preferred in const ['normal', 'holo', 'reverse']) {
      final plain = variants
          .where(
            (variant) =>
                variant['finish'] == preferred &&
                (variant['stamp'] as List).isEmpty &&
                (variant['foil'] as String).isEmpty,
          )
          .toList();
      if (plain.isNotEmpty) return plain.first;
    }

    // If there is no plain base variant, use the special foil variant.
    for (final preferred in const [
      'gold',
      'rainbow',
      'cosmos',
      'textured',
      'etched',
      'firstEdition',
      'foil',
    ]) {
      final matching = variants
          .where((variant) => variant['finish'] == preferred)
          .toList();
      if (matching.isEmpty) continue;
      final unstamped = matching
          .where((variant) => (variant['stamp'] as List).isEmpty)
          .toList();
      return unstamped.isNotEmpty ? unstamped.first : matching.first;
    }

    final matching = variants
        .where((variant) => variant['finish'] == finish)
        .toList();
    final pool = matching.isEmpty ? variants : matching;
    final unstamped = pool
        .where((variant) => (variant['stamp'] as List).isEmpty)
        .toList();
    return unstamped.isNotEmpty ? unstamped.first : pool.first;
  }

  String _variantFinish(String type, String foil) {
    // The base printing type (normal / reverse / holo) decides the finish;
    // the foil field carries the special pattern (Poké Ball, Master Ball,
    // etched...) which is shown in the variant label.
    final fromType = _finishFromFoil(type);
    if (fromType.isNotEmpty) return fromType;
    return _finishFromFoil(foil);
  }

  String _variantLabel(String finish, List<String> stamps, [String foil = '']) {
    var label = switch (finish) {
      'normal' => 'Normal',
      'reverse' => 'Reverse Holo',
      'holo' => 'Holo',
      'foil' => 'Foil',
      'cosmos' => 'Cosmos',
      'textured' => 'Texture',
      'rainbow' => 'Rainbow',
      'gold' => 'Gold',
      'etched' => 'Etched',
      'firstEdition' => '1st Edition',
      _ => finish,
    };
    if (stamps.contains('1st-edition')) {
      label = finish == 'holo' ? '1st Edition Holo' : '1st Edition';
    }
    if (stamps.contains('set-logo')) {
      label = '$label (set logo)';
    } else if (stamps.contains('pre-release')) {
      label = '$label (pre-release)';
    } else if (stamps.isNotEmpty) {
      label = '$label (${stamps.first.replaceAll('-', ' ')})';
    }
    final pattern = _foilPatternLabel(foil);
    if (pattern.isNotEmpty &&
        !label.toLowerCase().contains(pattern.toLowerCase())) {
      if (finish == 'normal' || finish.isEmpty) {
        label = pattern;
      } else {
        label = '$label – $pattern';
      }
    }
    return label;
  }

  /// Human label for the extra foil pattern in TCGdex `variants_detailed`
  /// (Poké Ball / Master Ball reverse holos, etched and other special foils).
  String _foilPatternLabel(String raw) {
    final foil = raw.toLowerCase().trim();
    return switch (foil) {
      '' ||
      'normal' ||
      'nonfoil' ||
      'non-foil' ||
      'holo' ||
      'holofoil' ||
      'reverse' ||
      'reverse holo' ||
      'reverseholofoil' ||
      'foil' => '',
      'pokeball' || 'poke-ball' || 'poke ball' => 'Poké Ball',
      'masterball' || 'master-ball' || 'master ball' => 'Master Ball',
      'etched' || 'etched foil' => 'Etched',
      'cracked-ice' || 'crackedice' || 'cracked ice' => 'Cracked Ice',
      'cosmos' || 'cosmos holo' => 'Cosmos',
      'rainbow' || 'rainbow rare' || 'rainbow foil' => 'Rainbow',
      'gold' || 'gold card' || 'gold foil' => 'Gold',
      'textured' || 'texture' || 'textured foil' => 'Texture',
      'galaxy' => 'Galaxy',
      'sparkle' || 'sparkling' => 'Sparkle',
      'league' || 'league stamp' => 'League',
      'prerelease' || 'pre-release' => 'Prerelease',
      'staff' => 'Staff',
      _ => _titleWords(foil.replaceAll('-', ' ').replaceAll('_', ' ')),
    };
  }

  String _titleWords(String value) {
    return value
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .map((word) => word[0].toUpperCase() + word.substring(1))
        .join(' ');
  }

  double _variantPrice(
    dynamic pricing,
    String finish, {
    String foil = '',
    bool preferBaseForHolo = false,
  }) {
    return tcgdexPriceFromPricing(
      pricing,
      finish,
      foil: foil,
      preferBaseForHolo: preferBaseForHolo,
    );
  }

  List<Map<String, dynamic>> _variantHistory(dynamic cardmarket, String type) {
    if (cardmarket is! Map) return <Map<String, dynamic>>[];
    final useHolo = type != 'normal';
    final now = DateTime.now().toUtc();
    final byDate = <String, Map<String, dynamic>>{};

    void addPoint(int daysAgo, dynamic value) {
      final price = _number(value);
      if (price <= 0) return;
      final date = now.subtract(Duration(days: daysAgo));
      final key = date.toIso8601String().substring(0, 10);
      byDate[key] = <String, dynamic>{
        'date': key,
        'price': price,
        'source': 'cardmarket',
      };
    }

    double field(String base) {
      final primary = _number(cardmarket[useHolo ? '$base-holo' : base]);
      if (primary > 0) return primary;
      return _number(cardmarket[useHolo ? base : '$base-holo']);
    }

    addPoint(30, field('avg30'));
    addPoint(7, field('avg7'));
    addPoint(1, field('avg1'));
    final average = field('avg');
    final trend = field('trend');
    addPoint(0, average > 0 ? average : trend);

    return byDate.values.toList()
      ..sort((a, b) => (a['date'] as String).compareTo(b['date'] as String));
  }

  double _number(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? 0;
  }

  dynamic _bestCardmarketPricing(dynamic card) {
    if (card is! Map) return null;
    final pricing = card['pricing'];
    if (pricing is Map && pricing['cardmarket'] is Map) {
      return pricing['cardmarket'];
    }
    final variants = card['variants_detailed'];
    if (variants is List) {
      for (final variant in variants) {
        if (variant is! Map) continue;
        final variantPricing = variant['pricing'];
        if (variantPricing is Map && variantPricing['cardmarket'] is Map) {
          return variantPricing['cardmarket'];
        }
      }
    }
    return null;
  }

  double _priceFromPricing(dynamic pricing) {
    if (pricing is! Map) return 0;

    final cardmarket = pricing['cardmarket'];
    if (cardmarket is Map) {
      final average = (cardmarket['avg'] as num?)?.toDouble() ?? 0;
      final trend = (cardmarket['trend'] as num?)?.toDouble() ?? 0;
      final low = (cardmarket['low'] as num?)?.toDouble() ?? 0;
      if (average > 0) return average;
      if (trend > 0) return trend;
      if (low > 0) return low;
    }

    final tcgplayer = pricing['tcgplayer'];
    if (tcgplayer is Map) {
      final average = (tcgplayer['avg'] as num?)?.toDouble() ?? 0;
      final market = (tcgplayer['market'] as num?)?.toDouble() ?? 0;
      final low = (tcgplayer['low'] as num?)?.toDouble() ?? 0;
      if (average > 0) return average;
      if (market > 0) return market;
      if (low > 0) return low;
    }
    return 0;
  }

  String _priceSourceForCard(dynamic card) {
    if (card is! Map) return '';

    var hasTcgplayer = false;
    bool hasCardmarket(dynamic pricing) {
      if (pricing is! Map) return false;
      final cardmarket = pricing['cardmarket'];
      if (cardmarket is! Map) return false;
      return _priceFromPricing(<String, dynamic>{'cardmarket': cardmarket}) > 0;
    }

    void inspect(dynamic pricing) {
      if (pricing is! Map) return;
      if (hasCardmarket(pricing)) return;
      final tcgplayer = pricing['tcgplayer'];
      if (tcgplayer is Map &&
          _priceFromPricing(<String, dynamic>{'tcgplayer': tcgplayer}) > 0) {
        hasTcgplayer = true;
      }
    }

    final pricing = card['pricing'];
    if (hasCardmarket(pricing)) return 'cardmarket';
    inspect(pricing);

    final variants = card['variants_detailed'];
    if (variants is List) {
      for (final variant in variants) {
        if (variant is! Map) continue;
        final variantPricing = variant['pricing'];
        if (hasCardmarket(variantPricing)) return 'cardmarket';
        inspect(variantPricing);
      }
    }
    return hasTcgplayer ? 'tcgplayer' : '';
  }

  List<String> _finishesFromVariants(
    dynamic variants, [
    dynamic variantsDetailed,
    dynamic pricing,
  ]) {
    final finishes = <String>[];

    // TCGdex exposes the actual foil style in variants_detailed. This is where
    // gold, rainbow, cosmos and textured cards differ from a plain holo card.
    if (variantsDetailed is List) {
      for (final variant in variantsDetailed) {
        if (variant is! Map) continue;
        final foil = _finishFromFoil(variant['foil']);
        if (foil.isNotEmpty) finishes.add(foil);
        final type = _finishFromFoil(variant['type']);
        if (type.isNotEmpty) finishes.add(type);
      }
    }

    if (variants is Map) {
      if (variants['rainbow'] == true || variants['rainbowRare'] == true) {
        finishes.add('rainbow');
      }
      if (variants['gold'] == true || variants['goldCard'] == true) {
        finishes.add('gold');
      }
      if (variants['cosmos'] == true) finishes.add('cosmos');
      if (variants['textured'] == true || variants['texture'] == true) {
        finishes.add('textured');
      }
      if (variants['holo'] == true || variants['holofoil'] == true) {
        finishes.add('holo');
      }
      if (variants['reverse'] == true) finishes.add('reverse');
      if (variants['firstEdition'] == true) finishes.add('firstEdition');
      if (variants['normal'] == true) finishes.add('normal');
    }

    for (final finish in tcgdexPricingFinishHints(pricing)) {
      finishes.add(finish);
    }

    return finishes.toSet().toList();
  }

  String _finishFromFoil(dynamic value) {
    final foil = (value ?? '').toString().toLowerCase().trim();
    if (foil.isEmpty) return '';
    if (foil == 'rainbow' || foil == 'rainbow rare') return 'rainbow';
    if (foil == 'gold' || foil == 'gold card') return 'gold';
    if (foil == 'cosmos') return 'cosmos';
    if (foil == 'textured' || foil == 'texture') return 'textured';
    if (foil == 'etched') return 'etched';
    if (foil == 'reverse' || foil == 'reverse holo') return 'reverse';
    if (foil == 'holo' || foil == 'holofoil') return 'holo';
    if (foil == 'foil') return 'foil';
    if (foil == 'normal' || foil == 'nonfoil') return 'normal';
    if (foil == 'firstedition' || foil == 'first edition')
      return 'firstEdition';
    return '';
  }

  String _primaryFinish(
    dynamic variants, [
    dynamic variantsDetailed,
    dynamic pricing,
  ]) {
    final finishes = _finishesFromVariants(variants, variantsDetailed, pricing);
    for (final preferred in const [
      'rainbow',
      'gold',
      'cosmos',
      'textured',
      'etched',
      'holo',
      'foil',
      'normal',
      'reverse',
      'firstEdition',
    ]) {
      if (finishes.contains(preferred)) return preferred;
    }
    return '';
  }

  /// Chinese TCGdex entries sometimes have no image. Try the same card name and
  /// local number in the other CJK endpoints before falling back to a placeholder.
  Future<String> _resolveImage(dynamic card, String language) async {
    final image = card['image']?.toString() ?? '';
    if (image.isNotEmpty) return '$image/high.webp';

    final name = card['name']?.toString() ?? '';
    final localId = card['localId']?.toString() ?? '';
    if (name.isEmpty || localId.isEmpty) return '';

    for (final alternate in const ['zh-tw', 'ja', 'zh-cn']) {
      if (alternate == language) continue;
      try {
        final response = await _getWithRetry(
          Uri.parse(
            '${_apiBase(alternate)}/cards?name=${Uri.encodeComponent(name)}',
          ),
        );
        if (response.statusCode != 200) continue;
        final cards = jsonDecode(response.body);
        if (cards is! List) continue;
        for (final candidate in cards) {
          if (candidate is! Map) continue;
          if (candidate['localId']?.toString() != localId) continue;
          final candidateImage = candidate['image']?.toString() ?? '';
          if (candidateImage.isNotEmpty) return '$candidateImage/high.webp';
        }
      } catch (_) {
        // A missing alternate image must never prevent the card from loading.
      }
    }

    // TCGdex occasionally has a card entry without an image (e.g. the SVE
    // basic energy set). Fall back to the Pokémon TCG API image CDN.
    final setMap = card['set'];
    final setId = setMap is Map
        ? (setMap['id']?.toString() ?? '')
        : _setIdFromCardId(card['id']?.toString() ?? '');
    final fallback = await _pokemonTcgImage(setId, localId);
    if (fallback.isNotEmpty) return fallback;
    return '';
  }

  Future<String> _pokemonTcgImage(
    String setId,
    String localId, {
    String abbreviation = '',
  }) async {
    final rawNumber = localId.replaceFirst(RegExp(r'^0+'), '');
    final number = rawNumber.isEmpty ? localId : rawNumber;
    if (setId.isEmpty || number.isEmpty) return '';
    const headers = {'User-Agent': 'RaritioTCG/1.0'};
    final apiSetId = pokemonTcgApiSetId(setId, abbreviation: abbreviation);
    final candidates = <String>[
      if (apiSetId.isNotEmpty) apiSetId,
      setId,
      if (setId.contains('.'))
        setId
            .toLowerCase()
            .replaceAllMapped(RegExp(r'(?<=[a-z])0+(\d)'), (m) => m.group(1)!)
            .replaceAll('.5', 'pt5')
            .replaceAll('.', ''),
      if (abbreviation.trim().isNotEmpty &&
          abbreviation.trim().toLowerCase() != apiSetId.toLowerCase())
        abbreviation.trim().toLowerCase(),
    ];
    for (final candidate in candidates.toSet()) {
      final direct =
          'https://images.pokemontcg.io/$candidate/${number}_hires.png';
      try {
        final response = await http
            .head(Uri.parse(direct), headers: headers)
            .timeout(const Duration(seconds: 6));
        if (response.statusCode == 200) return direct;
      } catch (_) {}
    }
    try {
      final query = 'set.id:$apiSetId number:$number';
      final response = await http
          .get(
            Uri.parse(
              'https://api.pokemontcg.io/v2/cards?q=${Uri.encodeComponent(query)}&pageSize=1',
            ),
            headers: headers,
          )
          .timeout(const Duration(seconds: 8));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final list = data is Map ? data['data'] : null;
        if (list is List && list.isNotEmpty && list.first is Map) {
          final images = (list.first as Map)['images'];
          if (images is Map) {
            final large = images['large']?.toString() ?? '';
            if (large.isNotEmpty) return large;
            final small = images['small']?.toString() ?? '';
            if (small.isNotEmpty) return small;
          }
        }
      }
    } catch (_) {}
    return '';
  }

  /// Cardmarket exposes 30/7/1-day averages, not a daily series. They give the
  /// price chart a useful starting trend until local snapshots accumulate.
  List<Map<String, dynamic>> _priceHistoryFromCardmarket(dynamic pricing) {
    if (pricing is! Map) return <Map<String, dynamic>>[];

    final now = DateTime.now().toUtc();
    final byDate = <String, Map<String, dynamic>>{};

    void addPoint(int daysAgo, dynamic value) {
      final price = (value as num?)?.toDouble() ?? 0.0;
      if (price <= 0) return;
      final date = now.subtract(Duration(days: daysAgo));
      final key = date.toIso8601String().substring(0, 10);
      byDate[key] = <String, dynamic>{
        'date': key,
        'price': price,
        'source': 'cardmarket',
      };
    }

    addPoint(30, pricing['avg30']);
    addPoint(7, pricing['avg7']);
    addPoint(1, pricing['avg1']);

    final average = (pricing['avg'] as num?)?.toDouble() ?? 0.0;
    final trend = (pricing['trend'] as num?)?.toDouble() ?? 0.0;
    addPoint(0, average > 0 ? average : trend);

    final points = byDate.values.toList()
      ..sort((a, b) => (a['date'] as String).compareTo(b['date'] as String));
    return points;
  }

  /// Searches Scryfall for MTG cards.
  ///
  /// [setCode] and [collectorNumber] come from the printed bottom line of the
  /// card (e.g. "L 0314  HOB • EN"). Scryfall's default search collapses every
  /// card to one representative printing and hides tokens/extra cards, which
  /// is why alternate arts (Full Art, Borderless, Bundle…) and token/helper
  /// cards were previously missing. We ask for all printings plus extras, pin
  /// the exact set+number when known and keep only name matches so a generic
  /// word like "Plains" cannot return unrelated cards.
  Future<List<Map<String, dynamic>>> searchMtg(
    String query, {
    String setCode = '',
    String collectorNumber = '',
  }) async {
    _mtgRateLimited = false;
    try {
      final apiUri = Uri.parse(mtgApiBase);
      if (_isBackedOff(apiUri)) {
        final until = _backoffUntil[apiUri.host];
        final remaining = until?.difference(DateTime.now());
        if (remaining != null &&
            remaining <= const Duration(milliseconds: 1500)) {
          await Future.delayed(remaining);
          _backoffUntil.remove(apiUri.host);
        } else {
          _mtgRateLimited = true;
          return [];
        }
      }
      final headers = {
        'User-Agent': 'RaritioTCG/1.0',
        'Accept': 'application/json',
      };
      final cleanQuery = _mtgCleanQuery(query);
      final hints = _mtgCollectorHints(query);
      final wantedSet = _normalizeMtgSet(
        setCode.isNotEmpty ? setCode : (hints.setCode ?? ''),
      );
      final wantedNumber = _normalizeMtgNumber(
        collectorNumber.isNotEmpty ? collectorNumber : (hints.number ?? ''),
      );
      final nameQuery = cleanQuery.isNotEmpty ? cleanQuery : query.trim();
      if (nameQuery.isEmpty && wantedNumber.isEmpty) return [];

      final cards = <Map<String, dynamic>>[];
      final seen = <String>{};

      Future<void> addResponse(
        http.Response response, {
        String? requireName,
        bool requireExact = false,
      }) async {
        if (response.statusCode == 429) {
          _mtgRateLimited = true;
          return;
        }
        if (response.statusCode != 200) return;
        final data = jsonDecode(response.body);
        if (data is! Map || data['data'] is! List) return;
        for (final raw in data['data'] as List) {
          if (raw is! Map) continue;
          final id = raw['id']?.toString() ?? '';
          if (id.isEmpty || seen.contains(id)) continue;
          final cardName = raw['name']?.toString() ?? '';
          if (requireExact) {
            if (requireName != null &&
                requireName.isNotEmpty &&
                !_mtgExactNameMatches(cardName, requireName)) {
              continue;
            }
          } else if (requireName != null &&
              requireName.isNotEmpty &&
              !_mtgNameMatches(cardName, requireName)) {
            continue;
          }
          seen.add(id);
          cards.add(_mtgCardMap(raw));
        }
      }

      Future<void> searchExact() async {
        if (wantedSet.isEmpty || wantedNumber.isEmpty) return;
        final q = 'set:$wantedSet number:$wantedNumber';
        final uri = Uri.parse(
          '$mtgApiBase/cards/search?q=${Uri.encodeComponent(q)}'
          '&unique=prints&include_extras=true',
        );
        try {
          final response = await _getWithRetry(uri, headers: headers);
          await addResponse(
            response,
            requireName: nameQuery,
            requireExact: true,
          );
        } catch (_) {
          // Network failure / timeout: do not fan out into more slow lookups.
          _mtgRateLimited = true;
        }
      }

      // Exact printing first (full-art lands, alternate treatments, promos…).
      await searchExact();
      if (_mtgRateLimited && cards.isEmpty) return cards;

      // When the printed set + collector number already resolved the exact
      // card, skip the broader name search: it costs another network round
      // trip and only adds other printings/treatments. Fall back to the name
      // search when the exact lookup failed (e.g. OCR misread a digit) or
      // when no set/number was available.
      if (nameQuery.isNotEmpty && cards.isEmpty) {
        Future<void> searchNameQuery(String q) async {
          final uri = Uri.parse(
            '$mtgApiBase/cards/search?q=${Uri.encodeComponent(q)}'
            '&unique=prints&include_extras=true&order=released',
          );
          try {
            final response = await _getWithRetry(uri, headers: headers);
            await addResponse(response, requireName: nameQuery);
          } catch (_) {
            _mtgRateLimited = true;
          }
        }

        // Prefer the scanned set: it keeps alternate treatments (Full Art,
        // Borderless, Bundle) but avoids fetching every historical printing
        // of common names like Plains/Island. Fall back to all sets when the
        // set-filtered search finds nothing (e.g. tokens living in THOB).
        if (wantedSet.isNotEmpty) {
          await searchNameQuery('$nameQuery set:$wantedSet');
          if (_mtgRateLimited && cards.isEmpty) return cards;
        }
        if (wantedSet.isEmpty || cards.isEmpty) {
          await searchNameQuery(nameQuery);
        }
      }

      return cards;
    } catch (e) {
      print("MTG search error: $e");
    }
    return [];
  }

  static String _mtgCleanQuery(String raw) {
    var text = raw.trim();
    // Drop trailing OCR collector number / set marker, and rules-text stats
    // such as "6/6" that the generic parser may append to a title.
    text = text.replaceAll(RegExp(r'\s+\d{1,3}\s*/\s*\d{1,3}\s*$'), '');
    text = text.replaceAll(
      RegExp(r'\s+(?:[CLURMPHS]\s*)?\d{2,4}\s*$', caseSensitive: false),
      '',
    );
    text = text.replaceAll(
      RegExp(
        r'\s+[A-Za-z]{2,4}\s+(?:EN|DE|FR|IT|ES|JA|KO|ZH)\s*$',
        caseSensitive: false,
      ),
      '',
    );
    text = text.replaceAll(RegExp(r'^[!]+'), '').trim();
    return text;
  }

  static ({String? setCode, String? number}) _mtgCollectorHints(String raw) {
    final normalized = raw
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9]+'), ' ')
        .trim();
    String? setCode;
    String? number;
    final setMatch = RegExp(
      r'(?:^|\s)([A-Z]{2,4}[0-9]?)\s+(?:[A-Z]{1,3}\s+)?EN(?=\s|$)',
    ).firstMatch(normalized);
    if (setMatch != null) setCode = setMatch.group(1);
    final numMatch = RegExp(r'(?:^|\s)(?:[CLURMPHS]\s*)?(\d{2,4})(?=\s|$)')
        .allMatches(normalized);
    for (final match in numMatch) {
      final digits = match.group(1)!;
      final value = int.tryParse(digits);
      if (value == null || value <= 0 || value > 999) continue;
      number = _normalizeMtgNumber(digits);
      break;
    }
    return (setCode: setCode, number: number);
  }

  static String _normalizeMtgSet(String code) {
    final value = code.trim().toLowerCase();
    if (value.length < 2 || value.length > 5) return '';
    if (!RegExp(r'^[a-z0-9]+$').hasMatch(value)) return '';
    return value;
  }

  static String _normalizeMtgNumber(String number) {
    final digits = number.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return '';
    final value = int.tryParse(digits);
    if (value == null || value <= 0 || value > 999) return '';
    return value.toString();
  }

  static String _mtgNormalizeName(String value) {
    // OCR often drops apostrophes ("Enchanted Rivers Grasp"); removing them on
    // both sides makes "River's" and "Rivers" compare equal.
    return value
        .toLowerCase()
        .replaceAll('’', "'")
        .replaceAll("'", '')
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static bool _mtgExactNameMatches(String cardName, String queryName) {
    final full = _mtgNormalizeName(cardName);
    final front = _mtgNormalizeName(cardName.split('//').first);
    final query = _mtgNormalizeName(queryName);
    if (query.isEmpty) return true;
    return full == query || front == query;
  }

  static bool _mtgNameMatches(String cardName, String queryName) {
    final full = _mtgNormalizeName(cardName);
    final front = _mtgNormalizeName(cardName.split('//').first);
    final query = _mtgNormalizeName(queryName);
    if (query.isEmpty) return true;
    if (full == query || front == query) return true;
    if (full.contains(query) || front.contains(query)) return true;
    if (query.contains(full) || query.contains(front)) return true;
    return false;
  }

  /// Reloads the Scryfall image for a stored MTG card id.
  String _categoryFromApi(dynamic value) {
    switch ((value ?? '').toString().toLowerCase()) {
      case 'trainer':
        return 'trainer';
      case 'energy':
        return 'energy';
      default:
        return 'pokemon';
    }
  }

  Future<String?> getMtgImage(String id) async {
    if (id.trim().isEmpty) return null;
    try {
      final response = await _getWithRetry(
        Uri.parse('$mtgApiBase/$id'),
        headers: {'User-Agent': 'RaritioTCG/1.0', 'Accept': 'application/json'},
      );
      if (response.statusCode != 200) return null;
      final card = jsonDecode(response.body);
      final image = _mtgImage(card);
      return image.isEmpty ? null : image;
    } catch (e) {
      print("MTG image error: $e");
      return null;
    }
  }

  String _mtgImage(dynamic card) {
    if (card is! Map) return '';
    final images = card['image_uris'];
    if (images is Map) {
      final large = images['large']?.toString() ?? '';
      if (large.isNotEmpty) return large;
      final normal = images['normal']?.toString() ?? '';
      if (normal.isNotEmpty) return normal;
    }
    final faces = card['card_faces'];
    if (faces is List) {
      for (final face in faces) {
        if (face is! Map) continue;
        final faceImages = face['image_uris'];
        if (faceImages is! Map) continue;
        final large = faceImages['large']?.toString() ?? '';
        if (large.isNotEmpty) return large;
        final normal = faceImages['normal']?.toString() ?? '';
        if (normal.isNotEmpty) return normal;
      }
    }
    return '';
  }

  String _mtgTreatment(dynamic card) {
    if (card is! Map) return 'Normal';
    final layout = card['layout']?.toString().toLowerCase() ?? '';
    final setName = card['set_name']?.toString().toLowerCase() ?? '';
    if (layout == 'token' || setName.contains('token')) return 'Token';
    final promos = card['promo_types'] is List
        ? (card['promo_types'] as List)
              .map((e) => e.toString().toLowerCase())
              .toList()
        : const <String>[];
    if (promos.contains('bundle')) return 'Bundle';
    final effects = card['frame_effects'] is List
        ? (card['frame_effects'] as List)
              .map((e) => e.toString().toLowerCase())
              .toList()
        : const <String>[];
    if (promos.contains('gilded')) return 'Gilded';
    if (effects.contains('retro') || card['frame']?.toString() == '1997') {
      return 'Retro Frame';
    }
    if (card['full_art'] == true) return 'Full Art';
    if (card['border_color']?.toString() == 'borderless') return 'Borderless';
    if (effects.contains('showcase')) return 'Showcase';
    if (effects.contains('extendedart')) return 'Extended Art';
    if (layout == 'adventure') return 'Adventure';
    return 'Normal';
  }

  Map<String, dynamic> _mtgRulesFields(dynamic card) {
    if (card is! Map) return const <String, dynamic>{};
    final keywords = card['keywords'] is List
        ? (card['keywords'] as List)
              .map((e) => e.toString())
              .where((e) => e.trim().isNotEmpty)
              .toList()
        : <String>[];
    final faces = <Map<String, dynamic>>[];
    if (card['card_faces'] is List) {
      for (final face in card['card_faces'] as List) {
        if (face is! Map) continue;
        faces.add(<String, dynamic>{
          'name': face['name']?.toString() ?? '',
          'typeLine': face['type_line']?.toString() ?? '',
          'manaCost': face['mana_cost']?.toString() ?? '',
          'oracleText': face['oracle_text']?.toString() ?? '',
          'flavorText': face['flavor_text']?.toString() ?? '',
          'power': face['power']?.toString() ?? '',
          'toughness': face['toughness']?.toString() ?? '',
          'loyalty': face['loyalty']?.toString() ?? '',
          'defense': face['defense']?.toString() ?? '',
        });
      }
    }
    return <String, dynamic>{
      'typeLine': card['type_line']?.toString() ?? '',
      'manaCost': card['mana_cost']?.toString() ?? '',
      'oracleText': card['oracle_text']?.toString() ?? '',
      'flavorText': card['flavor_text']?.toString() ?? '',
      'power': card['power']?.toString() ?? '',
      'toughness': card['toughness']?.toString() ?? '',
      'loyalty': card['loyalty']?.toString() ?? '',
      'defense': card['defense']?.toString() ?? '',
      'colors': card['colors'] is List
          ? (card['colors'] as List)
                .map((e) => e.toString().toUpperCase())
                .toList()
          : const <String>[],
      'colorIdentity': card['color_identity'] is List
          ? (card['color_identity'] as List)
                .map((e) => e.toString().toUpperCase())
                .toList()
          : const <String>[],
      'keywords': keywords,
      'layout': card['layout']?.toString() ?? '',
      'cardFaces': faces,
      // Needed by the MTG deck builder (mana curve, color identity, format
      // checks and aggregation across different printings).
      'manaValue': card['cmc'] is num
          ? (card['cmc'] as num).toDouble()
          : double.tryParse((card['cmc'] ?? '').toString()) ?? 0.0,
      'legalities': card['legalities'] is Map
          ? Map<String, dynamic>.from(card['legalities'] as Map)
          : const <String, dynamic>{},
      'oracleId': card['oracle_id']?.toString() ?? '',
      // Metadata lets older saved MTG cards fill a missing edition after
      // opening "Popis karty" (and keeps the set picker complete).
      'set': card['set_name']?.toString() ?? '',
      'setId': card['set']?.toString() ?? '',
      'rarity': card['rarity']?.toString() ?? '',
      'number': card['collector_number']?.toString() ?? '',
      'artist': card['artist']?.toString() ?? '',
      'rulesLoaded': true,
    };
  }

  /// Batch-fetches Scryfall metadata for existing saved MTG cards (the deck
  /// builder needs mana value, color identity, oracle id and format
  /// legalities). Uses `/cards/collection` with up to 75 ids per request so a
  /// whole collection is enriched in a few polite calls and then cached in
  /// the saved state.
  Future<Map<String, Map<String, dynamic>>> getMtgCollectionInfo(
    List<String> ids,
  ) async {
    final result = <String, Map<String, dynamic>>{};
    final unique = <String>[];
    for (final raw in ids) {
      final id = raw.trim();
      if (id.isNotEmpty && !unique.contains(id)) unique.add(id);
    }
    for (var i = 0; i < unique.length; i += 75) {
      final end = i + 75 > unique.length ? unique.length : i + 75;
      final chunk = unique.sublist(i, end);
      final cards = await _postScryfallCollection(
        chunk.map((id) => <String, String>{'id': id}).toList(),
      );
      result.addAll(mtgCollectionInfoFromScryfall(cards));
    }
    return result;
  }

  Future<List<dynamic>> _postScryfallCollection(
    List<Map<String, String>> identifiers,
  ) async {
    if (identifiers.isEmpty) return const <dynamic>[];
    final uri = Uri.parse('$mtgApiBase/collection');
    final host = uri.host;
    for (var attempt = 0; attempt < 3; attempt++) {
      if (_isBackedOff(uri)) {
        final until = _backoffUntil[host];
        if (until != null) {
          final wait = until.difference(DateTime.now());
          if (wait > Duration.zero) await Future.delayed(wait);
        }
      }
      await _throttle(uri);
      try {
        final response = await http
            .post(
              uri,
              headers: const {
                'User-Agent': 'RaritioTCG/1.0',
                'Accept': 'application/json',
                'Content-Type': 'application/json',
              },
              body: jsonEncode(<String, dynamic>{'identifiers': identifiers}),
            )
            .timeout(const Duration(seconds: 10));
        final status = response.statusCode;
        if (status == 200) {
          _backoffUntil.remove(host);
          final decoded = jsonDecode(response.body);
          if (decoded is Map && decoded['data'] is List) {
            return decoded['data'] as List<dynamic>;
          }
          return const <dynamic>[];
        }
        if (status == 429) {
          final delay = _retryDelay(response, attempt);
          _backoffUntil[host] = DateTime.now().add(delay);
          if (attempt < 2) await Future.delayed(delay);
          continue;
        }
        if (status >= 500) {
          if (attempt < 2) {
            await Future.delayed(Duration(milliseconds: 600 * (attempt + 1)));
          }
          continue;
        }
        return const <dynamic>[];
      } catch (_) {
        if (attempt >= 2) return const <dynamic>[];
        await Future.delayed(Duration(milliseconds: 600 * (attempt + 1)));
      }
    }
    return const <dynamic>[];
  }

  /// Fetches oracle text and keywords for an existing MTG printing.
  Future<Map<String, dynamic>?> getMtgRules(String id) async {
    if (id.trim().isEmpty) return null;
    try {
      final response = await _getWithRetry(
        Uri.parse('$mtgApiBase/cards/${Uri.encodeComponent(id)}'),
        headers: {'User-Agent': 'RaritioTCG/1.0', 'Accept': 'application/json'},
      );
      if (response.statusCode != 200) return null;
      final card = jsonDecode(response.body);
      if (card is! Map) return null;
      return <String, dynamic>{
        'id': card['id'] ?? id,
        'name': card['name'] ?? '',
        'game': 'mtg',
        ..._mtgRulesFields(card),
      };
    } catch (e) {
      print('MTG rules error: $e');
      return null;
    }
  }

  Map<String, dynamic> _mtgCardMap(dynamic card) {
    final variants = _mtgVariants(card);
    final primary = _primaryMtgVariant(variants);
    final finish = (primary?['finish'] ?? 'normal').toString();
    final treatment = _mtgTreatment(card);
    return <String, dynamic>{
      ..._mtgRulesFields(card),
      'id': card['id'],
      'name': card['name'],
      'game': 'mtg',
      'language': 'en',
      'set': card['set_name'] ?? '',
      'setId': card['set'] ?? '',
      'setRelease': card['released_at'] ?? '',
      'imageUri': _mtgImage(card),
      'price': (primary?['price'] as num?)?.toDouble() ?? 0.0,
      'priceSource': 'scryfall',
      'priceCurrency': 'USD',
      'rarity': card['rarity'] ?? 'Unknown',
      'foil': finish != 'normal',
      'finish': finish,
      'finishes': variants.map((variant) => variant['finish']).toSet().toList(),
      'variants': variants,
      'variantId': primary?['id']?.toString() ?? '',
      'variantLabel': primary?['label']?.toString() ?? 'Normal',
      'number': card['collector_number'] ?? '',
      'artist': card['artist'] ?? '',
      'treatment': treatment,
      'fullArt': card['full_art'] == true,
      'borderless': card['border_color']?.toString() == 'borderless',
      'borderColor': card['border_color']?.toString() ?? '',
      'promoTypes': card['promo_types'] is List
          ? (card['promo_types'] as List).map((e) => e.toString()).toList()
          : const <String>[],
      'frameEffects': card['frame_effects'] is List
          ? (card['frame_effects'] as List).map((e) => e.toString()).toList()
          : const <String>[],
      'scryfallFrame': card['frame']?.toString() ?? '',
      'layout': card['layout']?.toString() ?? '',
      'cardType': 'mtg',
      'detailsLoaded': true,
    };
  }

  /// Scryfall lists available print finishes (nonfoil / foil / etched) with
  /// separate prices. Expose them as selectable variants like Pokémon cards.
  List<Map<String, dynamic>> _mtgVariants(dynamic card) {
    if (card is! Map) return <Map<String, dynamic>>[];
    final rawPrices = card['prices'];
    final prices = rawPrices is Map
        ? Map<String, dynamic>.from(rawPrices)
        : <String, dynamic>{};

    double priceOf(String key) {
      final raw = prices[key];
      if (raw is num) return raw.toDouble();
      if (raw is String) return double.tryParse(raw) ?? 0;
      return 0;
    }

    final rawFinishes = _mtgFinishes(card);
    if (rawFinishes.isEmpty) rawFinishes.add('nonfoil');
    final result = <Map<String, dynamic>>[];
    for (final raw in rawFinishes) {
      final finish = _mtgFinishName(raw);
      final label = switch (finish) {
        'normal' => 'Normal',
        'foil' => 'Foil',
        'etched' => 'Etched',
        'glossy' => 'Glossy',
        _ => _titleWords(raw.replaceAll('-', ' ')),
      };
      double price;
      if (raw == 'nonfoil') {
        price = priceOf('usd') > 0 ? priceOf('usd') : priceOf('usd_foil');
      } else if (raw == 'foil') {
        price = priceOf('usd_foil') > 0 ? priceOf('usd_foil') : priceOf('usd');
      } else if (raw == 'etched') {
        price = priceOf('usd_etched') > 0
            ? priceOf('usd_etched')
            : (priceOf('usd_foil') > 0 ? priceOf('usd_foil') : priceOf('usd'));
      } else {
        final specific = priceOf('usd_$raw');
        price = specific > 0 ? specific : priceOf('usd');
      }
      result.add(<String, dynamic>{
        'id': 'mtg_$raw',
        'finish': finish,
        'label': label,
        'price': price,
        'priceSource': price > 0 ? 'scryfall' : '',
        'priceCurrency': 'USD',
        'image': _mtgImage(card),
        'type': raw,
        'foil': '',
        'stamp': const <String>[],
        'priceHistory': const <Map<String, dynamic>>[],
      });
    }
    return result;
  }

  String _mtgFinishName(String raw) {
    return switch (raw.toLowerCase()) {
      'nonfoil' || 'normal' => 'normal',
      'foil' => 'foil',
      'etched' => 'etched',
      'glossy' => 'glossy',
      _ => raw.toLowerCase(),
    };
  }

  Map<String, dynamic>? _primaryMtgVariant(
    List<Map<String, dynamic>> variants,
  ) {
    if (variants.isEmpty) return null;
    for (final preferred in const ['normal', 'foil', 'etched', 'glossy']) {
      for (final variant in variants) {
        if (variant['finish'] == preferred) return variant;
      }
    }
    return variants.first;
  }

  List<String> _mtgFinishes(dynamic card) {
    final raw = card is Map ? card['finishes'] : null;
    if (raw is! List) return <String>[];
    return raw
        .map((finish) => finish.toString().toLowerCase())
        .where((finish) => finish.isNotEmpty)
        .toList();
  }
}
