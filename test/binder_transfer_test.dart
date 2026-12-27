import 'package:flutter_test/flutter_test.dart';
import 'package:raritio/services/shared_binder_service.dart';

void main() {
  test('normalizes readable binder transfer codes', () {
    expect(SharedBinderService.normalizeTransferToken('ab-c 12'), 'ABC12');
    expect(SharedBinderService.normalizeTransferToken('  '), '');
  });

  test('extracts token from deep link, web link and raw code', () {
    expect(
      SharedBinderService.extractTransferToken('raritio://receive/abc123def456'),
      'ABC123DEF456',
    );
    expect(
      SharedBinderService.extractTransferToken(
        'https://zdenoiva.github.io/raritio/?receive=abc123def456',
      ),
      'ABC123DEF456',
    );
    expect(
      SharedBinderService.extractTransferToken('abc-123-def-456'),
      'ABC123DEF456',
    );
    // A web link for a shared binder is not a transfer code.
    expect(
      SharedBinderService.extractTransferToken(
        'https://zdenoiva.github.io/raritio/?share=abcdef',
      ),
      '',
    );
    expect(SharedBinderService.extractTransferToken(''), '');
  });
}
