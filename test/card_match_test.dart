import 'package:flutter_test/flutter_test.dart';
import 'package:raritio/utils/card_match.dart';

void main() {
  test('exact name beats a different printing of the base name', () {
    expect(cardNameScore('Jolteon ex', 'Jolteon ex'), 1.0);
    expect(cardNameScore('Jolteon ex', 'Jolteon EX'), 1.0);
    expect(cardNameScore('Jolteon', 'Jolteon'), 1.0);
    // "Jolteon" must not tie with "Jolteon ex": a scan of the ex card with an
    // unreadable number used to fall back to the old plain Jolteon.
    expect(cardNameScore('Jolteon', 'Jolteon ex'), 0.98);
    expect(cardNameScore('Jolteon ex', 'Jolteon'), 0.98);
    expect(
      cardNameScore('Jolteon ex', 'Jolteon ex'),
      greaterThan(cardNameScore('Jolteon ex', 'Jolteon')),
    );
  });

  test('partial names score lower than exact ones', () {
    expect(cardNameScore('Jolteon', 'Jolteon V'), 0.92);
    expect(cardNameScore('Misty', "Misty's Gyarados"), 0.85);
    expect(cardNameScore('Charizard ex', 'Charizard'), 0.98);
    expect(cardNameScore('', 'Charizard'), 0);
    expect(cardNameScore('Charizard', ''), 0);
  });

  test('matches Korean card names and punctuation-insensitive variants', () {
    expect(cardNameScore('나몰빼미', '나몰빼미'), 1.0);
    expect(cardNameScore('도희의 비기', '도희의 비기'), 1.0);
    expect(cardNameScore('시드라', '시드라'), 1.0);
  });

  test('number keys ignore leading zeros and totals', () {
    expect(cardNumberKey('030/131'), '30');
    expect(cardNumberKey('030'), '30');
    expect(cardNumberKey('30'), '30');
    expect(cardNumberKey('TG04/TG30'), '4');
    expect(normalizeLocalId('030'), '30');
    expect(normalizeLocalId('30'), '30');
    expect(normalizeLocalId('tg04'), 'TG04');
    expect(normalizeLocalId('130'), '130');
  });

  test('fuzzy-matches one-letter OCR mistakes in card names', () {
    expect(cardNameScore('Skelp', 'Skrelp'), greaterThanOrEqualTo(0.85));
    expect(cardNameScore('Skreip', 'Skrelp'), greaterThanOrEqualTo(0.85));
    expect(cardNameScore('Gourge1st', 'Gourgeist'), greaterThanOrEqualTo(0.85));
    expect(cardNameScore('Gourgelst', 'Gourgeist'), greaterThanOrEqualTo(0.85));
    expect(cardNameScore('Palosand', 'Palossand'), greaterThanOrEqualTo(0.85));
    // Unrelated names must stay at zero.
    expect(cardNameScore('Skrelp', 'Skarmory'), 0);
    expect(cardNameScore('Gourgeist', 'Gyarados'), 0);
  });

  test('closestCatalogNames picks the repaired spelling only', () {
    expect(closestCatalogNames('Skelp', ['Skrelp', 'Skarmory', 'Skitty']), [
      'Skrelp',
    ]);
    expect(
      closestCatalogNames('Palosand', ['Palossand', 'Palossand ex', 'Pikachu']),
      ['Palossand'],
    );
    expect(closestCatalogNames('Pikachu', ['Charizard']), isEmpty);
  });

  test('equivalentPrintingScore picks the official English Palossand', () {
    Map<String, dynamic> card(
      String id,
      String hp,
      String stage,
      String evolvesFrom,
      List<Map<String, dynamic>> attacks,
    ) {
      return <String, dynamic>{
        'id': id,
        'name': 'Palossand',
        'pokemonRules': <String, dynamic>{
          'hp': hp,
          'stage': stage,
          'evolveFrom': evolvesFrom,
          'attacks': attacks,
        },
      };
    }

    final rawOcr =
        'Stage1 Palossand 140 HP Evolves from Sandygast Sand Burial '
        'Super Absorption 90 043/096 U';
    final swsh2 = card('swsh2-82', '140', 'Stage1', 'Sandygast', [
      {'name': 'Sand Sink', 'damage': ''},
      {'name': 'Super Absorption', 'damage': '90'},
    ]);
    final sm12 = card('sm12-127', '140', 'Stage1', 'Sandygast', [
      {'name': 'Guard Press', 'damage': '80'},
      {'name': 'Earthquake', 'damage': '150'},
    ]);
    final b1 = card('B1-144', '140', 'Stage1', '', [
      {'name': 'Life Sucker', 'damage': '70'},
    ]);
    final swsh8 = card('swsh8-126', '140', 'Stage1', 'Sandygast', [
      {'name': 'Spooky Sand', 'damage': '120'},
      {'name': 'Oppressing Sandstorm', 'damage': ''},
    ]);
    final scores = [swsh2, sm12, b1, swsh8]
        .map((c) => equivalentPrintingScore(c, rawOcr, queryName: 'Palossand'))
        .toList();
    expect(scores.first, greaterThan(scores[1]));
    expect(scores.first, greaterThan(scores[2]));
    expect(scores.first, greaterThan(scores[3]));
  });

  test('equivalentPrintingScore uses illustrator and regulation mark', () {
    Map<String, dynamic> card(
      String id,
      String illustrator,
      String mark,
      List<String> attacks,
    ) {
      return <String, dynamic>{
        'id': id,
        'name': 'Lickitung',
        'illustrator': illustrator,
        'pokemonRules': <String, dynamic>{
          'hp': '80',
          'stage': 'Basic',
          'regulateMark': mark,
          'regulationMark': mark,
          'attacks': [
            for (final attack in attacks) {'name': attack, 'damage': ''},
          ],
        },
      };
    }

    final raw =
        'Lickitung HP 80 Illus. HYOGONOSUKE E 113/163 '
        'Tongue Slap Hammer In';
    final swsh5 = card('swsh5-113', 'HYOGONOSUKE', 'E', [
      'Tongue Slap',
      'Hammer In',
    ]);
    final sm10 = card('sm10-152', 'Yukiko Baba', '', ['Lick']);
    final scoreNew = equivalentPrintingScore(
      swsh5,
      raw,
      queryName: 'Lickitung',
    );
    final scoreOld = equivalentPrintingScore(sm10, raw, queryName: 'Lickitung');
    expect(scoreNew, greaterThan(scoreOld));
  });
}
