import 'dart:convert';

import 'package:http/http.dart' as http;

/// Korean card catalogue fallback.
///
/// TCGdex only covers older Korean sets, so the official Korean set codes
/// (`SV6a`, `SV7`, ...) have no records there. The MIT-licensed
/// `type-null/PTCG-database` project scrapes the official Korean card site
/// (`pokemoncard.co.kr`) and stores one small JSON file per card:
///
///   `data_ko/<set>/<number>.json`
///
/// Cards are fetched on demand by the printed set code + collector number
/// (both come from the OCR pass over the bottom strip of the card), so the
/// app downloads only the card that was actually scanned.
class KoreanCardService {
  static const String rawBase =
      'https://raw.githubusercontent.com/type-null/PTCG-database/main/data_ko';
  static const String officialSearchUrl =
      'https://pokemoncard.co.kr/v2/ajax2_dev2';
  static const Duration _timeout = Duration(seconds: 12);

  KoreanCardService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  final Map<String, String> _resolvedFolders = {};
  final Map<String, Map<String, dynamic>> _cardCache = {};
  final Map<String, List<KoreanSiteHit>> _officialSearchCache = {};

  /// Looks up a Korean card by printed set code + collector number, with a
  /// Korean-name fallback against the official card site when OCR misreads or
  /// misses the tiny set code (for example `5y6a003/064c`, `svba`, or only
  /// `059/064U`).
  Future<List<Map<String, dynamic>>> search(
    String query, {
    String setCode = '',
    String collectorNumber = '',
  }) async {
    final set = setCode.trim().isNotEmpty
        ? setCode.trim()
        : extractKoreanSetCode(query);
    final rawNumber = collectorNumber.trim().isNotEmpty
        ? collectorNumber.trim()
        : extractKoreanNumber(query);
    final number = _fileNumber(rawNumber);
    if (set.isNotEmpty && number != null) {
      final card = await fetchCard(setCode: set, collectorNumber: number);
      if (card != null) return <Map<String, dynamic>>[koreanCardToCard(card)];
    }

    final baseName = extractKoreanCardName(query);
    if (baseName.isEmpty) return const [];
    final names = _koreanSearchNameVariants(baseName);
    for (final name in names) {
      final hits = await _searchOfficial(name, wantedNumber: number);
      if (hits.isEmpty) continue;

      var matched = number != null
          ? hits
                .where((hit) => _sameCollectorNumber(hit.number, number))
                .toList()
          : (set.isNotEmpty
                ? hits
                      .where((hit) => _setEditDistance(hit.folder, set) <= 3)
                      .toList()
                : List<KoreanSiteHit>.from(hits));
      if (matched.isEmpty) continue;

      if (set.isNotEmpty) {
        final indexed = <({KoreanSiteHit hit, int order})>[
          for (var i = 0; i < matched.length; i++) (hit: matched[i], order: i),
        ];
        indexed.sort((a, b) {
          final byDistance = _setEditDistance(
            a.hit.folder,
            set,
          ).compareTo(_setEditDistance(b.hit.folder, set));
          if (byDistance != 0) return byDistance;
          return a.order.compareTo(b.order);
        });
        matched = indexed.map((item) => item.hit).toList(growable: false);
      }

      // With neither a set code nor a collector number the site search can
      // return unrelated cards matching attack/flavour text, so verify the
      // fetched card name before accepting name-only hits.
      final verifyName = number == null && set.isEmpty;
      final normalizedName = _compactKoreanName(name);
      final found = <Map<String, dynamic>>[];
      final seenCards = <String>{};
      var attempts = 0;
      for (final hit in matched) {
        if (attempts >= 8 || found.length >= 3) break;
        attempts++;
        final card = await fetchCard(
          setCode: hit.folder,
          collectorNumber: hit.number,
        );
        if (card == null) continue;
        if (verifyName &&
            _compactKoreanName((card['name'] ?? '').toString()) !=
                normalizedName) {
          continue;
        }
        final mapped = koreanCardToCard(card);
        final key = '${mapped['setId']}/${mapped['number']}';
        if (seenCards.add(key)) {
          found.add(mapped);
          // With a set code or collector number the first matching card is
          // the exact printing; name-only lookups keep a few alternatives.
          if (!verifyName) return found;
        }
      }
      if (found.isNotEmpty) return found;
    }
    return const [];
  }

