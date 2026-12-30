import 'dart:convert';

import 'package:http/http.dart' as http;

/// Last-resort USD price lookup through TCGplayer's public TCGCSV mirror.
///
/// TCGdex occasionally has a card record whose pricing object is empty (for
/// example Dragon Majesty's Blaine's Last Stand). TCGCSV exposes the same
/// TCGplayer market prices as simple JSON and no API key is needed.
class TcgCsvPriceService {
  static const String _base = 'https://tcgcsv.com/tcgplayer';
  static const Duration _ttl = Duration(hours: 12);
  static const Map<String, int> _categoryIds = <String, int>{
    'pokemon': 3,
    'mtg': 1,
  };

  TcgCsvPriceService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  DateTime? _groupsAt;
  final Map<int, List<Map<String, dynamic>>> _groupsByCategory = {};
  final Map<String, _TcgCsvGroupData> _groupCache = {};

  Future<Map<String, dynamic>?> getPrice({
    required String game,
    required String setName,
    required String cardName,
    required String number,
    String finish = '',
  }) async {
    final category = _categoryIds[game.trim().toLowerCase()];
    if (category == null) return null;
    if (setName.trim().isEmpty || cardName.trim().isEmpty) return null;

    final group = await _findGroup(category, setName);
    if (group == null) return null;
    final groupId = int.tryParse(group['groupId']?.toString() ?? '') ?? 0;
    if (groupId <= 0) return null;

    final data = await _loadGroup(category, groupId);
    if (data == null) return null;

    final wantedNumber = _normalizeNumber(number);
    final wantedName = _normalizeName(cardName);
    Map<String, dynamic>? bestProduct;
    var bestLength = 1 << 30;
    for (final product in data.products) {
      if (wantedNumber.isNotEmpty && _productNumber(product) != wantedNumber) {
        continue;
      }
      final productName = _normalizeName(
        (product['name'] ?? product['cleanName'] ?? '').toString(),
      );
      if (wantedName.isEmpty || productName.isEmpty) continue;
      if (productName != wantedName && !productName.startsWith(wantedName)) {
        continue;
      }
      // Prefer the plain printing ("Blaine's Last Stand") over variants such
      // as "Blaine's Last Stand (Full Art)" when both share a number.
      if (productName.length < bestLength) {
        bestLength = productName.length;
        bestProduct = product;
      }
    }
    if (bestProduct == null) return null;

    final productId =
        int.tryParse(bestProduct['productId']?.toString() ?? '') ?? 0;
    final prices = data.pricesByProduct[productId];
    final price = _selectPrice(prices, finish);
    if (price == null || price <= 0) return null;
    return <String, dynamic>{
      'price': price,
      'currency': 'USD',
      'source': 'tcgplayer',
      'url': bestProduct['url']?.toString() ?? '',
      'updated': DateTime.now().toUtc().toIso8601String(),
    };
  }

  Future<Map<String, dynamic>?> _findGroup(int category, String setName) async {
    final groups = await _groups(category);
    if (groups.isEmpty) return null;
    final wanted = _normalizeName(setName);
    final wantedAbbr = _normalizeName(setName);
    if (wanted.isEmpty) return null;
    for (final group in groups) {
      final rawName = (group['name'] ?? '').toString();
      final stripped = rawName.replaceFirst(
        RegExp(r'^[A-Za-z0-9]{1,10}:\s*'),
        '',
      );
      final name = _normalizeName(stripped);
      final fullName = _normalizeName(rawName);
      final abbreviation = _normalizeName(
        (group['abbreviation'] ?? '').toString(),
      );
      if (wanted == name ||
          wanted == fullName ||
          (abbreviation.isNotEmpty && wantedAbbr == abbreviation)) {
        return group;
      }
    }
    return null;
  }

  Future<List<Map<String, dynamic>>> _groups(int category) async {
    final cached = _groupsByCategory[category];
    final now = DateTime.now();
    if (cached != null &&
        _groupsAt != null &&
        now.difference(_groupsAt!) < _ttl) {
      return cached;
    }
    final json = await _getJson('$_base/$category/groups');
    if (json == null) return cached ?? const <Map<String, dynamic>>[];
    final raw = json['results'];
    if (raw is! List) return cached ?? const <Map<String, dynamic>>[];
    final groups = raw
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
    _groupsByCategory[category] = groups;
    _groupsAt = now;
    return groups;
  }

