import 'dart:convert';

import 'package:http/http.dart' as http;

/// Reads public PriceCharting pages through Jina's text reader.
///
/// PriceCharting itself answers direct requests with a Cloudflare challenge on
/// Android. The reader endpoint returns the same page as Markdown, including
/// the complete "Full Price Guide" with every grading company and the recent
/// sold listings.
class PriceChartingService {
  static const String _readerBase = 'https://r.jina.ai/';

  final http.Client _client;

  PriceChartingService({http.Client? client}) : _client = client ?? http.Client();

  static const String _pokePricesBase = 'https://www.pokeprices.io/set/';
  static const String _bankTcgBase = 'https://www.banktcg.com/cards/pokemon/';

  /// TCGdex set names that differ from PokePrices/PriceCharting set slugs.
  /// Keys are normalized with [_lookupKey].
  static const Map<String, String> _pokePricesSetAliases = <String, String>{
    '151': 'Scarlet & Violet 151',
    'expedition base set': 'Expedition',
    'team magma vs team aqua': 'Team Magma & Team Aqua',
    'firered & leafgreen': 'Fire Red & Leaf Green',
    'heartgold soulsilver': 'HeartGold & SoulSilver',
    'pokemon go': 'Go',
    'pokemon rumble': 'Rumble',
    'hidden fates shiny vault': 'Hidden Fates',
    'shining fates shiny vault': 'Shining Fates',
    'celebrations classic collection': 'Celebrations',
    'brilliant stars trainer gallery': 'Brilliant Stars',
    'astral radiance trainer gallery': 'Astral Radiance',
    'lost origin trainer gallery': 'Lost Origin',
    'silver tempest trainer gallery': 'Silver Tempest',
    'crown zenith galarian gallery': 'Crown Zenith',
    'unseen forces unown collection': 'Unseen Forces',
    "mcdonald's collection 2016": 'McDonalds 2016',
    "mcdonald's collection 2018": 'McDonalds 2018',
    "mcdonald's collection 2019": 'McDonalds 2019',
    "mcdonald's collection 2021": 'McDonalds 2021',
    "mcdonald's collection 2022": 'McDonalds 2022',
    "mcdonald's collection 2023": 'McDonalds 2023',
    "mcdonald's collection 2024": 'McDonalds 2024',
    'radiant collection': 'Legendary Treasures',
    'wizards black star promos': 'Promo',
    'nintendo black star promos': 'Promo',
    'dp black star promos': 'Promo',
    'hgss black star promos': 'Promo',
    'bw black star promos': 'Promo',
    'xy black star promos': 'Promo',
    'sm black star promos': 'Promo',
    'swsh black star promos': 'Promo',
    'svp black star promos': 'Promo',
    'mep black star promos': 'Promo',
    'miscellaneous promos': 'Promo',
    'w promotional': 'Promo',
    'yellow a alternate': 'Promo',
    'promos-a': 'Promo',
  };

