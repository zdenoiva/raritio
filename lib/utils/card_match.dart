/// Name and collector-number normalisation shared by the scanner and search.
library;

String _normalizeCardName(String value) {
  return value
      .toLowerCase()
      .replaceAll(
        RegExp(
          r"[^a-z0-9à-ž\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\uac00-\ud7a3\u1100-\u11ff\u3130-\u318f\s'\-]",
        ),
        ' ',
      )
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// How well a catalogue name matches the name read from a card (0..1).
///
/// "Jolteon" and "Jolteon ex" are different cards: the shorter name used to
/// score the same as the exact one, so an old "Jolteon" print could be picked
/// for a scan of "Jolteon ex" whenever the collector number was unreadable.
double cardNameScore(String queryName, String candidateName) {
  final query = _normalizeCardName(queryName);
  final candidate = _normalizeCardName(candidateName);
  if (query.isEmpty || candidate.isEmpty) return 0;
  if (candidate == query) return 1;
  if (candidate == '$query ex' || query == '$candidate ex') return 0.98;
  if (candidate.startsWith('$query ') || query.startsWith('$candidate ')) {
    return 0.92;
  }
  if (candidate.contains(query) || query.contains(candidate)) return 0.85;

  // OCR often drops/inserts one letter or swaps a letter for a digit
  // ("Skelp"/"Skreip" -> Skrelp, "Gourge1st" -> Gourgeist). Treat a one/edit
  // (two on long names) Levenshtein distance as a strong fuzzy match so the
  // scanner does not discard a correct fuzzy catalogue result as "weak".
  if (_isLatinName(query) && _isLatinName(candidate)) {
    final distance = cardNameEditDistance(query, candidate);
    final longest = query.length > candidate.length
        ? query.length
        : candidate.length;
    final allowed = longest >= 10 ? 2 : 1;
    if (distance <= allowed) return distance <= 1 ? 0.9 : 0.86;
  }

  final queryWords = query.split(' ').where((word) => word.length >= 3).toSet();
  if (queryWords.isEmpty) return 0;
  final candidateWords = candidate.split(' ').toSet();
  final matched = queryWords.where(candidateWords.contains).length;
  return 0.7 * matched / queryWords.length;
}

bool _isLatinName(String value) {
  return !RegExp(
    r'[\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\uac00-\ud7a3\u1100-\u11ff\u3130-\u318f]',
  ).hasMatch(value);
}

/// Compact lower-case name used for OCR distance comparisons. Common OCR
/// digit-for-letter confusions ("1" for i/l, "0" for o) are repaired here.
String _ocrNameKey(String value) {
  var text = _normalizeCardName(value).replaceAll(' ', '');
  text = text.replaceAll('1', 'i').replaceAll('0', 'o');
  return text;
}

/// Levenshtein distance between two card names, ignoring punctuation/spacing
/// and repairing the most common OCR digit/letter confusions.
int cardNameEditDistance(String a, String b) {
  final left = _ocrNameKey(a);
  final right = _ocrNameKey(b);
  if (left.isEmpty) return right.length;
  if (right.isEmpty) return left.length;
  var previous = List<int>.generate(right.length + 1, (i) => i);
  for (var i = 1; i <= left.length; i++) {
    final current = List<int>.filled(right.length + 1, 0);
    current[0] = i;
    for (var j = 1; j <= right.length; j++) {
      final cost = left.codeUnitAt(i - 1) == right.codeUnitAt(j - 1) ? 0 : 1;
      var best = previous[j] + 1;
      final insertion = current[j - 1] + 1;
      final substitution = previous[j - 1] + cost;
      if (insertion < best) best = insertion;
      if (substitution < best) best = substitution;
      current[j] = best;
    }
    previous = current;
  }
  return previous[right.length];
}

/// Picks the catalogue names closest to an OCR-garbled Latin name. The
/// distance limit is intentionally conservative (1 edit, or 2 for long
/// names) so unrelated cards are never pulled in.
List<String> closestCatalogNames(
  String query,
  Iterable<String> catalogueNames, {
  int limit = 2,
}) {
  final normalizedQuery = _normalizeCardName(query);
  if (normalizedQuery.isEmpty || !_isLatinName(normalizedQuery)) {
    return const <String>[];
  }
  final queryLength = normalizedQuery.replaceAll(' ', '').length;
  if (queryLength < 4) return const <String>[];
  final scored = <({String name, int distance, int lengthDiff})>[];
  final seen = <String>{};
  for (final raw in catalogueNames) {
    final name = raw.trim();
    if (name.isEmpty) continue;
    final key = name.toLowerCase();
    if (!seen.add(key)) continue;
    if (!_isLatinName(name)) continue;
    final normalized = _normalizeCardName(name);
    if (normalized.isEmpty) continue;
    final lengthDiff = (normalized.replaceAll(' ', '').length - queryLength)
        .abs();
    // A length difference above 2 can never pass the edit threshold.
    if (lengthDiff > 2) continue;
    final distance = cardNameEditDistance(normalizedQuery, normalized);
    final longest = normalized.replaceAll(' ', '').length > queryLength
        ? normalized.replaceAll(' ', '').length
        : queryLength;
    final allowed = longest >= 10 ? 2 : 1;
    if (distance <= allowed) {
      scored.add((name: name, distance: distance, lengthDiff: lengthDiff));
    }
  }
  scored.sort((a, b) {
    final byDistance = a.distance.compareTo(b.distance);
    if (byDistance != 0) return byDistance;
    final byLength = a.lengthDiff.compareTo(b.lengthDiff);
    if (byLength != 0) return byLength;
    return a.name.compareTo(b.name);
  });
  return scored.take(limit).map((item) => item.name).toList();
}

/// Scores how well a catalogue printing matches the OCR text of a card (HP,
/// stage, evolves-from and attack names/damage). Used only when the printed
/// collector number has no direct catalogue hit, e.g. a Japanese S2 proxy
/// whose official English equivalent is a different set/number.
double equivalentPrintingScore(
  Map<String, dynamic> card,
  String rawText, {
  String queryName = '',
}) {
  final rules = card['pokemonRules'];
  if (rules is! Map) return 0;
  final compact = rawText.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  if (compact.isEmpty) return 0;
  var score = 0.0;
  final name = (card['name'] ?? '').toString();
  if (queryName.isNotEmpty) score += cardNameScore(queryName, name) * 2;

  final hp = (rules['hp'] ?? '').toString().replaceAll(RegExp(r'[^0-9]'), '');
  if (hp.isNotEmpty) {
    final hpPattern = RegExp('(?:hp$hp|${hp}hp)');
    if (hpPattern.hasMatch(compact)) score += 3;
  }

  final stage = (rules['stage'] ?? '').toString().toLowerCase();
  if (stage.contains('stage1') &&
      (compact.contains('stage1') || RegExp(r'stage[il]').hasMatch(compact))) {
    score += 1;
  } else if (stage.contains('stage2') &&
      (compact.contains('stage2') ||
          RegExp(r'stage(?:2|ii)').hasMatch(compact))) {
    score += 1;
  } else if (stage.contains('basic') && compact.contains('basic')) {
    score += 0.5;
  }

  final evolveFrom = (rules['evolveFrom'] ?? '').toString();
  if (evolveFrom.isNotEmpty) {
    final key = evolveFrom.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    if (key.length >= 3 && compact.contains(key)) score += 2;
  }

  final illustrator = (card['illustrator'] ?? '').toString();
  if (illustrator.isNotEmpty) {
    final key = illustrator.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    if (key.length >= 4 && compact.contains(key)) score += 3;
  }

  final mark = (rules['regulationMark'] ?? '').toString().trim();
  if (RegExp(r'^[A-Za-z]$').hasMatch(mark)) {
    final markPattern = RegExp(
      '(?:^|[^A-Za-z])${RegExp.escape(mark)}'
      r'\s*\d{1,4}\s*/\s*\d{1,4}',
    );
    if (markPattern.hasMatch(rawText)) score += 1.5;
  }

  final attacks = rules['attacks'];
  if (attacks is List) {
    for (final raw in attacks) {
      if (raw is! Map) continue;
      final attackName = (raw['name'] ?? '').toString();
      final key = attackName.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
      if (key.length < 4 || !compact.contains(key)) continue;
      score += 2;
      final damage = (raw['damage'] ?? '').toString().replaceAll(
        RegExp(r'[^0-9]'),
        '',
      );
      if (damage.isNotEmpty && compact.contains('$key$damage')) score += 1;
    }
  }
  return score;
}

/// "030" and "30" are the same printed number; "TG04" stays "tg04".
String cardNumberKey(String value) {
  final first = value.split('/').first.trim().toLowerCase();
  final digits = RegExp(r'\d+').firstMatch(first)?.group(0);
  if (digits == null) return first;
  return digits.replaceFirst(RegExp(r'^0+'), '');
}

/// Local id comparison used by the card search: strips leading zeros from
/// purely numeric ids ("030" == "30") and upper-cases the rest.
String normalizeLocalId(String value) {
  final cleaned = value.trim().toUpperCase().replaceAll(' ', '');
  if (cleaned.isEmpty) return '';
  if (RegExp(r'^\d+$').hasMatch(cleaned)) {
    final stripped = cleaned.replaceFirst(RegExp(r'^0+'), '');
    return stripped.isEmpty ? '0' : stripped;
  }
  return cleaned;
}
