import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:app_links/app_links.dart';
import 'package:file_picker/file_picker.dart';
import 'package:raritio/l10n/app_language.dart';
import 'package:raritio/l10n/localized_material.dart';
import 'package:flutter/services.dart' hide appBuildNumber;
import 'package:http/http.dart' as http;
import 'package:cryptography/cryptography.dart' show SecretKey;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import 'package:raritio/app_version.dart';
import 'package:raritio/config/supabase_config.dart';
import 'package:raritio/screens/camera_screen.dart';
import 'package:raritio/screens/card_grading_screen.dart';
import 'package:raritio/screens/external_browser_screen.dart';
import 'package:raritio/screens/notifications_screen.dart';
import 'package:raritio/screens/shared_binder_detail_screen.dart';
import 'package:raritio/screens/shared_binders_screen.dart';
import 'package:raritio/services/app_pin_service.dart';
import 'package:raritio/services/app_security_controller.dart';
import 'package:raritio/services/backup_crypto_service.dart';
import 'package:raritio/services/binder_export_service.dart';
import 'package:raritio/services/bridge_service.dart';
import 'package:raritio/services/card_service.dart';
import 'package:raritio/services/card_grading_service.dart';
import 'package:raritio/services/card_image_cache_service.dart';
import 'package:raritio/services/chinese_card_service.dart';
import 'package:raritio/services/custom_card_image_service.dart';
import 'package:raritio/services/exchange_rate_service.dart';
import 'package:raritio/services/grading_token_service.dart';
import 'package:raritio/services/korean_card_service.dart';
import 'package:raritio/services/price_charting_service.dart';
import 'package:raritio/services/price_service.dart';
import 'package:raritio/services/restore_account_policy.dart';
import 'package:raritio/services/scan_sfx_service.dart';
import 'package:raritio/services/search_query_expander.dart';
import 'package:raritio/services/shared_binder_service.dart';
import 'package:raritio/services/state_service.dart';
import 'package:raritio/services/tcgcsv_price_service.dart';
import 'package:raritio/services/update_service.dart';
import 'package:raritio/services/visual_match_service.dart';
import 'package:raritio/utils/notification_text.dart';
import 'package:raritio/utils/card_match.dart';
import 'package:raritio/utils/url_guard.dart';
import 'package:raritio/screens/receive_binder_screen.dart';
import 'package:raritio/theme/app_theme_palette.dart';
import 'package:raritio/widgets/app_lock_screen.dart';
import 'package:raritio/widgets/glass_splash_screen.dart';
import 'package:raritio/widgets/pin_dialogs.dart';
import 'package:raritio/widgets/send_binder_sheet.dart';
import 'package:raritio/widgets/share_binder_sheet.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.black,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  await Supabase.initialize(
    url: SupabaseConfig.url,
    publishableKey: SupabaseConfig.anonKey,
  );
  final security = AppLockController(AppPinService());
  await security.initialize();
  await loadTranslations();
  var savedLanguage = '';
  try {
    final initialState = await StateService().loadState();
    final theme = initialState?['settings']?['theme'];
    if (theme is String && theme.trim().isNotEmpty) {
      security.setThemeId(theme.trim());
    }
    final settings = initialState?['settings'];
    if (settings is Map && settings['language'] is String) {
      savedLanguage = settings['language'] as String;
    }
  } catch (_) {
    // The default Glass palette is a safe fallback for the lock screen.
  }
  // First launch follows the phone's language; unsupported languages fall
  // back to English. A previously chosen language always wins.
  appLanguage.value = resolveInitialLanguage(
    savedLanguage,
    deviceLocale: PlatformDispatcher.instance.locale,
  );
  runApp(RaritioApp(security: security));
}

class RaritioApp extends StatefulWidget {
  const RaritioApp({super.key, required this.security});

  final AppLockController security;

  @override
  State<RaritioApp> createState() => _RaritioAppState();
}

class _RaritioAppState extends State<RaritioApp> with WidgetsBindingObserver {
  bool _splashVisible = true;
  double _splashOpacity = 1;
  bool _splashContentReady = false;
  bool _splashHiding = false;
  bool _splashMinElapsed = false;
  Timer? _splashMinTimer;
  Timer? _splashFailsafeTimer;
  Timer? _splashRemoveTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Keep the splash up briefly so the opening moment is not a flicker and
    // the first binder cards can finish loading behind it. After that it
    // disappears as soon as the visible cards are ready.
    _splashMinTimer = Timer(const Duration(milliseconds: 900), () {
      _splashMinElapsed = true;
      _maybeHideSplash();
    });
    _splashFailsafeTimer = Timer(
      const Duration(seconds: 12),
      () {
        _splashMinElapsed = true;
        _splashContentReady = true;
        _maybeHideSplash();
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.security.locked) _maybeHideSplash();
    });
  }

  void _onContentReady() {
    _splashContentReady = true;
    _maybeHideSplash();
  }

  void _maybeHideSplash() {
    if (!mounted || _splashHiding || !_splashMinElapsed) return;
    // With app lock on, the WebView is not loaded yet; reveal the lock screen
    // after the short minimum instead of waiting for hydration.
    if (!_splashContentReady && !widget.security.locked) return;
    _splashHiding = true;
    setState(() => _splashOpacity = 0);
    _splashRemoveTimer = Timer(const Duration(milliseconds: 280), () {
      if (mounted) setState(() => _splashVisible = false);
    });
  }

  @override
  void dispose() {
    _splashMinTimer?.cancel();
    _splashFailsafeTimer?.cancel();
    _splashRemoveTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      widget.security.onAppPaused();
    } else if (state == AppLifecycleState.resumed) {
      widget.security.onAppResumed();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: appLanguage,
      builder: (context, language, _) => MaterialApp(
      title: 'Raritio',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: const Color(0xFF0A0A0C),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF3B82F6),
          secondary: Color(0xFF8B5CF6),
          surface: Color(0xFF16161A),
          error: Color(0xFFEF4444),
        ),
        dialogTheme: const DialogThemeData(backgroundColor: Color(0xFF16161A)),
        snackBarTheme: const SnackBarThemeData(
          backgroundColor: Color(0xFF1E1E24),
          contentTextStyle: TextStyle(color: Color(0xFFF8FAFC)),
        ),
      ),
      home: RaritioTCG(
        security: widget.security,
        onContentReady: _onContentReady,
      ),
      builder: (context, child) => Stack(
        fit: StackFit.expand,
        children: [
          _AppLockGate(
            controller: widget.security,
            child: child ?? const SizedBox.shrink(),
          ),
          if (_splashVisible)
            Positioned.fill(
              child: IgnorePointer(
                ignoring: _splashHiding,
                child: AnimatedOpacity(
                  opacity: _splashOpacity,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: const GlassSplashScreen(),
                ),
              ),
            ),
        ],
      ),
    ),
    );
  }
}

class _AppLockGate extends StatelessWidget {
  const _AppLockGate({required this.controller, required this.child});

  final AppLockController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        if (!controller.ready) {
          return const ColoredBox(color: Color(0xFF0A0A0C));
        }
        return Stack(
          fit: StackFit.expand,
          children: [
            child,
            if (controller.locked)
              Positioned.fill(child: AppLockScreen(controller: controller)),
          ],
        );
      },
    );
  }
}

class RaritioTCG extends StatefulWidget {
  const RaritioTCG({super.key, required this.security, this.onContentReady});

  final AppLockController security;
  final VoidCallback? onContentReady;

  @override
  State<RaritioTCG> createState() => _RaritioTCGState();
}