  /// PokePrices lists the same grade ladder as PriceCharting, but its pages
  /// are directly readable. BankTCG uses the same product slugs as a fallback.
  Future<Map<String, dynamic>?> fetchForCard({
    required String name,
    required String set,
    required String number,
    String game = 'pokemon',
    String? language,
    String? existingUrl,
    String? variant,
  }) async {
    if (name.trim().isEmpty) return null;

    final productUrls = buildUrlCandidates(
      name: name,
      set: set,
      number: number,
      game: game,
      variant: variant ?? '',
    );

    if (game != 'mtg') {
      final mirror = await _fetchPokePrices(
        set: set,
        productUrls: productUrls,
      );
      if (mirror != null) return mirror;
      final bank = await _fetchBankTcg(productUrls);
      if (bank != null) return bank;
    }

    final candidates = <String>[];
    // Prefer the exact printing (for example Drednaw [Cracked Ice]) over the
    // base card, then fall back to a saved URL and the plain base product.
    for (final url in productUrls) {
      if (!candidates.contains(url)) candidates.add(url);
    }
    final saved = (existingUrl ?? '').trim();
    if (saved.isNotEmpty && !candidates.contains(saved)) candidates.add(saved);

    for (final url in candidates) {
      final markdown = await _read(url);
      if (markdown == null) continue;
      final parsed = parsePage(markdown, url: url);
      if (parsed != null) return parsed;
    }

    // Fallback: search PriceCharting by name, variant and collector number.
    // This also handles set names that use a different slug on the site.
    final variantQuery = (variant ?? '').trim();
    final query = [
      name,
      if (variantQuery.isNotEmpty) variantQuery,
      number,
      set,
    ].where((part) => part.trim().isNotEmpty).join(' ').trim();
    if (query.isEmpty) return null;

    final searchUrl =
        'https://www.pricecharting.com/search-products?q=${Uri.encodeQueryComponent(query)}&type=prices';
    final searchMarkdown = await _read(searchUrl);
    if (searchMarkdown == null) return null;

    final productUrl = findProductUrl(
      searchMarkdown,
      name: name,
      number: number,
      set: set,
      variant: variant,
    );
    if (productUrl == null || candidates.contains(productUrl)) return null;

    final markdown = await _read(productUrl);
    if (markdown == null) return null;
    return parsePage(markdown, url: productUrl);
  }

  static List<String> pokePricesSetCandidates(String set) {
    final raw = set.trim();
    if (raw.isEmpty) return const <String>[];
    final alias = _pokePricesSetAliases[_lookupKey(raw)];
    return <String>[alias ?? raw];
  }

