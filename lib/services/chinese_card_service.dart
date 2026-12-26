import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Simplified Chinese card catalogue fallback.
///
/// TCGdex currently has no card records for most mainland-China sets
/// (`CSV5C`, `CSV8C`, ...), and its Chinese names are Traditional. The
/// community PTCG-CHS-Datasets project publishes the official Simplified
/// Chinese card database as a single JSON file. It is downloaded on demand
/// (about 4 MB gzipped), converted to a compact local index and cached; the
/// app only fetches it when a Chinese card is actually scanned or searched.
class ChineseCardService {
  static const String datasetUrl =
      'https://raw.githubusercontent.com/duanxr/PTCG-CHS-Datasets/main/ptcg_chs_infos.json';
  static const String fallbackDatasetUrl =
      'https://cdn.jsdelivr.net/gh/duanxr/PTCG-CHS-Datasets@main/ptcg_chs_infos.json';
  static const String imageBaseUrl =
      'https://cdn.jsdelivr.net/gh/duanxr/PTCG-CHS-Datasets@main/';
  static const int _cacheVersion = 1;
  static const String _cacheFileName = 'chinese_cards_index_v1.json';
  static const Duration _cacheTtl = Duration(days: 7);

  ChineseCardService({http.Client? client})
    : _client = client ?? http.Client();

  final http.Client _client;
  List<List<dynamic>>? _records;
  Future<List<List<dynamic>>>? _loading;

  Future<List<List<dynamic>>> _ensureIndex() {
    final loaded = _records;
    if (loaded != null) return Future.value(loaded);
    return _loading ??= _loadIndex();
  }

  Future<List<List<dynamic>>> _loadIndex() async {
    try {
      File? cacheFile;
      try {
        cacheFile = await _cacheFile();
        if (cacheFile != null && await cacheFile.exists()) {
          final decoded = jsonDecode(await cacheFile.readAsString());
          if (decoded is Map &&
              decoded['version'] == _cacheVersion &&
              decoded['records'] is List) {
            final records = (decoded['records'] as List)
                .whereType<List>()
                .map((item) => List<dynamic>.from(item))
                .toList(growable: false);
            if (records.isNotEmpty) {
              _records = records;
              final fetchedAt = DateTime.tryParse(
                (decoded['fetchedAt'] ?? '').toString(),
              );
              final fresh =
                  fetchedAt != null &&
                  DateTime.now().toUtc().difference(fetchedAt.toUtc()) <
                      _cacheTtl;
              if (fresh) return records;
              // Stale cache: refresh in the background; if offline keep
              // serving the old index instead of failing the scan.
              unawaited(_refreshCache(records));
              return records;
            }
          }
        }
      } catch (_) {
        // Corrupt cache is ignored and rebuilt below.
      }

      final fresh = await _downloadAndParse();
      if (fresh.isNotEmpty) {
        _records = fresh;
        if (cacheFile != null) await _writeCache(cacheFile, fresh);
        return fresh;
      }
      return _records ?? const <List<dynamic>>[];
    } catch (_) {
      return _records ?? const <List<dynamic>>[];
    } finally {
      _loading = null;
    }
  }

  Future<void> _refreshCache(List<List<dynamic>> existing) async {
    try {
      final fresh = await _downloadAndParse();
      if (fresh.isEmpty) return;
      _records = fresh;
      final file = await _cacheFile();
      if (file != null) await _writeCache(file, fresh);
    } catch (_) {
      // Keep using the cached index.
    }
  }

  Future<List<List<dynamic>>> _downloadAndParse() async {
    String? body;
    for (final url in const [datasetUrl, fallbackDatasetUrl]) {
      try {
        final response = await _client
            .get(Uri.parse(url))
            .timeout(const Duration(seconds: 90));
        if (response.statusCode != 200) continue;
        List<int> bytes = response.bodyBytes;
        if (bytes.length > 2 && bytes[0] == 0x1f && bytes[1] == 0x8b) {
          bytes = gzip.decode(bytes);
        }
        if (bytes.length < 1000) continue;
        body = utf8.decode(bytes, allowMalformed: true);
        break;
      } catch (_) {
        // Try the CDN mirror or next scan.
      }
    }
    final raw = body;
    if (raw == null) return const <List<dynamic>>[];
    return Isolate.run(() => parseChineseDataset(raw));
  }