  Future<List<KoreanSiteHit>> _searchOfficial(
    String name, {
    String? wantedNumber,
  }) async {
    final cached = _officialSearchCache[name];
    var hits = cached ?? const <KoreanSiteHit>[];
    if (cached == null) {
      final first = await _fetchOfficialSearchPage(name, 0);
      if (first.isEmpty) return const [];
      hits = first;
      _officialSearchCache[name] = hits;
    }
    if (hits.isEmpty ||
        wantedNumber == null ||
        hits.any((hit) => _sameCollectorNumber(hit.number, wantedNumber))) {
      return hits;
    }
    // Newer cards can be beyond the first 30 results for popular names.
    for (final page in const [1, 2]) {
      final more = await _fetchOfficialSearchPage(name, page);
      if (more.isEmpty) break;
      final seen = hits.map((hit) => '${hit.folder}/${hit.number}').toSet();
      final merged = List<KoreanSiteHit>.from(hits);
      for (final hit in more) {
        if (seen.add('${hit.folder}/${hit.number}')) merged.add(hit);
      }
      hits = merged;
      _officialSearchCache[name] = hits;
      if (hits.any((hit) => _sameCollectorNumber(hit.number, wantedNumber))) {
        break;
      }
    }
    return hits;
  }

  Future<List<KoreanSiteHit>> _fetchOfficialSearchPage(
    String name,
    int page,
  ) async {
    try {
      final response = await _client
          .post(
            Uri.parse(officialSearchUrl),
            headers: const {
              'User-Agent': 'Mozilla/5.0 (Linux; Android) Raritio',
              'Accept': 'application/json, text/plain, */*',
              'X-Requested-With': 'XMLHttpRequest',
              'Referer': 'https://pokemoncard.co.kr/cards',
            },
            body: <String, String>{
              'action': 'search_text_cards',
              'search_text': name,
              'search_params': 'all',
              'limit': '$page',
            },
          )
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return const [];
      return parseKoreanSiteSearchResponse(
        utf8.decode(response.bodyBytes, allowMalformed: true),
      );
    } catch (_) {
      return const [];
    }
  }

  /// Fetches one card JSON file. Tries the known folder casing first and
  /// falls back to the usual Korean set-code casings when OCR uppercases the
  /// suffix (`SV6A` -> `SV6a`).
  Future<Map<String, dynamic>?> fetchCard({
    required String setCode,
    required String collectorNumber,
  }) async {
    final number = _fileNumber(collectorNumber);
    final base = _cleanSetCode(setCode);
    if (number == null || base.isEmpty) return null;
    final candidates = koreanSetFolderCandidates(base);
    final resolved = _resolvedFolders[base.toUpperCase()];
    if (resolved != null && candidates.remove(resolved)) {
      candidates.insert(0, resolved);
    }
    for (final folder in candidates) {
      final key = '$folder/$number';
      final cached = _cardCache[key];
      if (cached != null) return cached;
      try {
        final response = await _client
            .get(Uri.parse('$rawBase/$folder/$number.json'))
            .timeout(_timeout);
        if (response.statusCode != 200) continue;
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is! Map) continue;
        final card = Map<String, dynamic>.from(decoded);
        _cardCache[key] = card;
        _resolvedFolders[base.toUpperCase()] = folder;
        return card;
      } catch (_) {
        // Try the next casing (or fail the lookup quietly).
      }
    }
    return null;
  }
}

/// One card entry returned by the official Korean card site search API.
class KoreanSiteHit {
  const KoreanSiteHit({
    required this.folder,
    required this.number,
    required this.cardNum,
  });

  final String folder;
  final String number;
  final String cardNum;
}

