import 'package:http/http.dart' as http;

import 'dart:convert';

class PriceService {
  static const String ptcgApiBase = 'https://api.pokemontcg.io/v2';
  static const String mtgApiBase = 'https://api.scryfall.com/cards';

  static const Duration _priceCacheTtl = Duration(hours: 6);
  final Map<String, ({DateTime at, double price})> _scryfallPriceCache = {};
  final Map<String, DateTime> _scryfallBackoff = {};
  DateTime _lastScryfallRequest = DateTime.fromMillisecondsSinceEpoch(0);

  String _tcgdexBase(String language) => 'https://api.tcgdex.net/v2/$language';

  Future<void> _throttleScryfall() async {
    final next = _lastScryfallRequest.add(const Duration(milliseconds: 200));
    final now = DateTime.now();
    if (next.isAfter(now)) await Future.delayed(next.difference(now));
    _lastScryfallRequest = DateTime.now();
  }

  Future<http.Response?> _getScryfall(Uri uri) async {
    const headers = {
      'User-Agent': 'RaritioTCG/1.0',
      'Accept': 'application/json',
    };
    if (_scryfallBackoff['api.scryfall.com']?.isAfter(DateTime.now()) ?? false) {
      return null;
    }
    for (var attempt = 0; attempt < 3; attempt++) {
      await _throttleScryfall();
      try {
        final response = await http
            .get(uri, headers: headers)
            .timeout(const Duration(seconds: 5));
        if (response.statusCode == 429) {
          final raw = response.headers['retry-after']?.trim() ?? '';
          final secs = int.tryParse(raw);
          final wait = Duration(seconds: (secs ?? 1).clamp(1, 8));
          _scryfallBackoff['api.scryfall.com'] = DateTime.now().add(wait);
          if (attempt < 2) {
            await Future.delayed(wait);
            continue;
          }
          return null;
        }
        return response;
      } catch (_) {
        if (attempt >= 2) return null;
        await Future.delayed(Duration(milliseconds: 500 * (attempt + 1)));
      }
    }
    return null;
  }

  /// Get price for a Pokémon card by ID.
  /// [source] is either 'tcgdex' (default) or 'ptcg' (pokemontcg.io).
  /// [language] selects the TCGdex language endpoint (en/ja/zh-cn).
  Future<double> getPokemonPrice(
    String cardId, {
    String source = 'tcgdex',
    String language = 'en',
    String? variantId,
    String? finish,
  }) async {
    // pokemontcg.io only indexes English cards.
    if (source == 'ptcg' && language == 'en') {
      return _getPtcgPrice(cardId);
    }

    try {
      final response = await _getWithRetry(
        '${_tcgdexBase(language)}/cards/$cardId',
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final selected = _findVariant(data, variantId, finish);
        if (selected != null) {
          final price = _variantPrice(selected, card: data);
          if (price > 0) return price;
        }
        final topLevel = _priceFromPricingForFinish(
          data['pricing'],
          finish,
          card: data,
        );
        if (topLevel > 0) return topLevel;
      }
    } catch (e) {
      print("Error fetching Pokemon price ($language): $e");
    }
    return 0.0;
  }

  dynamic _findVariant(dynamic card, String? variantId, String? finish) {
    if (card is! Map) return null;
    final variants = card['variants_detailed'];
    if (variants is! List) return null;

    if (variantId != null && variantId.trim().isNotEmpty) {
      for (final variant in variants) {
        if (variant is Map &&
            variant['variantId']?.toString() == variantId.trim()) {
          return variant;
        }
      }
    }

    if (finish == null || finish.trim().isEmpty) return null;
    final wanted = finish.trim().toLowerCase();
    final matching = variants.whereType<Map>().where((variant) {
      return _finishForVariant(variant) == wanted;
    }).toList();
    if (matching.isEmpty) return null;
    final plain = matching.where((variant) {
      final stamp = variant['stamp'];
      final foil = variant['foil']?.toString().trim() ?? '';
      return (stamp is! List || stamp.isEmpty) && foil.isEmpty;
    }).toList();
    if (plain.isNotEmpty) return plain.first;
    final unstamped = matching.where((variant) {
      final stamp = variant['stamp'];
      return stamp is! List || stamp.isEmpty;
    }).toList();
    return unstamped.isNotEmpty ? unstamped.first : matching.first;
  }