  Future<File?> _cacheFile() async {
    try {
      Directory dir;
      try {
        dir = await getApplicationSupportDirectory();
      } catch (_) {
        dir = await getApplicationDocumentsDirectory();
      }
      return File(p.join(dir.path, _cacheFileName));
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCache(
    File file,
    List<List<dynamic>> records,
  ) async {
    try {
      final encoded = jsonEncode(<String, dynamic>{
        'version': _cacheVersion,
        'fetchedAt': DateTime.now().toUtc().toIso8601String(),
        'records': records,
      });
      final temp = File('${file.path}.tmp');
      await temp.writeAsString(encoded, flush: true);
      try {
        await temp.rename(file.path);
      } on FileSystemException {
        if (await file.exists()) await file.delete();
        await temp.rename(file.path);
      }
    } catch (_) {
      // Caching is best-effort; next lookup can re-download.
    }
  }

  /// Looks up cards by Chinese name, printed set code and/or collector number.
  Future<List<Map<String, dynamic>>> search(
    String query, {
    String setCode = '',
    String collectorNumber = '',
  }) async {
    final records = await _ensureIndex();
    if (records.isEmpty) return const [];
    final matches = searchChineseRecords(
      records,
      query,
      setCode: setCode,
      collectorNumber: collectorNumber,
    );
    return matches.take(8).map(chineseRecordToCard).toList(growable: false);
  }
}

/// Builds the compact index from the upstream `ptcg_chs_infos.json` payload.
///
/// Kept as a top-level function so it can run in a background isolate.
List<List<dynamic>> parseChineseDataset(String raw) {
  final decoded = jsonDecode(raw);
  if (decoded is! Map) return const <List<dynamic>>[];
  final collections = decoded['collections'];
  if (collections is! List) return const <List<dynamic>>[];
  final records = <List<dynamic>>[];
  for (final rawCollection in collections) {
    if (rawCollection is! Map) continue;
    final collection = Map<String, dynamic>.from(rawCollection);
    final code = (collection['commodityCode'] ?? '').toString().trim();
    final name = (collection['name'] ?? '').toString().trim();
    final collectionId = (collection['id'] ?? '').toString();
    final release = (collection['salesDate'] ?? '').toString();
    final cards = collection['cards'];
    if (cards is! List) continue;
    for (final rawCard in cards) {
      if (rawCard is! Map) continue;
      final card = Map<String, dynamic>.from(rawCard);
      final rawDetails = card['details'];
      if (rawDetails is! Map) continue;
      final details = Map<String, dynamic>.from(rawDetails);
      final features = <List<String>>[];
      final rawFeatures = details['cardFeatureItemList'];
      if (rawFeatures is List) {
        for (final item in rawFeatures) {
          if (item is! Map) continue;
          features.add(<String>[
            (item['featureName'] ?? '').toString(),
            (item['featureDesc'] ?? '').toString(),
          ]);
        }
      }
      final attacks = <List<String>>[];
      final rawAttacks = details['abilityItemList'];
      if (rawAttacks is List) {
        for (final item in rawAttacks) {
          if (item is! Map) continue;
          attacks.add(<String>[
            (item['abilityName'] ?? '').toString(),
            (item['abilityCost'] ?? '').toString(),
            (item['abilityDamage'] ?? '').toString(),
            (item['abilityText'] ?? '').toString(),
          ]);
        }
      }
      final rawArtist = details['illustratorName'];
      final artist = rawArtist is List
          ? rawArtist
                .map((item) => item?.toString() ?? '')
                .where((item) => item.trim().isNotEmpty)
                .join(', ')
          : (rawArtist ?? '').toString();
      final hp = int.tryParse((details['hp'] ?? '').toString()) ?? 0;
      records.add(<dynamic>[
        (card['id'] ?? '').toString(),
        code,
        name,
        (card['name'] ?? '').toString(),
        (details['collectionNumber'] ?? '').toString(),
        (details['rarityText'] ?? '').toString(),
        (card['image'] ?? '').toString(),
        collectionId,
        release,
        hp,
        (details['cardType'] ?? '').toString(),
        (details['evolveText'] ?? '').toString(),
        (details['trainerTypeText'] ?? '').toString(),
        (details['energyTypeText'] ?? '').toString(),
        (details['attribute'] ?? '').toString(),
        features,
        attacks,
        (details['ruleText'] ?? '').toString(),
        artist,
      ]);
    }
  }
  return records;
}

String _compactName(String value) {
  return value
      .toLowerCase()
      .replaceAll(RegExp(r'[\s\u3000·・,，.。:：;；!！?？()（）\[\]【】\-_/]+'), '');
}

String _numberKey(String raw) {
  var text = raw.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');
  text = text.replaceAll(RegExp(r'[|\\]'), '/');
  final slash = RegExp(r'(\d+)\s*/\s*(\d+)').firstMatch(text);
  if (slash != null) {
    final left = int.tryParse(slash.group(1)!) ?? 0;
    final right = int.tryParse(slash.group(2)!) ?? 0;
    return '$left/$right';
  }
  text = text.replaceAll(RegExp(r'(^|/)0+(?=\d)'), r'$1');
  return text;
}

String _normalizeCode(String raw) {
  return raw
      .trim()
      .toUpperCase()
      .replaceAll('–', '-')
      .replaceAll(RegExp(r'[^A-Z0-9.]'), '');
}

bool _setMatches(String recordCode, String queryCode) {
  final a = _normalizeCode(recordCode);
  final b = _normalizeCode(queryCode);
  if (a.isEmpty || b.isEmpty) return false;
  if (a == b) return true;
  if (b.length >= 3 && a.endsWith(b)) return true;
  if (a.length >= 3 && b.endsWith(a)) return true;
  final ad = a.replaceAll('.', '');
  final bd = b.replaceAll('.', '');
  if (ad == bd) return true;
  if (bd.length >= 3 && ad.endsWith(bd)) return true;
  if (ad.length >= 3 && bd.endsWith(ad)) return true;
  return false;
}

List<String> _candidateSetCodes(String query, String setCode) {
  final codes = <String>[];
  void add(String value) {
    final normalized = _normalizeCode(value);
    if (normalized.length >= 3 && !codes.contains(normalized)) {
      codes.add(normalized);
    }
  }

  if (setCode.trim().isNotEmpty) add(setCode);
  for (final match in RegExp(
    r'\b(?:CSV|CSM|CBB|CS|SV|PROMO|30th)[A-Z0-9.]*\d[A-Z0-9.]*\b',
    caseSensitive: false,
  ).allMatches(query)) {
    add(match.group(0)!);
  }
  return codes;
}

String _extractNumber(String query, String collectorNumber) {
  final direct = _numberKey(collectorNumber);
  if (direct.isNotEmpty && RegExp(r'\d').hasMatch(direct)) return direct;
  final match = RegExp(
    r'([0-9]{1,4})\s*[/|\\]\s*([0-9]{1,3})[A-Za-z]?',
  ).firstMatch(query);
  return match == null ? '' : _numberKey('${match.group(1)}/${match.group(2)}');
}

String _extractName(String query) {
  var text = query;
  text = text.replaceAll(
    RegExp(r'[0-9]{1,4}\s*[/|\\]\s*[0-9]{1,3}[A-Za-z]?'),
    ' ',
  );
  text = text.replaceAll(
    RegExp(
      r'\b(?:CSV|CSM|CBB|CS|SV|PROMO|30th)[A-Z0-9.]*\d[A-Z0-9.]*\b',
      caseSensitive: false,
    ),
    ' ',
  );
  // Remove standalone rarity letters glued to the number ("... 121/207 RR").
  text = text.replaceAll(RegExp(r'\b(?:RRR|RR|SR|SAR|UR|CSR|CHR|SSR|AR|ACE|C|U|R)\b'), ' ');
  return _compactName(text);
}

/// Pure search over the compact record list (also used by unit tests).
List<List<dynamic>> searchChineseRecords(
  List<List<dynamic>> records,
  String query, {
  String setCode = '',
  String collectorNumber = '',
}) {
  final nameQuery = _extractName(query);
  final numberQuery = _extractNumber(query, collectorNumber);
  final codes = _candidateSetCodes(query, setCode);
  if (nameQuery.isEmpty && numberQuery.isEmpty) {
    return const <List<dynamic>>[];
  }

  final scored = <({List<dynamic> record, int score})>[];
  for (final record in records) {
    if (record.length < 19) continue;
    final recordName = _compactName(record[3].toString());
    final recordNumber = _numberKey(record[4].toString());
    final recordCode = record[1].toString();
    final numHit = numberQuery.isNotEmpty && recordNumber == numberQuery;
    final setHit = codes.any((code) => _setMatches(recordCode, code));
    final exactSetHit = codes.any(
      (code) => _normalizeCode(recordCode) == code,
    );
    final nameExact = nameQuery.isNotEmpty && recordName == nameQuery;
    final nameContains =
        nameQuery.isNotEmpty &&
        recordName.isNotEmpty &&
        (recordName.contains(nameQuery) ||
            (nameQuery.length >= 2 && nameQuery.contains(recordName)));
    if (!numHit && !nameExact && !nameContains) continue;

    var score = 0;
    if (numHit) score += 30;
    if (setHit) score += 25;
    if (exactSetHit) score += 10;
    if (nameExact) {
      score += 35;
    } else if (nameContains) {
      score += recordName.startsWith(nameQuery) ? 22 : 14;
    }
    if (numHit && setHit) score += 40;
    if (numHit && nameExact) score += 20;
    if (setHit && nameExact) score += 20;
    // Require at least one strong identifier, not just a fuzzy set name.
    if (!numHit && !nameExact && !(setHit && nameContains)) continue;
    scored.add((record: record, score: score));
  }

  scored.sort((a, b) {
    final byScore = b.score.compareTo(a.score);
    if (byScore != 0) return byScore;
    // Base printing before parallel/holo variants with stars in the rarity.
    final aStar = a.record[5].toString().contains('★') ? 1 : 0;
    final bStar = b.record[5].toString().contains('★') ? 1 : 0;
    if (aStar != bStar) return aStar.compareTo(bStar);
    final byRelease = b.record[8].toString().compareTo(
      a.record[8].toString(),
    );
    if (byRelease != 0) return byRelease;
    return a.record[4].toString().compareTo(b.record[4].toString());
  });

  final seen = <String>{};
  final results = <List<dynamic>>[];
  for (final item in scored) {
    final record = item.record;
    final key =
        '${record[1]}|${_numberKey(record[4].toString())}|${_compactName(record[3].toString())}';
    if (!seen.add(key)) continue;
    results.add(record);
    if (results.length >= 16) break;
  }
  return results;
}

const Map<String, String> _chineseAttributeTypes = {
  '1': 'Grass',
  '2': 'Fire',
  '3': 'Water',
  '4': 'Lightning',
  '5': 'Psychic',
  '6': 'Fighting',
  '7': 'Darkness',
  '8': 'Metal',
  '9': 'Fairy',
  '10': 'Dragon',
  '11': 'Colorless',
};

const Map<String, String> _chineseCostLabels = {
  '1': 'Grass',
  '2': 'Fire',
  '3': 'Water',
  '4': 'Lightning',
  '5': 'Psychic',
  '6': 'Fighting',
  '7': 'Darkness',
  '8': 'Metal',
  '9': 'Fairy',
  '10': 'Dragon',
  '11': 'Colorless',
};

/// Converts one compact record to the card map expected by the WebView.
Map<String, dynamic> chineseRecordToCard(List<dynamic> record) {
  final id = record[0].toString();
  final code = record[1].toString();
  final setName = record[2].toString();
  final name = record[3].toString();
  final number = record[4].toString();
  final rarity = record[5].toString();
  final imagePath = record[6].toString();
  final collectionId = record[7].toString();
  final release = record[8].toString();
  final hp = record[9] is num ? (record[9] as num).toInt() : 0;
  final cardType = record[10].toString();
  final evolve = record[11].toString();
  final trainerType = record[12].toString();
  final energyType = record[13].toString();
  final attribute = record[14].toString();
  final artist = record[18].toString();

  final category = switch (cardType) {
    '2' => 'trainer',
    '3' => 'energy',
    _ => 'pokemon',
  };
  final features = record[15] is List ? record[15] as List : const [];
  final attacks = record[16] is List ? record[16] as List : const [];
  final ruleText = record[17].toString();

  final abilities = <Map<String, dynamic>>[];
  for (final item in features) {
    if (item is! List || item.length < 2) continue;
    final abilityName = item[0].toString().trim();
    final abilityText = item[1].toString().trim();
    if (abilityName.isEmpty && abilityText.isEmpty) continue;
    abilities.add(<String, dynamic>{
      'name': abilityName,
      'type': 'Schopnosť',
      'effect': abilityText,
    });
  }

  final attackList = <Map<String, dynamic>>[];
  for (final item in attacks) {
    if (item is! List || item.length < 4) continue;
    final attackName = item[0].toString().trim();
    final costRaw = item[1].toString().trim();
    final damage = item[2].toString().trim();
    final effect = item[3].toString().trim();
    if (attackName.isEmpty && effect.isEmpty) continue;
    final cost = costRaw.isEmpty
        ? const <String>[]
        : costRaw
              .split(',')
              .map(
                (part) =>
                    _chineseCostLabels[part.trim()] ?? part.trim(),
              )
              .where((part) => part.isNotEmpty)
              .toList(growable: false);
    attackList.add(<String, dynamic>{
      'name': attackName,
      'cost': cost,
      if (damage.isNotEmpty && damage.toLowerCase() != 'none') 'damage': damage,
      'effect': effect,
    });
  }

  final rules = ruleText
      .split('|')
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList(growable: false);
  final typeName = _chineseAttributeTypes[attribute] ?? '';
  final pokemonRules = <String, dynamic>{
    'rulesLoaded': true,
    'category': category,
    if (evolve.isNotEmpty) 'stage': evolve,
    if (trainerType.isNotEmpty) 'trainerType': trainerType,
    if (energyType.isNotEmpty) 'energyType': energyType,
    if (hp > 0) 'hp': hp,
    if (typeName.isNotEmpty) 'types': <String>[typeName],
    if (abilities.isNotEmpty) 'abilities': abilities,
    if (attackList.isNotEmpty) 'attacks': attackList,
    if (rules.isNotEmpty) 'rules': rules,
  };

  final imageUri = imagePath.isEmpty
      ? ''
      : ChineseCardService.imageBaseUrl +
            imagePath.replaceFirst(RegExp(r'^/+'), '');

  return <String, dynamic>{
    'id': 'chs-$collectionId-$id',
    'name': name,
    'game': 'pokemon',
    'language': 'zh-cn',
    'set': setName,
    'setId': code,
    'setRelease': release,
    'imageUri': imageUri,
    'price': 0.0,
    'priceCurrency': 'EUR',
    'priceSource': '',
    'source': 'ptcg-chs',
    'rarity': rarity,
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