/// Parses the official site JSON search response. Entries carry only
/// `CardNum` and `feature_image`; the image file name encodes set + number
/// (for example `wmimages/SV/SV6a/SV6a_003.png`).
List<KoreanSiteHit> parseKoreanSiteSearchResponse(String body) {
  dynamic decoded;
  try {
    decoded = jsonDecode(body);
  } catch (_) {
    return const [];
  }
  if (decoded is! Map) return const [];
  final result = decoded['result'];
  final entries = <dynamic>[];
  if (result is Map) {
    entries.addAll(result.values);
  } else if (result is List) {
    entries.addAll(result);
  }
  final hits = <KoreanSiteHit>[];
  for (final entry in entries) {
    if (entry is! Map) continue;
    final cardNum = (entry['CardNum'] ?? '').toString().trim();
    final image = (entry['feature_image'] ?? '').toString().split('?').first;
    final base = image.split('/').last;
    final dot = base.lastIndexOf('.');
    final stem = dot > 0 ? base.substring(0, dot) : base;
    final parts = stem.split('_').where((part) => part.isNotEmpty).toList();
    if (parts.length < 2) continue;
    var number = '';
    var numberIndex = -1;
    for (var i = parts.length - 1; i >= 1; i--) {
      if (RegExp(r'^[0-9]{1,4}[A-Za-z]?$').hasMatch(parts[i])) {
        number = parts[i];
        numberIndex = i;
        break;
      }
    }
    if (number.isEmpty || numberIndex <= 0) continue;
    final folder = parts.sublist(0, numberIndex).join('_');
    if (folder.isEmpty) continue;
    hits.add(KoreanSiteHit(folder: folder, number: number, cardNum: cardNum));
  }
  return hits;
}

String _compactKoreanName(String value) {
  return value.replaceAll(RegExp(r'\s+'), '').trim();
}

/// Candidate Korean names to try against the official site search. OCR often
/// glues the stage/badge label ("기본", "고대", "미래") to the title, and the
/// site search only matches the clean printed name.
List<String> _koreanSearchNameVariants(String rawName) {
  final result = <String>[];
  void add(String value) {
    final trimmed = value.trim();
    if (trimmed.isNotEmpty && !result.contains(trimmed)) result.add(trimmed);
  }

  final name = rawName.trim();
  add(name);
  final tokens = name
      .split(RegExp(r'\s+'))
      .where((token) => token.isNotEmpty)
      .toList(growable: false);
  const labels = <String>{'기본', '1진화', '2진화', '고대', '미래', '테라'};
  if (tokens.length > 1 && labels.contains(tokens.first)) {
    add(tokens.skip(1).join(' '));
  }
  if (tokens.length > 1 && labels.contains(tokens.last)) {
    add(tokens.take(tokens.length - 1).join(' '));
  }
  final glued = RegExp(r'^(?:기본|1진화|2진화|고대|미래|테라)(?=[가-힣]{2,})')
      .firstMatch(name);
  if (glued != null) add(name.substring(glued.end));
  final existing = List<String>.from(result);
  for (final variant in existing) {
    add(_compactKoreanName(variant));
  }
  return result;
}

String _cleanSetCode(String raw) {
  return raw.trim().replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '');
}

bool _sameCollectorNumber(String a, String b) {
  String key(String raw) {
    final first = raw
        .trim()
        .replaceAll('|', '/')
        .replaceAll('\\', '/')
        .split('/')
        .first;
    final digits = RegExp(r'\d+').firstMatch(first)?.group(0);
    if (digits != null) return (int.tryParse(digits) ?? 0).toString();
    return first.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
  }

  final left = key(a);
  final right = key(b);
  return left.isNotEmpty && left == right;
}