  Future<_TcgCsvGroupData?> _loadGroup(int category, int groupId) async {
    final key = '$category/$groupId';
    final cached = _groupCache[key];
    final now = DateTime.now();
    if (cached != null && now.difference(cached.at) < _ttl) return cached;

    final results = await Future.wait<Map<String, dynamic>?>([
      _getJson('$_base/$category/$groupId/products'),
      _getJson('$_base/$category/$groupId/prices'),
    ]);
    final productsJson = results[0];
    final pricesJson = results[1];
    if (productsJson == null || pricesJson == null) return null;

    final productsRaw = productsJson['results'];
    final pricesRaw = pricesJson['results'];
    if (productsRaw is! List || pricesRaw is! List) return null;
    final products = productsRaw
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
    final pricesByProduct = <int, List<Map<String, dynamic>>>{};
    for (final raw in pricesRaw) {
      if (raw is! Map) continue;
      final price = Map<String, dynamic>.from(raw);
      final id = int.tryParse(price['productId']?.toString() ?? '');
      if (id == null) continue;
      pricesByProduct
          .putIfAbsent(id, () => <Map<String, dynamic>>[])
          .add(price);
    }
    final data = _TcgCsvGroupData(
      at: now,
      products: products,
      pricesByProduct: pricesByProduct,
    );
    _groupCache[key] = data;
    return data;
  }

  Future<Map<String, dynamic>?> _getJson(String url) async {
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final response = await _client
            .get(
              Uri.parse(url),
              headers: const {
                'Accept': 'application/json',
                'User-Agent': 'RaritioTCG/1.0',
              },
            )
            .timeout(const Duration(seconds: 12));
        if (response.statusCode == 200) {
          final decoded = jsonDecode(utf8.decode(response.bodyBytes));
          if (decoded is Map) return Map<String, dynamic>.from(decoded);
        }
      } catch (_) {
        // Retry transient network errors from the public mirror.
      }
      if (attempt < 2) {
        await Future<void>.delayed(Duration(milliseconds: 450 * (attempt + 1)));
      }
    }
    return null;
  }

  static String _productNumber(Map<String, dynamic> product) {
    final extended = product['extendedData'];
    if (extended is List) {
      for (final entry in extended) {
        if (entry is Map &&
            (entry['name'] ?? '').toString().toLowerCase() == 'number') {
          return _normalizeNumber((entry['value'] ?? '').toString());
        }
      }
    }
    return _normalizeNumber(
      (product['number'] ?? product['cardNumber'] ?? '').toString(),
    );
  }

  static double? _selectPrice(
    List<Map<String, dynamic>>? entries,
    String finish,
  ) {
    if (entries == null || entries.isEmpty) return null;
    final normalized = finish.trim().toLowerCase();
    final preferred = switch (normalized) {
      'reverse' => const ['Reverse Holofoil', 'Reverse Holo'],
      'holo' => const ['Holofoil', 'Holo', 'Foil'],
      'foil' => const ['Foil', 'Holofoil', 'Holo'],
      'etched' => const ['Etched Holofoil', 'Etched Foil', 'Foil', 'Holofoil'],
      'firstedition' || 'first edition' => const [
        '1st Edition Holofoil',
        '1st Edition',
        'Holofoil',
      ],
      _ => const ['Normal', 'Holofoil', 'Foil', 'Reverse Holofoil'],
    };
    double? pick(Map<String, dynamic> entry) {
      for (final field in const ['marketPrice', 'midPrice', 'lowPrice']) {
        final value = entry[field];
        final price = value is num
            ? value.toDouble()
            : double.tryParse(value?.toString() ?? '');
        if (price != null && price > 0) return price;
      }
      return null;
    }

    for (final subtype in preferred) {
      for (final entry in entries) {
        if ((entry['subTypeName'] ?? '').toString().toLowerCase() ==
            subtype.toLowerCase()) {
          final price = pick(entry);
          if (price != null) return price;
        }
      }
    }
    for (final entry in entries) {
      final price = pick(entry);
      if (price != null) return price;
    }
    return null;
  }

  static String _normalizeNumber(String value) {
    final first = value.split('/').first.trim().toLowerCase();
    final match = RegExp(r'^([a-z]*)(\d+)$').firstMatch(first);
    if (match == null) {
      return first.replaceAll(RegExp(r'[^a-z0-9]'), '');
    }
    final prefix = match.group(1) ?? '';
    final digits = (match.group(2) ?? '').replaceFirst(RegExp(r'^0+'), '');
    return '$prefix${digits.isEmpty ? '0' : digits}';
  }

  static String _normalizeName(String value) {
    return value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '');
  }
}

class _TcgCsvGroupData {
  const _TcgCsvGroupData({
    required this.at,
    required this.products,
    required this.pricesByProduct,
  });

  final DateTime at;
  final List<Map<String, dynamic>> products;
  final Map<int, List<Map<String, dynamic>>> pricesByProduct;
}
