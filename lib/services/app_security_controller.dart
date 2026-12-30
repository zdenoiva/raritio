import 'package:flutter/foundation.dart';

import 'package:raritio/services/app_pin_service.dart';

/// Keeps the cold-start/resume lock state and exposes PIN actions to the app.
class AppLockController extends ChangeNotifier {
  AppLockController(
    this.service, {
    String themeId = 'glass',
    this.backgroundLockDelay = const Duration(seconds: 60),
    // ignore: prefer_initializing_formals
  }) : _themeId = themeId;

  final AppPinService service;
  final Duration backgroundLockDelay;

  bool _ready = false;
  bool _locked = false;
  String _themeId;
  DateTime? _backgroundedAt;

  bool get ready => _ready;
  bool get locked => _locked;
  bool get hasPin => service.hasPin;
  bool get appLockEnabled => service.appLockEnabled;
  bool get backupKeyReady => service.backupKeyReady;
  String get themeId => _themeId;

  Future<void> initialize() async {
    await service.load();
    _ready = true;
    _locked = service.appLockEnabled;
    notifyListeners();
  }

  Future<bool> unlock(String pin) async {
    final ok = await service.verifyPin(pin);
    if (ok) {
      _locked = false;
      notifyListeners();
    }
    return ok;
  }

  Future<void> createPin(String pin, {bool enableAppLock = false}) async {
    await service.createPin(pin, enableAppLock: enableAppLock);
    // Enabling protection in Settings must not immediately lock the user
    // out of the screen they are currently using.
    if (!enableAppLock || !_ready) _locked = false;
    notifyListeners();
  }

  Future<void> adoptPin(
    String pin, {
    required List<int> salt,
    required int iterations,
  }) async {
    await service.adoptPin(pin, salt: salt, iterations: iterations);
    notifyListeners();
  }

  Future<bool> verifyPin(String pin) => service.verifyPin(pin);

  Future<void> changePin(String oldPin, String newPin) async {
    await service.changePin(oldPin, newPin);
    notifyListeners();
  }

  Future<void> replaceVerifiedPin(String newPin) async {
    await service.replaceVerifiedPin(newPin);
    notifyListeners();
  }

  Future<void> setAppLockEnabled(bool enabled) async {
    await service.setAppLockEnabled(enabled);
    if (!enabled) _locked = false;
    notifyListeners();
  }

  void onAppPaused([DateTime? at]) {
    _backgroundedAt = at ?? DateTime.now();
  }

  void onAppResumed([DateTime? at]) {
    final since = _backgroundedAt;
    _backgroundedAt = null;
    if (since == null) return;
    final elapsed = (at ?? DateTime.now()).difference(since);
    if (appLockEnabled && elapsed >= backgroundLockDelay && !_locked) {
      _locked = true;
      notifyListeners();
    }
  }

  void setThemeId(String themeId) {
    final next = themeId.trim();
    if (next.isEmpty || next == _themeId) return;
    _themeId = next;
    notifyListeners();
  }
}