  String _finishForVariant(Map variant) {
    final foil = variant['foil']?.toString().trim().toLowerCase() ?? '';
    if (foil == 'rainbow') return 'rainbow';
    if (foil == 'gold') return 'gold';
    if (foil == 'cosmos') return 'cosmos';
    if (foil == 'textured' || foil == 'texture') return 'textured';
    if (foil == 'etched') return 'etched';
    final type = variant['type']?.toString().trim().toLowerCase() ?? '';
    if (type == 'reverse') return 'reverse';
    if (type == 'holo') return 'holo';
    if (type == 'normal') return 'normal';
    return type;
  }

  double _variantPrice(Map variant, {dynamic card}) {
    final type = variant['type']?.toString().trim().toLowerCase() ?? '';
    final pricing = variant['pricing'];
    if (pricing is! Map) return 0;

    final cardmarket = pricing['cardmarket'];
    if (cardmarket is Map) {
      final useHolo = _useHoloPrice(type, card);
      final average = _number(cardmarket[useHolo ? 'avg-holo' : 'avg']);
      final trend = _number(cardmarket[useHolo ? 'trend-holo' : 'trend']);
      final low = _number(cardmarket[useHolo ? 'low-holo' : 'low']);
      final fallbackAverage = _number(cardmarket[useHolo ? 'avg' : 'avg-holo']);
      final fallbackTrend = _number(
        cardmarket[useHolo ? 'trend' : 'trend-holo'],
      );
      final fallbackLow = _number(cardmarket[useHolo ? 'low' : 'low-holo']);
      if (average > 0) return average;
      if (trend > 0) return trend;
      if (low > 0) return low;
      if (fallbackAverage > 0) return fallbackAverage;
      if (fallbackTrend > 0) return fallbackTrend;
      if (fallbackLow > 0) return fallbackLow;
    }
    return _priceFromTcgplayer(pricing);
  }

  double _priceFromPricingForFinish(
    dynamic pricing,
    String? finish, {
    dynamic card,
  }) {
    if (pricing is! Map) return 0;
    final cardmarket = pricing['cardmarket'];
    if (cardmarket is Map) {
      final type = (finish ?? '').trim().toLowerCase();
      final useHolo =
          type.isNotEmpty &&
          type != 'normal' &&
          type != 'firstEdition' &&
          _useHoloPrice(type, card);
      final average = _number(cardmarket[useHolo ? 'avg-holo' : 'avg']);
      final trend = _number(cardmarket[useHolo ? 'trend-holo' : 'trend']);
      final low = _number(cardmarket[useHolo ? 'low-holo' : 'low']);
      if (average > 0) return average;
      if (trend > 0) return trend;
      if (low > 0) return low;
    }
    return _priceFromTcgplayer(pricing);
  }

  /// TCGdex sometimes maps both holo and reverse-holo printings to the same
  /// Cardmarket product. On a reverse-only extra printing, `avg-holo` is the
  /// reverse-holo price and plain `avg` is the regular holo price. Gengar
  /// Legendary Collection 11/110 is a real example: holo ~212 EUR, reverse
  /// holo ~3810 EUR. Do not bill the reverse price to a regular holo card.
  bool _useHoloPrice(String type, dynamic card) {
    if (type == 'normal') return false;
    if (type != 'holo') return true;
    if (card is Map) {
      final variants = card['variants'];
      if (variants is Map &&
          variants['normal'] != true &&
          variants['reverse'] == true) {
        return false;
      }
    }
    return true;
  }

  double _number(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? 0;
  }