int _setEditDistance(String left, String right) {
  final a = _cleanSetCode(left).toUpperCase().replaceAll('.', '');
  final b = _cleanSetCode(right).toUpperCase().replaceAll('.', '');
  if (a == b) return 0;
  if (a.isEmpty) return b.length;
  if (b.isEmpty) return a.length;
  var previous = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final current = List<int>.filled(b.length + 1, 0);
    current[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
      final deletion = previous[j] + 1;
      final insertion = current[j - 1] + 1;
      final substitution = previous[j - 1] + cost;
      var best = deletion < insertion ? deletion : insertion;
      if (substitution < best) best = substitution;
      current[j] = best;
    }
    previous = current;
  }
  return previous[b.length];
}

/// Korean card name from OCR/search text (`나몰빼미 003/064` -> `나몰빼미`).
String extractKoreanCardName(String query) {
  final words = RegExp(r'[\uac00-\ud7a3\u1100-\u11ff\u3130-\u318f]+')
      .allMatches(query)
      .map((match) => match.group(0)!)
      .where((word) {
        return word.trim().isNotEmpty;
      })
      .toList(growable: false);
  return words.join(' ').trim();
}

/// Folder name candidates for a printed Korean set code. The upstream folders
/// use mixed casing (`SV6a`, `SV5M`, `S10D`, `S8b`, `xy1y`), while OCR usually
/// returns an uppercase code.
List<String> koreanSetFolderCandidates(String raw) {
  final base = _cleanSetCode(raw);
  if (base.isEmpty) return const [];
  final upper = base.toUpperCase();
  final seen = <String>{};
  final result = <String>[];
  void add(String value) {
    if (value.isNotEmpty && seen.add(value)) result.add(value);
  }

  add(base);
  add(upper);
  // `SV6A` -> `SV6a`, `S8B` -> `S8b`, `SM10A` -> `SM10a`.
  final trailing = RegExp(r'^(.*\d)([A-Z]+)$').firstMatch(upper);
  if (trailing != null) {
    add('${trailing.group(1)!}${trailing.group(2)!.toLowerCase()}');
  }
  // Old XY-era sets live in all-lowercase folders (`xy1y`, `xyb`, `xy5t`).
  add(upper.toLowerCase());
  return result;
}

String? _fileNumber(String raw) {
  final first = raw
      .trim()
      .replaceAll(RegExp(r'\s+'), '')
      .replaceAll('|', '/')
      .replaceAll('\\', '/')
      .split('/')
      .first;
  final digits = RegExp(r'\d+').firstMatch(first)?.group(0);
  final value = int.tryParse(digits ?? '');
  if (value == null || value <= 0) return null;
  return value.toString().padLeft(3, '0');
}

/// Set code near the collector number in OCR text, e.g. `SV6a 003/064`.
String extractKoreanSetCode(String query) {
  final patterns = <RegExp>[
    RegExp(
      r'\b([A-Za-z]{1,5}\d{1,2}[A-Za-z]?)\s+(?:[A-Za-z]{2}\s+)?\d{1,4}\s*[/\\|]\s*\d',
      caseSensitive: false,
    ),
    RegExp(
      r'\b([A-Za-z]{1,5}\d{1,2}[A-Za-z]?)\s+\d{1,4}\b',
      caseSensitive: false,
    ),
  ];
  for (final pattern in patterns) {
    for (final match in pattern.allMatches(query)) {
      final code = match.group(1)!.toUpperCase();
      if (code.length >= 2) return code;
    }
  }
  return '';
}

/// Collector number in OCR text (`003/064`, `003` or `#3`).
String extractKoreanNumber(String query) {
  final slash = RegExp(r'(\d{1,4})\s*[/\\|]\s*(\d{1,4})').firstMatch(query);
  if (slash != null) return slash.group(1)!;
  final digits = RegExp(r'(?:^|\s)#?(\d{1,4})(?=\s|$)').firstMatch(query);
  return digits?.group(1) ?? '';
}

String _shortSetName(String full) {
  final trimmed = full.trim();
  if (trimmed.isEmpty) return '';
  final bracketed = RegExp(r'[「『\[（(]([^」』\]）)]+)[」』\]）)]').firstMatch(trimmed);
  if (bracketed != null) {
    final inner = bracketed.group(1)!.trim();
    if (inner.isNotEmpty) return inner;
  }
  return trimmed;
}

