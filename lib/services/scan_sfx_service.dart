import 'package:flutter/services.dart';

/// Price tier used by both scan sound and visual feedback.
/// The threshold is in EUR; prices above half of it get a medium reward and
/// prices at/above the threshold get the full expensive-card reward.
String scanFeedbackTier(double priceEur, double threshold) {
  if (threshold <= 0 || priceEur <= 0) return 'normal';
  if (priceEur >= threshold) return 'high';
  if (priceEur >= threshold / 2) return 'medium';
  return 'normal';
}

/// Short synthesized scan feedback sounds played by the Android host.
/// No-ops silently on platforms/tests where the channel is unavailable.
class ScanSfxService {
  static const MethodChannel _channel = MethodChannel(
    'sk.zdenoiva.raritio/sfx',
  );

  Future<void> play({required String game, required String tier}) async {
    try {
      await _channel.invokeMethod('playScanSfx', <String, dynamic>{
        'game': game == 'mtg' ? 'mtg' : 'pokemon',
        'tier': tier,
      });
    } catch (_) {}
  }

  /// Short bell chime when a new in-app notification arrives while the app is
  /// open. Silent on platforms/tests where the native channel is unavailable.
  Future<void> playNotification() async {
    try {
      await _channel.invokeMethod('playNotificationSfx');
    } catch (_) {}
  }
}
