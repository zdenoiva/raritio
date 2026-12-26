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
  static const Duration _timeout = Duration(seconds: 12);

  KoreanCardService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  final Map<String, String> _resolvedFolders = {};
  final Map<String, Map<String, dynamic>> _cardCache = {};

  /// Looks up a Korean card by printed set code and collector number.
  Future<List<Map<String, dynamic>>> search(
    String query, {
    String setCode = '',
    String collectorNumber = '',
  }) async {
    final set = setCode.trim().isNotEmpty
        ? setCode.trim()
        : extractKoreanSetCode(query);
    final number = collectorNumber.trim().isNotEmpty
        ? collectorNumber.trim()
        : extractKoreanNumber(query);
    if (set.isEmpty || number.isEmpty) return const [];
    final card = await fetchCard(setCode: set, collectorNumber: number);
    if (card == null) return const [];
    return <Map<String, dynamic>>[koreanCardToCard(card)];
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

String _cleanSetCode(String raw) {
  return raw.trim().replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '');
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
    RegExp(r'\b([A-Za-z]{1,5}\d{1,2}[A-Za-z]?)\s+\d{1,4}\b', caseSensitive: false),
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
  final bracketed = RegExp(
    r'[「『\[（(]([^」』\]）)]+)[」』\]）)]',
  ).firstMatch(trimmed);
  if (bracketed != null) {
    final inner = bracketed.group(1)!.trim();
    if (inner.isNotEmpty) return inner;
  }
  return trimmed;
}

String _koreanCategory(
  String rawType,
  String? stage,
) {
  final type = rawType.trim();
  final lower = type.toLowerCase();
  if (lower == 'pokémon' || lower == 'pokemon') return 'pokemon';
  if (type.contains('에너지')) return 'energy';
  if (type.contains('포켓몬') && !type.contains('도구')) return 'pokemon';
  if (stage != null && stage.trim().isNotEmpty && type.isEmpty) return 'pokemon';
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