String _koreanCategory(String rawType, String? stage) {
  final type = rawType.trim();
  final lower = type.toLowerCase();
  if (lower == 'pokémon' || lower == 'pokemon') return 'pokemon';
  if (type.contains('에너지')) return 'energy';
  if (type.contains('포켓몬') && !type.contains('도구')) return 'pokemon';
  if (stage != null && stage.trim().isNotEmpty && type.isEmpty) {
    return 'pokemon';
  }
  return 'trainer';
}

String? _koreanTrainerType(String rawType) {
  final type = rawType.trim();
  if (type.contains('아이템')) return 'Item';
  if (type.contains('도구')) return 'Pokémon Tool';
  if (type.contains('서포트')) return 'Supporter';
  if (type.contains('스타디움')) return 'Stadium';
  if (type.contains('트레이너')) return 'Trainer';
  return type.isEmpty ? null : type;
}

String? _koreanEnergyType(String rawType) {
  final type = rawType.trim();
  if (!type.contains('에너지')) return null;
  if (type.contains('기본')) return 'Basic';
  if (type.contains('특수')) return 'Special';
  return 'Energy';
}

Map<String, dynamic> _koreanAttack(Map raw) {
  final costRaw = raw['cost'];
  final cost = costRaw is List
      ? costRaw
            .map((item) => item?.toString().trim() ?? '')
            .where((item) => item.isNotEmpty)
            .toList()
      : const <String>[];
  return <String, dynamic>{
    'name': (raw['name'] ?? '').toString(),
    'cost': cost,
    'damage': (raw['damage'] ?? '').toString(),
    'effect': (raw['effect'] ?? '').toString(),
  };
}

Map<String, dynamic> _koreanAbility(Map raw) {
  return <String, dynamic>{
    'name': (raw['name'] ?? '').toString(),
    'type': 'Schopnosť',
    'effect': (raw['effect'] ?? '').toString(),
  };
}

List<Map<String, dynamic>> _koreanTypeValues(Map raw, String key) {
  final entry = raw[key];
  if (entry is! Map) return const [];
  final typesRaw = entry['type'];
  final value = (entry['value'] ?? '').toString().trim();
  final types = typesRaw is List
      ? typesRaw
            .map((item) => item?.toString().trim() ?? '')
            .where((item) => item.isNotEmpty)
            .toList()
      : const <String>[];
  if (types.isEmpty) return const [];
  return types
      .map((type) => <String, dynamic>{'type': type, 'value': value})
      .toList(growable: false);
}