  double _priceFromTcgplayer(dynamic pricing) {
    if (pricing is! Map) return 0;
    final tcgplayer = pricing['tcgplayer'];
    if (tcgplayer is! Map) return 0;
    final average = (tcgplayer['avg'] as num?)?.toDouble() ?? 0;
    final market = (tcgplayer['market'] as num?)?.toDouble() ?? 0;
    final low = (tcgplayer['low'] as num?)?.toDouble() ?? 0;
    if (average > 0) return average;
    if (market > 0) return market;
    if (low > 0) return low;
    return 0;
  }

  Future<double> _getPtcgPrice(String cardId) async {
    try {
      final response = await http.get(Uri.parse('$ptcgApiBase/cards/$cardId'));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body)['data'];
        final tcgPrices = data['tcgplayer']?['prices'];
        if (tcgPrices != null) {
          for (final key in [
            'holofoil',
            'normal',
            'reverseHolofoil',
            '1stEditionHolofoil',
          ]) {
            final market = tcgPrices[key]?['market'];
            if (market != null) return (market as num).toDouble();
          }
        }
        final cmPrice = data['cardmarket']?['prices']?['averageSellPrice'];
        if (cmPrice != null) return (cmPrice as num).toDouble();
      }
    } catch (e) {
      print("Error fetching Pokemon price (ptcg): $e");
    }
    return 0.0;
  }

  /// Get price for an MTG printing using Scryfall. When the exact Scryfall id
  /// is known the price comes from that printing (so Full Art, Borderless,
  /// Bundle and Foil versions do not share the wrong price).
  Future<double> getMtgPrice(
    String cardName, {
    String finish = '',
    String cardId = '',
  }) async {
    try {
      final id = cardId.trim();
      final cacheKey = '${id}|${finish.toLowerCase().trim()}';
      if (id.isNotEmpty) {
        final cached = _scryfallPriceCache[cacheKey];
        if (cached != null &&
            DateTime.now().difference(cached.at) < _priceCacheTtl) {
          return cached.price;
        }
      }
      http.Response? response;
      if (id.isNotEmpty) {
        final byId = await _getScryfall(
          Uri.parse('$mtgApiBase/${Uri.encodeComponent(id)}'),
        );
        if (byId != null && byId.statusCode == 200) response = byId;
      }
      if (response == null) {
        final encodedName = Uri.encodeComponent(cardName);
        response = await _getScryfall(
          Uri.parse('$mtgApiBase/named?fuzzy=$encodedName'),
        );
      }

      if (response != null && response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final prices = data['prices'];

        if (prices != null) {
          final normalized = finish.toLowerCase().trim();
          final keys = switch (normalized) {
            'foil' => const ['usd_foil', 'eur_foil', 'usd', 'eur', 'tix'],
            'etched' => const [
              'usd_etched',
              'eur_etched',
              'usd_foil',
              'eur_foil',
              'usd',
              'eur',
            ],
            _ => const ['usd', 'eur', 'usd_foil', 'eur_foil', 'tix'],
          };
          for (final key in keys) {
            final value = prices[key];
            if (value == null) continue;
            final parsed = double.tryParse(value.toString());
            if (parsed != null && parsed > 0) {
              if (id.isNotEmpty) {
                _scryfallPriceCache[cacheKey] = (
                  at: DateTime.now(),
                  price: parsed,
                );
              }
              return parsed;
            }
          }
        }
      }
    } catch (e) {
      print("Error fetching MTG price: $e");
    }
    return 0.0;
  }

  /// Retries transient 5xx errors (TCGdex occasionally answers "no available server").
  Future<http.Response> _getWithRetry(String url) async {
    http.Response? lastResponse;
    Object? lastError;
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        lastResponse = await http
            .get(Uri.parse(url))
            .timeout(const Duration(seconds: 6));
        lastError = null;
        if (lastResponse.statusCode < 500) return lastResponse;
      } catch (error) {
        lastError = error;
      }
      if (attempt < 2) {
        await Future.delayed(const Duration(milliseconds: 700));
      }
    }
    if (lastResponse != null) return lastResponse;
    throw lastError ?? Exception('Price request failed');
  }
}