  static String _lookupKey(String value) {
    var text = value
        .toLowerCase()
        .replaceAll('’', "'")
        .replaceAll('–', '-')
        .replaceAll('—', '-');
    const replacements = <String, String>{
      'á': 'a',
      'ä': 'a',
      'č': 'c',
      'ď': 'd',
      'é': 'e',
      'ě': 'e',
      'í': 'i',
      'ň': 'n',
      'ó': 'o',
      'ö': 'o',
      'ř': 'r',
      'š': 's',
      'ť': 't',
      'ú': 'u',
      'ů': 'u',
      'ü': 'u',
      'ý': 'y',
      'ž': 'z',
    };
    replacements.forEach((from, to) => text = text.replaceAll(from, to));
    return text.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String _cardSlugFromUrl(String url) {
    final parsed = Uri.tryParse(url);
    if (parsed == null || parsed.pathSegments.isEmpty) return '';
    return parsed.pathSegments.last.trim();
  }

  Future<String?> _getText(String url) async {
    try {
      final response = await _client
          .get(
            Uri.parse(url),
            headers: const {
              'Accept': 'text/html,application/xhtml+xml',
              'User-Agent':
                  'Mozilla/5.0 (Linux; Android 14) RaritioTCG/1.0',
            },
          )
          .timeout(const Duration(seconds: 18));
      if (response.statusCode != 200) return null;
      return utf8.decode(response.bodyBytes, allowMalformed: true);
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> _fetchPokePrices({
    required String set,
    required List<String> productUrls,
  }) async {
    final setNames = pokePricesSetCandidates(set);
    if (setNames.isEmpty) return null;
    for (final productUrl in productUrls) {
      final slug = _cardSlugFromUrl(productUrl);
      if (slug.isEmpty) continue;
      for (final setName in setNames) {
        final pageUrl =
            '$_pokePricesBase${Uri.encodeComponent(setName)}/card/$slug';
        final html = await _getText(pageUrl);
        if (html == null) continue;
        final parsed = parsePokePricesHtml(html, slug: slug, url: productUrl);
        if (parsed != null) return parsed;
      }
    }
    return null;
  }

  /// PokePrices embeds the complete PriceCharting-style grade ladder in its
  /// React payload as `"raw_usd":144,"psa10_usd":23750,...` (US cents).
  static Map<String, dynamic>? parsePokePricesHtml(
    String html, {
    required String slug,
    String? url,
  }) {
    final text = html.replaceAll(r'\"', '"');
    final slugMatch =
        RegExp(r'"card_url_slug"\s*:\s*"([^"]+)"').firstMatch(text);
    if (slugMatch == null || slugMatch.group(1) != slug) return null;

    const fields = <List<String>>[
      <String>['raw_usd', 'Ungraded'],
      <String>['grade1_usd', 'Grade 1'],
      <String>['grade2_usd', 'Grade 2'],
      <String>['grade3_usd', 'Grade 3'],
      <String>['grade4_usd', 'Grade 4'],
      <String>['grade5_usd', 'Grade 5'],
      <String>['grade6_usd', 'Grade 6'],
      <String>['psa7_usd', 'PSA 7'],
      <String>['psa8_usd', 'PSA 8'],
      <String>['psa9_usd', 'PSA 9'],
      <String>['cgc95_usd', 'CGC 9.5'],
      <String>['bgs95_usd', 'BGS 9.5'],
      <String>['psa10_usd', 'PSA 10'],
      <String>['bgs10_usd', 'BGS 10'],
      <String>['bgs10black_usd', 'BGS 10 Black'],
      <String>['cgc10_usd', 'CGC 10'],
      <String>['cgc10pristine_usd', 'CGC 10 Pristine'],
      <String>['sgc10_usd', 'SGC 10'],
      <String>['tag10_usd', 'TAG 10'],
      <String>['ace10_usd', 'ACE 10'],
    ];
    final grades = <Map<String, dynamic>>[];
    for (final field in fields) {
      final match = RegExp(
        '"${field[0]}"\\s*:\\s*(null|-?[0-9]+(?:\\.[0-9]+)?)',
      ).firstMatch(text);
      if (match == null) continue;
      final cents = double.tryParse(match.group(1) ?? '');
      if (cents == null || cents <= 0) continue;
      grades.add(<String, dynamic>{
        'label': field[1],
        'price': cents / 100.0,
      });
    }
    if (grades.isEmpty) return null;
    final price = grades.firstWhere(
      (grade) => grade['label'] == 'Ungraded',
      orElse: () => grades.first,
    )['price'] as double;
    return <String, dynamic>{
      'url': url,
      'gradePrices': grades,
      'price': price,
      'priceHistory': <Map<String, dynamic>>[],
      'source': 'pricecharting',
      'updated': DateTime.now().toUtc().toIso8601String(),
    };
  }

  Future<Map<String, dynamic>?> _fetchBankTcg(List<String> productUrls) async {
    for (final productUrl in productUrls) {
      final parsedUrl = Uri.tryParse(productUrl);
      if (parsedUrl == null) continue;
      final segments = parsedUrl.pathSegments
          .where((segment) => segment.isNotEmpty)
          .toList();
      if (segments.length < 3 || segments[0] != 'game') continue;
      final consoleSlug = segments[segments.length - 2];
      final cardSlug = segments.last;
      final pageUrl = '$_bankTcgBase$consoleSlug/$cardSlug';
      final html = await _getText(pageUrl);
      if (html == null) continue;
      final parsed = parseBankTcgHtml(html, url: productUrl);
      if (parsed != null) return parsed;
    }
    return null;
  }

  /// BankTCG exposes the PriceCharting product under the same console/card
  /// slugs and publishes ungraded/PSA prices as schema.org Product offers.
  static Map<String, dynamic>? parseBankTcgHtml(
    String html, {
    String? url,
  }) {
    final grades = <Map<String, dynamic>>[];
    final scripts = RegExp(
      r'<script[^>]*type="application/ld\+json"[^>]*>([\s\S]*?)</script>',
    ).allMatches(html);
    for (final script in scripts) {
      try {
        final decoded = jsonDecode(script.group(1) ?? '');
        final items = decoded is List ? decoded : <dynamic>[decoded];
        for (final item in items) {
          if (item is! Map || item['@type'] != 'Product') continue;
          final offersRaw = item['offers'];
          final offers = <dynamic>[];
          if (offersRaw is Map) {
            final nested = offersRaw['offers'];
            if (nested is List) {
              offers.addAll(nested);
            } else {
              offers.add(offersRaw);
            }
          } else if (offersRaw is List) {
            offers.addAll(offersRaw);
          }
          for (final offer in offers) {
            if (offer is! Map) continue;
            final rawName = (offer['name'] ?? '').toString().trim();
            if (rawName.isEmpty) continue;
            final price = double.tryParse(
              (offer['price'] ?? '').toString().replaceAll(',', ''),
            );
            if (price == null || price <= 0) continue;
            final lower = rawName.toLowerCase();
            final label = lower.contains('raw') || lower.contains('ungraded')
                ? 'Ungraded'
                : rawName
                    .replaceAll(RegExp(r'\s+Graded$', caseSensitive: false), '')
                    .trim();
            if (label.isEmpty || grades.any((grade) => grade['label'] == label)) {
              continue;
            }
            grades.add(<String, dynamic>{'label': label, 'price': price});
          }
        }
      } catch (_) {
        continue;
      }
    }
    if (grades.isEmpty) return null;
    final price = grades.firstWhere(
      (grade) => grade['label'] == 'Ungraded',
      orElse: () => grades.first,
    )['price'] as double;
    return <String, dynamic>{
      'url': url,
      'gradePrices': grades,
      'price': price,
      'priceHistory': <Map<String, dynamic>>[],
      'source': 'pricecharting',
      'updated': DateTime.now().toUtc().toIso8601String(),
    };
  }

  Future<String?> _read(String targetUrl) async {
    try {
      // The reader only includes the hidden "Full Price Guide" section (all
      // grading companies) when it renders the complete page. The query option
      // is understood by the reader and is not sent to PriceCharting.
      final separator = targetUrl.contains('?') ? '&' : '?';
      final readerUrl =
          '$_readerBase$targetUrl${separator}x-return-format=html';
      final response = await _client
          .get(
            Uri.parse(readerUrl),
            headers: const {
              'Accept': 'text/plain',
              'User-Agent': 'RaritioTCG/1.0 (Android)',
            },
          )
          .timeout(const Duration(seconds: 35));
      if (response.statusCode != 200) return null;
      return utf8.decode(response.bodyBytes, allowMalformed: true);
    } catch (_) {
      return null;
    }
  }

  /// PriceCharting prints special foils as separate products with a bracket
  /// suffix, for example "Drednaw [Cracked Ice] #39" or
  /// "Drednaw [Reverse Holo] #39". Generic finishes (Normal/Holo/Foil) use
  /// the base product instead.
  static List<String> variantNameCandidates(String variant) {
    final raw = variant.trim();
    if (raw.isEmpty) return const <String>[];
    final result = <String>[];
    void add(String value) {
      final cleaned = value.trim();
      if (cleaned.isEmpty) return;
      final lower = cleaned.toLowerCase();
      if (lower == 'normal' ||
          lower == 'non-holo' ||
          lower == 'non holo' ||
          lower == 'nonfoil' ||
          lower == 'non-foil' ||
          lower == 'foil' ||
          lower == 'holo') {
        return;
      }
      if (!result.any((existing) => existing.toLowerCase() == lower)) {
        result.add(cleaned);
      }
    }

    final dashParts = raw.split(RegExp(r'\s+[-–—]\s+'));
    if (dashParts.length > 1) add(dashParts.last);
    add(raw.replaceAll(RegExp(r'\s*\([^)]*\)'), ''));
    return result;
  }

  static List<String> buildVariantUrlCandidates({
    required String name,
    required String set,
    required String number,
    String game = 'pokemon',
    String variant = '',
  }) {
    final urls = <String>[];
    for (final variantName in variantNameCandidates(variant)) {
      final url = _buildUrlForName('$name [$variantName]', set, number, game);
      if (url != null && !urls.contains(url)) urls.add(url);
    }
    return urls;
  }

  static List<String> buildUrlCandidates({
    required String name,
    required String set,
    required String number,
    String game = 'pokemon',
    String variant = '',
  }) {
    final urls = <String>[];
    void add(String? url) {
      if (url != null && url.isNotEmpty && !urls.contains(url)) urls.add(url);
    }

    for (final url in buildVariantUrlCandidates(
      name: name,
      set: set,
      number: number,
      game: game,
      variant: variant,
    )) {
      add(url);
    }
    add(_buildUrlForName(name, set, number, game));
    return urls;
  }

  static String? buildUrl({
    required String name,
    required String set,
    required String number,
    String game = 'pokemon',
    String variant = '',
  }) {
    final urls = buildUrlCandidates(
      name: name,
      set: set,
      number: number,
      game: game,
      variant: variant,
    );
    return urls.isEmpty ? null : urls.first;
  }

  static String? _buildUrlForName(
    String name,
    String set,
    String number,
    String game,
  ) {
    final setSlug = slugify(set);
    final nameSlug = slugify(name);
    final numberSlug = _numberSlug(number);
    if (setSlug.isEmpty || nameSlug.isEmpty || numberSlug.isEmpty) return null;

    final category = game == 'mtg' ? 'magic-the-gathering' : 'pokemon';
    final prefix = setSlug.startsWith('pokemon') ? '' : '$category-';
    return 'https://www.pricecharting.com/game/$prefix$setSlug/$nameSlug-$numberSlug';
  }

  static String? findProductUrl(
    String markdown, {
    required String name,
    required String number,
    String? set,
    String? variant,
  }) {
    final wantedName = _normalizeText(name);
    final wantedNumber = _normalizeNumber(number);
    final setSlug = slugify(set ?? '');
    final variantSlugs = variantNameCandidates(variant ?? '')
        .map(slugify)
        .where((slug) => slug.isNotEmpty)
        .toList();

    // Product titles for special foils contain nested brackets, e.g.
    // "[Drednaw [Cracked Ice] #39](https://.../drednaw-cracked-ice-39)".
    final links = RegExp(
      r'\[((?:[^\[\]]|\[[^\]]*\])+)\]\((https://www\.pricecharting\.com/game/[^)\s]+)',
    ).allMatches(markdown);

    String? nameAndNumberMatch;
    String? variantMatch;
    String? setMatch;
    for (final link in links) {
      final title = _normalizeText(link.group(1) ?? '');
      final url = link.group(2) ?? '';
      if (url.isEmpty) continue;

      final titleWithoutNumber = title.split('#').first.trim();
      final nameMatches = wantedName.isNotEmpty &&
          (title.contains(wantedName) ||
              wantedName.contains(titleWithoutNumber) ||
              titleWithoutNumber.contains(wantedName));
      final numberMatches = wantedNumber.isEmpty || title.contains(wantedNumber);
      if (!nameMatches || !numberMatches) continue;

      final inSet = setSlug.isNotEmpty && url.contains(setSlug);
      final titleSlug = slugify(title);
      final variantMatches = variantSlugs.isEmpty ||
          variantSlugs.any((slug) => url.contains(slug) || titleSlug.contains(slug));
      if (inSet && variantMatches) return url;
      if (inSet) setMatch ??= url;
      if (variantMatches && variantSlugs.isNotEmpty) variantMatch ??= url;
      nameAndNumberMatch ??= url;
    }
    // Prefer the exact printing; then a product in the right set; then a
    // variant match from another set slug; never a random unrelated first hit.
    return setMatch ?? variantMatch ?? nameAndNumberMatch;
  }

  static Map<String, dynamic>? parsePage(String markdown, {String? url}) {
    // Prefer the complete guide (Ungraded, Grade 1-9.5, PSA/BGS/CGC/SGC/TAG/
    // ACE 10 and their variants). The compact table only contains a subset.
    final grades = _parseFullPriceGuide(markdown);
    if (grades.isEmpty) grades.addAll(_parseGradeTable(markdown));
    final history = _parseSoldHistory(markdown);
    if (grades.isEmpty && history.isEmpty) return null;

    double price = 0;
    for (final grade in grades) {
      if (grade['label'] == 'Ungraded') {
        price = (grade['price'] as num).toDouble();
        break;
      }
    }
    if (price <= 0 && grades.isNotEmpty) {
      price = (grades.first['price'] as num).toDouble();
    }

    return <String, dynamic>{
      'url': url,
      'gradePrices': grades,
      'price': price,
      'priceHistory': history,
      'source': 'pricecharting',
      'updated': DateTime.now().toUtc().toIso8601String(),
    };
  }

  static List<Map<String, dynamic>> _parseFullPriceGuide(String markdown) {
    final lines = markdown.split(RegExp(r'\r?\n'));
    var inGuide = false;
    final result = <Map<String, dynamic>>[];
    final pricePattern =
        RegExp(r'^(.+?)\s*\$([0-9][0-9,]*(?:\.[0-9]+)?)\s*$');
    final noPricePattern = RegExp(r'^(.+?)\s*-\s*$');

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (!inGuide) {
        if (line.toLowerCase().startsWith('## full price guide')) {
          inGuide = true;
        }
        continue;
      }

      if (line.isEmpty) {
        if (result.isNotEmpty) break;
        continue;
      }
      if (line.toLowerCase().startsWith('all prices are')) break;

      final priceMatch = pricePattern.firstMatch(line);
      if (priceMatch != null) {
        final label = _cleanLabel(priceMatch.group(1) ?? '');
        final price = double.tryParse(
          (priceMatch.group(2) ?? '').replaceAll(',', ''),
        );
        if (label.isNotEmpty && price != null && price > 0) {
          result.add(<String, dynamic>{'label': label, 'price': price});
        }
        continue;
      }

      // PriceCharting lists some grades without a market price, for example
      // "TAG 10 -". They are intentionally skipped instead of shown as $0.
      if (noPricePattern.hasMatch(line)) continue;

      if (result.isNotEmpty) break;
    }

    return result;
  }

  static List<Map<String, dynamic>> _parseGradeTable(String markdown) {
    final lines = markdown.split(RegExp(r'\r?\n'));
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (!line.startsWith('|')) continue;
      if (!line.contains('Ungraded') || !line.toLowerCase().contains('grade')) {
        continue;
      }

      final headers = _tableCells(line);
      if (headers.length < 2) continue;

      var dataIndex = i + 1;
      while (dataIndex < lines.length &&
          (!lines[dataIndex].trim().startsWith('|') ||
              _isSeparator(lines[dataIndex]))) {
        dataIndex++;
      }
      if (dataIndex >= lines.length) continue;

      final values = _tableCells(lines[dataIndex]);
      if (values.isEmpty) continue;

      final result = <Map<String, dynamic>>[];
      for (var column = 0; column < headers.length; column++) {
        final label = _cleanLabel(headers[column]);
        if (label.isEmpty || label.toLowerCase() == 'volume') continue;
        final cell = column < values.length ? values[column] : '';
        final price = _firstPrice(cell);
        if (price == null || price <= 0) continue;
        result.add(<String, dynamic>{'label': label, 'price': price});
      }
      if (result.isNotEmpty) return result;
    }
    return <Map<String, dynamic>>[];
  }

  static List<Map<String, dynamic>> _parseSoldHistory(String markdown) {
    final byDate = <String, double>{};
    final linePattern = RegExp(r'^\|\s*(\d{4}-\d{2}-\d{2})\s*\|(.*)$');
    final pricePattern = RegExp(r'\$\s*([0-9][0-9,]*\.?[0-9]*)');

    for (final line in markdown.split(RegExp(r'\r?\n'))) {
      final match = linePattern.firstMatch(line.trim());
      if (match == null) continue;
      final date = match.group(1)!;
      final rest = match.group(2)!;
      final prices = pricePattern
          .allMatches(rest)
          .map((price) => double.tryParse(
                (price.group(1) ?? '').replaceAll(',', ''),
              ))
          .whereType<double>()
          .where((price) => price > 0)
          .toList();
      if (prices.isEmpty) continue;
      // The sold price is the last amount in the row (shipping/asking prices
      // can appear before it).
      byDate[date] = prices.last;
    }

    final points = byDate.entries
        .map((entry) => <String, dynamic>{
              'date': entry.key,
              'price': entry.value,
              'source': 'pricecharting',
            })
        .toList()
      ..sort((a, b) => (a['date'] as String).compareTo(b['date'] as String));
    return points.length > 40
        ? points.sublist(points.length - 40)
        : points;
  }

  static List<String> _tableCells(String line) {
    final trimmed = line.trim();
    final withoutEdges = trimmed.startsWith('|') ? trimmed.substring(1) : trimmed;
    final value = withoutEdges.endsWith('|')
        ? withoutEdges.substring(0, withoutEdges.length - 1)
        : withoutEdges;
    return value.split('|').map((cell) => cell.trim()).toList();
  }

  static bool _isSeparator(String line) {
    final cells = _tableCells(line);
    if (cells.isEmpty) return false;
    return cells.every((cell) {
      final value = cell.replaceAll(RegExp(r'[\s:\-]'), '');
      return value.isEmpty;
    });
  }

  static String _cleanLabel(String value) {
    return value
        .replaceAllMapped(
          RegExp(r'\[([^\]]*)\]\([^)]*\)'),
          (match) => match.group(1) ?? '',
        )
        .replaceAll(RegExp(r'[*_`]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static double? _firstPrice(String value) {
    final match = RegExp(r'\$\s*([0-9][0-9,]*\.?[0-9]*)').firstMatch(value);
    if (match == null) return null;
    return double.tryParse((match.group(1) ?? '').replaceAll(',', ''));
  }

  static String _numberSlug(String value) {
    final first = value.split('/').first.trim().toLowerCase();
    final match = RegExp(r'^([a-z]*)(\d+)$').firstMatch(first);
    if (match == null) return slugify(first);
    final prefix = match.group(1) ?? '';
    final digits = (match.group(2) ?? '').replaceFirst(RegExp(r'^0+'), '');
    return slugify('$prefix${digits.isEmpty ? '0' : digits}');
  }

  static String _normalizeNumber(String value) {
    final first = value.split('/').first.trim().toLowerCase();
    final match = RegExp(r'^([a-z]*)(\d+)$').firstMatch(first);
    if (match == null) return _normalizeText(first);
    final prefix = match.group(1) ?? '';
    final digits = (match.group(2) ?? '').replaceFirst(RegExp(r'^0+'), '');
    return _normalizeText('$prefix${digits.isEmpty ? '0' : digits}');
  }

  static String _normalizeText(String value) {
    return slugify(value).replaceAll('-', ' ').trim();
  }

  static String slugify(String value) {
    const replacements = {
      'á': 'a',
      'à': 'a',
      'ä': 'a',
      'â': 'a',
      'ã': 'a',
      'å': 'a',
      'é': 'e',
      'è': 'e',
      'ë': 'e',
      'ê': 'e',
      'í': 'i',
      'ì': 'i',
      'ï': 'i',
      'î': 'i',
      'ó': 'o',
      'ò': 'o',
      'ö': 'o',
      'ô': 'o',
      'õ': 'o',
      'ú': 'u',
      'ù': 'u',
      'ü': 'u',
      'û': 'u',
      'ý': 'y',
      'ÿ': 'y',
      'ñ': 'n',
      'ç': 'c',
      'ß': 'ss',
    };
    var text = value.toLowerCase();
    replacements.forEach((from, to) {
      text = text.replaceAll(from, to);
    });
    return text
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
  }
}

