import 'package:flutter_test/flutter_test.dart';
import 'package:raritio/services/card_service.dart';

Map<String, dynamic> _cardmarketPayload() {
  return <String, dynamic>{
    'pricing': <String, dynamic>{
      'cardmarket': <String, dynamic>{
        'avg': 0.04,
        'avg-holo': 0.12,
        'trend': 0.03,
        'trend-holo': 0.17,
        'low': 0.02,
        'low-holo': 0.02,
        'avg1': 0.03,
        'avg1-holo': 0.13,
        'avg7': 0.03,
        'avg7-holo': 0.18,
        'avg30': 0.03,
        'avg30-holo': 0.12,
      },
      'tcgplayer': <String, dynamic>{
        'unit': 'USD',
        'normal': <String, dynamic>{
          'marketPrice': 0.16,
          'midPrice': 0.2,
          'lowPrice': 0.02,
        },
        'reverse-holofoil': <String, dynamic>{
          'marketPrice': 0.27,
          'midPrice': 0.29,
          'lowPrice': 0.03,
        },
      },
    },
  };
}

void main() {
  test('uses top-level cardmarket price when variants have no pricing', () {
    final card = _cardmarketPayload();
    expect(tcgdexPriceFromCardData(card, finish: 'normal'), 0.04);
    expect(tcgdexPriceFromCardData(card, finish: 'reverse'), 0.12);
    expect(tcgdexPriceFromCardData(card, finish: 'holo'), 0.12);
  });

  test('falls back to nested TCGplayer finish prices without cardmarket', () {
    final card = _cardmarketPayload();
    (card['pricing'] as Map).remove('cardmarket');
    expect(tcgdexPriceFromCardData(card, finish: 'normal'), 0.16);
    expect(tcgdexPriceFromCardData(card, finish: 'reverse'), 0.27);
  });

  test('supports the older flat TCGplayer fields', () {
    final card = <String, dynamic>{
      'pricing': <String, dynamic>{
        'tcgplayer': <String, dynamic>{
          'avg': 1.25,
          'market': 1.10,
          'low': 0.90,
        },
      },
    };
    expect(tcgdexPriceFromCardData(card), 1.25);
  });

  test('returns zero when there is no usable pricing', () {
    expect(tcgdexPriceFromCardData(<String, dynamic>{}), 0);
    expect(
      tcgdexPriceFromCardData(<String, dynamic>{
        'pricing': <String, dynamic>{'cardmarket': <String, dynamic>{}},
      }),
      0,
    );
  });

  test('infers missing foil finishes from TCGplayer pricing keys', () {
    expect(
      tcgdexPricingFinishHints(<String, dynamic>{
        'tcgplayer': <String, dynamic>{
          'normal': <String, dynamic>{'marketPrice': 0.12},
          'reverse-holofoil': <String, dynamic>{'marketPrice': 0.25},
        },
      }),
      containsAll(<String>['normal', 'reverse']),
    );
    expect(
      tcgdexPricingFinishHints(<String, dynamic>{
        'tcgplayer': <String, dynamic>{
          'holofoil': <String, dynamic>{'marketPrice': 3.33},
        },
      }),
      <String>['holo'],
    );
    expect(
      tcgdexPricingFinishHints(<String, dynamic>{
        'tcgplayer': <String, dynamic>{
          'reverse-holofoil': <String, dynamic>{'marketPrice': 0},
          'holofoil': <String, dynamic>{'marketPrice': 0},
        },
      }),
      isEmpty,
    );
    expect(
      tcgdexPricingFinishHints(<String, dynamic>{
        'tcgplayer': <String, dynamic>{'avg': 1.2, 'market': 1.1},
      }),
      isEmpty,
    );
    expect(tcgdexPricingFinishHints(<String, dynamic>{}), isEmpty);
  });
}
