import 'package:flutter/services.dart';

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
}
