import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:raritio/services/card_text_parser.dart';

TextLine line(
  String text,
  double left,
  double top,
  double width,
  double height,
) {
  return TextLine(
    text: text,
    elements: const [],
    boundingBox: Rect.fromLTWH(left, top, width, height),
    recognizedLanguages: const [],
    cornerPoints: const [],
    confidence: 1.0,
    angle: 0.0,
  );
}

void main() {
  final parser = CardTextParser();

  test('picks the card name over the Tera rule text', () {
    // Modern ex cards print the Tera rule right under the name. The long
    // sentence used to win because it has more letters.
    final lines = [
      line('STAGE1', 20, 30, 80, 16),
      line('Jolteon ex', 70, 40, 300, 46),
      line('HP 260', 700, 45, 120, 22),
      line('Tera', 640, 80, 70, 20),
      line(
        'As long as this Pokemon is on your Bench, prevent all',
        60,
        120,
        640,
        18,
      ),
      line(
        'damage done to this Pokemon by attacks (both yours',
        60,
        142,
        600,
        18,
      ),
      line("and your opponent's).", 60, 164, 240, 18),
      line('Flashing Spear', 220, 560, 300, 26),
      line('Dravite', 260, 760, 200, 26),
      line('030/131', 60, 1180, 130, 18),
    ];

    expect(
      parser.parseLines(lines, imageWidth: 760, imageHeight: 1250),
      'Jolteon ex 030/131',
    );
  });

  test('keeps the card name when the collector number is unreadable', () {
    final lines = [
      line('STAGE1', 20, 30, 80, 16),
      line('Jolteon ex', 70, 40, 300, 46),
      line('HP 260', 700, 45, 120, 22),
      line(
        'As long as this Pokemon is on your Bench, prevent all',
        60,
        120,
        640,
        18,
      ),
    ];

    expect(
      parser.parseLines(lines, imageWidth: 760, imageHeight: 1250),
      'Jolteon ex',
    );
  });

  test('does not mistake a trainers rules text for its name', () {
    final lines = [
      line('ITEM', 20, 30, 60, 14),
      line('Ultra Ball', 90, 45, 260, 44),
      line(
        'You can use this card only if you discard 2 other',
        60,
        120,
        640,
        18,
      ),
      line('cards from your hand.', 60, 142, 300, 18),
      line('196/182', 70, 1180, 130, 18),
    ];

    expect(
      parser.parseLines(lines, imageWidth: 760, imageHeight: 1250),
      'Ultra Ball 196/182',
    );
  });

  test('reads the collector number from the bottom strip text', () {
    expect(parser.parseNumberFromText('PRE EN 030/131\nH 030/131'), '030/131');
    expect(parser.parseNumberFromText('PRE EN O3O/13I'), '030/131');
    expect(parser.parseNumberFromText('SVP 001'), isNull);
    expect(parser.parseNumberFromText(''), isNull);
  });

  test('reads the printed set code from the bottom strip text', () {
    expect(parser.parseSetCodeFromText('PRE EN 030/131'), 'PRE');
    expect(parser.parseSetCodeFromText('SVI EN 123/198'), 'SVI');
    expect(parser.parseSetCodeFromText('MEW EN 001/165'), 'MEW');
    expect(parser.parseSetCodeFromText('EN 030/131'), isNull);
    expect(parser.parseSetCodeFromText('030/131'), isNull);
    expect(parser.parseSetCodeFromText('MEE EN 014'), 'MEE');
  });

  test('reads set code and standalone collector number (no slash)', () {
    final basicEnergy = parser.parseSetAndStandaloneNumber('MEE EN 014');
    expect(basicEnergy?.setCode, 'MEE');
    expect(basicEnergy?.number, '014');

    final japanese = parser.parseSetAndStandaloneNumber('SV7a 014');
    expect(japanese?.setCode, 'SV7A');
    expect(japanese?.number, '014');

    final glued = parser.parseSetAndStandaloneNumber(
      'SVEEN014\nO2024Pokemon/Nintendo/Creatures/GAMEFREAK',
    );
    expect(glued?.setCode, 'SVE');
    expect(glued?.number, '014');

    final gluedNumber = parser.parseSetAndStandaloneNumber('SVE014');
    expect(gluedNumber?.setCode, 'SVE');
    expect(gluedNumber?.number, '014');
    expect(parser.parseSetCodeFromText('SVEEN014'), 'SVE');

    expect(parser.parseStandaloneNumber('014\n©2024 Pokémon'), '014');
    expect(parser.parseStandaloneNumber('2024 Pokemon/Nintendo'), isNull);

    expect(parser.parseSetAndStandaloneNumber('HP 260'), isNull);
    expect(
      parser.parseSetAndStandaloneNumber('C 0109 HOB EN CHRIS COLD TM 2026'),
      isNull,
    );
  });

  test('does not treat copyright Nintendo/Creatures as a collector number', () {
    expect(
      parser.parseNumberFromText(
        'SVEEN\n010\n2024Pokemon/Nintendo/Creatures/GAMEFREAK',
      ),
      isNull,
    );
    expect(
      parser.parseNumberFromText('2024Pokemon/Nintendo/Creatures/GAMEFREAK'),
      isNull,
    );
    final noisyNumber = parser.parseSetAndStandaloneNumber(
      'SVEEN\nJ014\nC2024Pokemon/Nintendo/Creatures/GAMEFREAK',
    );
    expect(noisyNumber?.setCode, 'SVE');
    expect(noisyNumber?.number, '014');
    expect(
      parser.parseStandaloneNumber(
        'SVEEN\nO10\n2024Pokemon/Nintendo/Creatures/GAMEFREAK',
      ),
      '010',
    );
    final oNumber = parser.parseSetAndStandaloneNumber('SVEEN O10');
    expect(oNumber?.setCode, 'SVE');
    expect(oNumber?.number, '010');
    final splitCode = parser.parseSetAndStandaloneNumber('SV E EN 010');
    expect(splitCode?.setCode, 'SVE');
    expect(splitCode?.number, '010');
    final confusedLang = parser.parseSetAndStandaloneNumber('SVEEM 010');
    expect(confusedLang?.setCode, 'SVE');
    expect(confusedLang?.number, '010');
    expect(parser.parsePlainText('Ancient!'), isNull);
  });

  test(
    'ignores a 6/6 rules-text fraction when finding the collector number',
    () {
      final lines = [
        line('The Misty Mountains Cold', 70, 66, 520, 48),
        line('Create a Treasure', 120, 418, 270, 32),
        line('a 6/6 red Dragon', 120, 626, 260, 35),
        line('Enchantment — Saga', 70, 1002, 350, 46),
      ];
      expect(
        parser.parseLines(lines, imageWidth: 840, imageHeight: 1176),
        'The Misty Mountains Cold',
      );
    },
  );

  test('keeps five-word and exclamation card titles', () {
    final lines = [
      line('Burn, Burn, Tree and Fern', 77, 33, 510, 49),
      line('(As this Saga enters', 82, 132, 287, 38),
      line('This Saga deals', 113, 363, 242, 36),
    ];
    expect(
      parser.parseLines(lines, imageWidth: 840, imageHeight: 1176),
      'Burn, Burn, Tree and Fern',
    );
    final eagles = [
      line('The Eagles Are Coming!', 90, 40, 480, 46),
      line('Draw a card.', 90, 140, 200, 30),
    ];
    expect(
      parser.parseLines(eagles, imageWidth: 840, imageHeight: 1176),
      'The Eagles Are Coming',
    );
  });

  test('ignores Ancient/Future artwork badges as a card name', () {
    final onlyBadge = [line('Ancient', 680, 90, 180, 48)];
    expect(
      parser.parseLines(onlyBadge, imageWidth: 840, imageHeight: 1176),
      isNull,
    );
    expect(parser.parsePlainText('Ancient\nFuture'), isNull);
    final lines = [
      line('Scream Tail', 110, 28, 380, 58),
      line('Ancient', 680, 90, 180, 48),
    ];
    expect(
      parser.parseLines(lines, imageWidth: 840, imageHeight: 1176),
      'Scream Tail',
    );
  });

  test('reads MTG collector number and set code from the bottom line', () {
    final smaug = parser.parseMtgCollectorInfo(
      'C 0109\nHOB • EN\nCHRIS COLD\nTM & © 2026 Wizards of the Coast',
    );
    expect(smaug?.setCode, 'HOB');
    expect(smaug?.number, '0109');

    final plains = parser.parseMtgCollectorInfo(
      'L 0314\nHOB ★ EN DAVID PETERSEN',
    );
    expect(plains?.setCode, 'HOB');
    expect(plains?.number, '0314');

    final token = parser.parseMtgCollectorInfo('H 0014\nHOB · EN KIM DINGWALL');
    expect(token?.setCode, 'HOB');
    expect(token?.number, '0014');

    final saga = parser.parseMtgCollectorInfo(
      'Enchantment -- Saga\nP0321\nBundle\nHOB★EN ROVINA CAI',
    );
    expect(saga?.setCode, 'HOB');
    expect(saga?.number, '0321');

    final glued = parser.parseMtgCollectorInfo('U0990\nHOBEN ROVINA CAI');
    expect(glued?.setCode, 'HOB');
    expect(glued?.number, '0990');

    final misreadPrefix = parser.parseMtgCollectorInfo(
      '10090\nHOB EN ROVINA CAI',
    );
    expect(misreadPrefix?.number, '0090');

    final forest = parser.parseMtgCollectorInfo(
      'Hush! Hush! Oak, Ash, and Thorn!\nL 0193\nHOB★EN KAMILA SZUTENBERG',
    );
    expect(forest?.setCode, 'HOB');
    expect(forest?.number, '0193');
  });

  test('recovers a collector number whose slash was read as 1', () {
    // Real photo OCR: Gourgeist 077/203 with a rarity star -> "0771203★".
    expect(parser.parseNumberFromText('0771203★'), '077/203');
    expect(parser.parseNumberFromText('631122'), '63/122');
    // Rarity dot read as a trailing zero, optionally together with the slash.
    expect(parser.parseNumberFromText('6311220'), '63/122');
    expect(parser.parseNumberFromText('63/1220'), '63/122');
    expect(
      parser.parseNumberCandidatesFromText('0411098U'),
      contains('041/098'),
    );
    // Copyright years and other 4-digit tokens must never become numbers.
    expect(parser.parseNumberFromText('©2021 Pokémon'), isNull);
    expect(parser.parseNumberFromText('1234 5678'), isNull);
  });

  test('cleans stage labels glued to the card name', () {
    expect(parser.parsePlainText('STAGE1Gourgeist'), 'Gourgeist');
    expect(parser.parsePlainText('BASICSkrelp'), 'Skrelp');
    final lines = [
      line('STAGE1Gourgeist', 90, 45, 420, 44),
      line('077/203★', 70, 1080, 130, 18),
    ];
    expect(
      parser.parseLines(lines, imageWidth: 720, imageHeight: 1280),
      'Gourgeist 077/203',
    );
  });

  test('ignores OCR-mangled TRAINER header and picks the card name below', () {
    final lines = [
      line('TRANER', 80, 20, 800, 70),
      line('Trainer', 760, 45, 190, 24),
      line('Power Spray', 550, 90, 380, 46),
      line("TEAM GALACTIC'S INVENTION G-103", 180, 96, 400, 22),
      line('You may play this card during your', 150, 600, 600, 26),
      line('117/127◆', 760, 1180, 140, 18),
    ];
    expect(
      parser.parseLines(lines, imageWidth: 1080, imageHeight: 1600),
      'Power Spray 117/127',
    );
    expect(
      parser.parseLines(
        lines.sublist(0, 5),
        imageWidth: 1080,
        imageHeight: 1600,
      ),
      'Power Spray',
    );
    expect(
      parser.parsePlainText('TRANER\nTrainer\nPower Spray'),
      'Power Spray',
    );
    expect(parser.parsePlainText('TRAINFR\nPower Spray'), 'Power Spray');
  });

  test('ignores fuzzy furniture labels from silver-border cards', () {
    expect(parser.parsePlainText('BASIG\nMarill'), 'Marill');
    expect(parser.parsePlainText('TRAINE\nDrayton'), 'Drayton');
    expect(parser.parsePlainText('Anclent\nKoraidon'), 'Koraidon');
    expect(
      parser.parsePlainText('BASIG\nCastformSunnyForm'),
      'CastformSunnyForm',
    );
  });

  test(
    'recovers slash-less number with glued regulation mark and LV cleanup',
    () {
      expect(parser.parseNumberFromText('D0851202★'), '085/202');
      expect(parser.parseNumberFromText('E1161191'), '116/191');
      expect(parser.parsePlainText('Nidorino 1v.25 90 HP'), 'Nidorino');
      expect(parser.parsePlainText('Nidorino LV.25'), 'Nidorino');
    },
  );

  test('strips glued regulation/set letters from slash numbers and names', () {
    expect(parser.parseNumberFromText('D085/202'), '085/202');
    expect(parser.parseNumberFromText('H SSP 013/191'), '013/191');
    expect(parser.parseNumberFromText('SSPEN013/191'), '013/191');
    expect(parser.parseNumberFromText('TG01/TG30'), 'TG01/TG30');
    expect(parser.parsePlainText('BASIGRellor'), 'Rellor');
    expect(parser.parsePlainText('BASICKoraidon'), 'Koraidon');
  });

  test('strips Korean stage/badge labels and reads sv6a collector strip', () {
    expect(parser.parsePlainText('기본\n땅을기는날개'), '땅을기는날개');
    expect(parser.parsePlainText('기본 땅을기는날개'), '땅을기는날개');
    expect(parser.parsePlainText('기본땅을기는날개'), '땅을기는날개');
    expect(parser.parsePlainText('땅을기는날개 고대'), '땅을기는날개');
    expect(parser.parsePlainText('고대'), isNull);
    expect(parser.parseSetCodeFromText('H sv6a 026/064 U'), 'SV6A');
    expect(parser.parseNumberFromText('H sv6a 026/064 U'), '026/064');
  });
}