/// Converts one upstream Korean card JSON record into the card map expected
/// by the WebView (same shape as the TCGdex details response).
Map<String, dynamic> koreanCardToCard(Map raw) {
  final name = (raw['name'] ?? '').toString().trim();
  final setCode = (raw['set_name'] ?? '').toString().trim();
  final koId = (raw['ko_id'] ?? '').toString().trim();
  final numberRaw = (raw['number'] ?? '').toString().trim();
  final totalRaw = (raw['set_total'] ?? '').toString().trim();
  final number = numberRaw.isEmpty
      ? ''
      : (totalRaw.isEmpty ? numberRaw : '$numberRaw/$totalRaw');
  final fullSetName = (raw['set_full_name'] ?? '').toString().trim();
  final setName = _shortSetName(fullSetName).isNotEmpty
      ? _shortSetName(fullSetName)
      : setCode;

  var imageUri = (raw['img'] ?? '').toString().trim();
  // Upstream links to the protected wmimages path; the public `images` path
  // serves the same file without a referer header.
  imageUri = imageUri.replaceFirst('/wmimages/', '/images/');
  if (imageUri.startsWith('http://')) {
    imageUri = imageUri.replaceFirst('http://', 'https://');
  }

  final authorRaw = raw['author'];
  final artist = authorRaw is List
      ? authorRaw
            .map((item) => item?.toString().trim() ?? '')
            .where((item) => item.isNotEmpty)
            .join(', ')
      : (authorRaw ?? '').toString().trim();

  final cardTypeRaw = (raw['card_type'] ?? '').toString().trim();
  final stage = (raw['stage'] ?? '').toString().trim();
  final category = _koreanCategory(cardTypeRaw, stage);
  final trainerType = category == 'trainer'
      ? _koreanTrainerType(cardTypeRaw)
      : null;
  final energyType = category == 'energy'
      ? _koreanEnergyType(cardTypeRaw)
      : null;

  final abilities = <Map<String, dynamic>>[];
  final rawAbilities = raw['abilities'];
  if (rawAbilities is List) {
    for (final item in rawAbilities) {
      if (item is Map) abilities.add(_koreanAbility(item));
    }
  }
  final attacks = <Map<String, dynamic>>[];
  final rawAttacks = raw['attacks'];
  if (rawAttacks is List) {
    for (final item in rawAttacks) {
      if (item is Map) attacks.add(_koreanAttack(item));
    }
  }

  final rules = <String>[];
  final ruleBox = (raw['rule_box'] ?? '').toString().trim();
  if (ruleBox.isNotEmpty) {
    rules.addAll(
      ruleBox
          .split(RegExp(r'[\n|]+'))
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty),
    );
  }

  final pokemonRules = <String, dynamic>{
    'rulesLoaded': true,
    'category': switch (category) {
      'pokemon' => 'Pokémon',
      'energy' => 'Energy',
      _ => 'Trainer',
    },
    if (stage.isNotEmpty) 'stage': stage,
    if (trainerType != null && trainerType.isNotEmpty)
      'trainerType': trainerType,
    if (energyType != null && energyType.isNotEmpty) 'energyType': energyType,
    if (raw['hp'] != null) 'hp': (raw['hp'] ?? '').toString(),
    if (raw['types'] is List)
      'types': (raw['types'] as List)
          .map((item) => item?.toString() ?? '')
          .where((item) => item.isNotEmpty)
          .toList(),
    if (raw['effect'] != null && raw['effect'].toString().trim().isNotEmpty)
      'effect': raw['effect'].toString(),
    if (raw['flavor_text'] != null &&
        raw['flavor_text'].toString().trim().isNotEmpty)
      'description': raw['flavor_text'].toString(),
    if (abilities.isNotEmpty) 'abilities': abilities,
    if (attacks.isNotEmpty) 'attacks': attacks,
    if (rules.isNotEmpty) 'rules': rules,
    if ((raw['retreat'] ?? '').toString().trim().isNotEmpty)
      'retreat': raw['retreat'].toString(),
    if (_koreanTypeValues(raw, 'weakness').isNotEmpty)
      'weaknesses': _koreanTypeValues(raw, 'weakness'),
    if (_koreanTypeValues(raw, 'resistance').isNotEmpty)
      'resistances': _koreanTypeValues(raw, 'resistance'),
    if ((raw['regulation'] ?? '').toString().trim().isNotEmpty)
      'regulationMark': raw['regulation'].toString(),
  };

  return <String, dynamic>{
    'id': koId.isNotEmpty ? 'ko-$koId' : 'ko-$setCode-$numberRaw',
    'name': name,
    'game': 'pokemon',
    'language': 'ko',
    'set': setName,
    'setId': setCode,
    'setRelease': '',
    'imageUri': imageUri,
    'price': 0.0,
    'priceCurrency': 'EUR',
    'priceSource': '',
    'source': 'ptcg-kr',
    'rarity': (raw['rarity'] ?? '').toString(),
    'finish': '',
    'finishes': const <String>[],
    'foil': false,
    'variants': const <Map<String, dynamic>>[],
    'variantId': '',
    'variantLabel': '',
    'number': number,
    'artist': artist,
    'cardType': category,
    'treatment': '',
    'detailsLoaded': true,
    'rulesLoaded': true,
    'pokemonRules': pokemonRules,
  };
}
