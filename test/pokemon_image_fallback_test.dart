import 'package:flutter_test/flutter_test.dart';
import 'package:raritio/services/card_service.dart';

void main() {
  test('maps dotted TCGdex set ids to Pokemon TCG API image ids', () {
    expect(pokemonTcgApiSetId('sm7.5'), 'sm75');
    expect(pokemonTcgApiSetId('sm3.5'), 'sm35');
    expect(pokemonTcgApiSetId('swsh3.5'), 'swsh35');
    expect(pokemonTcgApiSetId('swsh4.5'), 'swsh45');
    expect(pokemonTcgApiSetId('swsh10.5'), 'pgo');
    expect(pokemonTcgApiSetId('swsh12.5'), 'swsh12pt5');
    expect(pokemonTcgApiSetId('swsh12.5gg'), 'swsh12pt5gg');
    expect(pokemonTcgApiSetId('sv03.5'), 'sv3pt5');
    expect(pokemonTcgApiSetId('sv04.5'), 'sv4pt5');
    expect(pokemonTcgApiSetId('sv06.5'), 'sv6pt5');
    expect(pokemonTcgApiSetId('sv08.5'), 'sv8pt5');
    expect(pokemonTcgApiSetId('2021swsh'), 'mcd21');
    expect(pokemonTcgApiSetId('2019sm'), 'mcd19');
    expect(pokemonTcgApiSetId('base1'), 'base1');
  });
}
