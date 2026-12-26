import 'package:flutter_test/flutter_test.dart';
import 'package:raritio/services/ocr_service.dart';

void main() {
  test('accepts real Latin card names', () {
    expect(isUsableLatinCardName('Charizard ex'), isTrue);
    expect(isUsableLatinCardName('Pikachu ex 025/131'), isTrue);
    expect(isUsableLatinCardName('Misty\'s Gyarados'), isTrue);
    expect(isUsableLatinCardName('Mew'), isTrue);
  });

  test('rejects set codes, collector noise and furniture from Latin OCR', () {
    expect(isUsableLatinCardName('SV5C'), isFalse);
    expect(isUsableLatinCardName('CSV8C 052/129U'), isFalse);
    expect(isUsableLatinCardName('HP 130'), isFalse);
    expect(isUsableLatinCardName('130'), isFalse);
    expect(isUsableLatinCardName('EX'), isFalse);
    expect(isUsableLatinCardName('TRAINER'), isFalse);
    expect(isUsableLatinCardName('椰蛋树'), isFalse);
    expect(isUsableLatinCardName('나몰빼미'), isFalse);
    expect(isUsableLatinCardName('도희의 비기'), isFalse);
    expect(isUsableLatinCardName(''), isFalse);
  });
}
