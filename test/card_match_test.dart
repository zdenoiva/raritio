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
    expect(cardNameScore('Jolteon ex', 'Jolteon ex'), greaterThan(cardNameScore('Jolteon ex', 'Jolteon')));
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
}
