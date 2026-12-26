import 'package:flutter_test/flutter_test.dart';
import 'package:raritio/services/card_service.dart';

void main() {
  test('parses Scryfall collection metadata for the deck builder', () {
    final info = mtgCollectionInfoFromScryfall([
      <String, dynamic>{
        'id': 'sv01-148',
        'cmc': 1,
        'legalities': <String, dynamic>{
          'commander': 'legal',
          'standard': 'legal',
        },
        'oracle_id': 'oracle-opt',
        'type_line': 'Instant',
        'oracle_text': 'Scry 1. Draw a card.',
        'mana_cost': '{U}',
        'colors': ['U'],
        'color_identity': ['U'],
        'keywords': <String>[],
        'power': null,
        'toughness': null,
        'layout': 'normal',
      },
      <String, dynamic>{
        'id': 'broken-no-id-name',
        'cmc': '3',
      },
      <String, dynamic>{'id': ''},
    ]);

    expect(info.keys, ['sv01-148', 'broken-no-id-name']);
    final opt = info['sv01-148']!;
    expect(opt['manaValue'], 1.0);
    expect(opt['oracleId'], 'oracle-opt');
    expect(opt['colorIdentity'], ['U']);
    expect((opt['legalities'] as Map)['commander'], 'legal');
    expect(opt['typeLine'], 'Instant');
    expect(opt['power'], '');

    final numericString = info['broken-no-id-name']!;
    expect(numericString['manaValue'], 3.0);
    expect(numericString['legalities'], isEmpty);
    expect(numericString['colorIdentity'], isEmpty);
  });
}
