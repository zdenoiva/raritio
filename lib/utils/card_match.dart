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

  final queryWords = query
      .split(' ')
      .where((word) => word.length >= 3)
      .toSet();
  if (queryWords.isEmpty) return 0;
  final candidateWords = candidate.split(' ').toSet();
  final matched = queryWords.where(candidateWords.contains).length;
  return 0.7 * matched / queryWords.length;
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
