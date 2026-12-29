import 'package:flutter_test/flutter_test.dart';
import 'package:raritio/services/scan_sfx_service.dart';

void main() {
  test('scan feedback is tiered around the expensive-card threshold', () {
    expect(scanFeedbackTier(0, 20), 'normal');
    expect(scanFeedbackTier(9.99, 20), 'normal');
    expect(scanFeedbackTier(10, 20), 'medium');
    expect(scanFeedbackTier(19.99, 20), 'medium');
    expect(scanFeedbackTier(20, 20), 'high');
    expect(scanFeedbackTier(150, 20), 'high');
    expect(scanFeedbackTier(50, 0), 'normal');
  });
}
