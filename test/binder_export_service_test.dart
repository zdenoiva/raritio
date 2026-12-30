import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:raritio/services/binder_export_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const onePixelPng =
      'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAusB9Wl2n1cAAAAASUVORK5CYII=';

  test('builds a multi-page PDF keeping card order and quantities', () async {
    final service = BinderExportService();
    final temp = Directory.systemTemp.createTempSync('raritio-export-test-');
    addTearDown(() {
      try {
        temp.deleteSync(recursive: true);
      } catch (_) {}
    });

    final cards = List.generate(13, (index) {
      final number = index + 1;
      return <String, dynamic>{
        'order': number,
        'name': 'Testovacia karta $number',
        'set': 'Testovacia edícia',
        'number': '$number/13',
        'finish': 'Holo',
        'quantity': number == 1 ? 3 : 1,
        'unitPriceEur': 0.11 * number,
        'totalPriceEur': 0.11 * number * (number == 1 ? 3 : 1),
        'imageData': onePixelPng,
        'imageUrl': '',
      };
    });

    final progress = <int>[];
    final file = await service.buildPdf(
      <String, dynamic>{
        'name': 'Testovací balík',
        'totalValueEur': cards.fold<double>(
          0,
          (sum, card) => sum + (card['totalPriceEur'] as double),
        ),
        'exportedAt': '2026-12-30T15:00:00.000Z',
        'cards': cards,
      },
      outputPath: '${temp.path}${Platform.pathSeparator}test.pdf',
      onProgress: (done, total, label) {
        progress.add(done);
        expect(label, contains('Pripravujem PDF'));
      },
    );

    final bytes = await file.readAsBytes();
    final raw = latin1.decode(bytes, allowInvalid: true);
    expect(file.existsSync(), isTrue);
    expect(bytes.length, greaterThan(1000));
    expect(raw.startsWith('%PDF-'), isTrue);
    expect(RegExp(r'/Type\s*/Page\b').allMatches(raw).length,
        equals(2));
    expect(progress.last, equals(13));
  });

}