class _RaritioTCGState extends State<RaritioTCG>
    with WidgetsBindingObserver {
  static const MethodChannel _externalBrowserChannel = MethodChannel(
    'sk.zdenoiva.raritio/external',
  );
  static const MethodChannel _performanceChannel = MethodChannel(
    'sk.zdenoiva.raritio/performance',
  );
  static const MethodChannel _musicChannel = MethodChannel(
    'sk.zdenoiva.raritio/audio',
  );
  late final WebViewController _controller;
  final BridgeService _bridge = BridgeService();
  final PriceService _priceService = PriceService();
  final CardService _cardService = CardService();
  final ChineseCardService _chineseCardService = ChineseCardService();
  final KoreanCardService _koreanCardService = KoreanCardService();
  final PriceChartingService _priceChartingService = PriceChartingService();
  final TcgCsvPriceService _tcgCsvPriceService = TcgCsvPriceService();
  final BinderExportService _binderExportService = BinderExportService();
  final ExchangeRateService _exchangeRateService = ExchangeRateService();
  final CardGradingService _gradingService = CardGradingService();
  final GradingTokenService _gradingTokens = GradingTokenService();
  bool _gradingFlowOpen = false;
  final Set<String> _gradingPolls = <String>{};
  final StateService _stateService = StateService();
  final BackupCryptoService _backupCrypto = BackupCryptoService();
  final CustomCardImageService _customCardImageService =
      CustomCardImageService();
  final CardImageCacheService _imageCache = CardImageCacheService();
  final UpdateService _updateService = UpdateService();
  final VisualMatchService _visualMatch = VisualMatchService();
  final SharedBinderService _sharedBinderService = SharedBinderService();
  final ScanSfxService _notificationSfx = ScanSfxService();
  bool _updateCheckStarted = false;
  bool _sharedScreenOpen = false;
  Timer? _notificationTimer;
  bool _notificationPollRunning = false;
  int _lastUnreadNotifications = 0;
  String _lastScanGame = 'pokemon';
  bool _scanGameLoaded = false;
  String _appTheme = 'classic';
  String _scanTargetName = '';
  bool _gameEffects = true;
  bool _appSounds = true;
  bool _glowEffect = true;
  double _glowThreshold = 20;
  StreamSubscription<Uri>? _linkSubscription;
  String _lastHandledLink = '';
  bool _webViewLoaded = false;
  bool _deepLinksInitialized = false;
  bool _appPaused = false;
  bool _contentReadySignaled = false;
  Timer? _splashReadyFallback;

  AppLockController get _security => widget.security;

  final List<Map<String, dynamic>> _priceQueue = [];
  bool _priceWorkerRunning = false;
  final Map<String, ScanRecognition?> _quickLiveCache = {};
  Future<void> _stateWriteChain = Future.value();

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) => _hydrateStateFromDisk(),
          onNavigationRequest: (request) {
            // Only the bundled app page may navigate in the privileged
            // WebView. Links (http/https) open in the isolated external
            // browser; every other scheme is blocked.
            if (isAllowedAppAssetUrl(request.url)) {
              return NavigationDecision.navigate;
            }
            if (isHttpsUrl(request.url)) {
              unawaited(_openExternal(request.url));
            }
            return NavigationDecision.prevent;
          },
        ),
      )
      ..addJavaScriptChannel(
        'flutterBridge',
        onMessageReceived: (JavaScriptMessage message) {
          _handleMessage(message.message);
        },
      );
    // Let the WebView start the background music by itself on launch instead
    // of waiting for the first user tap (Web Audio autoplay policy).
    final platformController = _controller.platform;
    if (platformController is AndroidWebViewController) {
      unawaited(platformController.setMediaPlaybackRequiresUserGesture(false));
    }
    _musicChannel.setMethodCallHandler((call) async {
      if (call.method == 'nativeMusicFailed') {
        unawaited(
          _controller
              .runJavaScript(
                'window.RaritioMusic && RaritioMusic.nativeFailed && RaritioMusic.nativeFailed()',
              )
              .catchError((Object error) {
                debugPrint('Native music fallback error: $error');
              }),
        );
      }
      return null;
    });
    _security.addListener(_onSecurityChanged);
    WidgetsBinding.instance.addObserver(this);
    _onSecurityChanged();
    unawaited(_loadLastScanGame());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final paused = state != AppLifecycleState.resumed;
    if (paused != _appPaused) {
      _appPaused = paused;
      _pushAppPausedToWeb();
    }
    if (state == AppLifecycleState.resumed && _contentReadySignaled) {
      // Do not wait for the next periodic tick after returning to the app:
      // new likes, friend requests and messages show up right away.
      unawaited(_pollNotifications(notify: true));
    }
  }

  void _onSecurityChanged() {
    if (!mounted) return;
    if (_security.ready && !_security.locked) {
      _ensureWebViewLoaded();
      if (_contentReadySignaled) {
        unawaited(_pollNotifications(notify: true));
      }
    }
    _pushAppPausedToWeb();
  }

  void _pushAppPausedToWeb() {
    final paused = _appPaused || _security.locked;
    // The native music engine pauses directly, independent of WebView JS.
    unawaited(
      _musicChannel
          .invokeMethod('setMusicPaused', {'paused': paused})
          .catchError((Object error) {
            debugPrint('Native music pause error: $error');
          }),
    );
    if (!_webViewLoaded) return;
    unawaited(
      _controller
          .runJavaScript('setAppPaused(${paused ? 'true' : 'false'})')
          .catchError((Object error) {
            debugPrint('Music pause sync error: $error');
          }),
    );
  }

  void _ensureWebViewLoaded() {
    if (_webViewLoaded || !_security.ready || _security.locked) return;
    _webViewLoaded = true;
    unawaited(_controller.loadFlutterAsset('assets/web_assets/index.html'));
    if (!_deepLinksInitialized) {
      _deepLinksInitialized = true;
      unawaited(_initDeepLinks());
    }
  }

  @override
  void dispose() {
    _splashReadyFallback?.cancel();
    _security.removeListener(_onSecurityChanged);
    WidgetsBinding.instance.removeObserver(this);
    _notificationTimer?.cancel();
    _linkSubscription?.cancel();
    unawaited(_imageCache.stop());
    super.dispose();
  }

  void _handleMessage(String message) {
    // While the native lock overlay is up, scripts in the WebView must not be
    // able to open screens, dialogs or native file pickers on top of it.
    if (_security.locked) return;
    if (message.startsWith('scanCard:')) {
      _handleScanAction();
    } else if (message.startsWith('securityState:') ||
        message.startsWith('requestSecurityState:')) {
      unawaited(_sendSecurityState());
    } else if (message.startsWith('setupPin:')) {
      unawaited(_handleSetupPin(message));
    } else if (message.startsWith('setAppLock:')) {
      unawaited(_handleSetAppLock(message));
    } else if (message.startsWith('changePin:')) {
      unawaited(_handleChangePin());
    } else if (message.startsWith('openExternal:')) {
      try {
        final data = jsonDecode(message.substring('openExternal:'.length));
        if (data is Map) {
          unawaited(_openExternal((data['url'] ?? '').toString()));
        }
      } catch (_) {}
    } else if (message.startsWith('openSystemBrowser:')) {
      try {
        final data = jsonDecode(message.substring('openSystemBrowser:'.length));
        if (data is Map) {
          final url = (data['url'] ?? '').toString();
          if (isHttpsUrl(url)) {
            unawaited(_openSystemBrowser(url));
          }
        }
      } catch (_) {}
    } else if (message.startsWith('searchCards:')) {
      _handleSearchCards(message);
    } else if (message.startsWith('cardDetails:')) {
      _handleCardDetails(message);
    } else if (message.startsWith('cardRules:')) {
      unawaited(_handleCardRules(message));
    } else if (message.startsWith('mtgDeckInfo:')) {
      unawaited(_handleMtgDeckInfo(message));
    } else if (message.startsWith('pokemonDeckInfo:')) {
      unawaited(_handlePokemonDeckInfo(message));
    } else if (message.startsWith('translateText:')) {
      unawaited(_handleTranslateText(message));
    } else if (message.startsWith('copyText:')) {
      final text = message.substring('copyText:'.length);
      if (text.isNotEmpty) {
        unawaited(Clipboard.setData(ClipboardData(text: text)));
      }
    } else if (message.startsWith('reloadCardImage:')) {
      _handleReloadCardImage(message);
    } else if (message.startsWith('captureCardPhoto:')) {
      _handleCaptureCardPhoto(message);
    } else if (message.startsWith('onboardingProfile:')) {
      unawaited(_handleOnboardingProfile(message));
    } else if (message.startsWith('startCardGrading:')) {
      unawaited(_handleStartCardGrading(message));
    } else if (message.startsWith('gradingConfig:')) {
      unawaited(_sendGradingConfig());
    } else if (message.startsWith('saveGradingToken:')) {
      unawaited(_handleSaveGradingToken(message));
    } else if (message.startsWith('clearGradingToken:')) {
      unawaited(_handleClearGradingToken());
    } else if (message.startsWith('openShared:')) {
      unawaited(_openSharedScreen());
    } else if (message.startsWith('openNotifications:')) {
      unawaited(_openNotificationsScreen());
    } else if (message.startsWith('notificationSound:')) {
      unawaited(_playNotificationSound());
    } else if (message.startsWith('musicConfigure:')) {
      unawaited(_handleMusicConfigure(message));
    } else if (message.startsWith('setAppLanguage:')) {
      final code = normalizeLanguageCode(
        message.substring('setAppLanguage:'.length),
      );
      if (code != null) appLanguage.value = code;
    } else if (message.startsWith('getImageCacheStats:')) {
      unawaited(_sendImageCacheStats());
    } else if (message.startsWith('clearImageCache:')) {
      unawaited(_clearImageCache());
    } else if (message.startsWith('refreshSharedBinders:')) {
      unawaited(_refreshSharedBinderSummaries());
    } else if (message.startsWith('openSharedBinder:')) {
      unawaited(_handleOpenSharedBinder(message));
    } else if (message.startsWith('sharedLikes:')) {
      unawaited(_handleSharedLikes(message));
    } else if (message.startsWith('shareBinder:')) {
      unawaited(_handleShareBinder(message));
    } else if (message.startsWith('sendBinder:')) {
      unawaited(_handleSendBinder(message));
    } else if (message.startsWith('openReceiveBinder:')) {
      unawaited(_handleOpenReceiveBinder(message));
    } else if (message.startsWith('sharedSync:')) {
      unawaited(_handleSharedSync(message));
    } else if (message.startsWith('stopShared:')) {
      unawaited(_handleStopShared(message));
    } else if (message.startsWith('requestExchangeRate:')) {
      unawaited(_sendExchangeRate());
    } else if (message.startsWith('getDevicePerformance:')) {
      unawaited(_sendDevicePerformance());
    } else if (message.startsWith('fetchPublicStats:')) {
      unawaited(_handlePublicStats());
    } else if (message.startsWith('setScanTarget:')) {
      try {
        final data = jsonDecode(message.substring('setScanTarget:'.length));
        if (data is Map) {
          _scanTargetName = (data['name'] ?? '').toString().trim();
        }
      } catch (_) {}
    } else if (message.startsWith('setGameEffects:')) {
      try {
        final data = jsonDecode(message.substring('setGameEffects:'.length));
        if (data is Map) {
          _gameEffects = data['enabled'] != false;
          _appSounds = data['sounds'] != false;
          _glowEffect = data['glowEffect'] != false;
          final threshold = double.tryParse(
            (data['glowThreshold'] ?? '').toString(),
          );
          if (threshold != null && threshold > 0) {
            _glowThreshold = threshold;
          }
        }
      } catch (_) {}
    } else if (message.startsWith('setAppTheme:')) {
      try {
        final data = jsonDecode(message.substring('setAppTheme:'.length));
        if (data is Map) {
          _appTheme = (data['theme'] ?? 'classic').toString();
          _security.setThemeId(_appTheme);
        }
      } catch (_) {}
    } else if (message.startsWith('trackTheme:')) {
      try {
        final data = jsonDecode(message.substring('trackTheme:'.length));
        if (data is Map) {
          unawaited(
            _sharedBinderService.updateTheme(
              (data['theme'] ?? 'classic').toString(),
            ),
          );
        }
      } catch (_) {}
    } else if (message.startsWith('checkUpdates:')) {
      unawaited(_forceCheckForUpdates());
    } else if (message.startsWith('fetchPrice:')) {
      _handleFetchPrice(message);
    } else if (message.startsWith('fetchPriceCharting:')) {
      _handleFetchPriceCharting(message);
    } else if (message.startsWith('exportBinderCsv:')) {
      unawaited(_handleExportBinderCsv(message));
    } else if (message.startsWith('exportBinderPdf:')) {
      unawaited(_handleExportBinderPdf(message));
    } else if (message.startsWith('saveState:')) {
      _handleSaveState(message);
    } else if (message.startsWith('backupState:')) {
      _handleBackupState(message);
    } else if (message.startsWith('autoBackup:')) {
      _handleAutoBackup(message);
    } else if (message.startsWith('restoreState:')) {
      _handleRestoreState();
    } else if (message.startsWith('binderReady:')) {
      _signalContentReady();
    }
  }

  void _signalContentReady() {
    if (_contentReadySignaled) return;
    _contentReadySignaled = true;
    _splashReadyFallback?.cancel();
    _splashReadyFallback = null;
    widget.onContentReady?.call();
  }

  Future<void> _hydrateStateFromDisk() async {
    _controller.runJavaScript('setAppVersion(${jsonEncode(appVersion)})');
    _controller.runJavaScript('setNativeLanguage(${jsonEncode(appLanguage.value)})');
    // Start the local image store before the page renders, so card images are
    // served from disk (or downloaded through it) from the very first paint.
    await _imageCache.start();
    if (_imageCache.baseUrl.isNotEmpty) {
      try {
        await _controller.runJavaScript(
          'setImageCacheBase(${jsonEncode(_imageCache.baseUrl)})',
        );
      } catch (_) {}
    }
    try {
      // Let any pending save finish before reading, so a page reload never
      // restores an older snapshot.
      await _stateWriteChain;
      final state = await _stateService.loadState();
      final firstRun = state == null;
      if (state != null) {
        try {
          // One-time move of old inline (data URI) custom photos into the
          // photo store; keeps the saved state and backups small.
          final migrated = await _imageCache.migrateLegacyCustomPhotos(state);
          if (migrated > 0) {
            await _stateService.saveState(jsonEncode(state));
          }
        } catch (e) {
          debugPrint('Photo migration error: $e');
        }
      }
      // Keep the WebView completely silent before the native engine is armed.
      try {
        await _controller.runJavaScript(
          'window.RaritioMusic && RaritioMusic.prepareNativeBackend && RaritioMusic.prepareNativeBackend()',
        );
      } catch (_) {}
      await _controller.runJavaScript(
        'hydrateState(${jsonEncode(state)}, false, $firstRun)',
      );
    } catch (e) {
      print('State load error: $e');
      await _controller.runJavaScript('hydrateState(null, false, true)');
    }
    // The Android app plays music through the native gapless AudioTrack
    // engine, which does not take audio focus from podcasts or other apps.
    // Arm it only after hydrateState(), so the saved theme starts directly.
    try {
      await _controller.runJavaScript(
        'window.RaritioMusic && RaritioMusic.setNativeBackend && RaritioMusic.setNativeBackend()',
      );
    } catch (_) {}
    // Let the splash preload the currently visible binder thumbnails before
    // it reveals the app. JS answers with binderReady:; this fallback stops
    // the splash from ever waiting more than ~8.5 s for images.
    unawaited(
      _controller
          .runJavaScript('prepareSplashContent()')
          .catchError((Object error) {
            debugPrint('Splash preparation error: $error');
            _signalContentReady();
          }),
    );
    _splashReadyFallback?.cancel();
    _splashReadyFallback = Timer(
      const Duration(milliseconds: 8500),
      _signalContentReady,
    );
    unawaited(_sendSecurityState());
    unawaited(_refreshSharedBinderSummaries());
    unawaited(_maybeCheckForUpdates());
    unawaited(_resumePendingGrading());
    _startNotificationPolling();
    unawaited(_cardService.warmUpSets());
    unawaited(_prepareVisualMatch());
    _pushAppPausedToWeb();
  }

  void _startNotificationPolling() {
    _notificationTimer?.cancel();
    _notificationTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      unawaited(_pollNotifications());
    });
    unawaited(_pollNotifications());
  }

  Future<void> _playNotificationSound() async {
    if (!_appSounds) return;
    await _notificationSfx.playNotification();
  }

  Future<void> _handleMusicConfigure(String message) async {
    try {
      final data = jsonDecode(message.substring('musicConfigure:'.length));
      if (data is! Map) return;
      await _musicChannel.invokeMethod('configureMusic', {
        'enabled': data['enabled'] != false,
        'theme': (data['theme'] ?? 'classic').toString(),
        'volume': double.tryParse((data['volume'] ?? 0.2).toString()) ?? 0.2,
      });
    } catch (error) {
      debugPrint('Native music configure error: $error');
    }
  }

  /// Raritio has no push service: while the app is open, new likes, interests
  /// and messages arrive as a banner in the WebView and as badges in Zdieľané.
  Future<void> _pollNotifications({bool notify = true}) async {
    if (!mounted || _notificationPollRunning || _security.locked) return;
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    _notificationPollRunning = true;
    try {
      final unread = await _sharedBinderService.getUnreadNotificationCount();
      final isNew = unread > _lastUnreadNotifications;
      _lastUnreadNotifications = unread;
      if (!mounted) return;
      unawaited(_controller.runJavaScript('setUnreadNotifications($unread)'));
      if (!notify || !isNew || _sharedScreenOpen) return;
      final latest = await _sharedBinderService.getNotifications(limit: 1);
      final latestItem = latest.isEmpty ? null : latest.first;
      final text = latestItem == null
          ? 'Máš nové upozornenie v Zdieľaných.'
          : notificationText(latestItem);
      final transferToken = latestItem != null && latestItem.isBinderTransfer
          ? latestItem.transferToken
          : '';
      if (!mounted) return;
      await _controller.runJavaScript(
        'handleIncomingNotification(${jsonEncode(text)}, ${jsonEncode(transferToken)})',
      );
    } catch (_) {
      // Polling is best effort and must never disturb the app.
    } finally {
      _notificationPollRunning = false;
    }
  }

  Future<void> _openExternal(String rawUrl) async {
    if (!isHttpsUrl(rawUrl)) return;
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null) return;
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ExternalBrowserScreen(url: uri.toString()),
      ),
    );
  }

  Future<void> _openSystemBrowser(String rawUrl) async {
    if (!isHttpsUrl(rawUrl)) return;
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null) return;
    try {
      await _externalBrowserChannel.invokeMethod<bool>('openUrl', {
        'url': uri.toString(),
      });
    } catch (_) {
      // If Android cannot hand the link to a browser, keep the in-app browser
      // as a fallback instead of losing the link entirely.
      if (mounted) await _openExternal(uri.toString());
    }
  }

  Future<void> _refreshSharedBinderSummaries() async {
    try {
      final summaries = await _sharedBinderService.getSharedWithMe();
      if (!mounted) return;
      _controller.runJavaScript(
        'handleSharedBinderSummaries(${jsonEncode(summaries.map((item) => item.toJson()).toList())})',
      );
      unawaited(_sharedBinderService.touchProfile());
    } catch (_) {
      // The binder picker simply shows no shared binders when offline.
    }
  }

  Future<void> _handleOpenSharedBinder(String message) async {
    try {
      final payload = message.substring('openSharedBinder:'.length).trim();
      final decoded = jsonDecode(payload);
      if (decoded is! Map) return;
      final id = (decoded['id'] ?? '').toString().trim();
      if (id.isEmpty) return;
      final data = await _sharedBinderService.getSharedBinder(id);
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => SharedBinderDetailScreen(
            service: _sharedBinderService,
            summary: data.summary,
            theme: _appTheme,
          ),
        ),
      );
      await _refreshSharedBinderSummaries();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  Future<void> _handleSharedLikes(String message) async {
    String sharedId = '';
    try {
      final payload = message.substring('sharedLikes:'.length).trim();
      final decoded = jsonDecode(payload);
      if (decoded is! Map) return;
      sharedId = (decoded['id'] ?? '').toString().trim();
      if (sharedId.isEmpty) return;
      final likes = await _sharedBinderService.getCardLikes(sharedId);
      if (!mounted) return;
      final payloadLikes = <String, dynamic>{
        for (final entry in likes.entries)
          entry.key: {
            'count': entry.value.count,
            'likedByMe': entry.value.likedByMe,
          },
      };
      _controller.runJavaScript(
        'handleBinderLikes(${jsonEncode(sharedId)}, ${jsonEncode(payloadLikes)})',
      );
    } catch (_) {
      // Likes are optional for the owner's binder view.
    }
  }

  Future<void> _maybeCheckForUpdates() async {
    if (_updateCheckStarted) return;
    _updateCheckStarted = true;

    try {
      final prefs = await SharedPreferences.getInstance();
      final last = prefs.getInt('raritio_last_update_check') ?? 0;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (now - last < const Duration(hours: 24).inMilliseconds) return;
      await prefs.setInt('raritio_last_update_check', now);

      final info = await _updateService.check();
      if (!mounted || info == null || !_isNewerVersion(info)) {
        return;
      }
      await _showUpdateDialog(info);
    } catch (_) {
      // Update checks must never block the app.
    }
  }

  Future<void> _forceCheckForUpdates() async {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Hľadám novú verziu Raritio...')),
    );
    final info = await _updateService.check();
    if (!mounted) return;
    if (info == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Aktualizácie sa nepodarilo skontrolovať.'),
        ),
      );
      return;
    }
    if (!_isNewerVersion(info)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Máš aktuálnu verziu $appVersion.')),
      );
      return;
    }
    await _showUpdateDialog(info);
  }

  /// True only when latest.json actually contains a newer build than this
  /// installed app. Comparing the version string too keeps a stale
  /// appBuildNumber from offering the same version as an update.
  bool _isNewerVersion(UpdateInfo info) {
    final latest = info.version.trim();
    if (latest.isEmpty) return false;
    if (latest == appVersion) return false;
    if (info.versionCode > appBuildNumber) return true;
    final current = appVersion.split('.').map(int.tryParse).toList();
    final incoming = latest.split('.').map(int.tryParse).toList();
    for (var i = 0; i < 3; i++) {
      final a = i < current.length ? (current[i] ?? 0) : 0;
      final b = i < incoming.length ? (incoming[i] ?? 0) : 0;
      if (b > a) return true;
      if (b < a) return false;
    }
    return info.versionCode > appBuildNumber;
  }

  Future<void> _showUpdateDialog(UpdateInfo info) async {
    if (!mounted) return;
    final changelog = info.changelog.isEmpty
        ? const ['Menšie opravy a vylepšenia.']
        : info.changelog;
    final sizeText = info.size > 0
        ? '${(info.size / (1024 * 1024)).toStringAsFixed(1)} MB'
        : '';

    final shouldDownload = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Nová verzia ${info.version}'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 360),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (sizeText.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      'Veľkosť: $sizeText',
                      style: const TextStyle(color: Color(0xFF94A3B8)),
                    ),
                  ),
                ...changelog.map(
                  (line) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('•  '),
                        Expanded(child: Text(line)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Android ešte vyžiada potvrdenie inštalácie. Ak je to potrebné, povoľ Rariťiu inštaláciu neznámych aplikácií.',
                  style: TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Neskôr'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Stiahnuť a nainštalovať'),
          ),
        ],
      ),
    );

    if (shouldDownload == true) {
      await _downloadAndInstallUpdate(info);
    }
  }

  Future<void> _downloadAndInstallUpdate(UpdateInfo info) async {
    if (!mounted) return;
    final progress = ValueNotifier<double>(0);
    final received = ValueNotifier<int>(0);
    var dialogOpen = true;

    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => PopScope(
          canPop: false,
          child: AlertDialog(
            title: Text('Sťahujem Raritio ${info.version}'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ValueListenableBuilder<double>(
                  valueListenable: progress,
                  builder: (context, value, child) => LinearProgressIndicator(
                    value: value <= 0 ? null : value,
                    minHeight: 6,
                  ),
                ),
                const SizedBox(height: 12),
                ValueListenableBuilder<int>(
                  valueListenable: received,
                  builder: (context, value, child) => Text(
                    '${(value / (1024 * 1024)).toStringAsFixed(1)} MB'
                    '${info.size > 0 ? ' / ${(info.size / (1024 * 1024)).toStringAsFixed(1)} MB' : ''}',
                    style: const TextStyle(color: Color(0xFF94A3B8)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    try {
      final file = await _updateService.download(
        info,
        onProgress: (value, bytes, total) {
          progress.value = value.clamp(0, 1).toDouble();
          received.value = bytes;
        },
      );
      if (mounted && dialogOpen) {
        Navigator.of(context, rootNavigator: true).pop();
        dialogOpen = false;
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Otváram inštalátor aktualizácie...')),
      );
      await _updateService.install(file);
    } catch (e) {
      if (mounted && dialogOpen) {
        Navigator.of(context, rootNavigator: true).pop();
        dialogOpen = false;
      }
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Aktualizáciu sa nepodarilo stiahnuť'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$e'),
              const SizedBox(height: 10),
              const Text(
                'Skús to znova. Ak to nepomôže, stiahni si APK ručne z GitHubu.',
                style: TextStyle(
                  color: Color(0xFF94A3B8),
                  fontSize: 12,
                  height: 1.35,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                unawaited(
                  _openExternal(
                    'https://github.com/zdenoiva/raritio/releases/tag/v${info.version}',
                  ),
                );
              },
              child: const Text('Stiahnuť ručne'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Zavrieť'),
            ),
          ],
        ),
      );
    } finally {
      progress.dispose();
      received.dispose();
    }
  }

  Future<void> _loadLastScanGame() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString('raritio_last_scan_game');
      if ((saved == 'mtg' || saved == 'pokemon') && mounted) {
        _lastScanGame = saved!;
      }
      _scanGameLoaded = true;
    } catch (_) {
      _scanGameLoaded = true;
    }
  }

  Future<void> _rememberScanGame(String game) async {
    final normalized = game == 'mtg' ? 'mtg' : 'pokemon';
    _lastScanGame = normalized;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('raritio_last_scan_game', normalized);
    } catch (_) {}
  }

  Future<void> _handleScanAction() async {
    try {
      if (!_scanGameLoaded) await _loadLastScanGame();
      if (!mounted) return;
      final CameraResult? cameraResult = await Navigator.push<CameraResult>(
        context,
        MaterialPageRoute(
          builder: (context) => CameraScreen(
            initialGame: _lastScanGame,
            theme: _appTheme,
            gameEffects: _gameEffects,
            appSounds: _appSounds,
            glowEffect: _glowEffect,
            glowThreshold: _glowThreshold,
            scanTarget: _scanTargetName,
            onGameChanged: (game) => unawaited(_rememberScanGame(game)),
            onRecognize: _recognizeScanCandidates,
            onResolveDetails: _resolveScanDetails,
            onAdd: _addScannedCard,
          ),
        ),
      );

      if (cameraResult == null) {
        // The user closed the camera without taking a photo.
        _controller.runJavaScript('isScanning = false');
        return;
      }
      await _rememberScanGame(cameraResult.game);

      if (cameraResult.ocrText?.trim().isNotEmpty == true) {
        _controller.runJavaScript(
          'handleScanResult(${jsonEncode(<String, dynamic>{'text': cameraResult.ocrText, 'language': cameraResult.ocrLanguage ?? 'en', 'game': cameraResult.game})})',
        );
        return;
      }

      final result = await _bridge.scanImagePath(cameraResult.path);
      if (result == null) {
        _controller.runJavaScript(
          'showSearch({ focus: true }); '
          'showErrorToast(${jsonEncode("Text sa nepodarilo prečítať. Zadaj kartu ručne.")})',
        );
        return;
      }

      final error = result['error'];
      if (error is String && error.isNotEmpty) {
        _controller.runJavaScript(
          'showSearch({ focus: true }); '
          'showErrorToast(${jsonEncode("Text sa nepodarilo prečítať. Zadaj kartu ručne.")})',
        );
      } else {
        result['game'] = cameraResult.game;
        _controller.runJavaScript('handleScanResult(${jsonEncode(result)})');
      }
    } catch (e) {
      _controller.runJavaScript('showError(${jsonEncode("Chyba kamery: $e")})');
    }
  }

  Future<ScanRecognition> _recognizeScanCandidates(
    String path,
    String game, {
    bool tightCard = false,
    String? liveQuery,
    String? liveSetCode,
    String? liveLanguage,
    bool quickOnly = false,
  }) async {
    // Live scanning already read the title and collector number from the
    // zoomed card bands. Use that text directly for an instant result when it
    // is strong; only fall back to a full OCR pass when it is not.
    final liveHint = (liveQuery ?? '').trim();
    final hintLanguage = (liveLanguage ?? 'en').trim().isEmpty
        ? 'en'
        : (liveLanguage ?? 'en').trim();
    if (liveHint.isNotEmpty) {
      final quick = await _quickLiveRecognition(
        path: path,
        game: game,
        query: liveHint,
        setCode: (liveSetCode ?? '').trim(),
        language: hintLanguage,
        tightCard: tightCard,
        quickOnly: quickOnly,
      );
      if (quick != null) return quick;
      if (quickOnly) {
        return ScanRecognition(
          query: liveHint,
          language: hintLanguage,
          candidates: const [],
        );
      }
    } else if (quickOnly) {
      return ScanRecognition(
        query: '',
        language: hintLanguage,
        candidates: const [],
      );
    }
    String? cropPath;
    try {
      var ocr = await _bridge.scanImagePath(
        path,
        keepCrop: true,
        tightCard: tightCard,
      );
      cropPath = ocr?['cropPath']?.toString();
      final cropTight = tightCard || ocr?['cropTight'] == true;
      final firstSetCode = (ocr?['setCode'] ?? '').toString().trim();
      var text = (ocr?['text'] ?? '').toString().trim();
      if (!cropTight && (ocr == null || text.isEmpty)) {
        // One fallback on the full photo, but only when the frame crop found
        // no readable name. This keeps the normal path fast.
        final full = await _bridge.scanImagePath(path, cropToFrame: false);
        final fullText = (full?['text'] ?? '').toString().trim();
        if (full != null && fullText.isNotEmpty) {
          ocr = full;
          text = fullText;
        }
      }
      if (ocr == null) {
        // Before falling back to the English visual index, make sure this is
        // not a Chinese card whose OCR produced no usable text at all.
        if (game != 'mtg') {
          final korean = await _rescueKoreanCard(
            cropPath ?? path,
            cropToFrame: cropPath == null && !cropTight,
            fallbackSetCode: firstSetCode,
            fallbackNumber: '',
          );
          if (korean != null) return korean;
          final chinese = await _rescueChineseCard(
            cropPath ?? path,
            cropToFrame: cropPath == null && !cropTight,
            fallbackSetCode: firstSetCode,
            fallbackNumber: '',
          );
          if (chinese != null) return chinese;
        }
        final visual = await _visualCandidates(
          cropPath ?? path,
          language: 'en',
          fullCard: cropTight,
        );
        if (visual.isNotEmpty) {
          return ScanRecognition(query: '', language: 'en', candidates: visual);
        }
        return const ScanRecognition(
          query: '',
          language: 'en',
          candidates: [],
          error: 'Nepodarilo sa prečítať text z karty.',
        );
      }
      final ocrError = ocr['error'];
      if (ocrError is String && ocrError.isNotEmpty) {
        return ScanRecognition(
          query: '',
          language: 'en',
          candidates: const [],
          error: ocrError,
        );
      }
      if (text.isEmpty) {
        // Empty OCR text on a Chinese card: retry with the Chinese model
        // before the visual fallback can turn it into an English card.
        if (game != 'mtg') {
          final korean = await _rescueKoreanCard(
            cropPath ?? path,
            cropToFrame: cropPath == null && !cropTight,
            fallbackSetCode: firstSetCode,
            fallbackNumber: (ocr['number'] ?? '').toString(),
          );
          if (korean != null) return korean;
          final chinese = await _rescueChineseCard(
            cropPath ?? path,
            cropToFrame: cropPath == null && !cropTight,
            fallbackSetCode: firstSetCode,
            fallbackNumber: (ocr['number'] ?? '').toString(),
          );
          if (chinese != null) return chinese;
        }
        final visual = await _visualCandidates(
          cropPath ?? path,
          language: 'en',
          fullCard: cropTight,
        );
        if (visual.isNotEmpty) {
          return ScanRecognition(query: '', language: 'en', candidates: visual);
        }
        return const ScanRecognition(
          query: '',
          language: 'en',
          candidates: [],
          error: 'Na karte sa nenašiel čitateľný názov.',
        );
      }

      // If the frame crop missed the collector number, one full-image OCR
      // pass can recover it and pick the correct printing.
      if (!cropTight && _queryNumber(text).isEmpty) {
        final full = await _bridge.scanImagePath(path, cropToFrame: false);
        final fullText = (full?['text'] ?? '').toString().trim();
        if (full != null &&
            fullText.isNotEmpty &&
            _queryNumber(fullText).isNotEmpty) {
          ocr = full;
          text = fullText;
        }
      }

      final rawText = (ocr['rawText'] ?? '').toString();
      final language = (ocr['language'] ?? 'en').toString();
      final secondSetCode = (ocr['setCode'] ?? '').toString().trim();
      final setCode = secondSetCode.isNotEmpty ? secondSetCode : firstSetCode;

      final outcome = await _findCards(
        query: text,
        requestedLanguage: language,
        requestedGame: game,
        fromOcr: true,
        setCode: setCode,
        collectorNumber: (ocr['number'] ?? '').toString(),
      );

      var candidates = outcome.results;
      final queryName = _queryName(text);
      final queryNumber = _queryNumber(text);
      final queryTotal = _queryTotal(text);
      final topName = candidates.isEmpty || queryName.isEmpty
          ? 0.0
          : _cardNameScore(
              queryName,
              (candidates.first['name'] ?? '').toString(),
            );
      final numberMatched =
          queryNumber.isNotEmpty &&
          candidates.any(
            (card) =>
                _numberKey((card['number'] ?? '').toString()) == queryNumber,
          );
      final explicitNumber = (ocr['number'] ?? '').toString().isNotEmpty;
      final exactSetNumber =
          explicitNumber &&
          queryNumber.isNotEmpty &&
          numberMatched &&
          setCode.isNotEmpty &&
          topName >= 0.30;
      // A card name with only one catalogue printing (e.g. Trainer Power
      // Spray) is unambiguous even when the tiny collector number was not
      // read at all, so it is a strong match without a number.
      final strongUniqueName =
          queryNumber.isEmpty &&
          queryName.isNotEmpty &&
          candidates.length == 1 &&
          topName >= 0.85;
      final totalExact =
          candidates.length == 1 &&
          _cardMatchesPrintedTotal(candidates.first, queryTotal) &&
          ((queryName.isNotEmpty && topName >= 0.85) ||
              (queryName.isEmpty && queryNumber.isNotEmpty && numberMatched));
      final strongOcr =
          (candidates.isNotEmpty &&
              queryNumber.isNotEmpty &&
              numberMatched &&
              topName >= 0.85) ||
          exactSetNumber ||
          strongUniqueName ||
          totalExact;

      // The printed collector number may not exist in the English catalogue
      // at all (for example a Japanese S2 043/096 proxy with English text).
      // In that case keep the strong name match, compare the printed card
      // text with the candidate printings and pick the closest official
      // English equivalent (Palossand S2 043/096 -> Rebel Clash 082/192).
      var approximateMatch = false;
      if (!strongOcr &&
          game != 'mtg' &&
          candidates.isNotEmpty &&
          queryName.isNotEmpty &&
          queryNumber.isNotEmpty &&
          topName >= 0.85) {
        final equivalent = await _pickEquivalentPrinting(
          candidates,
          queryName: queryName,
          queryNumber: queryNumber,
          rawText: rawText,
        );
        if (equivalent != null) {
          candidates = <Map<String, dynamic>>[
            equivalent,
            ...candidates.where((card) => card['id'] != equivalent['id']),
          ];
          approximateMatch = true;
        }
      }

      final originalHasCjk = RegExp(
        r'[\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff'
        r'\uac00-\ud7a3\u1100-\u11ff\u3130-\u318f]',
      ).hasMatch(text);
      // Latin OCR sometimes reads a Chinese/Korean card title as random Latin
      // noise ("Fes", "AEA", ...). Skip the slow Korean/Chinese OCR passes
      // when the Latin title already matched a real catalogue name; they only
      // waste seconds on English cards with a misread collector number.
      final looksLikeLatinCard =
          !originalHasCjk &&
          RegExp(r'[A-Za-z]{3,}').hasMatch(queryName) &&
          topName >= 0.85;
      // A real photographed English card has many Latin words in its OCR
      // text (title, attacks, rules). That is never a Chinese/Korean card
      // misread by the Latin model, so the slow CJK rescue passes are pure
      // latency there.
      final richLatinText =
          RegExp(r'[A-Za-z]{3,}').allMatches(rawText).length >= 4;
      if (!strongOcr &&
          !approximateMatch &&
          game != 'mtg' &&
          !originalHasCjk &&
          !looksLikeLatinCard &&
          !richLatinText) {
        final korean = await _rescueKoreanCard(
          cropPath ?? path,
          cropToFrame: cropPath == null,
          fallbackSetCode: setCode,
          fallbackNumber: (ocr['number'] ?? '').toString(),
        );
        if (korean != null) return korean;
        final chinese = await _rescueChineseCard(
          cropPath ?? path,
          cropToFrame: cropPath == null,
          fallbackSetCode: setCode,
          fallbackNumber: (ocr['number'] ?? '').toString(),
        );
        if (chinese != null) return chinese;
      }

      // Visual fallback: confirms the exact printing when OCR lacks the name
      // or the number, and takes over when OCR found nothing useful. Never
      // use it to fabricate a random card when Latin OCR clearly read a real
      // English card body; DINOv2 nearest neighbours are not reliable enough
      // for that (they returned unrelated Black Bolt cards for Power Spray).
      if (!strongOcr &&
          !approximateMatch &&
          !looksLikeLatinCard &&
          !richLatinText &&
          game != 'mtg') {
        final visual = await _visualMatches(
          cropPath ?? path,
          fullCard: cropTight,
        );
        if (visual.isNotEmpty) {
          candidates = await _fuseVisual(
            ocrCandidates: candidates,
            visual: visual,
            language: language,
            queryName: queryName,
            queryNumber: queryNumber,
          );
        }
      }

      var finalCandidates = _finalizeScanCandidates(candidates, rawText);

      // If the full-card OCR chose the wrong CJK script or lost the title but
      // the live stream already read a Hangul title, resolve that title via
      // the Korean catalogue before reporting failure.
      if (finalCandidates.isEmpty &&
          game != 'mtg' &&
          RegExp(r'[\uac00-\ud7a3\u1100-\u11ff\u3130-\u318f]')
              .hasMatch(liveHint)) {
        final koreanHint = await _findCards(
          query: liveHint,
          requestedLanguage: 'ko',
          requestedGame: game,
          fromOcr: true,
          setCode: (liveSetCode ?? '').trim(),
          collectorNumber: '',
        );
        if (koreanHint.results.isNotEmpty) {
          return ScanRecognition(
            query: liveHint,
            language: 'ko',
            candidates: _finalizeScanCandidates(koreanHint.results, liveHint),
          );
        }
      }

      return ScanRecognition(
        query: text,
        language: language,
        candidates: finalCandidates,
        error: finalCandidates.isEmpty
            ? 'Kartu sa nepodarilo nájsť v katalógu.'
            : null,
      );
    } catch (e) {
      return ScanRecognition(
        query: '',
        language: 'en',
        candidates: const [],
        error: 'Rozpoznávanie zlyhalo: $e',
      );
    } finally {
      if (cropPath != null) {
        try {
          final file = File(cropPath);
          if (await file.exists()) await file.delete();
        } catch (_) {}
      }
    }
  }

  Future<ScanRecognition?> _rescueChineseCard(
    String path, {
    required bool cropToFrame,
    required String fallbackSetCode,
    required String fallbackNumber,
  }) async {
    try {
      final cnOcr = await _bridge.scanImagePath(
        path,
        cropToFrame: cropToFrame,
        chineseOnly: true,
      );
      final cnText = (cnOcr?['text'] ?? '').toString().trim();
      if (cnText.isEmpty) return null;
      if (!RegExp(r'[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff]')
          .hasMatch(cnText)) {
        return null;
      }
      // Kana means the card is Japanese, not Simplified Chinese.
      if (RegExp(r'[\u3040-\u30ff]').hasMatch(cnText)) return null;
      final ocrSetCode = (cnOcr?['setCode'] ?? '').toString().trim();
      final ocrNumber = (cnOcr?['number'] ?? '').toString().trim();
      final candidates = await _chineseCardService.search(
        cnText,
        setCode: ocrSetCode.isNotEmpty ? ocrSetCode : fallbackSetCode,
        collectorNumber: ocrNumber.isNotEmpty ? ocrNumber : fallbackNumber,
      );
      if (candidates.isEmpty) return null;
      final finalized = _finalizeScanCandidates(candidates, cnText);
      if (finalized.isEmpty) return null;
      return ScanRecognition(
        query: cnText,
        language: 'zh-cn',
        candidates: finalized,
      );
    } catch (_) {
      return null;
    }
  }

  /// Korean-only rescue: the Latin OCR model cannot read Hangul and the
  /// Chinese/Japanese models do not produce usable Korean titles. Runs the
  /// Korean ML Kit model, then fetches the exact Korean printing from the
  /// community PTCG-database by the printed set code + collector number.
  Future<ScanRecognition?> _rescueKoreanCard(
    String path, {
    required bool cropToFrame,
    required String fallbackSetCode,
    required String fallbackNumber,
  }) async {
    try {
      final krOcr = await _bridge.scanImagePath(
        path,
        cropToFrame: cropToFrame,
        koreanOnly: true,
      );
      final krText = (krOcr?['text'] ?? '').toString().trim();
      if (krText.isEmpty) return null;
      if (!RegExp(r'[\uac00-\ud7a3\u1100-\u11ff\u3130-\u318f]')
          .hasMatch(krText)) {
        return null;
      }
      // Kana means Japanese, not Korean.
      if (RegExp(r'[\u3040-\u30ff]').hasMatch(krText)) return null;
      final ocrSetCode = (krOcr?['setCode'] ?? '').toString().trim();
      final ocrNumber = (krOcr?['number'] ?? '').toString().trim();
      final candidates = await _koreanCardService.search(
        krText,
        setCode: ocrSetCode.isNotEmpty ? ocrSetCode : fallbackSetCode,
        collectorNumber: ocrNumber.isNotEmpty ? ocrNumber : fallbackNumber,
      );
      if (candidates.isEmpty) return null;
      final finalized = _finalizeScanCandidates(candidates, krText);
      if (finalized.isEmpty) return null;
      return ScanRecognition(
        query: krText,
        language: 'ko',
        candidates: finalized,
      );
    } catch (_) {
      return null;
    }
  }

  /// Fast path for a live-scanned card: the zoomed title/number bands already
  /// gave us a query, so no second OCR pass is needed. Returns null when the
  /// text does not find any card (the caller then runs the full OCR pass).
  void _cacheQuickLiveLookup(String key, ScanRecognition? value) {
    if (_quickLiveCache.length >= 32 && !_quickLiveCache.containsKey(key)) {
      _quickLiveCache.remove(_quickLiveCache.keys.first);
    }
    _quickLiveCache[key] = value;
  }

  Future<ScanRecognition?> _quickLiveRecognition({
    required String path,
    required String game,
    required String query,
    required String setCode,
    required String language,
    bool tightCard = false,
    bool quickOnly = false,
  }) async {
    final cacheKey =
        '$game|$language|${query.trim().toLowerCase()}|${setCode.trim().toUpperCase()}|${tightCard ? 1 : 0}';
    if (_quickLiveCache.containsKey(cacheKey)) {
      final cached = _quickLiveCache[cacheKey];
      if (cached == null) return null;
      return ScanRecognition(
        query: cached.query,
        language: cached.language,
        candidates: cached.candidates
            .map((card) => Map<String, dynamic>.from(card))
            .toList(),
        error: cached.error,
      );
    }
    try {
      final outcome = await _findCards(
        query: query,
        requestedLanguage: language,
        requestedGame: game,
        fromOcr: true,
        setCode: setCode,
        fast: true,
      );
      var candidates = outcome.results;
      if (candidates.isEmpty) return null;

      final queryName = _queryName(query);
      final queryNumber = _queryNumber(query);
      final queryTotal = _queryTotal(query);
      final topName = queryName.isEmpty
          ? 0.0
          : _cardNameScore(
              queryName,
              (candidates.first['name'] ?? '').toString(),
            );
      final numberMatched =
          queryNumber.isNotEmpty &&
          candidates.any(
            (card) =>
                _numberKey((card['number'] ?? '').toString()) == queryNumber,
          );
      final strongUniqueName =
          queryNumber.isEmpty &&
          queryName.isNotEmpty &&
          candidates.length == 1 &&
          topName >= 0.85;
      final totalExact =
          candidates.length == 1 &&
          _cardMatchesPrintedTotal(candidates.first, queryTotal) &&
          ((queryName.isNotEmpty && topName >= 0.85) ||
              (queryName.isEmpty && queryNumber.isNotEmpty && numberMatched));
      final hasHangulQuery = RegExp(
        r'[\uac00-\ud7a3\u1100-\u11ff\u3130-\u318f]',
      ).hasMatch(query);
      // The Korean catalogue already verified exact Korean-name matches. A
      // card can have multiple Korean printings (e.g. 땅을기는날개 has SV4K,
      // SV6a, SV8a and MC printings), so do not discard these just because
      // there is more than one; the live stream usually does not read the
      // tiny collector number before the auto-shutter fires.
      final trustedKoreanCatalogue =
          hasHangulQuery &&
          candidates.isNotEmpty &&
          topName >= 0.85 &&
          candidates.every(
            (card) => card['source'] == 'ptcg-kr' && card['language'] == 'ko',
          );
      final strongOcr =
          (queryNumber.isNotEmpty && numberMatched && topName >= 0.85) ||
          (game != 'mtg' &&
              queryNumber.isNotEmpty &&
              numberMatched &&
              setCode.isNotEmpty &&
              topName >= 0.30) ||
          strongUniqueName ||
          totalExact ||
          trustedKoreanCatalogue;

      // MTG has no visual fallback; a weak live hint (for example a title
      // without a matching collector number) must go through the full still
      // OCR pass instead of returning unrelated cards from a broad name search.
      if (game == 'mtg' && !strongOcr) return null;
      // A Hangul live hint that did not resolve to a trusted Korean catalogue
      // match must fall through to full still OCR + catalogue lookup.
      if (!strongOcr && hasHangulQuery) return null;
      // Quick path never blocks on rescue OCR / DINOv2 visual matching. Those
      // run only when the fast lookup did not match, after a still capture.
      if (quickOnly && !strongOcr) return null;

      if (!strongOcr && game != 'mtg') {
        final originalHasCjk = RegExp(
          r'[\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff'
          r'\uac00-\ud7a3\u1100-\u11ff\u3130-\u318f]',
        ).hasMatch(query);
        if (!originalHasCjk) {
          // A real English/Latin card title with several catalogue printings
          // (e.g. "Tepig" without the tiny collector number) is not a
          // misread CJK card; skip the slow Korean/Chinese rescue OCR passes
          // and let the full still-photo OCR pass read the number.
          final looksLikeLatinCard =
              RegExp(r'[A-Za-z]{3,}').hasMatch(queryName) && topName >= 0.85;
          if (!looksLikeLatinCard) {
            // A Chinese/Korean card misread by the Latin live-model must be
            // retried with the matching OCR model; never let the quick visual
            // fallback turn it into an English printing. If rescue does not
            // match, return null so the full still-photo OCR pipeline handles
            // the crop.
            final hintNumber = _queryNumber(query);
            final korean = await _rescueKoreanCard(
              path,
              cropToFrame: !tightCard,
              fallbackSetCode: setCode,
              fallbackNumber: hintNumber,
            );
            if (korean != null) return korean;
            final chinese = await _rescueChineseCard(
              path,
              cropToFrame: !tightCard,
              fallbackSetCode: setCode,
              fallbackNumber: '',
            );
            if (chinese != null) return chinese;
          }
          return null;
        }
        // A Hangul query must never go through the English visual fallback.
        if (RegExp(r'[\uac00-\ud7a3\u1100-\u11ff\u3130-\u318f]')
            .hasMatch(query)) {
          return null;
        }
        final visual = await _visualMatches(path, fullCard: true);
        if (visual.isNotEmpty) {
          candidates = await _fuseVisual(
            ocrCandidates: candidates,
            visual: visual,
            language: language,
            queryName: queryName,
            queryNumber: queryNumber,
          );
        }
      }

      final finalCandidates = _finalizeScanCandidates(candidates, query);
      if (finalCandidates.isEmpty) return null;
      final recognition = ScanRecognition(
        query: query,
        language: language,
        candidates: finalCandidates,
      );
      _cacheQuickLiveLookup(cacheKey, recognition);
      return recognition;
    } catch (_) {
      return null;
    }
  }

  /// Chooses the official English printing that best matches the card text
  /// read from a card whose printed collector number is not in the catalogue.
  Future<Map<String, dynamic>?> _pickEquivalentPrinting(
    List<Map<String, dynamic>> candidates, {
    required String queryName,
    required String queryNumber,
    required String rawText,
  }) async {
    final sameName = candidates
        .where(
          (card) =>
              _cardNameScore(queryName, (card['name'] ?? '').toString()) >=
              0.95,
        )
        .take(30)
        .toList();
    if (sameName.isEmpty) return null;
    final details = await Future.wait(
      sameName.map((card) async {
        try {
          return await _cardService.getPokemonDetails(
            (card['id'] ?? '').toString(),
            language: (card['language'] ?? 'en').toString(),
          );
        } catch (_) {
          return null;
        }
      }),
    );
    Map<String, dynamic>? best;
    var bestScore = 0.0;
    for (final detail in details) {
      if (detail == null) continue;
      final score = equivalentPrintingScore(
        detail,
        rawText,
        queryName: queryName,
      );
      if (score > bestScore) {
        bestScore = score;
        best = detail;
      }
    }
    if (best == null || bestScore <= 0) return null;
    best['approxMatch'] = true;
    best['approxNote'] = 'Približná zhoda – anglický ekvivalent';
    best['approxOriginalNumber'] = queryNumber;
    return best;
  }

  List<Map<String, dynamic>> _finalizeScanCandidates(
    List<Map<String, dynamic>> candidates,
    String rawText,
  ) {
    return candidates.take(6).map((card) {
      final result = Map<String, dynamic>.from(card);
      final apiType = (result['cardType'] ?? '').toString();
      result['cardType'] = apiType.isNotEmpty
          ? apiType
          : _cardCategory(rawText, result);
      return result;
    }).toList();
  }

  Future<void> _prepareVisualMatch() async {
    await _visualMatch.ensureReady();
  }

  Future<List<VisualMatch>> _visualMatches(
    String path, {
    bool fullCard = false,
  }) async {
    if (!_visualMatch.isReady) {
      unawaited(_visualMatch.ensureReady());
      return const [];
    }
    try {
      return await _visualMatch.matchFile(path, fullCard: fullCard);
    } catch (_) {
      return const [];
    }
  }

  Future<List<Map<String, dynamic>>> _visualCandidates(
    String path, {
    required String language,
    bool fullCard = false,
  }) async {
    final visual = await _visualMatches(path, fullCard: fullCard);
    if (visual.isEmpty) return [];
    return _visualCards(visual, language: language);
  }

  Future<List<Map<String, dynamic>>> _visualCards(
    List<VisualMatch> visual, {
    required String language,
  }) async {
    final result = <Map<String, dynamic>>[];
    for (final match in visual.take(4)) {
      if (match.similarity < 0.62) break;
      final details = await _cardService.getPokemonDetails(
        match.cardId,
        language: language,
      );
      if (details == null) continue;
      details['visualScore'] = match.similarity;
      result.add(details);
    }
    return result;
  }

  Future<List<Map<String, dynamic>>> _fuseVisual({
    required List<Map<String, dynamic>> ocrCandidates,
    required List<VisualMatch> visual,
    required String language,
    required String queryName,
    required String queryNumber,
  }) async {
    if (ocrCandidates.isEmpty) {
      return _visualCards(visual, language: language);
    }
    final visualById = <String, double>{
      for (final match in visual) match.cardId: match.similarity,
    };
    final pool = List<Map<String, dynamic>>.from(ocrCandidates);
    final known = {for (final card in pool) card['id']?.toString() ?? ''};
    // Add the strongest visual matches that OCR did not return.
    for (final match in visual.take(3)) {
      if (match.similarity < 0.66) break;
      if (known.contains(match.cardId)) continue;
      final details = await _cardService.getPokemonDetails(
        match.cardId,
        language: language,
      );
      if (details == null) continue;
      details['visualScore'] = match.similarity;
      pool.add(details);
      known.add(match.cardId);
    }
    double scoreOf(Map<String, dynamic> card) {
      final id = card['id']?.toString() ?? '';
      final name = (card['name'] ?? '').toString();
      var score = queryName.isEmpty ? 0.0 : _cardNameScore(queryName, name);
      if (queryNumber.isNotEmpty &&
          _numberKey((card['number'] ?? '').toString()) == queryNumber) {
        score += 2;
      }
      score += 0.7 * (visualById[id] ?? 0.0);
      return score;
    }

    pool.sort((a, b) {
      final byScore = scoreOf(b).compareTo(scoreOf(a));
      if (byScore != 0) return byScore;
      return (b['setRelease'] ?? '').toString().compareTo(
        (a['setRelease'] ?? '').toString(),
      );
    });
    return pool;
  }

  String _cardCategory(String rawText, Map<String, dynamic> card) {
    if (card['game'] == 'mtg') return 'mtg';
    final text = rawText.toUpperCase();
    if (RegExp(r'\b(HP\s*\d+|\d+\s*HP|STAGE\s*\d|BASIC|EVOLVES FROM)\b')
        .hasMatch(text)) {
      return 'pokemon';
    }
    if (RegExp(
      r'\b(POK[EÉ]MON TOOL|POKEMON TOOL|TRAINER|SUPPORTER|STADIUM|ITEM)\b',
    ).hasMatch(text)) {
      return 'trainer';
    }
    if (RegExp(r'\b(SPECIAL ENERGY|BASIC ENERGY|ENERGY)\b').hasMatch(text)) {
      return 'energy';
    }
    return 'pokemon';
  }

  Future<Map<String, dynamic>?> _resolveScanDetails(
    Map<String, dynamic> card,
  ) async {
    if (card['detailsLoaded'] == true) return card;
    if (card['game'] == 'pokemon') {
      final details = await _cardService.getPokemonDetails(
        (card['id'] ?? '').toString(),
        language: (card['language'] ?? 'en').toString(),
      );
      if (details != null) {
        final apiType = (details['cardType'] ?? '').toString();
        if (apiType.isEmpty) {
          details['cardType'] = _cardCategory('', details);
        }
        return details;
      }
    }
    return card;
  }

  Future<void> _sendDevicePerformance() async {
    try {
      final info = await _performanceChannel
          .invokeMethod<Map<Object?, Object?>>('getDeviceInfo');
      if (!mounted || info == null) return;
      final payload = <String, dynamic>{
        for (final entry in info.entries) entry.key.toString(): entry.value,
      };
      _controller.runJavaScript('setDevicePerformance(${jsonEncode(payload)})');
    } catch (_) {
      // Web fallback estimates the profile from hardwareConcurrency/memory.
    }
  }

  Future<void> _sendExchangeRate() async {
    try {
      final rate = await _exchangeRateService.getUsdEur(force: true);
      if (!mounted) return;
      _controller.runJavaScript('setUsdEurRate(${rate.toStringAsFixed(6)})');
    } catch (_) {
      // Keep the cached rate in the WebView.
    }
  }

  Future<void> _handlePublicStats() async {
    final stats = <String, dynamic>{};
    try {
      final data = await Supabase.instance.client.rpc('get_public_stats');
      if (data is Map) {
        stats.addAll(Map<String, dynamic>.from(data));
      }
    } catch (_) {
      stats['note'] = 'Supabase štatistiky nie sú dostupné. Spusti SQL migráciu public_stats.';
    }

    try {
      final response = await http.get(
        Uri.parse(
          'https://api.github.com/repos/zdenoiva/raritio/releases?per_page=100',
        ),
        headers: const {
          'Accept': 'application/vnd.github+json',
          'User-Agent': 'Raritio',
        },
      );
      if (response.statusCode == 200) {
        final releases = jsonDecode(response.body);
        if (releases is List) {
          var downloads = 0;
          for (final release in releases) {
            if (release is! Map) continue;
            final assets = release['assets'];
            if (assets is! List) continue;
            for (final asset in assets) {
              if (asset is Map) {
                downloads += (asset['download_count'] as num?)?.toInt() ?? 0;
              }
            }
          }
          stats['downloads'] = downloads;
        }
      }
    } catch (_) {
      // GitHub rate limit or offline: leave the value empty.
    }

    stats['latestVersion'] = appVersion;
    _controller.runJavaScript('handlePublicStats(${jsonEncode(stats)})');
  }

  Future<bool> _addScannedCard(Map<String, dynamic> card) async {
    try {
      final raw = await _controller.runJavaScriptReturningResult(
        'addScannedCard(${jsonEncode(card)})',
      );
      final value = raw.toString().replaceAll('"', '').trim();
      return value == 'added' || value.startsWith('added:');
    } catch (e) {
      print('Add scanned card error: $e');
      return false;
    }
  }

  Future<void> _handleSearchCards(String message) async {
    dynamic requestId;
    try {
      final payload = message.substring('searchCards:'.length).trim();
      var query = payload;
      var fromOcr = false;
      var requestedLanguage = 'auto';
      var requestedGame = 'all';

      if (payload.startsWith('{')) {
        final data = jsonDecode(payload);
        if (data is Map) {
          query = (data['query'] as String? ?? '').trim();
          fromOcr = data['ocr'] == true;
          requestId = data['requestId'];
          requestedLanguage = (data['language']?.toString() ?? 'auto')
              .trim()
              .toLowerCase();
          requestedGame = (data['game']?.toString() ?? 'all')
              .trim()
              .toLowerCase();
        }
      }

      if (query.isEmpty) {
        _controller.runJavaScript(
          'handleSearchResults([], ${jsonEncode(query)}, ${jsonEncode(requestId)})',
        );
        return;
      }

      final outcome = await _findCards(
        query: query,
        requestedLanguage: requestedLanguage,
        requestedGame: requestedGame,
        fromOcr: fromOcr,
      );

      _controller.runJavaScript(
        'handleSearchResults(${jsonEncode(outcome.results)}, ${jsonEncode(outcome.usedQuery)}, ${jsonEncode(requestId)})',
      );
    } catch (e) {
      print("Search error: $e");
      _controller.runJavaScript(
        'handleSearchResults([], ${jsonEncode(null)}, ${jsonEncode(requestId)})',
      );
    }
  }

  Future<({List<Map<String, dynamic>> results, String usedQuery})> _findCards({
    required String query,
    required String requestedLanguage,
    required String requestedGame,
    required bool fromOcr,
    String setCode = '',
    String collectorNumber = '',
    bool fast = false,
  }) async {
    final language = _resolveSearchLanguage(query, requestedLanguage);
    final variants = SearchQueryExpander.expand(
      query,
      maxVariants: fast ? 2 : 6,
    );

    // Simplified Chinese cards are missing from TCGdex for most mainland
    // sets (and TCGdex uses Traditional characters for the ones it has), so
    // consult the Simplified Chinese index first whenever the OCR/search text
    // contains Han characters. If it has no match/offline, the regular
    // TCGdex/Scryfall flow below still runs.
    if (requestedGame != 'mtg' &&
        RegExp(r'[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff]').hasMatch(query)) {
      final chinese = await _chineseCardService.search(
        query,
        setCode: setCode,
        collectorNumber: collectorNumber,
      );
      if (chinese.isNotEmpty) {
        return (results: chinese, usedQuery: query);
      }
    }

    // Korean cards are missing from TCGdex for current sets (SV6a, ...), so
    // consult the Korean catalogue by printed set code + collector number
    // whenever the OCR text contains Hangul.
    if (requestedGame != 'mtg' &&
        RegExp(r'[\uac00-\ud7a3\u1100-\u11ff\u3130-\u318f]').hasMatch(query)) {
      final korean = await _koreanCardService.search(
        query,
        setCode: setCode,
        collectorNumber: collectorNumber,
      );
      if (korean.isNotEmpty) {
        return (results: korean, usedQuery: query);
      }
      // The Korean database can lag behind a new set. Japanese TCGdex shares
      // the printed set code + collector number (e.g. SV6a 026/064), so use it
      // as a fallback instead of returning unrelated older Korean printings.
      final fallbackNumber = collectorNumber.trim().isNotEmpty
          ? collectorNumber.trim()
          : _queryNumber(query);
      if (setCode.trim().isNotEmpty && fallbackNumber.isNotEmpty) {
        final japanese = await _cardService.searchPokemon(
          '',
          language: 'ja',
          setCode: setCode,
          collectorNumber: fallbackNumber,
          printedTotal: _queryTotal(query),
        );
        if (japanese.isNotEmpty) {
          return (results: japanese, usedQuery: query);
        }
      }
    }

    var usedQuery = query;
    var results = <Map<String, dynamic>>[];
    var bestScore = -1.0;
    final queryName = _queryName(query);
    final queryNumber = _queryNumber(query);
    final queryTotal = _queryTotal(query);

    // English cards are searched in TCGdex and Scryfall in parallel. For
    // Japanese/Chinese text, MTG is skipped and the other CJK language is
    // used as a fallback in case the script detector picked the wrong one.
    final cjkLanguages = switch (language) {
      'ja' => const <String>['ja', 'zh-cn'],
      'ko' => const <String>['ko'],
      _ => const <String>['zh-cn', 'ja'],
    };

    for (final variant in variants) {
      final found = <Map<String, dynamic>>[];
      if (language == 'en') {
        // Query TCGdex and Scryfall in parallel so a scan does not wait for
        // two network round trips one after another.
        final searches = <Future<List<Map<String, dynamic>>>>[];
        if (requestedGame != 'mtg') {
          searches.add(
            _cardService.searchPokemon(
              variant,
              setCode: setCode,
              collectorNumber: collectorNumber,
              printedTotal: queryTotal,
            ),
          );
        }
        if (requestedGame != 'pokemon') {
          searches.add(
            _cardService.searchMtg(
              variant,
              setCode: setCode,
              collectorNumber: collectorNumber,
            ),
          );
        }
        final lists = await Future.wait(searches);
        for (final list in lists) {
          found.addAll(list);
        }
        // Scryfall rate limit / network failure: trying more query variants
        // would only add more retries and make the scan spin for ~15 seconds.
        if (_cardService.mtgRateLimited && found.isEmpty) break;
      } else if (requestedGame == 'mtg') {
        continue;
      } else {
        for (final searchLanguage in cjkLanguages) {
          found.addAll(
            await _cardService.searchPokemon(
              variant,
              language: searchLanguage,
              setCode: setCode,
              collectorNumber: collectorNumber,
              printedTotal: queryTotal,
            ),
          );
          if (found.isNotEmpty) break;
        }
      }

      if (found.isEmpty) continue;

      if (queryName.isEmpty) {
        if (results.isEmpty) {
          results = found;
          usedQuery = variant;
        }
        break;
      }

      double scoreOf(Map<String, dynamic> card) {
        var score = _cardNameScore(queryName, (card['name'] ?? '').toString());
        if (queryNumber.isNotEmpty &&
            _numberKey((card['number'] ?? '').toString()) == queryNumber) {
          score += 2;
        }
        return score;
      }

      final ranked = List<Map<String, dynamic>>.from(found);
      ranked.sort((a, b) {
        final byScore = scoreOf(b).compareTo(scoreOf(a));
        if (byScore != 0) return byScore;
        // Same name and no matching number: the newest printing is the most
        // likely card in hand.
        final byRelease = (b['setRelease'] ?? '').toString().compareTo(
          (a['setRelease'] ?? '').toString(),
        );
        if (byRelease != 0) return byRelease;
        return (a['id'] ?? '').toString().compareTo((b['id'] ?? '').toString());
      });
      final score = scoreOf(ranked.first);
      if (score > bestScore) {
        bestScore = score;
        results = ranked;
        usedQuery = variant;
      }
      if (bestScore >= 0.9) break;
    }

    if (results.isEmpty && setCode.isNotEmpty) {
      // A misread or unknown printed set code must not hide the card.
      return _findCards(
        query: query,
        requestedLanguage: requestedLanguage,
        requestedGame: requestedGame,
        fromOcr: fromOcr,
        collectorNumber: collectorNumber,
      );
    }

    return (results: results, usedQuery: usedQuery);
  }

  String _queryName(String query) {
    var name = query
        .replaceAll(
          RegExp(r'\s*#?[A-Za-z]{0,4}\d{1,4}(?:\s*/\s*[A-Za-z0-9-]+)?\s*$'),
          '',
        )
        .trim();
    if (name.isEmpty) {
      name = query
          .replaceAll(
            RegExp(r'^\s*#?[A-Za-z]{0,4}\d{1,4}(?:\s*/\s*[A-Za-z0-9-]+)?\s*'),
            '',
          )
          .trim();
    }
    return name;
  }

  String _queryNumber(String query) {
    final trailing = RegExp(
      r'([A-Za-z]{0,4}\d{1,4})(?:\s*/\s*[A-Za-z0-9-]+)?\s*$',
    ).firstMatch(query);
    if (trailing != null) return _numberKey(trailing.group(1)!);
    final leading = RegExp(
      r'^\s*#?([A-Za-z]{0,4}\d{1,4})(?:\s*/\s*[A-Za-z0-9-]+)?\s+',
    ).firstMatch(query);
    return leading == null ? '' : _numberKey(leading.group(1)!);
  }

  /// Printed denominator of the collector number, e.g. 203 from "129/203".
  int? _queryTotal(String query) {
    final matches = RegExp(r'/\s*([0-9OoIl]{1,4})').allMatches(query).toList();
    if (matches.isEmpty) return null;
    final raw = matches.last
        .group(1)!
        .replaceAll('O', '0')
        .replaceAll('o', '0');
    final value = int.tryParse(raw);
    if (value == null || value < 10 || value > 999) return null;
    return value;
  }

  bool _cardMatchesPrintedTotal(Map<String, dynamic> card, int? total) {
    if (total == null) return false;
    final official = int.tryParse((card['setOfficialCount'] ?? '').toString());
    final all = int.tryParse((card['setTotalCount'] ?? '').toString());
    return official == total || all == total;
  }

  String _numberKey(String value) => cardNumberKey(value);

  double _cardNameScore(String queryName, String candidateName) {
    return cardNameScore(queryName, candidateName);
  }

  String _detectLanguage(String query) {
    if (RegExp(r'[\u3040-\u30ff]').hasMatch(query)) return 'ja';
    if (RegExp(r'[\uac00-\ud7a3\u1100-\u11ff\u3130-\u318f]').hasMatch(query)) {
      return 'ko';
    }
    if (RegExp(r'[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff]').hasMatch(query)) {
      return 'zh-cn';
    }
    return 'en';
  }

  /// Trusts the script actually found in the OCR text. Han-only text can be
  /// either Chinese or Japanese, so an explicit Japanese request is kept.
  String _resolveSearchLanguage(String query, String requested) {
    final detected = _detectLanguage(query);
    if (detected == 'en') return 'en';
    if (detected == 'ja') return 'ja';
    if (detected == 'ko') return 'ko';
    if (requested == 'ja') return 'ja';
    return 'zh-cn';
  }

  Future<void> _handleCardDetails(String message) async {
    try {
      final payload = message.substring('cardDetails:'.length).trim();
      var game = '';
      var id = '';
      var language = 'en';

      if (payload.startsWith('{')) {
        final data = jsonDecode(payload);
        if (data is Map) {
          game = (data['game'] as String? ?? '').trim();
          id = (data['id'] as String? ?? '').trim();
          language = (data['language'] as String? ?? 'en').trim();
        }
      } else {
        // Backward-compatible "game:id" form.
        final parts = payload.split(':');
        game = parts.length > 1 ? parts[1] : '';
        id = parts.length > 2 ? parts.sublist(2).join(':') : '';
      }

      Map<String, dynamic>? details;
      if (game == 'pokemon') {
        details = await _cardService.getPokemonDetails(id, language: language);
      }

      if (details != null) {
        _controller.runJavaScript('handleCardDetails(${jsonEncode(details)})');
      } else {
        _controller.runJavaScript('handleCardDetailsError(${jsonEncode(id)})');
      }
    } catch (e) {
      print("Card detail error: $e");
    }
  }

  Future<void> _handleCardRules(String message) async {
    var id = '';
    var game = '';
    var language = 'en';
    try {
      final payload = message.substring('cardRules:'.length).trim();
      final data = jsonDecode(payload);
      if (data is Map) {
        id = (data['id'] as String? ?? '').trim();
        game = (data['game'] as String? ?? '').trim().toLowerCase();
        language = (data['language'] as String? ?? 'en').trim();
      }
      if (id.isEmpty) return;
      Map<String, dynamic>? rules;
      if (game == 'mtg') {
        rules = await _cardService.getMtgRules(id);
      } else {
        rules = await _cardService.getPokemonRules(id, language: language);
      }
      if (rules != null) {
        _controller.runJavaScript('handleCardRules(${jsonEncode(rules)})');
      } else {
        _controller.runJavaScript('handleCardRulesError(${jsonEncode(id)})');
      }
    } catch (e) {
      print('Card rules error: $e');
      if (id.isNotEmpty) {
        _controller.runJavaScript('handleCardRulesError(${jsonEncode(id)})');
      }
    }
  }

  /// Batch metadata for the MTG deck builder: returns Scryfall mana values,
  /// legalities and oracle ids for the provided card ids.
  Future<void> _handleMtgDeckInfo(String message) async {
    var requestId = '';
    try {
      final payload = jsonDecode(message.substring('mtgDeckInfo:'.length));
      if (payload is! Map) return;
      requestId = (payload['requestId'] ?? '').toString();
      final rawIds = payload['ids'];
      final ids = rawIds is List
          ? rawIds
                .map((item) => item?.toString().trim() ?? '')
                .where((item) => item.isNotEmpty)
                .toList()
          : const <String>[];
      final info = ids.isEmpty
          ? <String, Map<String, dynamic>>{}
          : await _cardService.getMtgCollectionInfo(ids);
      _controller.runJavaScript(
        'handleMtgDeckInfo(${jsonEncode(requestId)}, ${jsonEncode(info)})',
      );
    } catch (e) {
      debugPrint('MTG deck info error: $e');
      if (requestId.isNotEmpty) {
        _controller.runJavaScript(
          'handleMtgDeckInfo(${jsonEncode(requestId)}, {})',
        );
      }
    }
  }

  /// Batch metadata for the Pokémon deck builder: returns TCGdex rules,
  /// types, attacks, trainer subtype and price for scanned Pokémon cards.
  Future<void> _handlePokemonDeckInfo(String message) async {
    var requestId = '';
    try {
      final payload = jsonDecode(message.substring('pokemonDeckInfo:'.length));
      if (payload is! Map) return;
      requestId = (payload['requestId'] ?? '').toString();
      final rawItems = payload['items'];
      final items = rawItems is List
          ? rawItems
                .whereType<Map>()
                .map(
                  (item) => <String, String>{
                    'key': (item['key'] ?? '').toString(),
                    'id': (item['id'] ?? '').toString(),
                    'language': (item['language'] ?? 'en').toString(),
                  },
                )
                .where(
                  (item) => item['key']!.isNotEmpty && item['id']!.isNotEmpty,
                )
                .toList()
          : const <Map<String, String>>[];
      final info = items.isEmpty
          ? <String, Map<String, dynamic>>{}
          : await _cardService.getPokemonCollectionInfo(items);
      _controller.runJavaScript(
        'handlePokemonDeckInfo(${jsonEncode(requestId)}, ${jsonEncode(info)})',
      );
    } catch (e) {
      debugPrint('Pokemon deck info error: $e');
      if (requestId.isNotEmpty) {
        _controller.runJavaScript(
          'handlePokemonDeckInfo(${jsonEncode(requestId)}, {})',
        );
      }
    }
  }

  Future<void> _handleTranslateText(String message) async {
    dynamic requestId = '';
    try {
      final payload = message.substring('translateText:'.length).trim();
      final data = jsonDecode(payload);
      if (data is! Map) return;
      requestId = data['requestId'] ?? '';
      final rawTexts = data['texts'];
      final texts = rawTexts is List
          ? rawTexts.map((e) => e?.toString() ?? '').toList()
          : <String>[];
      final source = (data['source'] ?? 'en').toString().trim();
      final target = (data['target'] ?? 'sk').toString().trim();
      if (texts.isEmpty) {
        _controller.runJavaScript(
          'handleTextTranslation(${jsonEncode(requestId)}, [], "empty")',
        );
        return;
      }
      final translated = <String>[];
      for (final text in texts) {
        if (text.trim().isEmpty) {
          translated.add('');
          continue;
        }
        final uri = Uri.parse(
          'https://translate.googleapis.com/translate_a/single'
          '?client=gtx&sl=${Uri.encodeComponent(source)}'
          '&tl=${Uri.encodeComponent(target)}&dt=t'
          '&q=${Uri.encodeComponent(text)}',
        );
        final response = await http
            .get(uri, headers: const {'User-Agent': 'Mozilla/5.0'})
            .timeout(const Duration(seconds: 15));
        if (response.statusCode != 200) {
          _controller.runJavaScript(
            'handleTextTranslation(${jsonEncode(requestId)}, [], "http")',
          );
          return;
        }
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is! List || decoded.isEmpty || decoded[0] is! List) {
          _controller.runJavaScript(
            'handleTextTranslation(${jsonEncode(requestId)}, [], "format")',
          );
          return;
        }
        final buffer = StringBuffer();
        for (final part in decoded[0] as List) {
          if (part is List && part.isNotEmpty && part[0] != null) {
            buffer.write(part[0].toString());
          }
        }
        translated.add(buffer.toString().trim());
      }
      _controller.runJavaScript(
        'handleTextTranslation(${jsonEncode(requestId)}, '
        '${jsonEncode(translated)}, "")',
      );
    } catch (e) {
      print('Translation error: $e');
      try {
        _controller.runJavaScript(
          'handleTextTranslation(${jsonEncode(requestId)}, [], "error")',
        );
      } catch (_) {}
    }
  }

  Future<void> _handleReloadCardImage(String message) async {
    String cardId = '';
    try {
      final payload = message.substring('reloadCardImage:'.length).trim();
      final data = jsonDecode(payload);
      if (data is! Map) return;

      cardId = (data['id'] as String? ?? '').trim();
      if (cardId.isEmpty) return;

      final game = (data['game'] as String? ?? 'pokemon').trim().toLowerCase();
      final language = (data['language'] as String? ?? 'en').trim();
      String? imageUri;

      if (game == 'mtg') {
        imageUri = await _cardService.getMtgImage(cardId);
      } else {
        final details = await _cardService.getPokemonDetails(
          cardId,
          language: language,
        );
        imageUri = details?['imageUri'] as String?;
      }

      if (imageUri != null && imageUri.isNotEmpty) {
        _controller.runJavaScript(
          'handleCardImageReload(${jsonEncode(cardId)}, ${jsonEncode(imageUri)})',
        );
      } else {
        _controller.runJavaScript(
          'handleCardImageReloadError(${jsonEncode(cardId)})',
        );
      }
    } catch (e) {
      print('Card image reload error: $e');
      if (cardId.isNotEmpty) {
        _controller.runJavaScript(
          'handleCardImageReloadError(${jsonEncode(cardId)})',
        );
      }
    }
  }

  Future<void> _handleCaptureCardPhoto(String message) async {
    String cardId = '';
    try {
      final payload = message.substring('captureCardPhoto:'.length).trim();
      final data = jsonDecode(payload);
      if (data is! Map) return;

      cardId = (data['id'] as String? ?? '').trim();
      if (cardId.isEmpty) return;

      final CameraResult? cameraResult = await Navigator.push<CameraResult>(
        context,
        MaterialPageRoute(
          builder: (context) => CameraScreen(
            captureOnly: true,
            theme: _appTheme,
            gameEffects: _gameEffects,
            scanTarget: _scanTargetName,
          ),
        ),
      );

      if (cameraResult == null) {
        _controller.runJavaScript(
          'handleCustomCardImageCancelled(${jsonEncode(cardId)})',
        );
        return;
      }
      final imagePath = cameraResult.path;

      _controller.runJavaScript(
        'handleCustomCardImageProcessing(${jsonEncode(cardId)})',
      );
      final bytes = await _customCardImageService.prepareBytesFromFile(
        imagePath,
        cropHint: cameraResult.cropHint,
      );
      try {
        await File(imagePath).delete();
      } catch (_) {
        // The camera cache is cleaned up by the OS if this fails.
      }

      if (bytes == null || bytes.isEmpty) {
        _controller.runJavaScript(
          'handleCustomCardImageError(${jsonEncode(cardId)})',
        );
        return;
      }

      // Own photos go into the local card photo store (served through the
      // same loopback server as cached card artwork and included in backups).
      // If the store is unavailable, keep the old inline data URI fallback.
      String? photoRef;
      try {
        final photoId = CardImageCacheService.customPhotoIdForCard(
          cardId,
          game: (data['game'] ?? 'pokemon').toString(),
          language: (data['language'] ?? 'en').toString(),
        );
        photoRef = await _imageCache.saveCustomPhoto(photoId, bytes);
      } catch (_) {}
      final imageValue =
          photoRef ?? 'data:image/jpeg;base64,${base64Encode(bytes)}';

      _controller.runJavaScript(
        'handleCustomCardImage(${jsonEncode(cardId)}, ${jsonEncode(imageValue)})',
      );
    } catch (e) {
      print('Custom card photo error: $e');
      if (cardId.isNotEmpty) {
        _controller.runJavaScript(
          'handleCustomCardImageError(${jsonEncode(cardId)})',
        );
      }
    }
  }

  Future<void> _handleOnboardingProfile(String message) async {
    try {
      final payload = message.substring('onboardingProfile:'.length).trim();
      final data = jsonDecode(payload);
      if (data is! Map) return;
      final nickname = (data['nickname'] ?? '').toString().trim();
      final countryCode = (data['countryCode'] ?? '').toString().trim();
      final discoverable = data['discoverable'] == true;
      if (nickname.length < 2) {
        _controller.runJavaScript(
          'handleOnboardingProfileError(${jsonEncode('Prezývka musí mať aspoň 2 znaky.')})',
        );
        return;
      }
      final profile = await _sharedBinderService.ensureProfile(
        nickname: nickname,
        countryCode: countryCode,
        discoverable: discoverable,
      );
      if (!mounted) return;
      _controller.runJavaScript(
        'handleOnboardingProfile(${jsonEncode(profile.toJson())})',
      );
    } catch (e) {
      if (!mounted) return;
      _controller.runJavaScript(
        'handleOnboardingProfileError(${jsonEncode(e.toString().replaceFirst('Exception: ', ''))})',
      );
    }
  }

  Future<void> _sendGradingConfig() async {
    final configured = await _gradingTokens.isConfigured();
    if (!mounted) return;
    _controller.runJavaScript(
      'handleGradingConfig(${jsonEncode({'configured': configured})})',
    );
  }

  AppThemePalette get _currentPalette => AppThemePalette.forName(_appTheme);

  Future<void> _sendSecurityState() async {
    if (!mounted) return;
    try {
      await _controller.runJavaScript(
        'handleSecurityState(${jsonEncode({
          'hasPin': _security.hasPin,
          'appLockEnabled': _security.appLockEnabled,
          'backupKeyReady': _security.backupKeyReady,
        })})',
      );
    } catch (_) {
      // The page may still be loading; hydrateState sends the state again.
    }
  }

  Future<void> _handleSetupPin(String message) async {
    var enableAppLock = false;
    try {
      final payload = jsonDecode(message.substring('setupPin:'.length));
      if (payload is Map) {
        enableAppLock = payload['enableAppLock'] == true;
      }
    } catch (_) {}

    if (_security.hasPin) {
      if (enableAppLock && !_security.appLockEnabled) {
        await _security.setAppLockEnabled(true);
      }
      await _sendSecurityState();
      if (!mounted) return;
      await _controller.runJavaScript(
        'handlePinSetupResult(${jsonEncode({
          'success': true,
          'hasPin': true,
          'appLockEnabled': _security.appLockEnabled,
        })})',
      );
      return;
    }

    if (!mounted) return;
    final pin = await showCreatePinDialog(
      context,
      title: 'Nastav PIN',
      subtitle:
          'PIN chráni zálohy a pri obnove na novom zariadení ho budeš potrebovať. Zapamätaj si ho – nedá sa obnoviť.',
      palette: _currentPalette,
    );
    if (!mounted) return;
    if (pin == null) {
      await _controller.runJavaScript(
        'handlePinSetupResult(${jsonEncode({
          'success': false,
          'cancelled': true,
          'hasPin': _security.hasPin,
          'appLockEnabled': _security.appLockEnabled,
        })})',
      );
      return;
    }

    try {
      await _security.createPin(pin, enableAppLock: enableAppLock);
      if (!mounted) return;
      await _sendSecurityState();
      if (!mounted) return;
      await _controller.runJavaScript(
        'handlePinSetupResult(${jsonEncode({
          'success': true,
          'hasPin': true,
          'appLockEnabled': _security.appLockEnabled,
        })})',
      );
    } catch (e) {
      if (!mounted) return;
      await _controller.runJavaScript(
        'handlePinSetupResult(${jsonEncode({
          'success': false,
          'hasPin': _security.hasPin,
          'appLockEnabled': _security.appLockEnabled,
          'message': e.toString().replaceFirst('FormatException: ', ''),
        })})',
      );
    }
  }

  Future<void> _handleSetAppLock(String message) async {
    var enabled = false;
    try {
      final payload = jsonDecode(message.substring('setAppLock:'.length));
      if (payload is Map) enabled = payload['enabled'] == true;
    } catch (_) {}
    try {
      if (enabled) {
        if (!_security.hasPin) {
          await _handleSetupPin(
            'setupPin:${jsonEncode({'enableAppLock': true})}',
          );
          return;
        }
        await _security.setAppLockEnabled(true);
        await _sendSecurityState();
        if (!mounted) return;
        await _controller.runJavaScript(
          'handleAppLockResult(${jsonEncode({'success': true, 'enabled': true})})',
        );
        return;
      }

      if (!_security.hasPin) {
        await _security.setAppLockEnabled(false);
        await _sendSecurityState();
        if (!mounted) return;
        await _controller.runJavaScript(
          'handleAppLockResult(${jsonEncode({'success': true, 'enabled': false})})',
        );
        return;
      }

      if (!mounted) return;
      final verified = await showVerifyPinDialog(
        context,
        title: 'Vypnúť ochranu aplikácie',
        subtitle: 'Na vypnutie ochrany zadaj svoj PIN.',
        palette: _currentPalette,
        verify: _security.verifyPin,
      );
      if (!mounted) return;
      if (!verified) {
        await _controller.runJavaScript(
          'handleAppLockResult(${jsonEncode({
            'success': false,
            'cancelled': true,
            'enabled': _security.appLockEnabled,
          })})',
        );
        return;
      }
      await _security.setAppLockEnabled(false);
      await _sendSecurityState();
      if (!mounted) return;
      await _controller.runJavaScript(
        'handleAppLockResult(${jsonEncode({'success': true, 'enabled': false})})',
      );
    } catch (e) {
      if (!mounted) return;
      await _controller.runJavaScript(
        'handleAppLockResult(${jsonEncode({
          'success': false,
          'enabled': _security.appLockEnabled,
          'message': e.toString(),
        })})',
      );
    }
  }

  Future<void> _handleChangePin() async {
    if (!_security.hasPin || !mounted) return;
    final verified = await showVerifyPinDialog(
      context,
      title: 'Zmeniť PIN',
      subtitle: 'Najprv zadaj svoj súčasný PIN.',
      palette: _currentPalette,
      verify: _security.verifyPin,
    );
    if (!mounted) return;
    if (!verified) {
      await _controller.runJavaScript(
        'handleChangePinResult(${jsonEncode({'success': false, 'cancelled': true})})',
      );
      return;
    }
    final newPin = await showCreatePinDialog(
      context,
      title: 'Nový PIN',
      subtitle:
          'Nový PIN bude chrániť nové zálohy. Zálohy vytvorené pred zmenou PINu si vyžiadajú starý PIN, ak ich chceš obnoviť.',
      palette: _currentPalette,
    );
    if (!mounted) return;
    if (newPin == null) {
      await _controller.runJavaScript(
        'handleChangePinResult(${jsonEncode({'success': false, 'cancelled': true})})',
      );
      return;
    }
    try {
      await _security.replaceVerifiedPin(newPin);
      await _sendSecurityState();
      if (!mounted) return;
      await _controller.runJavaScript(
        'handleChangePinResult(${jsonEncode({'success': true})})',
      );
    } catch (e) {
      if (!mounted) return;
      await _controller.runJavaScript(
        'handleChangePinResult(${jsonEncode({
          'success': false,
          'message': e.toString().replaceFirst('FormatException: ', ''),
        })})',
      );
    }
  }

  Future<void> _handleSaveGradingToken(String message) async {
    try {
      final payload = message.substring('saveGradingToken:'.length).trim();
      final data = jsonDecode(payload);
      final token = data is Map ? (data['token'] ?? '').toString().trim() : '';
      if (token.length < 20) {
        _controller.runJavaScript(
          'handleGradingTokenSaved(false, ${jsonEncode('Token je príliš krátky. Skopíruj celý token z Ximilar App.')})',
        );
        return;
      }
      await _gradingTokens.saveToken(token);
      await _sendGradingConfig();
      _controller.runJavaScript(
        'handleGradingTokenSaved(true, ${jsonEncode('Ximilar token bol uložený.')})',
      );
    } catch (e) {
      _controller.runJavaScript(
        'handleGradingTokenSaved(false, ${jsonEncode('Token sa nepodarilo uložiť: $e')})',
      );
    }
  }

  Future<void> _handleClearGradingToken() async {
    await _gradingTokens.clearToken();
    await _sendGradingConfig();
    _controller.runJavaScript(
      'handleGradingTokenSaved(true, ${jsonEncode('Ximilar token bol odstránený.')})',
    );
  }

  Future<void> _handleStartCardGrading(String message) async {
    if (_gradingFlowOpen) return;
    String cardId = '';
    String cardName = 'Karta';
    String game = 'pokemon';
    try {
      final payload = message.substring('startCardGrading:'.length).trim();
      final data = jsonDecode(payload);
      if (data is! Map) return;
      cardId = (data['id'] ?? '').toString().trim();
      cardName = (data['name'] ?? 'Karta').toString();
      game = (data['game'] ?? 'pokemon').toString();
      if (cardId.isEmpty) return;

      _gradingFlowOpen = true;
      final outcome = await Navigator.push<CardGradingOutcome>(
        context,
        MaterialPageRoute(
          builder: (context) => CardGradingScreen(
            cardId: cardId,
            cardName: cardName,
            game: game,
            theme: _appTheme,
            gameEffects: _gameEffects,
            scanTarget: _scanTargetName,
          ),
        ),
      );
      if (!mounted) return;
      if (outcome == null || outcome.cancelled) {
        _controller.runJavaScript(
          'handleGradingCancelled(${jsonEncode(cardId)})',
        );
        return;
      }
      if (outcome.result != null) {
        if (outcome.requestId != null) {
          await _gradingService.clearPending(outcome.requestId!);
        }
        _controller.runJavaScript(
          'handleGradingResult(${jsonEncode(cardId)}, ${jsonEncode(outcome.result!.toJson())}, true)',
        );
        return;
      }
      if (outcome.requestId != null) {
        _controller.runJavaScript(
          'handleGradingStarted(${jsonEncode(cardId)})',
        );
        unawaited(_pollGrading(outcome.requestId!, cardId));
      }
    } catch (e) {
      if (!mounted) return;
      _controller.runJavaScript(
        'handleGradingError(${jsonEncode(cardId)}, ${jsonEncode('Hodnotenie zlyhalo: $e')})',
      );
    } finally {
      _gradingFlowOpen = false;
    }
  }

  Future<void> _pollGrading(String requestId, String cardId) async {
    if (!_gradingPolls.add(requestId)) return;
    final started = DateTime.now();
    try {
      while (mounted) {
        final result = await _gradingService.poll(requestId);
        if (!mounted) return;
        if (result != null) {
          _controller.runJavaScript(
            'handleGradingResult(${jsonEncode(cardId)}, ${jsonEncode(result.toJson())}, false)',
          );
          return;
        }
        if (DateTime.now().difference(started) > const Duration(minutes: 10)) {
          throw const GradingException(
            'Hodnotenie trvá príliš dlho. Skús to neskôr.',
          );
        }
        await Future<void>.delayed(const Duration(seconds: 3));
      }
    } catch (e) {
      if (!mounted) return;
      _controller.runJavaScript(
        'handleGradingError(${jsonEncode(cardId)}, ${jsonEncode(e.toString())})',
      );
    } finally {
      _gradingPolls.remove(requestId);
    }
  }

  Future<void> _resumePendingGrading() async {
    try {
      final pending = await _gradingService.loadPending();
      for (final item in pending) {
        if (!mounted) return;
        _controller.runJavaScript(
          'handleGradingStarted(${jsonEncode(item.cardId)})',
        );
        unawaited(_pollGrading(item.requestId, item.cardId));
      }
    } catch (_) {}
  }

  Future<void> _openSharedScreen({int initialTab = 0}) async {
    if (_sharedScreenOpen || !mounted) return;
    _sharedScreenOpen = true;
    try {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => SharedBindersScreen(
            service: _sharedBinderService,
            theme: _appTheme,
            initialTab: initialTab,
            onAccountDeleted: () {
              _controller.runJavaScript('handleAccountDeleted()');
            },
          ),
        ),
      );
    } finally {
      _sharedScreenOpen = false;
      unawaited(_pollNotifications(notify: false));
      if (mounted) {
        _controller.runJavaScript("updateNav('nav-binder')");
        unawaited(_refreshSharedBinderSummaries());
      }
    }
  }

  Future<void> _openNotificationsScreen() async {
    if (!mounted) return;
    String? action;
    try {
      action = await Navigator.push<String>(
        context,
        MaterialPageRoute(
          builder: (context) => NotificationsScreen(
            service: _sharedBinderService,
            theme: _appTheme,
            onChanged: () => unawaited(_pollNotifications(notify: false)),
            onImportTransfer: _importTransferredBinder,
          ),
        ),
      );
    } finally {
      if (mounted) {
        _controller.runJavaScript("updateNav('nav-binder')");
        unawaited(_pollNotifications(notify: false));
      }
    }
    if (!mounted || action == null) return;
    // Tapping a friend notification in the inbox jumps straight to the screen
    // where it can be confirmed (friend request) or where the friends are.
    if (action == 'friend_requests') {
      await _openSharedScreen(initialTab: SharedBindersScreen.tabPlayers);
    } else if (action == 'friends') {
      await _openSharedScreen(initialTab: SharedBindersScreen.tabFriends);
    }
  }

  Future<void> _handleShareBinder(String message) async {
    try {
      final payload = message.substring('shareBinder:'.length).trim();
      final decoded = jsonDecode(payload);
      if (decoded is! Map) return;
      final data = Map<String, dynamic>.from(decoded);
      final localId = (data['localId'] ?? '').toString().trim();
      final sharedId = (data['sharedId'] ?? '').toString().trim();
      final token = (data['token'] ?? '').toString().trim();
      final name = (data['name'] ?? 'Balík').toString().trim();
      final snapshot = data['snapshot'] is Map
          ? Map<String, dynamic>.from(data['snapshot'] as Map)
          : <String, dynamic>{};
      final cardCount = int.tryParse(data['cardCount']?.toString() ?? '') ?? 0;
      final totalValue =
          double.tryParse(data['totalValue']?.toString() ?? '') ?? 0.0;

      final summary = await _sharedBinderService.shareBinder(
        sharedId: sharedId.isEmpty ? null : sharedId,
        name: name.isEmpty ? 'Balík' : name,
        snapshot: snapshot,
        cardCount: cardCount,
        totalValue: totalValue,
        existingToken: token.isEmpty ? null : token,
      );

      if (!mounted) return;
      _controller.runJavaScript(
        'handleShareBinderResult(${jsonEncode({'localId': localId, 'id': summary.id, 'token': summary.shareToken})})',
      );
      _controller.runJavaScript('closeBinderActions()');

      final stopped = await showShareBinderSheet(
        context,
        summary: summary,
        service: _sharedBinderService,
        theme: _appTheme,
      );
      if (stopped == true && mounted) {
        _controller.runJavaScript(
          'handleSharedStopped(${jsonEncode(summary.id)})',
        );
      }
    } catch (e) {
      final message = e.toString().replaceFirst('Exception: ', '');
      if (mounted) {
        _controller.runJavaScript('handleSharedError(${jsonEncode(message)})');
      }
    }
  }

  Future<void> _handleSendBinder(String message) async {
    try {
      final payload = jsonDecode(message.substring('sendBinder:'.length));
      if (payload is! Map) return;
      final name = (payload['name'] ?? 'Balík').toString();
      final snapshot = payload['snapshot'] is Map
          ? Map<String, dynamic>.from(payload['snapshot'] as Map)
          : <String, dynamic>{};
      final cardCount =
          int.tryParse(payload['cardCount']?.toString() ?? '') ?? 0;
      final totalValue =
          double.tryParse(payload['totalValue']?.toString() ?? '') ?? 0.0;
      if (!mounted) return;
      await showSendBinderSheet(
        context,
        name: name,
        snapshot: snapshot,
        cardCount: cardCount,
        totalValue: totalValue,
        service: _sharedBinderService,
        theme: _appTheme,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  Future<void> _handleOpenReceiveBinder(String message) async {
    var token = '';
    try {
      final payload = message.substring('openReceiveBinder:'.length).trim();
      if (payload.isNotEmpty) {
        final decoded = jsonDecode(payload);
        if (decoded is Map) token = (decoded['token'] ?? '').toString();
      }
    } catch (_) {}
    await _openReceiveBinderScreen(token: token);
  }

  Future<void> _openReceiveBinderScreen({String token = ''}) async {
    if (!mounted) return;
    try {
      final result = await Navigator.push<BinderTransferPreview>(
        context,
        MaterialPageRoute(
          builder: (context) => ReceiveBinderScreen(
            service: _sharedBinderService,
            theme: _appTheme,
            token: token,
            onImported: _importTransferredBinder,
          ),
        ),
      );
      if (result != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Balík ${result.name} pridaný medzi tvoje balíky.'),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  Future<void> _importTransferredBinder(BinderTransferPreview preview) async {
    try {
      await _controller.runJavaScript(
        'receiveTransferredBinder(${jsonEncode({'name': preview.name, 'snapshot': preview.snapshot})})',
      );
    } catch (e) {
      debugPrint('Receive binder import error: $e');
    }
  }

  Future<void> _handleSharedSync(String message) async {
    try {
      final payload = message.substring('sharedSync:'.length).trim();
      final decoded = jsonDecode(payload);
      if (decoded is! Map) return;
      final binders = decoded['binders'];
      if (binders is! List) return;

      for (final raw in binders) {
        if (raw is! Map) continue;
        final item = Map<String, dynamic>.from(raw);
        final id = (item['id'] ?? '').toString().trim();
        if (id.isEmpty) continue;
        final snapshot = item['snapshot'] is Map
            ? Map<String, dynamic>.from(item['snapshot'] as Map)
            : <String, dynamic>{};
        await _sharedBinderService.syncSharedBinder(
          sharedId: id,
          name: (item['name'] ?? 'Balík').toString(),
          snapshot: snapshot,
          cardCount: int.tryParse(item['cardCount']?.toString() ?? '') ?? 0,
          totalValue:
              double.tryParse(item['totalValue']?.toString() ?? '') ?? 0.0,
        );
      }
    } catch (_) {
      // A shared snapshot sync is best-effort; the next state change retries.
    }
  }

  Future<void> _handleStopShared(String message) async {
    try {
      final payload = message.substring('stopShared:'.length).trim();
      final decoded = jsonDecode(payload);
      if (decoded is! Map) return;
      final id = (decoded['id'] ?? '').toString().trim();
      if (id.isEmpty) return;
      await _sharedBinderService.stopSharing(id);
    } catch (_) {
      // Deleting a local binder must succeed even when the network is down.
    }
  }

  Future<void> _initDeepLinks() async {
    try {
      final appLinks = AppLinks();
      _linkSubscription = appLinks.uriLinkStream.listen(
        (uri) => unawaited(_handleDeepLink(uri)),
        onError: (_) {},
      );
      final initial = await appLinks.getInitialLink();
      if (initial != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          unawaited(_handleDeepLink(initial));
        });
      }
    } catch (_) {
      // Deep links are optional; QR scanning inside the app still works.
    }
  }

  Future<bool> _confirmDeepLink({
    required String title,
    required String message,
    required String confirmLabel,
  }) async {
    if (!mounted) return false;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Zrušiť'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return result == true;
  }

  Future<void> _handleDeepLink(Uri uri) async {
    if (uri.scheme != 'raritio' || _security.locked) return;
    final key = uri.toString();
    if (key == _lastHandledLink) return;
    _lastHandledLink = key;

    try {
      if (uri.host == 'share') {
        final token = uri.pathSegments.isNotEmpty ? uri.pathSegments.first : '';
        if (token.isEmpty) return;
        // Any installed app can fire a custom-scheme deep link. Ask before
        // adding a shared binder to the user's list.
        final confirmed = await _confirmDeepLink(
          title: 'Otvoriť zdieľaný balík?',
          message:
              'Odkaz chce pridať zdieľaný balík do tvojho zoznamu. Pokračovať?',
          confirmLabel: 'Otvoriť',
        );
        if (!confirmed || !mounted) return;
        final data = await _sharedBinderService.acceptShareToken(token);
        if (!mounted) return;
        unawaited(_refreshSharedBinderSummaries());
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => SharedBinderDetailScreen(
              service: _sharedBinderService,
              summary: data.summary,
              theme: _appTheme,
            ),
          ),
        );
        return;
      }

      if (uri.host == 'receive') {
        final token = uri.pathSegments.isNotEmpty ? uri.pathSegments.first : '';
        if (token.isEmpty) return;
        await _openReceiveBinderScreen(token: token);
        return;
      }

      if (uri.host == 'friend') {
        final code = uri.pathSegments.isNotEmpty ? uri.pathSegments.first : '';
        if (code.isEmpty) return;
        // Deep links can be fired by any other app on the device. Require
        // explicit confirmation before creating a mutual friendship.
        final confirmed = await _confirmDeepLink(
          title: 'Pridať kamoša?',
          message:
              'Odkaz chce pridať kamoša s kódom $code do tvojho zoznamu. '
              'Pokračovať?',
          confirmLabel: 'Pridať',
        );
        if (!confirmed || !mounted) return;
        final friend = await _sharedBinderService.addFriendByCode(code);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Kamoš ${friend.nickname} je pridaný.')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  void _handleFetchPrice(String message) {
    try {
      final data = jsonDecode(message.substring('fetchPrice:'.length));
      if (data is Map) {
        _priceQueue.add(Map<String, dynamic>.from(data));
        _processPriceQueue();
      }
    } catch (e) {
      print("Invalid price request: $e");
    }
  }

  /// Prices are fetched one by one so a large binder does not flood the APIs.
  Future<void> _processPriceQueue() async {
    if (_priceWorkerRunning) return;
    _priceWorkerRunning = true;

    var success = 0;
    var failed = 0;
    final failedCards = <Map<String, dynamic>>[];

    while (_priceQueue.isNotEmpty) {
      final data = _priceQueue.removeAt(0);
      final ok = await _fetchAndSendPrice(data);
      if (ok) {
        success++;
      } else {
        failed++;
        failedCards.add(<String, dynamic>{
          'id': (data['id'] ?? '').toString(),
          'name': (data['name'] ?? '').toString(),
          'set': (data['set'] ?? '').toString(),
          'number': (data['number'] ?? '').toString(),
          'game': (data['game'] ?? 'pokemon').toString(),
          'language': (data['language'] ?? 'en').toString(),
          'variantId': (data['variantId'] ?? '').toString(),
          'finish': (data['finish'] ?? '').toString(),
        });
      }
      // PriceService already throttles TCGdex/Scryfall requests per host.
      // The extra 180 ms sleep only made an 800-card refresh take minutes.
    }

    _priceWorkerRunning = false;

    // A new request may have arrived while the last one was finishing.
    if (_priceQueue.isNotEmpty) {
      _processPriceQueue();
      return;
    }

    if (success + failed > 0) {
      _controller.runJavaScript(
        'onPriceRefreshFinished($success, $failed, ${jsonEncode(failedCards)})',
      );
    }
  }

  Future<bool> _fetchAndSendPrice(Map<String, dynamic> data) async {
    try {
      final cardId = data['id'] as String? ?? '';
      final game = data['game'] as String? ?? '';
      final cardName = data['name'] as String? ?? '';
      final language = data['language'] as String? ?? 'en';
      final set = data['set'] as String? ?? '';
      final setId = data['setId'] as String? ?? '';
      final number = data['number'] as String? ?? '';
      final variantId = data['variantId'] as String? ?? '';
      final finish = data['finish'] as String? ?? '';
      final variantLabel = data['variantLabel'] as String? ?? '';
      final source = data['source'] as String? ?? 'tcgdex';
      final existingUrl = data['priceChartingUrl'] as String? ?? '';

      if (cardId.isEmpty) return false;

      void sendPrice(
        double value, {
        String priceSource = '',
        String priceCurrency = '',
      }) {
        final sourceArgs = priceSource.isEmpty
            ? ''
            : ', ${jsonEncode(priceSource)}, ${jsonEncode(priceCurrency)}';
        _controller.runJavaScript(
          'updatePriceInUI(${jsonEncode(cardId)}, $value, '
          '${jsonEncode(language)}, ${jsonEncode(game)}, '
          '${jsonEncode(variantId)}, ${jsonEncode(finish)}$sourceArgs)',
        );
      }

      final isKorean = language == 'ko' || source == 'ptcg-kr';
      double price = 0.0;
      if (!isKorean && source != 'ptcg-chs') {
        if (game == 'mtg') {
          price = await _priceService.getMtgPrice(
            cardName,
            finish: finish,
            cardId: cardId,
          );
        } else {
          // Always query TCGdex for Pokemon because its Cardmarket pricing is
          // the primary source. PriceCharting remains a last-resort fallback.
          price = await _priceService.getPokemonPrice(
            cardId,
            language: language,
            variantId: variantId.isEmpty ? null : variantId,
            finish: finish.isEmpty ? null : finish,
          );
        }
      }

      if (price > 0) {
        sendPrice(price);
        return true;
      }

      // Korean cards are not indexed by Cardmarket/TCGplayer directly. Their
      // set codes and card numbers usually match the Japanese TCGdex printing,
      // which does have a Cardmarket market price.
      if (isKorean) {
        final localNumber = number.split('/').first.trim();
        if (setId.trim().isNotEmpty && localNumber.isNotEmpty) {
          price = await _priceService.getPokemonPrice(
            '${setId.trim()}-$localNumber',
            language: 'ja',
          );
          if (price > 0) {
            sendPrice(price, priceSource: 'cardmarket', priceCurrency: 'EUR');
            return true;
          }
        }
      }

      // TCGdex sometimes has a card record with an empty pricing object (for
      // example Dragon Majesty's Blaine's Last Stand). TCGCSV mirrors the
      // TCGplayer market prices in USD and fills that gap for English cards.
      if (language == 'en' &&
          (game == 'pokemon' || game.isEmpty) &&
          cardName.trim().isNotEmpty &&
          set.trim().isNotEmpty) {
        final csvPrice = await _tcgCsvPriceService.getPrice(
          game: 'pokemon',
          setName: set,
          cardName: cardName,
          number: number,
          finish: finish,
        );
        final fallbackPrice = (csvPrice?['price'] as num?)?.toDouble() ?? 0;
        if (csvPrice != null && fallbackPrice > 0) {
          sendPrice(
            fallbackPrice,
            priceSource: (csvPrice['source'] ?? 'tcgplayer').toString(),
            priceCurrency: (csvPrice['currency'] ?? 'USD').toString(),
          );
          return true;
        }
      }

      // A missing standard price is exactly where PriceCharting helps most.
      // Japanese/Chinese names are skipped because they are not indexed there.
      if (cardName.isNotEmpty && RegExp(r'[A-Za-z]').hasMatch(cardName)) {
        final fallback = await _priceChartingService.fetchForCard(
          name: cardName,
          set: set,
          number: number,
          game: game,
          language: language,
          existingUrl: existingUrl,
          variant: variantLabel,
        );
        if (fallback != null) {
          _controller.runJavaScript(
            'handlePriceCharting(${jsonEncode(cardId)}, '
            '${jsonEncode(fallback)}, ${jsonEncode(language)}, '
            '${jsonEncode(game)})',
          );
          final hasPrice = (fallback['price'] as num? ?? 0) > 0;
          final hasGrades =
              (fallback['gradePrices'] as List?)?.isNotEmpty ?? false;
          return hasPrice || hasGrades;
        }
      }
      return false;
    } catch (e) {
      print("Error fetching price: $e");
      return false;
    }
  }

  String _safeExportFileName(
    String raw,
    String extension, {
    String fallbackBase = 'raritio-export',
  }) {
    var name = raw.split(RegExp(r'[\\/]')).last.trim();
    name = name.replaceAll(RegExp(r'[<>:"|?*\u0000-\u001F]'), '_');
    if (name.isEmpty) name = '$fallbackBase.$extension';
    if (!name.toLowerCase().endsWith('.$extension')) {
      name = '$name.$extension';
    }
    if (name.length > 110) {
      name = '${name.substring(0, 110 - extension.length - 1)}.$extension';
    }
    return name;
  }

  Future<void> _handleExportBinderCsv(String message) async {
    var ok = false;
    var text = 'CSV sa nepodarilo exportovať.';
    try {
      final decoded = jsonDecode(
        message.substring('exportBinderCsv:'.length).trim(),
      );
      if (decoded is! Map) throw const FormatException('Invalid CSV payload');
      final payload = Map<String, dynamic>.from(decoded);
      final fileName = _safeExportFileName(
        (payload['fileName'] ?? '').toString(),
        'csv',
        fallbackBase: 'raritio-balik',
      );
      final csv = (payload['csv'] ?? '').toString();
      if (csv.isEmpty) throw StateError('Empty CSV export');
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}${Platform.pathSeparator}$fileName');
      await file.writeAsBytes(utf8.encode(csv), flush: true);
      if (!mounted) return;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'text/csv')],
          subject:
              'Raritio – CSV export balíka ${(payload['name'] ?? '').toString()}',
          text: 'CSV export balíka z Raritia.',
        ),
      );
      ok = true;
      text = 'CSV je pripravené na zdieľanie.';
    } catch (e) {
      debugPrint('CSV export error: $e');
    }
    if (mounted) {
      _controller.runJavaScript(
        'binderExportFinished(${jsonEncode(ok)}, ${jsonEncode(text)})',
      );
    }
  }

  Future<void> _handleExportBinderPdf(String message) async {
    var ok = false;
    var text = 'PDF sa nepodarilo exportovať.';
    var lastProgressAt = 0;
    try {
      final decoded = jsonDecode(
        message.substring('exportBinderPdf:'.length).trim(),
      );
      if (decoded is! Map) throw const FormatException('Invalid PDF payload');
      final payload = Map<String, dynamic>.from(decoded);
      final fileName = _safeExportFileName(
        (payload['fileName'] ?? '').toString(),
        'pdf',
        fallbackBase: 'raritio-balik',
      );
      final dir = await getTemporaryDirectory();
      final outputPath = '${dir.path}${Platform.pathSeparator}$fileName';
      final file = await _binderExportService.buildPdf(
        payload,
        outputPath: outputPath,
        onProgress: (done, total, label) {
          if (!mounted) return;
          final now = DateTime.now().millisecondsSinceEpoch;
          if (done < total && now - lastProgressAt < 250) return;
          lastProgressAt = now;
          _controller.runJavaScript(
            'updateBinderExportProgress(${jsonEncode(label)})',
          );
        },
      );
      if (!mounted) return;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'application/pdf')],
          subject:
              'Raritio – PDF export balíka ${(payload['name'] ?? '').toString()}',
          text: 'PDF export balíka z Raritia.',
        ),
      );
      ok = true;
      text = 'PDF je pripravené na zdieľanie.';
    } catch (e) {
      debugPrint('PDF export error: $e');
    }
    if (mounted) {
      _controller.runJavaScript(
        'binderExportFinished(${jsonEncode(ok)}, ${jsonEncode(text)})',
      );
    }
  }

  Future<void> _handleFetchPriceCharting(String message) async {
    String cardId = '';
    String language = 'en';
    String game = 'pokemon';
    try {
      final payload = message.substring('fetchPriceCharting:'.length).trim();
      final data = jsonDecode(payload);
      if (data is! Map) return;

      cardId = (data['id'] as String? ?? '').trim();
      if (cardId.isEmpty) return;
      game = (data['game'] as String? ?? 'pokemon').trim();
      language = (data['language'] as String? ?? 'en').trim();

      final result = await _priceChartingService.fetchForCard(
        name: (data['name'] as String? ?? '').trim(),
        set: (data['set'] as String? ?? '').trim(),
        number: (data['number'] as String? ?? '').trim(),
        game: game,
        language: language,
        existingUrl: (data['priceChartingUrl'] as String? ?? '').trim(),
        variant: (data['variant'] as String? ?? '').trim(),
      );

      if (result == null) {
        _controller.runJavaScript(
          'handlePriceChartingError(${jsonEncode(cardId)}, '
          '${jsonEncode(language)}, ${jsonEncode(game)})',
        );
      } else {
        _controller.runJavaScript(
          'handlePriceCharting(${jsonEncode(cardId)}, '
          '${jsonEncode(result)}, ${jsonEncode(language)}, '
          '${jsonEncode(game)})',
        );
      }
    } catch (e) {
      print("PriceCharting error: $e");
      if (cardId.isNotEmpty) {
        _controller.runJavaScript(
          'handlePriceChartingError(${jsonEncode(cardId)}, '
          '${jsonEncode(language)}, ${jsonEncode(game)})',
        );
      }
    }
  }

  void _handleSaveState(String message) {
    try {
      final json = message.substring('saveState:'.length);
      jsonDecode(json); // validate before writing

      _stateWriteChain = _stateWriteChain
          .then((_) {
            return _stateService.saveState(json);
          })
          .catchError((Object error) {
            print('State save error: $error');
          });
    } catch (e) {
      print("Invalid state payload: $e");
    }
  }

  Future<Map<String, dynamic>?> _backupAccountData() async {
    try {
      final profile =
          await _sharedBinderService.getProfile() ??
          await _sharedBinderService.ensureProfile();
      final session = Supabase.instance.client.auth.currentSession;
      // The whole backup is encrypted with the user's PIN, so manual and
      // automatic backups both carry the session needed to restore sharing
      // on a new device.
      return <String, dynamic>{
        'userId': profile.id,
        'nickname': profile.nickname,
        'friendCode': profile.friendCode,
        'accessToken': session?.accessToken ?? '',
        'refreshToken': session?.refreshToken ?? '',
      };
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>> _backupSecrets() async {
    final ximilarToken = await _gradingTokens.getToken();
    return <String, dynamic>{
      if (ximilarToken.isNotEmpty) 'ximilarToken': ximilarToken,
      'appLockEnabled': _security.appLockEnabled,
    };
  }

  /// Own card photos referenced by [stateJson], as {id: base64(jpeg)}.
  Future<Map<String, String>> _backupPhotos(String stateJson) async {
    try {
      final decoded = jsonDecode(stateJson);
      return await _imageCache.collectPhotosForBackup(decoded);
    } catch (_) {
      return const <String, String>{};
    }
  }

  Future<void> _sendImageCacheStats({bool cleared = false}) async {
    try {
      await _imageCache.start();
      final stats = await _imageCache.stats();
      await _controller.runJavaScript(
        'handleImageCacheStats(${jsonEncode(<String, dynamic>{
          ...stats.toJson(),
          if (cleared) 'cleared': true,
        })})',
      );
    } catch (_) {}
  }

  Future<void> _clearImageCache() async {
    try {
      await _imageCache.clearCache();
    } catch (_) {}
    await _sendImageCacheStats(cleared: true);
  }

  Future<({SecretKey key, List<int> salt, int iterations})?>
  _pinBackupMaterial() async {
    final key = _security.service.backupKey;
    final salt = _security.service.salt;
    if (!_security.hasPin || key == null || salt == null) return null;
    return (
      key: key,
      salt: salt,
      iterations: _security.service.activeIterations,
    );
  }

  Future<void> _handleBackupState(String message) async {
    try {
      final stateJson = message.substring('backupState:'.length);
      jsonDecode(stateJson); // validate before wrapping

      final material = await _pinBackupMaterial();
      if (material == null) {
        await _controller.runJavaScript(
          'onBackupResult(false, ${jsonEncode("Najprv si nastav PIN. Bez PINu sa záloha nedá vytvoriť.")})',
        );
        return;
      }
      final account = await _backupAccountData();
      final secrets = await _backupSecrets();
      final photos = await _backupPhotos(stateJson);
      final backup = _stateService.createBackup(
        stateJson,
        account: account,
        secrets: secrets,
        photos: photos,
      );
      final encrypted = await _backupCrypto.encryptWithPinKey(
        backup,
        key: material.key,
        salt: material.salt,
        iterations: material.iterations,
      );
      final path = await _stateService.saveBackup(encrypted);
      _controller.runJavaScript(
        'onBackupResult(true, ${jsonEncode("Záloha uložená: $path")})',
      );
    } catch (e) {
      print("Backup error: $e");
      _controller.runJavaScript(
        'onBackupResult(false, ${jsonEncode("Zálohu sa nepodarilo uložiť: $e")})',
      );
    }
  }

  Future<void> _handleAutoBackup(String message) async {
    try {
      final stateJson = message.substring('autoBackup:'.length);
      jsonDecode(stateJson); // validate before wrapping
      final material = await _pinBackupMaterial();
      if (material == null) {
        throw StateError('Nie je nastavený PIN.');
      }
      final account = await _backupAccountData();
      final secrets = await _backupSecrets();
      final photos = await _backupPhotos(stateJson);
      final backup = _stateService.createBackup(
        stateJson,
        account: account,
        secrets: secrets,
        photos: photos,
      );
      final encrypted = await _backupCrypto.encryptWithPinKey(
        backup,
        key: material.key,
        salt: material.salt,
        iterations: material.iterations,
      );
      final path = await _stateService.ensureDailyBackup(encrypted);
      if (path != null) {
        print('Automatic backup: $path');
      }
      await _controller.runJavaScript(
        'handleAutoBackupResult(${jsonEncode({'success': true, 'path': path ?? ''})})',
      );
    } catch (e) {
      final text = e
          .toString()
          .replaceFirst('Bad state: ', '')
          .replaceFirst('Exception: ', '');
      try {
        await _controller.runJavaScript(
          'handleAutoBackupResult(${jsonEncode({'success': false, 'message': text})})',
        );
      } catch (_) {}
      print('Automatic backup error: $e');
    }
  }

  Future<void> _handleRestoreState() async {
    try {
      final picked = await FilePicker.pickFile(
        dialogTitle: 'Vybrať zálohu Raritio',
        type: FileType.any,
      );

      if (picked == null) {
        _controller.runJavaScript(
          'onRestoreResult(false, ${jsonEncode("Obnova bola zrušená.")})',
        );
        return;
      }

      final bytes = await picked.readAsBytes();
      final raw = utf8.decode(bytes, allowMalformed: true);
      String content = raw;
      String? pinUsed;
      PinBackupParameters? pinParams;

      if (_backupCrypto.isEncrypted(raw)) {
        final kind = _backupCrypto.encryptionKind(raw);
        if (kind == 'app') {
          try {
            content = await _backupCrypto.decryptWithAppKey(raw);
          } catch (_) {
            _controller.runJavaScript(
              'onRestoreResult(false, ${jsonEncode("Zálohu sa nepodarilo dešifrovať. Môže byť poškodená alebo z inej verzie appky.")})',
            );
            return;
          }
        } else if (kind == 'device') {
          try {
            content = await _backupCrypto.decryptWithDeviceKey(raw);
          } catch (_) {
            _controller.runJavaScript(
              'onRestoreResult(false, ${jsonEncode("Táto staršia záloha je viazaná na pôvodné zariadenie. Použi novšiu zálohu alebo manuálnu zálohu chránenú heslom.")})',
            );
            return;
          }
        } else if (kind == BackupCryptoService.pinKdf) {
          if (!mounted) return;
          final pin = await showPinEntryDialog(
            context,
            title: 'PIN k zálohe',
            subtitle: 'Zadaj PIN, ktorým bola záloha zašifrovaná.',
            helper:
                'Po obnove sa tento PIN nastaví aj pre túto aplikáciu. Ak si PIN neskôr zmenil, staršie zálohy si vyžiadajú pôvodný PIN.',
            palette: _currentPalette,
          );
          if (pin == null) {
            _controller.runJavaScript(
              'onRestoreResult(false, ${jsonEncode("Obnova bola zrušená.")})',
            );
            return;
          }
          try {
            content = await _backupCrypto.decryptWithPin(raw, pin);
            pinUsed = pin;
            pinParams = _backupCrypto.pinParameters(raw);
          } catch (_) {
            _controller.runJavaScript(
              'onRestoreResult(false, ${jsonEncode("Nesprávny PIN alebo poškodená záloha.")})',
            );
            return;
          }
        } else {
          final password = await _askRestorePassword();
          if (password == null) {
            _controller.runJavaScript(
              'onRestoreResult(false, ${jsonEncode("Obnova bola zrušená.")})',
            );
            return;
          }
          try {
            content = await _backupCrypto.decryptWithPassword(raw, password);
          } catch (_) {
            _controller.runJavaScript(
              'onRestoreResult(false, ${jsonEncode("Nesprávne heslo alebo poškodená záloha.")})',
            );
            return;
          }
        }
      }

      final envelope = _stateService.extractEnvelope(content);
      if (envelope == null || envelope['state'] is! Map) {
        _controller.runJavaScript(
          'onRestoreResult(false, ${jsonEncode("Vybraný súbor nie je platná záloha Raritio.")})',
        );
        return;
      }

      final state = Map<String, dynamic>.from(envelope['state'] as Map);
      final account = envelope['account'] is Map
          ? Map<String, dynamic>.from(envelope['account'] as Map)
          : null;

      // Nickname, friend code, friends and shared binders live in Supabase
      // under the account, not in the local state. Adopting the session from
      // a backup signs this phone into the same account. Supabase rotates
      // refresh tokens, so one anonymous account cannot stay active on two
      // phones at once: the older phone is signed out and creates a new
      // account. An existing account on this phone is therefore never replaced
      // silently.
      var accountOutcome = _RestoreAccountOutcome.notInBackup;
      var keptNickname = '';
      var keptFriendCode = '';
      final backupNickname = (account?['nickname'] ?? '').toString().trim();
      final backupFriendCode = (account?['friendCode'] ?? '').toString().trim();
      final backupUserId = (account?['userId'] ?? '').toString();
      final refreshToken = (account?['refreshToken'] ?? '').toString();
      final accessToken = (account?['accessToken'] ?? '').toString();
      final auth = Supabase.instance.client.auth;
      final currentUser = auth.currentUser;
      if (account != null) {
        final sameUser = currentUser != null &&
            backupUserId.isNotEmpty &&
            currentUser.id == backupUserId;
        RaritioProfile? currentProfile;
        if (currentUser != null && !sameUser) {
          try {
            currentProfile = await _sharedBinderService.getProfile();
          } catch (_) {}
        }
        final decision = decideRestoreAccount(
          backupRefreshToken: refreshToken,
          backupUserId: backupUserId,
          currentUserId: currentUser?.id,
          currentNickname: currentProfile?.nickname,
        );
        var adoptBackupAccount = decision == RestoreAccountDecision.adopt;
        switch (decision) {
          case RestoreAccountDecision.notInBackup:
            break;
          case RestoreAccountDecision.sameAccount:
            // Restoring the backup of the account that is already signed in.
            accountOutcome = _RestoreAccountOutcome.sameAccount;
            break;
          case RestoreAccountDecision.adopt:
            break;
          case RestoreAccountDecision.askCurrent:
            final profile = currentProfile;
            if (profile == null) {
              adoptBackupAccount = true;
              break;
            }
            final choice = await _askRestoreAccountChoice(
              currentNickname: profile.nickname,
              currentFriendCode: profile.friendCode,
              backupNickname: backupNickname.isEmpty ? 'Hráč' : backupNickname,
              backupFriendCode: backupFriendCode,
            );
            if (choice == _RestoreAccountChoice.cancel) {
              _controller.runJavaScript(
                'onRestoreResult(false, ${jsonEncode("Obnova bola zrušená.")})',
              );
              return;
            }
            adoptBackupAccount = choice == _RestoreAccountChoice.adoptBackup;
            if (!adoptBackupAccount) {
              keptNickname = profile.nickname;
              keptFriendCode = profile.friendCode;
              accountOutcome = _RestoreAccountOutcome.keptCurrent;
            }
            break;
        }
        if (adoptBackupAccount) {
          try {
            await auth.setSession(
              refreshToken,
              accessToken: accessToken.isEmpty ? null : accessToken,
            );
            accountOutcome = _RestoreAccountOutcome.adopted;
            // The profile lives in Supabase; only recreate it when missing
            // so the restored account does not ask for a name again.
            try {
              final restoredProfile = await _sharedBinderService.getProfile();
              if (restoredProfile == null && backupNickname.length >= 2) {
                await _sharedBinderService.ensureProfile(
                  nickname: backupNickname,
                );
              }
            } catch (_) {}
          } catch (_) {
            accountOutcome = _RestoreAccountOutcome.failed;
          }
        }
      }

      // A PIN-encrypted backup carries the PIN KDF parameters. Adopt the same
      // PIN locally so future automatic backups use it and app lock keeps
      // working on the new device.
      if (pinUsed != null && pinParams != null) {
        await _security.adoptPin(
          pinUsed,
          salt: pinParams.salt,
          iterations: pinParams.iterations,
        );
      }

      // Own card photos from the backup (stored outside the LRU image cache).
      try {
        await _imageCache.start();
        await _imageCache.restorePhotosFromBackup(envelope['photos']);
        await _imageCache.migrateLegacyCustomPhotos(state);
      } catch (e) {
        debugPrint('Restore photos error: $e');
      }

      // The backup carries the language chosen on the old phone.
      final restoredSettings = state['settings'];
      if (restoredSettings is Map) {
        final restoredLanguage = normalizeLanguageCode(
          restoredSettings['language']?.toString(),
        );
        if (restoredLanguage != null) appLanguage.value = restoredLanguage;
      }

      // Restore device secrets (Ximilar token, app-lock preference). Legacy
      // backups without a secrets block keep the current local token.
      final secrets = envelope['secrets'];
      if (secrets is Map) {
        final token = (secrets['ximilarToken'] ?? '').toString().trim();
        if (token.length >= 20) {
          await _gradingTokens.saveToken(token);
        } else {
          await _gradingTokens.clearToken();
        }
        final lockFlag = secrets['appLockEnabled'];
        if (lockFlag is bool) {
          await _security.setAppLockEnabled(lockFlag && _security.hasPin);
        }
      }

      final stateJson = jsonEncode(state);
      _stateWriteChain = _stateWriteChain.then((_) {
        return _stateService.saveState(stateJson);
      });
      await _stateWriteChain;

      await _controller.runJavaScript(
        'hydrateState(${jsonEncode(state)}, true, false)',
      );
      unawaited(_refreshSharedBinderSummaries());
      await _sendSecurityState();
      await _sendGradingConfig();
      final backupLabel = backupNickname.isEmpty ? 'Hráč' : backupNickname;
      final backupCodeLabel = backupFriendCode.isEmpty
          ? ''
          : ' (kamarátsky kód $backupFriendCode)';
      final keptLabel = keptFriendCode.isEmpty
          ? '„$keptNickname“'
          : '„$keptNickname“ (kód $keptFriendCode)';
      final message = switch (accountOutcome) {
        _RestoreAccountOutcome.sameAccount =>
          'Lokálne dáta a Ximilar token boli obnovené. Účet zostal rovnaký '
              '($backupLabel$backupCodeLabel).',
        _RestoreAccountOutcome.adopted =>
          'Účet zo zálohy „$backupLabel“$backupCodeLabel bol prevzatý a dáta '
              's Ximilar tokenom sú obnovené. Ak appku používaš aj na starom '
              'telefóne, prestaň ho používať — prihlásenie sa presunulo sem.',
        _RestoreAccountOutcome.keptCurrent =>
          'Lokálne dáta a Ximilar token boli obnovené. Účet na tomto telefóne '
              'zostal $keptLabel — účet zo zálohy „$backupLabel“ sa neprevzal, '
              'aby sa z pôvodného telefónu neodhlásil.',
        _RestoreAccountOutcome.failed =>
          'Lokálne dáta a Ximilar token boli obnovené. Účet zo zálohy sa '
              'nepodarilo prihlásiť (vypršala session) — na tomto telefóne '
              'zostáva pôvodný alebo sa vytvorí nový.',
        _RestoreAccountOutcome.notInBackup =>
          'Lokálne dáta a Ximilar token boli obnovené. Záloha neobsahuje účet, '
              'prihlásenie na tomto telefóne sa nezmenilo.',
      };
      await _controller.runJavaScript(
        'onRestoreResult(true, ${jsonEncode(message)})',
      );
    } catch (e) {
      print("Restore error: $e");
      _controller.runJavaScript(
        'onRestoreResult(false, ${jsonEncode("Obnovu sa nepodarilo dokončiť: $e")})',
      );
    }
  }

  Future<_RestoreAccountChoice> _askRestoreAccountChoice({
    required String currentNickname,
    required String currentFriendCode,
    required String backupNickname,
    required String backupFriendCode,
  }) async {
    final palette = _currentPalette;
    final result = await showDialog<_RestoreAccountChoice>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        backgroundColor: palette.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: palette.border),
        ),
        title: Text(
          'Účet v zálohe je iný',
          style: TextStyle(color: palette.text, fontWeight: FontWeight.w800),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Tento telefón je prihlásený ako',
                style: TextStyle(color: palette.muted, fontSize: 12),
              ),
              const SizedBox(height: 2),
              Text(
                currentFriendCode.isEmpty
                    ? currentNickname
                    : '$currentNickname  ·  kód $currentFriendCode',
                style: TextStyle(
                  color: palette.text,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Záloha patrí účtu',
                style: TextStyle(color: palette.muted, fontSize: 12),
              ),
              const SizedBox(height: 2),
              Text(
                backupFriendCode.isEmpty
                    ? backupNickname
                    : '$backupNickname  ·  kód $backupFriendCode',
                style: TextStyle(
                  color: palette.text,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Prezývka, kamarátsky kód, kamoši a zdieľané balíky patria k účtu, '
                'nie k lokálnym dátam. Ak prevziať účet zo zálohy, tento telefón '
                'sa prihlási do účtu zo zálohy. Ak rovnaký účet používaš aj na '
                'starom telefóne, tam sa po chvíli odhlási a vytvorí si nový '
                'anonymný účet.',
                style: TextStyle(
                  color: palette.muted,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.pop(context, _RestoreAccountChoice.cancel),
            child: Text('Zrušiť', style: TextStyle(color: palette.muted)),
          ),
          TextButton(
            onPressed: () =>
                Navigator.pop(context, _RestoreAccountChoice.keepCurrent),
            child: const Text('Ponechať tento účet'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: palette.accent,
              foregroundColor: palette.onAccent,
            ),
            onPressed: () =>
                Navigator.pop(context, _RestoreAccountChoice.adoptBackup),
            child: const Text('Prevziať zo zálohy'),
          ),
        ],
      ),
    );
    return result ?? _RestoreAccountChoice.cancel;
  }

  Future<String?> _askRestorePassword() async {
    final password = TextEditingController();
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Heslo k zálohe'),
        content: TextField(
          controller: password,
          obscureText: true,
          autofocus: true,
          decoration: InputDecoration(labelText: tr('Heslo')),
          onSubmitted: (_) => Navigator.pop(context, password.text),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Zrušiť'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, password.text),
            child: const Text('Obnoviť'),
          ),
        ],
      ),
    ).whenComplete(password.dispose);
  }

  Future<void> _handleAndroidBack() async {
    if (_security.locked) {
      await SystemNavigator.pop();
      return;
    }
    try {
      final result = await _controller.runJavaScriptReturningResult(
        'handleAndroidBack()',
      );
      final handled =
          result == true || result.toString().trim().toLowerCase() == 'true';
      if (!handled) {
        await SystemNavigator.pop();
      }
    } catch (_) {
      await SystemNavigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        unawaited(_handleAndroidBack());
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(child: WebViewWidget(controller: _controller)),
      ),
    );
  }
}

enum _RestoreAccountChoice { cancel, keepCurrent, adoptBackup }

enum _RestoreAccountOutcome { notInBackup, sameAccount, adopted, keptCurrent, failed }
