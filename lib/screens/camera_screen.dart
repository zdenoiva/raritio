import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:file_picker/file_picker.dart';
import 'package:raritio/l10n/localized_material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../services/card_text_parser.dart';
import '../services/custom_card_image_service.dart';
import '../services/live_frame_service.dart';
import '../services/ocr_service.dart';
import '../services/scan_sfx_service.dart';

class ScanRecognition {
  const ScanRecognition({
    required this.query,
    required this.language,
    required this.candidates,
    this.error,
  });

  final String query;
  final String language;
  final List<Map<String, dynamic>> candidates;
  final String? error;

  bool get hasCandidates => candidates.isNotEmpty;
}

class CameraResult {
  const CameraResult({
    required this.path,
    required this.game,
    this.ocrText,
    this.ocrLanguage,
    this.cropHint,
  });

  final String path;
  final String game;
  final String? ocrText;
  final String? ocrLanguage;
  final CustomCardCropHint? cropHint;
}

class CameraScreen extends StatefulWidget {
  const CameraScreen({
    super.key,
    this.initialGame = 'pokemon',
    this.captureOnly = false,
    this.theme = 'classic',
    this.gameEffects = true,
    this.appSounds = true,
    this.glowEffect = true,
    this.glowThreshold = 20,
    this.scanTarget = '',
    this.onGameChanged,
    this.onRecognize,
    this.onResolveDetails,
    this.onAdd,
  });

  final String initialGame;
  final String theme;
  final bool gameEffects;
  final bool appSounds;
  final bool glowEffect;
  final double glowThreshold;
  final String scanTarget;

  /// Called whenever the user switches the scanned game (Pokémon / MTG), so
  /// the choice can be remembered for the next time the scanner opens.
  final ValueChanged<String>? onGameChanged;

  /// Used by the custom-card-photo flow. It only takes a photo and returns it
  /// without running recognition or showing the card suggestion sheet.
  final bool captureOnly;
  final Future<ScanRecognition> Function(
    String path,
    String game, {
    bool tightCard,
    bool quickOnly,
    String? liveQuery,
    String? liveSetCode,
    String? liveLanguage,
  })?
  onRecognize;
  final Future<Map<String, dynamic>?> Function(Map<String, dynamic> card)?
  onResolveDetails;
  final Future<bool> Function(Map<String, dynamic> card)? onAdd;

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen>
    with TickerProviderStateMixin {
  static const double _cardAspect = 63 / 88;
  late final _ScannerPalette _palette = _paletteFor(widget.theme);
  bool get _gameFx => widget.gameEffects;
  Color get _gameAccent =>
      _game == 'mtg' ? const Color(0xFFE8C967) : const Color(0xFFFFCB05);
  Color get _gameSecondary =>
      _game == 'mtg' ? const Color(0xFF2DD4BF) : const Color(0xFF38BDF8);
  Color get _frameAccent => _gameFx ? _gameAccent : _palette.accent;
  Color get _frameSecondary => _gameFx ? _gameSecondary : _palette.accent;
  Color get _neon => _gameFx ? _gameAccent : _palette.accent;
  // Live scanner feedback (only with game effects on): red = looking for a
  // card, orange = reading it, green = confirmed result.
  Color get _scanStateColor {
    if (_processing) return const Color(0xFFF59E0B);
    if (_resultVisible && _selectedCandidate != null) {
      return const Color(0xFF22C55E);
    }
    if (_liveHint != null && _liveHint!.isNotEmpty) {
      return const Color(0xFFF59E0B);
    }
    return const Color(0xFFEF4444);
  }

  late final AnimationController _beamController;
  late final AnimationController _scanFxController;
  final ScanSfxService _scanSfx = ScanSfxService();
  bool _fxVisible = false;
  String _fxTier = 'normal';
  String _fxGame = 'pokemon';
  String _feedbackCardId = '';

  CameraController? _controller;
  List<CameraDescription>? _cameras;
  String? _error;
  bool _isTakingPicture = false;
  bool _torchOn = false;
  late String _game = widget.initialGame == 'mtg' ? 'mtg' : 'pokemon';
  double _zoom = 1;
  double _maxZoom = 1;

  bool _processing = false;
  bool _resultVisible = false;
  String _processingLabel = 'Rozpoznávam kartu…';
  bool _adding = false;
  int _addQuantity = 1;
  bool _resolvingDetails = false;
  String? _currentPath;
  bool _currentPathIsTemporary = false;
  ScanRecognition? _recognition;
  Map<String, dynamic>? _selectedCandidate;
  String? _addError;
  String? _lastAddedLabel;

  // Live scanning (no shutter needed): camera stream frames are analyzed in
  // the background; two matching reads freeze the frame and open the sheet.
  final OCRService _liveOcr = OCRService();
  final OCRService _liveStripOcr = OCRService();
  final CardTextParser _liveParser = CardTextParser();
  bool _liveStreaming = false;
  bool _liveBusy = false;
  int _lastPrefocusAt = 0;
  String? _liveHint;
  int _liveCardStreak = 0;
  final List<
    ({String name, String number, String setCode, String language, DateTime at})
  >
  _liveReadings = [];
  Uint8List? _lastLiveFrameJpeg;
  Size? _screenSize;
  Directory? _liveTempDir;
  File? _liveNameFile;
  File? _liveStripFile;

  @override
  void initState() {
    super.initState();
    _beamController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2600),
    );
    if (_gameFx) _beamController.repeat();
    _scanFxController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );
    _scanFxController.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _fxVisible = false);
      }
    });
    // Card scanning is portrait-only; the card frame and OCR bands assume a
    // portrait image. Restore all orientations when leaving the scanner.
    unawaited(
      SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]),
    );
    _initializeCamera();
  }

  Future<void> _initializeCamera() async {
    try {
      _cameras = await availableCameras().timeout(
        const Duration(seconds: 10),
        onTimeout: () => <CameraDescription>[],
      );
      if (_cameras == null || _cameras!.isEmpty) {
        if (mounted) {
          setState(
            () => _error = 'Kameru sa nepodarilo spustiť.\nSkontroluj povolenie kamery v nastaveniach aplikácie.',
          );
        }
        return;
      }

      final candidates = <CameraDescription>[
        ..._cameras!.where((c) => c.lensDirection == CameraLensDirection.back),
        ..._cameras!.where((c) => c.lensDirection != CameraLensDirection.back),
      ];

      Object? lastError;
      for (final camera in candidates) {
        CameraController? controller;
        try {
          controller = CameraController(
            camera,
            // AI grading needs full-resolution photos; ResolutionPreset.high
            // often returns 1280x720 (portrait 720x1280), whose short side
            // tripped the old "photo is too small" check even with the card
            // perfectly filling the frame.
            widget.captureOnly ? ResolutionPreset.max : ResolutionPreset.high,
            enableAudio: false,
            imageFormatGroup: ImageFormatGroup.nv21,
          );
          await controller.initialize().timeout(
            const Duration(seconds: 20),
            onTimeout: () => throw Exception('Kamera nereaguje (timeout).'),
          );
          try {
            await controller.setFocusMode(FocusMode.auto);
          } catch (_) {}
          try {
            await controller.setExposureMode(ExposureMode.auto);
          } catch (_) {}
          try {
            _maxZoom = await controller.getMaxZoomLevel();
          } catch (_) {
            _maxZoom = 1;
          }
          if (!mounted) {
            await controller.dispose();
            return;
          }
          setState(() {
            _controller = controller;
            _error = null;
          });
          if (!widget.captureOnly) {
            unawaited(_startLiveStream());
          }
          return;
        } catch (e) {
          lastError = e;
          await controller?.dispose();
        }
      }

      if (mounted) {
        setState(
          () => _error =
              'Kameru sa nepodarilo spustiť.\nSkontroluj povolenie kamery v nastaveniach aplikácie.\n\n$lastError',
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Chyba kamery: $e');
    }
  }

  void _showCaptureMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _takePicture() async {
    if (_isTakingPicture || _processing || _resultVisible) return;
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      _showCaptureMessage('Kamera sa ešte spúšťa. Skús to o chvíľu.');
      return;
    }
    setState(() => _isTakingPicture = true);
    try {
      await _stopLiveStream();
      final file = await controller.takePicture().timeout(
        const Duration(seconds: 25),
      );
      if (!mounted) return;
      setState(() => _isTakingPicture = false);
      await _recognizePath(file.path, temporary: true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isTakingPicture = false);
      _showCaptureMessage('Nepodarilo sa odfotiť. Skús to znova.');
      unawaited(_startLiveStream());
    }
  }

  Future<void> _captureForCustomPhoto() async {
    if (_isTakingPicture) return;
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      _showCaptureMessage('Kamera sa ešte spúšťa. Skús to o chvíľu.');
      return;
    }
    setState(() => _isTakingPicture = true);
    try {
      final file = await controller.takePicture().timeout(
        const Duration(seconds: 25),
      );
      final dir = await getTemporaryDirectory();
      final target = p.join(
        dir.path,
        'raritio-custom-${DateTime.now().microsecondsSinceEpoch}.jpg',
      );
      await File(file.path).copy(target);
      final screen = _screenSize;
      CustomCardCropHint? cropHint;
      if (screen != null && screen.width > 0 && screen.height > 0) {
        final frame = _scanFrameRect(screen);
        cropHint = CustomCardCropHint(
          screenWidth: screen.width,
          screenHeight: screen.height,
          left: frame.left,
          top: frame.top,
          right: frame.right,
          bottom: frame.bottom,
        );
      }
      if (mounted) {
        Navigator.pop(
          context,
          CameraResult(path: target, game: _game, cropHint: cropHint),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isTakingPicture = false);
        _showCaptureMessage('Nepodarilo sa odfotiť. Skús to znova.');
      }
    }
  }

  Future<void> _pickGallery() async {
    if (_processing || _resultVisible || _isTakingPicture) return;
    await _stopLiveStream();
    final picked = await FilePicker.pickFile(
      dialogTitle: 'Vybrať fotku karty',
      type: FileType.image,
    );
    final path = picked?.path;
    if (path == null || path.isEmpty || !mounted) {
      unawaited(_startLiveStream());
      return;
    }
    if (widget.captureOnly) {
      Navigator.pop(context, CameraResult(path: path, game: _game));
      return;
    }
    await _recognizePath(path);
  }

  /// Starts the continuous camera stream used for shutter-less scanning.
  /// If the device cannot stream, the shutter button keeps working.
  Future<void> _startLiveStream() async {
    if (widget.captureOnly) return;
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (_processing || _resultVisible || _isTakingPicture) return;
    if (!controller.supportsImageStreaming()) return;
    if (controller.value.isStreamingImages) {
      _liveStreaming = true;
      return;
    }
    _liveStreaming = true;
    try {
      await controller.startImageStream(_onLiveImage);
    } catch (e) {
      _liveStreaming = false;
      print('Live scan not available: $e');
    }
  }

  Future<void> _stopLiveStream() async {
    _liveStreaming = false;
    _liveReadings.clear();
    _liveCardStreak = 0;
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    try {
      if (controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }
    } catch (_) {}
  }

  String _liveNormalizeName(String value) {
    return value.toLowerCase().replaceAll(
      RegExp(r'[^0-9a-z\u00c0-\u024f\uac00-\ud7a3\u3040-\u30ff\u4e00-\u9fff]'),
      '',
    );
  }

  bool _liveNamesMatch(String a, String b) {
    final na = _liveNormalizeName(a);
    final nb = _liveNormalizeName(b);
    if (na.isEmpty || nb.isEmpty) return false;
    if (na == nb) return true;
    if (na.length >= 3 &&
        nb.length >= 3 &&
        (na.contains(nb) || nb.contains(na))) {
      return true;
    }
    if (na.length < 5 || nb.length < 5) return false;
    if ((na.length - nb.length).abs() > 1) return false;
    var i = 0;
    var j = 0;
    var edits = 0;
    while (i < na.length && j < nb.length) {
      if (na.codeUnitAt(i) == nb.codeUnitAt(j)) {
        i++;
        j++;
        continue;
      }
      edits++;
      if (edits > 1) return false;
      if (na.length > nb.length) {
        i++;
      } else if (nb.length > na.length) {
        j++;
      } else {
        i++;
        j++;
      }
    }
    if (i < na.length || j < nb.length) edits++;
    return edits <= 1;
  }

  void _prefocusLive(CameraController controller) {
    if (!controller.value.isInitialized) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastPrefocusAt < 2500) return;
    _lastPrefocusAt = now;
    unawaited(() async {
      try {
        await controller.setFocusPoint(const Offset(0.5, 0.5));
        await controller.setFocusMode(FocusMode.auto);
      } catch (_) {
        // Focus point is best-effort while the image stream is running.
      }
    }());
  }

  void _onLiveImage(CameraImage image) {
    if (!_liveStreaming ||
        _liveBusy ||
        _processing ||
        _resultVisible ||
        _isTakingPicture) {
      return;
    }
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (image.planes.isEmpty) return;
    final width = image.width;
    final height = image.height;
    if (width <= 0 || height <= 0) return;
    final plane = image.planes.first;
    final expected = width * height;
    final expectedFull = expected + (expected >> 1);
    if (plane.bytes.length < expected) return;
    // The NV21 frame is luminance followed by interleaved VU chroma. Copy
    // the whole buffer (not just Y) so the card detector and DINOv2 work with
    // real colour instead of a gray stream frame.
    final nv21 = Uint8List(expectedFull);
    nv21.setRange(0, math.min(expectedFull, plane.bytes.length), plane.bytes);
    final rotation = controller.description.sensorOrientation;
    final uprightWidth = rotation % 180 == 0 ? width : height;
    final uprightHeight = rotation % 180 == 0 ? height : width;
    final screen = _screenSize;
    final cardRect = screen == null
        ? null
        : _liveCardRectNorm(screen, uprightWidth, uprightHeight);
    _liveBusy = true;
    unawaited(_processLiveFrame(nv21, width, height, controller, cardRect));
  }

  /// Normalized position of the on-screen scan frame inside the upright
  /// camera stream frame, accounting for the BoxFit.cover preview crop.
  ({double left, double top, double right, double bottom}) _liveCardRectNorm(
    Size screen,
    int imageWidth,
    int imageHeight,
  ) {
    final frame = _scanFrameRect(screen);
    final scale = math.max(
      screen.width / imageWidth,
      screen.height / imageHeight,
    );
    final displayedWidth = imageWidth * scale;
    final displayedHeight = imageHeight * scale;
    final offsetX = (displayedWidth - screen.width) / 2;
    final offsetY = (displayedHeight - screen.height) / 2;
    var left = (frame.left + offsetX) / displayedWidth;
    var top = (frame.top + offsetY) / displayedHeight;
    var right = (frame.right + offsetX) / displayedWidth;
    var bottom = (frame.bottom + offsetY) / displayedHeight;
    // A tiny margin so a card a little off inside the frame still keeps its
    // title and collector number inside the zoomed bands.
    final width = right - left;
    final height = bottom - top;
    left = (left - width * 0.03).clamp(0.0, 1.0);
    top = (top - height * 0.02).clamp(0.0, 1.0);
    right = (right + width * 0.03).clamp(0.0, 1.0);
    bottom = (bottom + height * 0.02).clamp(0.0, 1.0);
    return (left: left, top: top, right: right, bottom: bottom);
  }

  Rect _scanFrameRect(Size screen) {
    final frameWidth = screen.width * 0.82;
    var frameHeight = frameWidth / _cardAspect;
    final maxHeight = screen.height * 0.62;
    final actualWidth = frameHeight > maxHeight
        ? maxHeight * _cardAspect
        : frameWidth;
    if (frameHeight > maxHeight) frameHeight = maxHeight;
    return Rect.fromCenter(
      center: Offset(screen.width / 2, screen.height * 0.46),
      width: actualWidth,
      height: frameHeight,
    );
  }

  Future<void> _processLiveFrame(
    Uint8List nv21,
    int width,
    int height,
    CameraController controller,
    ({double left, double top, double right, double bottom})? cardRect,
  ) async {
    try {
      final prepared = await prepareLiveFrame(
        nv21: nv21,
        width: width,
        height: height,
        rotationDegrees: controller.description.sensorOrientation,
        cardLeft: cardRect?.left,
        cardTop: cardRect?.top,
        cardRight: cardRect?.right,
        cardBottom: cardRect?.bottom,
      );
      if (prepared == null || !mounted) return;
      _lastLiveFrameJpeg = prepared.frameJpeg;
      if (!_liveStreaming || _processing || _resultVisible) return;
      final hadCard = _liveCardStreak > 0;
      _liveCardStreak = prepared.cardDetected ? _liveCardStreak + 1 : 0;
      if (hadCard != (_liveCardStreak > 0) && mounted) {
        setState(() {});
      }

      if (prepared.cardDetected) _prefocusLive(controller);
      var dir = _liveTempDir;
      if (dir == null) {
        dir = await getTemporaryDirectory();
        _liveTempDir = dir;
        _liveNameFile = File(p.join(dir.path, 'raritio-live-name.jpg'));
        _liveStripFile = File(p.join(dir.path, 'raritio-live-strip.jpg'));
      }
      final nameFile = _liveNameFile!;
      final stripFile = _liveStripFile!;
      // Write files concurrently and without fsync (flush: true made every
      // live frame wait for slow storage I/O). The strip OCR is skipped when
      // no card is detected yet, saving half of the OCR work on empty frames.
      final readStrip = prepared.cardDetected || _liveCardStreak > 0;
      final writes = <Future<File>>[nameFile.writeAsBytes(prepared.nameJpeg)];
      if (readStrip) writes.add(stripFile.writeAsBytes(prepared.stripJpeg));
      await Future.wait(writes);

      final nameFuture = _liveOcr.scanName(
        nameFile,
        imageWidth: prepared.nameWidth.toDouble(),
        imageHeight: prepared.nameHeight.toDouble(),
      );
      final stripFuture = readStrip
          ? _liveStripOcr.scanText(stripFile)
          : Future<String>.value('');
      final nameResult = await nameFuture;
      final name = (nameResult?.name ?? '').trim();
      if (name.isEmpty) {
        await stripFuture;
        if (mounted && _liveHint != null) setState(() => _liveHint = null);
        // The card is physically in frame but live OCR only saw artwork /
        // noise. Capture a still and let the full-resolution pipeline read
        // the title and number instead of waiting forever.
        if (_liveCardStreak >= 3 &&
            _liveStreaming &&
            !_processing &&
            !_resultVisible) {
          await _triggerLiveRecognition(
            hintText: '',
            setCode: '',
            language: 'en',
          );
        }
        return;
      }
      final stripText = await stripFuture;
      if (!mounted || !_liveStreaming || _processing || _resultVisible) {
        return;
      }
      final slashNumber = _liveParser.parseNumberFromText(stripText);
      final standalone = slashNumber == null
          ? _liveParser.parseSetAndStandaloneNumber(stripText)
          : null;
      final mtgInfo = slashNumber == null && standalone == null
          ? _liveParser.parseMtgCollectorInfo(stripText)
          : null;
      final number =
          slashNumber ??
          standalone?.number ??
          mtgInfo?.number ??
          _liveParser.parseStandaloneNumber(stripText) ??
          '';
      final setCode =
          _liveParser.parseSetCodeFromText(stripText) ??
          standalone?.setCode ??
          mtgInfo?.setCode ??
          '';
      final hint = number.isNotEmpty
          ? 'Overujem… $name • $number'
          : 'Overujem… $name';
      if (hint != _liveHint) setState(() => _liveHint = hint);

      // OCR on stream frames flickers between a clean title and noise (for
      // example the "Ancient" / "Future" badge in the artwork), and the tiny
      // collector number is often read only on every other frame. Requiring
      // two strictly consecutive identical frames used to keep the scanner
      // waiting forever. Instead, vote over the last few seconds: two matching
      // title readings within 3 seconds are enough to trigger the still-photo
      // recognition, using the collector number if one of them had it.
      final now = DateTime.now();
      _liveReadings.removeWhere(
        (reading) => now.difference(reading.at) > const Duration(seconds: 3),
      );
      _liveReadings.add((
        name: name,
        number: number,
        setCode: setCode,
        language: nameResult?.language ?? 'en',
        at: now,
      ));
      if (_liveReadings.length > 6) _liveReadings.removeAt(0);

      String bestName = '';
      var bestCount = 0;
      var bestHasNumber = false;
      var bestAt = DateTime.fromMillisecondsSinceEpoch(0);
      final seenKeys = <String>{};
      for (final reading in _liveReadings) {
        final key = _liveNormalizeName(reading.name);
        if (key.isEmpty || !seenKeys.add(key)) continue;
        final group = _liveReadings
            .where(
              (item) =>
                  _liveNormalizeName(item.name) == key ||
                  _liveNamesMatch(item.name, reading.name),
            )
            .toList();
        final count = group.length;
        final hasNumber = group.any((item) => item.number.isNotEmpty);
        var latestAt = group.first.at;
        for (final item in group) {
          if (item.at.isAfter(latestAt)) latestAt = item.at;
        }
        final better =
            count > bestCount ||
            (count == bestCount &&
                ((hasNumber && !bestHasNumber) ||
                    (hasNumber == bestHasNumber && latestAt.isAfter(bestAt))));
        if (better) {
          bestName = reading.name;
          bestCount = count;
          bestHasNumber = hasNumber;
          bestAt = latestAt;
        }
      }

      final bestNameLength = _liveNormalizeName(bestName).length;
      // Trigger on the first valid name reading (with or without a collector
      // number) so the auto-shutter is not delayed by waiting for extra
      // frames; the still capture itself settles focus/exposure.
      final strongSingle =
          bestCount == 1 &&
          ((bestHasNumber && bestNameLength >= 3) || bestNameLength >= 4);
      if ((bestCount >= 2 || strongSingle) &&
          _liveStreaming &&
          !_processing &&
          !_resultVisible) {
        final group = _liveReadings
            .where(
              (item) =>
                  _liveNormalizeName(item.name) ==
                      _liveNormalizeName(bestName) ||
                  _liveNamesMatch(item.name, bestName),
            )
            .toList();
        final chosen = group.lastWhere(
          (item) => item.number.isNotEmpty,
          orElse: () => group.last,
        );
        await _triggerLiveRecognition(
          hintText: chosen.number.isNotEmpty
              ? '${chosen.name} ${chosen.number}'
              : chosen.name,
          setCode: chosen.setCode,
          language: chosen.language,
        );
      } else if (_liveCardStreak >= 3 &&
          _liveStreaming &&
          !_processing &&
          !_resultVisible) {
        // Name keeps flickering (e.g. OCR alternates between title and an
        // artwork badge). A card has been detected for several frames, so
        // take the still photo and resolve it with the full OCR pipeline.
        await _triggerLiveRecognition(
          hintText: '',
          setCode: '',
          language: 'en',
        );
      }
    } catch (_) {
      // A single bad frame must not stop live scanning.
    } finally {
      _liveBusy = false;
    }
  }

  Future<String?> _saveLiveFrameTemporary(Uint8List frame) async {
    try {
      final dir = await getTemporaryDirectory();
      final file = File(
        p.join(
          dir.path,
          'raritio-live-frame-${DateTime.now().microsecondsSinceEpoch}.jpg',
        ),
      );
      await file.writeAsBytes(frame);
      return file.path;
    } catch (_) {
      return null;
    }
  }

  double _scanPriceEur(Map<String, dynamic> card) {
    final raw = card['price'] ?? card['currentPrice'];
    final price = double.tryParse(raw?.toString() ?? '') ?? 0;
    if (price <= 0) return 0;
    final currency = (card['priceCurrency'] ?? '')
        .toString()
        .trim()
        .toUpperCase();
    // Threshold is in EUR; USD prices are converted with the same fallback
    // rate the web collection value uses when no live rate is available.
    return currency == 'USD' ? price * 0.92 : price;
  }

  String _scanTierForCard(Map<String, dynamic> card) {
    return scanFeedbackTier(_scanPriceEur(card), widget.glowThreshold);
  }

  void _triggerScanStart() {
    final game = _game == 'mtg' ? 'mtg' : 'pokemon';
    if (widget.appSounds) {
      unawaited(_scanSfx.play(game: game, tier: 'normal'));
    }
    unawaited(HapticFeedback.mediumImpact());
  }

  void _showScanEffect(String tier) {
    if (!widget.glowEffect) return;
    final game = _game == 'mtg' ? 'mtg' : 'pokemon';
    setState(() {
      _fxTier = tier;
      _fxGame = game;
      _fxVisible = true;
    });
    _scanFxController.duration = Duration(
      milliseconds: tier == 'high' ? 1300 : (tier == 'medium' ? 850 : 520),
    );
    _scanFxController.forward(from: 0);
  }

  void _triggerScanReward(String tier) {
    final game = _game == 'mtg' ? 'mtg' : 'pokemon';
    if (widget.appSounds) {
      unawaited(_scanSfx.play(game: game, tier: tier));
      if (tier == 'high') {
        unawaited(HapticFeedback.mediumImpact());
      } else {
        unawaited(HapticFeedback.lightImpact());
      }
    }
    _showScanEffect(tier);
  }

  void _applyRecognitionResult(
    ScanRecognition result,
    String path, {
    required bool temporary,
  }) {
    setState(() {
      _processing = false;
      _recognition = result;
      _selectedCandidate = result.candidates.isEmpty
          ? null
          : result.candidates.first;
      if (result.candidates.isEmpty) {
        _error = result.error ?? 'Kartu sa nepodarilo rozpoznať.';
      } else {
        _error = null;
      }
      _currentPath = path;
      _currentPathIsTemporary = temporary;
      _fxVisible = false;
      _feedbackCardId = '';
    });
    final selected = _selectedCandidate;
    if (selected != null) {
      _feedbackCardId = (selected['id'] ?? '').toString();
      final ready = selected['detailsLoaded'] == true;
      final tier = ready ? _scanTierForCard(selected) : 'normal';
      if (tier != 'normal') {
        _triggerScanReward(tier);
      } else {
        // The first chime already played when loading started; here we only
        // add the visual confirmation (or a price reward once details load).
        _showScanEffect('normal');
      }
      unawaited(_resolveSelected());
    }
  }

  Future<void> _triggerLiveRecognition({
    required String hintText,
    required String setCode,
    required String language,
  }) async {
    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        _processing ||
        _resultVisible) {
      return;
    }
    _liveReadings.clear();
    _liveCardStreak = 0;

    // Auto-shutter: the live stream is only used to detect that a card is in
    // frame. Recognition itself uses the same high-resolution still photo
    // path as the manual shutter button, which is both faster and much more
    // accurate than running OCR on a 600 px live frame.
    setState(() {
      _processing = true;
      _resultVisible = true;
      _processingLabel = 'Rozpoznávam kartu…';
      _adding = false;
      _addQuantity = 1;
      _resolvingDetails = false;
      _recognition = null;
      _selectedCandidate = null;
      _currentPath = null;
      _currentPathIsTemporary = false;
      _addError = null;
      _lastAddedLabel = null;
    });
    // Sound + haptic confirmation right when the card is caught and loading
    // starts, not after OCR finishes.
    _triggerScanStart();

    await _stopLiveStream();
    if (!mounted) return;
    try {
      final file = await controller.takePicture().timeout(
        const Duration(seconds: 12),
      );
      if (!mounted) return;
      await _recognizePath(
        file.path,
        temporary: true,
        playStartFeedback: false,
      );
      return;
    } catch (_) {
      // Camera busy or capture failed: fall back to the tight live frame.
    }
    if (!mounted) return;
    final frame = _lastLiveFrameJpeg;
    if (frame != null) {
      final path = await _saveLiveFrameTemporary(frame);
      if (!mounted) return;
      if (path != null) {
        await _recognizePath(
          path,
          temporary: true,
          tightCard: true,
          playStartFeedback: false,
        );
        return;
      }
    }
    if (!mounted) return;
    setState(() {
      _processing = false;
      _resultVisible = false;
    });
    unawaited(_startLiveStream());
  }

  Future<void> _recognizePath(
    String path, {
    bool temporary = false,
    bool tightCard = false,
    bool playStartFeedback = true,
    String? liveQuery,
    String? liveSetCode,
    String? liveLanguage,
  }) async {
    final recognize = widget.onRecognize;
    if (recognize == null || !mounted) return;

    await _stopLiveStream();
    if (!mounted) return;
    setState(() {
      _processing = true;
      _resultVisible = true;
      _processingLabel = 'Rozpoznávam kartu…';
      _adding = false;
      _addQuantity = 1;
      _resolvingDetails = false;
      _recognition = null;
      _selectedCandidate = null;
      _currentPath = path;
      _currentPathIsTemporary = temporary;
      _addError = null;
      _lastAddedLabel = null;
    });
    if (playStartFeedback) _triggerScanStart();

    try {
      final result = await recognize(
        path,
        _game,
        tightCard: tightCard,
        liveQuery: liveQuery,
        liveSetCode: liveSetCode,
        liveLanguage: liveLanguage,
      );
      if (!mounted) return;
      _applyRecognitionResult(result, path, temporary: temporary);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _processing = false;
        _error = 'Kartu sa nepodarilo rozpoznať: $e';
      });
    }
  }

  Future<void> _resolveSelected() async {
    final selected = _selectedCandidate;
    if (selected == null || selected['detailsLoaded'] == true) return;
    await _resolveCandidate(selected);
  }

  Future<void> _resolveCandidate(Map<String, dynamic> card) async {
    final resolver = widget.onResolveDetails;
    if (resolver == null || card['detailsLoaded'] == true) return;
    if (mounted) setState(() => _resolvingDetails = true);
    try {
      final details = await resolver(card);
      if (!mounted) return;
      if (details != null) {
        final candidates = _recognition?.candidates;
        if (candidates != null) {
          final index = candidates.indexWhere(
            (item) => item['id'] == card['id'],
          );
          if (index >= 0) candidates[index] = details;
        }
        if (_selectedCandidate?['id'] == card['id']) {
          _selectedCandidate = details;
          if (_feedbackCardId == (card['id'] ?? '').toString()) {
            final tier = _scanTierForCard(details);
            if (tier != 'normal') {
              _feedbackCardId = '';
              _triggerScanReward(tier);
            }
          }
        }
      }
    } catch (_) {
      // Keep the summary if details fail.
    } finally {
      if (mounted) setState(() => _resolvingDetails = false);
    }
  }

  void _selectCandidate(Map<String, dynamic> card) {
    setState(() => _selectedCandidate = card);
    unawaited(_resolveCandidate(card));
  }

  Future<void> _addSelected() async {
    var card = _selectedCandidate;
    final add = widget.onAdd;
    if (card == null || _adding || add == null) return;

    if (card['detailsLoaded'] != true) {
      await _resolveCandidate(card);
      card = _selectedCandidate;
      if (card == null) return;
    }

    final quantity = _addQuantity.clamp(1, 99).toInt();
    setState(() {
      _adding = true;
      _addError = null;
    });
    var added = false;
    try {
      final payload = Map<String, dynamic>.from(card);
      payload['addQuantity'] = quantity;
      added = await add(payload);
    } catch (_) {
      added = false;
    }
    if (!mounted) return;
    if (!added) {
      setState(() {
        _adding = false;
        _addError = 'Kartu nebolo možné pridať. Skús to znova.';
      });
      return;
    }

    // Keep an inline confirmation in the scanner (no transient toast): the
    // card stays visible in the live view until the next scan starts.
    final label = _addedLabel(card, quantity);
    setState(() {
      _adding = false;
      _lastAddedLabel = label;
    });
    await _finishResult(resumeLive: true);
  }

  String _addedLabel(Map<String, dynamic> card, [int quantity = 1]) {
    final name = (card['name'] ?? '').toString().trim();
    final number = (card['number'] ?? '').toString().trim();
    var variant = (card['variantLabel'] ?? '').toString().trim();
    if (variant.isEmpty) {
      variant = _finishLabel((card['finish'] ?? '').toString());
    }
    if (variant == 'Normal') variant = '';
    final parts = <String>[
      if (name.isNotEmpty) name,
      if (number.isNotEmpty) '#$number',
      if (variant.isNotEmpty) variant,
      if (quantity > 1) '$quantity ks',
    ];
    return parts.join(' • ');
  }

  Future<void> _manualSearch() async {
    final path = _currentPath;
    if (path == null) return;

    var target = path;
    try {
      final dir = await getTemporaryDirectory();
      final copy = File(
        p.join(
          dir.path,
          'raritio-scan-${DateTime.now().microsecondsSinceEpoch}.jpg',
        ),
      );
      await File(path).copy(copy.path);
      target = copy.path;
    } catch (_) {}

    if (!mounted) return;
    final recognition = _recognition;
    Navigator.pop(
      context,
      CameraResult(
        path: target,
        game: _game,
        ocrText: recognition?.query,
        ocrLanguage: recognition?.language,
      ),
    );
  }

  Future<void> _finishResult({bool resumeLive = true}) async {
    final path = _currentPath;
    final temporary = _currentPathIsTemporary;
    if (!mounted) return;
    setState(() {
      _processing = false;
      _resultVisible = false;
      _adding = false;
      _resolvingDetails = false;
      _recognition = null;
      _selectedCandidate = null;
      _currentPath = null;
      _currentPathIsTemporary = false;
      _addError = null;
      _liveHint = null;
      _liveReadings.clear();
      _liveCardStreak = 0;
      _fxVisible = false;
      _feedbackCardId = '';
    });
    if (temporary && path != null) {
      try {
        final file = File(path);
        if (await file.exists()) await file.delete();
      } catch (_) {}
      // BridgeService keeps the cropped card next to the temporary photo for
      // visual matching; clean it up too so long scan sessions do not pile up
      // temporary files.
      for (final suffix in const ['.crop.jpg', '.strip.jpg', '.gray.jpg']) {
        try {
          final extra = File('$path$suffix');
          if (await extra.exists()) await extra.delete();
        } catch (_) {}
      }
    }
    if (resumeLive && mounted) {
      unawaited(_startLiveStream());
    }
  }

  Future<void> _toggleTorch() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    try {
      await controller.setFlashMode(_torchOn ? FlashMode.off : FlashMode.torch);
      if (mounted) setState(() => _torchOn = !_torchOn);
    } catch (_) {}
  }

  Future<void> _setZoom(double value) async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final target = value.clamp(1.0, _maxZoom > 1 ? _maxZoom : 1.0).toDouble();
    try {
      await controller.setZoomLevel(target);
      if (mounted) setState(() => _zoom = target);
    } catch (_) {}
  }

  Future<void> _chooseGame() async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF16161A),
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 18, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Čo skenuješ?',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
            _GameOption(
              icon: Icons.catching_pokemon_rounded,
              title: 'Pokémon',
              selected: _game == 'pokemon',
              onTap: () => Navigator.pop(context, 'pokemon'),
            ),
            _GameOption(
              icon: Icons.style_rounded,
              title: 'MTG',
              selected: _game == 'mtg',
              onTap: () => Navigator.pop(context, 'mtg'),
            ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
    if (selected != null && mounted) {
      setState(() => _game = selected);
      widget.onGameChanged?.call(selected);
    }
  }

  Future<void> _showSettings() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF16161A),
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(
                _torchOn
                    ? Icons.flashlight_on_rounded
                    : Icons.flashlight_off_rounded,
                color: Colors.white,
              ),
              title: const Text('Blesk', style: TextStyle(color: Colors.white)),
              trailing: Switch(
                value: _torchOn,
                onChanged: (_) {
                  Navigator.pop(context);
                  _toggleTorch();
                },
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 18),
              child: Text(
                'Kartu stačí držať v rámiku – rozpozná sa sama. '
                'Spúšť použi na ručné odfotenie. Pri slabom svetle zapni blesk.',
                style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _liveStreaming = false;
    _beamController.dispose();
    _scanFxController.dispose();
    _controller?.dispose();
    _liveOcr.dispose();
    _liveStripOcr.dispose();
    unawaited(SystemChrome.setPreferredOrientations(DeviceOrientation.values));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: _error != null
            ? _CameraMessage(
                message: _error!,
                onClose: () => Navigator.pop(context),
                onRetry: () {
                  _controller?.dispose();
                  _controller = null;
                  setState(() => _error = null);
                  _initializeCamera();
                },
              )
            : _controller == null || !_controller!.value.isInitialized
            ? _CameraMessage(
                message: tr('Spúšťam kameru...'),
                loading: true,
                onClose: () => Navigator.pop(context),
              )
            : _buildCamera(context),
      ),
    );
  }

  Widget _buildCamera(BuildContext context) {
    final controller = _controller!;
    final screen = MediaQuery.sizeOf(context);
    _screenSize = screen;
    final frameRect = _scanFrameRect(screen);

    return Stack(
      fit: StackFit.expand,
      children: [
        _cameraPreview(controller),
        _FixedFrameOverlay(
          frameRect: frameRect,
          accent: _frameAccent,
          secondary: _frameSecondary,
          animation: _beamController,
          animated: _gameFx,
          statusColor: _gameFx ? _scanStateColor : null,
        ),
        if (_fxVisible)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _scanFxController,
                builder: (context, _) => CustomPaint(
                  painter: _ScanFxPainter(
                    progress: _scanFxController.value,
                    game: _fxGame,
                    tier: _fxTier,
                    frameRect: frameRect,
                  ),
                ),
              ),
            ),
          ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
              child: Row(
                children: [
                  _RoundIconButton(
                    icon: Icons.close_rounded,
                    onTap: () => Navigator.pop(context),
                    tooltip: tr('Zavrieť'),
                  ),
                  Expanded(
                    child: Center(
                      child: _GamePill(
                        game: _game,
                        onTap: _chooseGame,
                        gameEffects: _gameFx,
                      ),
                    ),
                  ),
                  _RoundIconButton(
                    icon: _torchOn
                        ? Icons.flashlight_on_rounded
                        : Icons.flashlight_off_rounded,
                    onTap: _toggleTorch,
                    tooltip: tr('Blesk'),
                    active: _torchOn,
                  ),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          top: frameRect.top - 68,
          left: 20,
          right: 20,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xCC000000),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: _neon.withValues(alpha: 0.5)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.inventory_2_outlined, color: _neon, size: 13),
                    const SizedBox(width: 5),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 250),
                      child: Text(
                        '→ Balík: ${widget.scanTarget.trim().isEmpty ? 'aktuálny balík' : widget.scanTarget.trim()}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (_lastAddedLabel != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xCC000000),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: _neon.withValues(alpha: 0.6)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.check_circle_rounded, color: _neon, size: 14),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'Pridané: ${_lastAddedLabel!}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: _neon,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        Positioned(
          top: frameRect.bottom + 10,
          left: 20,
          right: 20,
          child: Text(
            _liveHint != null && _liveHint!.isNotEmpty
                ? _liveHint!
                : 'Rozpoznám ju automaticky',
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: _liveHint != null && _liveHint!.isNotEmpty
                  ? _neon
                  : Colors.white70,
              fontSize: _liveHint != null && _liveHint!.isNotEmpty ? 14 : 11,
              fontWeight: FontWeight.w800,
              shadows: const [Shadow(color: Colors.black87, blurRadius: 8)],
            ),
          ),
        ),
        Positioned(
          top: frameRect.bottom + 38,
          left: 0,
          right: 0,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [1.0, 2.0, 3.0].map((value) {
              final available = value <= _maxZoom + 0.01;
              final active = (_zoom - value).abs() < 0.05;
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: GestureDetector(
                  onTap: available ? () => _setZoom(value) : null,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: active
                          ? const Color(0xFFFFC107)
                          : const Color(0x99000000),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: available
                            ? Colors.white.withValues(alpha: 0.25)
                            : Colors.white.withValues(alpha: 0.08),
                      ),
                    ),
                    child: Text(
                      '${value.toStringAsFixed(0)}x',
                      style: TextStyle(
                        color: active
                            ? Colors.black
                            : available
                            ? Colors.white
                            : Colors.white38,
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        Positioned(
          bottom: 24 + MediaQuery.of(context).padding.bottom,
          left: 24,
          right: 24,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _BottomCircleButton(
                icon: Icons.photo_library_outlined,
                onTap: _pickGallery,
                tooltip: tr('Vybrať z galérie'),
              ),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _isTakingPicture
                    ? null
                    : widget.captureOnly
                    ? _captureForCustomPhoto
                    : _takePicture,
                child: Container(
                  width: 82,
                  height: 82,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 4),
                    color: Colors.white.withValues(alpha: 0.18),
                    boxShadow: const [
                      BoxShadow(color: Colors.black54, blurRadius: 16),
                    ],
                  ),
                  child: _isTakingPicture
                      ? const Padding(
                          padding: EdgeInsets.all(24),
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 3,
                          ),
                        )
                      : Center(
                          child: Container(
                            width: 58,
                            height: 58,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.white,
                            ),
                          ),
                        ),
                ),
              ),
              _BottomCircleButton(
                icon: Icons.tune_rounded,
                onTap: _showSettings,
                tooltip: tr('Nastavenia skenera'),
              ),
            ],
          ),
        ),
        if (_resultVisible) _buildResultSheet(),
      ],
    );
  }

  Widget _cameraPreview(CameraController controller) {
    final previewSize = controller.value.previewSize;
    if (previewSize == null) return CameraPreview(controller);
    final portrait = MediaQuery.of(context).orientation == Orientation.portrait;
    final width = portrait ? previewSize.height : previewSize.width;
    final height = portrait ? previewSize.width : previewSize.height;
    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: width,
          height: height,
          child: CameraPreview(controller),
        ),
      ),
    );
  }

  Widget _buildResultSheet() {
    final recognition = _recognition;
    final selected = _selectedCandidate;
    final candidates =
        recognition?.candidates ?? const <Map<String, dynamic>>[];
    final styles = selected == null
        ? const <_CardStyle>[]
        : _styleOptions(selected);

    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: Material(
        color: _palette.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      onPressed: _finishResult,
                      icon: const Icon(
                        Icons.close_rounded,
                        color: Colors.white70,
                      ),
                      tooltip: tr('Zavrieť návrh'),
                    ),
                  ],
                ),
                if (_processing)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(0, 8, 0, 22),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: _neon,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Text(
                              _processingLabel,
                              style: const TextStyle(color: Colors.white),
                            ),
                          ],
                        ),
                        if (_liveHint != null && _liveHint!.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            _liveHint!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: _neon,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ],
                    ),
                  )
                else if (selected == null)
                  _buildFailure()
                else ...[
                  Row(
                    children: [
                      const Text(
                        'Návrh karty',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '${candidates.length} ${_resultsLabel(candidates.length)}',
                        style: const TextStyle(
                          color: Color(0xFF94A3B8),
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                  if (candidates.length > 1) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 76,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: candidates.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (context, index) {
                          final card = candidates[index];
                          final active = identical(card, selected);
                          return GestureDetector(
                            onTap: () => _selectCandidate(card),
                            child: Container(
                              width: 54,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: active ? _neon : Colors.white24,
                                  width: active ? 2 : 1,
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: _cardImage(card),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 64,
                        height: 90,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: _cardImage(selected),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              (selected['name'] ?? '').toString(),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _cardSubtitle(selected),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFF94A3B8),
                                fontSize: 12,
                              ),
                            ),
                            if (selected['approxMatch'] == true) ...[
                              const SizedBox(height: 5),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF2A210F),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: const Color(0xFFF59E0B)
                                        .withValues(alpha: 0.55),
                                  ),
                                ),
                                child: Text(
                                  (selected['approxNote'] ??
                                          'Približná zhoda – anglický ekvivalent')
                                      .toString(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xFFFBBF24),
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(height: 8),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF1E2A16),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: _neon.withValues(alpha: 0.45),
                                    ),
                                  ),
                                  child: Text(
                                    _cardTypeLabel(selected),
                                    style: TextStyle(
                                      color: _neon,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  _resolvingDetails
                                      ? 'Načítavam…'
                                      : _priceLabel(selected),
                                  style: TextStyle(
                                    color: _neon,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const Spacer(),
                                if (styles.length > 1)
                                  _styleMenu(selected, styles),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Container(
                        height: 46,
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E1E24),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.white24),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _QuantityButton(
                              icon: Icons.remove_rounded,
                              tooltip: tr('Menej kusov'),
                              onTap: _addQuantity > 1 && !_adding
                                  ? () => setState(
                                      () => _addQuantity = math.max(
                                        1,
                                        _addQuantity - 1,
                                      ),
                                    )
                                  : null,
                            ),
                            SizedBox(
                              width: 30,
                              child: Text(
                                '$_addQuantity',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            _QuantityButton(
                              icon: Icons.add_rounded,
                              tooltip: tr('Viac kusov'),
                              onTap: !_adding && _addQuantity < 99
                                  ? () => setState(
                                      () => _addQuantity = math.min(
                                        99,
                                        _addQuantity + 1,
                                      ),
                                    )
                                  : null,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _adding ? null : _addSelected,
                          icon: _adding
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.black,
                                  ),
                                )
                              : const Icon(Icons.add_rounded),
                          label: Text('Pridať $_addQuantity ks'),
                          style: FilledButton.styleFrom(
                            backgroundColor: _neon,
                            foregroundColor: Colors.black,
                            minimumSize: const Size.fromHeight(46),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_addError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        _addError!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Color(0xFFFF8A80),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      TextButton(
                        onPressed: _manualSearch,
                        child: const Text('Hľadať ručne'),
                      ),
                      TextButton(
                        onPressed: () => _finishResult(resumeLive: true),
                        child: const Text('Skúsiť znova'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFailure() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.search_off_rounded, color: Colors.white54, size: 34),
          const SizedBox(height: 8),
          const Text(
            'Kartu sa nepodarilo rozpoznať.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Color(0xFF94A3B8), height: 1.4),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TextButton(
                onPressed: _manualSearch,
                child: const Text('Hľadať ručne'),
              ),
              FilledButton(
                onPressed: () => _finishResult(resumeLive: true),
                style: FilledButton.styleFrom(
                  backgroundColor: _neon,
                  foregroundColor: Colors.black,
                ),
                child: const Text('Skúsiť znova'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _cardImage(Map<String, dynamic> card) {
    final raw = (card['imageUri'] ?? '').toString().trim();
    final valid = raw.startsWith('http://') || raw.startsWith('https://');
    if (!valid) {
      return const ColoredBox(
        color: Color(0xFF1E1E24),
        child: Icon(Icons.style_rounded, color: Colors.white24),
      );
    }
    return Image.network(
      raw,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => const ColoredBox(
        color: Color(0xFF1E1E24),
        child: Icon(Icons.style_rounded, color: Colors.white24),
      ),
    );
  }

  String _resultsLabel(int count) {
    if (count == 1) return 'výsledok';
    if (count < 5) return 'výsledky';
    return 'výsledkov';
  }

  String _cardTypeLabel(Map<String, dynamic> card) {
    return switch ((card['cardType'] ?? '').toString()) {
      'energy' => 'Energy',
      'trainer' => 'Trainer',
      'mtg' => 'MTG',
      _ => 'Pokémon',
    };
  }

  List<_CardStyle> _styleOptions(Map<String, dynamic> card) {
    final rawVariants = card['variants'];
    final result = <_CardStyle>[];
    if (rawVariants is List) {
      for (final raw in rawVariants) {
        if (raw is! Map) continue;
        final finish = (raw['finish'] ?? '').toString();
        final id = (raw['id'] ?? finish).toString();
        if (id.isEmpty) continue;
        final label = (raw['label'] ?? '').toString();
        result.add(
          _CardStyle(
            id: id,
            label: label.isNotEmpty ? label : _finishLabel(finish),
            finish: finish,
            image: (raw['image'] ?? '').toString(),
            price: raw['price'] is num
                ? (raw['price'] as num).toDouble()
                : null,
            currency: (raw['priceCurrency'] ?? '').toString(),
          ),
        );
      }
    }
    if (result.isNotEmpty) return result;

    final finishes = card['finishes'];
    if (finishes is List && finishes.length > 1) {
      for (final raw in finishes) {
        final finish = raw.toString();
        if (finish.isEmpty) continue;
        result.add(
          _CardStyle(
            id: finish,
            label: _finishLabel(finish),
            finish: finish,
            image: '',
            price: card['price'] is num
                ? (card['price'] as num).toDouble()
                : null,
            currency: (card['priceCurrency'] ?? '').toString(),
          ),
        );
      }
    }
    return result;
  }

  String _finishLabel(String raw) {
    return switch (raw.toLowerCase()) {
      'normal' || 'nonfoil' || 'non-foil' => 'Normal',
      'holo' || 'holofoil' || 'holo foil' => 'Holo',
      'reverse' || 'reverseholofoil' || 'reverse holo' => 'Reverse Holo',
      'foil' => 'Foil',
      'etched' => 'Etched',
      'glossy' => 'Glossy',
      'textured' || 'texture' => 'Texture',
      'cosmos' => 'Cosmos',
      'rainbow' => 'Rainbow',
      'gold' => 'Gold',
      'pokeball' => 'Poké Ball',
      'masterball' => 'Master Ball',
      'cracked-ice' || 'crackedice' => 'Cracked Ice',
      '1st edition' || 'firstedition' => '1st Edition',
      _ => raw,
    };
  }

  Widget _styleMenu(Map<String, dynamic> card, List<_CardStyle> styles) {
    final variantId = (card['variantId'] ?? '').toString();
    final finish = (card['finish'] ?? '').toString();
    var current = styles.first;
    for (final style in styles) {
      if (variantId.isNotEmpty && style.id == variantId) {
        current = style;
        break;
      }
      if (variantId.isEmpty && style.finish == finish) {
        current = style;
      }
    }

    return PopupMenuButton<String>(
      tooltip: tr('Vybrať vizuál karty'),
      onSelected: (id) {
        final style = styles.firstWhere((item) => item.id == id);
        _selectStyle(style);
      },
      itemBuilder: (context) => styles
          .map(
            (style) => PopupMenuItem<String>(
              value: style.id,
              child: Row(
                children: [
                  if (style.id == current.id)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Icon(Icons.check_rounded, size: 16, color: _neon),
                    ),
                  Text(style.label),
                ],
              ),
            ),
          )
          .toList(),
      child: Container(
        margin: const EdgeInsets.only(left: 6),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: const Color(0xFF1E2A16),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: _neon.withValues(alpha: 0.45)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.palette_outlined, color: _neon, size: 15),
            const SizedBox(width: 5),
            Text(
              current.label,
              style: TextStyle(
                color: _neon,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
            Icon(Icons.arrow_drop_down_rounded, color: _neon, size: 19),
          ],
        ),
      ),
    );
  }

  void _selectStyle(_CardStyle style) {
    final card = _selectedCandidate;
    if (card == null) return;
    setState(() {
      card['finish'] = style.finish;
      card['variantId'] = style.id;
      card['variantLabel'] = style.label;
      if (style.image.isNotEmpty) card['imageUri'] = style.image;
      if (style.price != null) {
        card['price'] = style.price;
        card['currentPrice'] = style.price;
      }
      if (style.currency.isNotEmpty) {
        card['priceCurrency'] = style.currency;
      }
    });
  }

  String _cardSubtitle(Map<String, dynamic> card) {
    final treatment = (card['treatment'] ?? '').toString().trim();
    final parts = <String>[
      if ((card['set'] ?? '').toString().trim().isNotEmpty)
        card['set'].toString(),
      if ((card['number'] ?? '').toString().trim().isNotEmpty)
        '#${card['number']}',
      if (treatment.isNotEmpty && treatment != 'Normal') treatment,
    ];
    return parts.join(' • ');
  }

  String _priceLabel(Map<String, dynamic> card) {
    final raw = card['currentPrice'] ?? card['price'];
    final price = raw is num ? raw.toDouble() : double.tryParse('$raw') ?? 0;
    if (price <= 0) return 'Cena neznáma';
    final currency = (card['priceCurrency'] ?? '').toString().toUpperCase();
    final symbol = currency == 'EUR' ? '€' : r'$';
    return '$symbol${price.toStringAsFixed(2)}';
  }
}

class _ScannerPalette {
  const _ScannerPalette({required this.accent, required this.surface});

  final Color accent;
  final Color surface;
}

_ScannerPalette _paletteFor(String theme) {
  return switch (theme) {
    'poke' => const _ScannerPalette(
      accent: Color(0xFFFFCB05),
      surface: Color(0xFF131C2E),
    ),
    'magic' => const _ScannerPalette(
      accent: Color(0xFFE8C967),
      surface: Color(0xFF081F2C),
    ),
    'stone' => const _ScannerPalette(
      accent: Color(0xFFC9A227),
      surface: Color(0xFF211912),
    ),
    'glass' => const _ScannerPalette(
      accent: Color(0xFF7DD3FC),
      surface: Color(0xFF121A26),
    ),
    _ => const _ScannerPalette(
      accent: Color(0xFFB6FF3B),
      surface: Color(0xFF101114),
    ),
  };
}

class _CardStyle {
  const _CardStyle({
    required this.id,
    required this.label,
    required this.finish,
    required this.image,
    required this.price,
    required this.currency,
  });

  final String id;
  final String label;
  final String finish;
  final String image;
  final double? price;
  final String currency;
}

class _QuantityButton extends StatelessWidget {
  const _QuantityButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onTap,
      icon: Icon(icon, size: 20),
      tooltip: tr(tooltip),
      color: Colors.white,
      disabledColor: Colors.white24,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 38, height: 44),
      visualDensity: VisualDensity.compact,
    );
  }
}

class _GamePill extends StatelessWidget {
  const _GamePill({
    required this.game,
    required this.onTap,
    this.gameEffects = false,
  });

  final String game;
  final VoidCallback onTap;
  final bool gameEffects;

  @override
  Widget build(BuildContext context) {
    final isMtg = game == 'mtg';
    final accent = isMtg ? const Color(0xFFE8C967) : const Color(0xFFFFCB05);
    final secondary = isMtg ? const Color(0xFF2DD4BF) : const Color(0xFF38BDF8);
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isMtg ? Icons.style_rounded : Icons.catching_pokemon_rounded,
            color: gameEffects ? accent : Colors.white,
            size: 18,
          ),
          const SizedBox(width: 7),
          Text(
            isMtg ? 'MTG' : 'Pokémon',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 5),
          Icon(
            Icons.keyboard_arrow_down_rounded,
            color: gameEffects ? accent.withValues(alpha: 0.9) : Colors.white70,
            size: 18,
          ),
        ],
      ),
    );
    if (!gameEffects) {
      return Material(
        color: const Color(0xAA000000),
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: content,
        ),
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        gradient: LinearGradient(
          colors: [
            accent.withValues(alpha: 0.26),
            secondary.withValues(alpha: 0.18),
          ],
        ),
        border: Border.all(color: accent.withValues(alpha: 0.72)),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.2),
            blurRadius: 14,
            spreadRadius: -2,
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: content,
        ),
      ),
    );
  }
}

class _GameOption extends StatelessWidget {
  const _GameOption({
    required this.icon,
    required this.title,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      leading: Icon(icon, color: Colors.white),
      title: Text(title, style: const TextStyle(color: Colors.white)),
      trailing: selected
          ? const Icon(Icons.check_rounded, color: Color(0xFF93C5FD))
          : null,
    );
  }
}

class _BottomCircleButton extends StatelessWidget {
  const _BottomCircleButton({
    required this.icon,
    required this.onTap,
    required this.tooltip,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tr(tooltip),
      child: Material(
        color: const Color(0xAA000000),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Icon(icon, color: Colors.white, size: 22),
          ),
        ),
      ),
    );
  }
}

class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({
    required this.icon,
    required this.onTap,
    required this.tooltip,
    this.active = false,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String tooltip;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tr(tooltip),
      child: Material(
        color: active ? const Color(0xCC3B82F6) : const Color(0x99000000),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 42,
            height: 42,
            child: Icon(icon, color: Colors.white, size: 22),
          ),
        ),
      ),
    );
  }
}

class _ScanFxPainter extends CustomPainter {
  const _ScanFxPainter({
    required this.progress,
    required this.game,
    required this.tier,
    required this.frameRect,
  });

  final double progress;
  final String game;
  final String tier;
  final Rect frameRect;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || progress >= 1) return;
    final isMtg = game == 'mtg';
    final isHigh = tier == 'high';
    final isMedium = tier == 'medium';
    final primary = isMtg ? const Color(0xFFE8C967) : const Color(0xFFFFCB05);
    final secondary = isMtg ? const Color(0xFF2DD4BF) : const Color(0xFF38BDF8);
    // Fast attack, gentle fade-out so the reward is clearly visible even on
    // short normal-scan feedback.
    final fade = math.sin(progress * math.pi).clamp(0.0, 1.0);
    final center = frameRect.center;
    final width = frameRect.width;

    if (!isHigh && !isMedium) {
      // Normal scan: a subtle coloured wave across the frame, one halo ring
      // and a small sparkle burst. Clearly noticeable, never distracting.
      canvas.save();
      canvas.clipRRect(
        RRect.fromRectAndRadius(frameRect, const Radius.circular(22)),
      );
      final sweepX = frameRect.left - width * 0.35 + width * 1.7 * progress;
      canvas.drawRect(
        Rect.fromLTWH(sweepX, frameRect.top, width * 0.34, frameRect.height),
        Paint()
          ..shader =
              LinearGradient(
                colors: [
                  Colors.transparent,
                  secondary.withValues(alpha: 0.22 * fade),
                  primary.withValues(alpha: 0.34 * fade),
                  Colors.transparent,
                ],
              ).createShader(
                Rect.fromLTWH(
                  sweepX,
                  frameRect.top,
                  width * 0.34,
                  frameRect.height,
                ),
              ),
      );
      canvas.restore();
      final pulse = frameRect.inflate(width * (0.015 + 0.055 * progress));
      canvas.drawRRect(
        RRect.fromRectAndRadius(pulse, const Radius.circular(24)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.0
          ..color = primary.withValues(alpha: 0.7 * fade)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(pulse, const Radius.circular(24)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = Colors.white.withValues(alpha: 0.55 * fade),
      );
      _paintParticles(
        canvas,
        center: center,
        width: width,
        primary: primary,
        secondary: secondary,
        isMtg: isMtg,
        isHigh: false,
        fade: fade,
        count: isMtg ? 6 : 7,
        maxSize: 1.8,
      );
      return;
    }

    // Medium/high reward: coloured flash over the preview, radial glow,
    // expanding rings, energy beams, light sweep and lots of sparkles.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..color = secondary.withValues(alpha: (isHigh ? 0.11 : 0.055) * fade),
    );
    final maxRadius = width * (isHigh ? 1.08 : 0.84);
    canvas.drawCircle(
      center,
      maxRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            secondary.withValues(alpha: (isHigh ? 0.34 : 0.2) * fade),
            primary.withValues(alpha: (isHigh ? 0.2 : 0.1) * fade),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: center, radius: maxRadius)),
    );

    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndRadius(frameRect, const Radius.circular(22)),
    );
    final sweepWidth = width * (isHigh ? 0.42 : 0.32);
    final sweepX =
        frameRect.left - sweepWidth + (width + sweepWidth) * progress;
    final sweepRect = Rect.fromLTWH(
      sweepX,
      frameRect.top,
      sweepWidth,
      frameRect.height,
    );
    canvas.drawRect(
      sweepRect,
      Paint()
        ..shader = LinearGradient(
          colors: [
            Colors.transparent,
            secondary.withValues(alpha: (isHigh ? 0.38 : 0.22) * fade),
            Colors.white.withValues(alpha: (isHigh ? 0.42 : 0.24) * fade),
            primary.withValues(alpha: (isHigh ? 0.5 : 0.28) * fade),
            Colors.transparent,
          ],
        ).createShader(sweepRect),
    );
    canvas.restore();

    final rings = isHigh ? 3 : 2;
    for (var i = 0; i < rings; i++) {
      final t = (progress * 1.15 - i * 0.14).clamp(0.0, 1.0);
      if (t <= 0) continue;
      final inflate = width * (0.015 + 0.13 * t) + i * 8.0;
      final ring = frameRect.inflate(inflate);
      canvas.drawRRect(
        RRect.fromRectAndRadius(ring, Radius.circular(22 + 18 * t)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = isHigh ? 3.0 : 2.0
          ..color = (i == 0 ? primary : secondary).withValues(
            alpha: (isHigh ? 0.74 : 0.46) * fade * (1 - 0.35 * t),
          )
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
    }

    // Rotating radial energy beams.
    final beams = isHigh ? (isMtg ? 14 : 16) : (isMtg ? 8 : 9);
    final rotation = isMtg ? progress * 0.55 - 0.35 : progress * 0.3 - 0.2;
    for (var i = 0; i < beams; i++) {
      final angle = i * (2 * math.pi / beams) + rotation;
      final r0 =
          width * (isHigh ? 0.26 + 0.2 * progress : 0.32 + 0.14 * progress);
      final r1 = r0 + width * (isHigh ? 0.32 : 0.16) * fade;
      canvas.drawLine(
        center + Offset(math.cos(angle) * r0, math.sin(angle) * r0 * 0.86),
        center + Offset(math.cos(angle) * r1, math.sin(angle) * r1 * 0.86),
        Paint()
          ..strokeWidth = isHigh ? 2.4 : 1.7
          ..strokeCap = StrokeCap.round
          ..color = (i.isEven ? primary : secondary).withValues(
            alpha: (isHigh ? 0.55 : 0.32) * fade,
          ),
      );
    }

    if (isHigh) {
      // Central star flare.
      final flare = width * 0.28 * fade;
      for (var i = 0; i < 4; i++) {
        final angle = i * math.pi / 4 + (isMtg ? 0.0 : math.pi / 8);
        final dx = math.cos(angle) * flare;
        final dy = math.sin(angle) * flare;
        canvas.drawLine(
          center - Offset(dx, dy),
          center + Offset(dx, dy),
          Paint()
            ..strokeWidth = i.isEven ? 2.8 : 1.8
            ..strokeCap = StrokeCap.round
            ..color = Colors.white.withValues(alpha: 0.55 * fade),
        );
      }
    }

    _paintParticles(
      canvas,
      center: center,
      width: width,
      primary: primary,
      secondary: secondary,
      isMtg: isMtg,
      isHigh: isHigh,
      fade: fade,
      count: isHigh ? (isMtg ? 26 : 30) : (isMtg ? 11 : 12),
      maxSize: isHigh ? 3.2 : 2.0,
    );
  }

  void _paintParticles(
    Canvas canvas, {
    required Offset center,
    required double width,
    required Color primary,
    required Color secondary,
    required bool isMtg,
    required bool isHigh,
    required double fade,
    required int count,
    required double maxSize,
  }) {
    const goldenAngle = 2.399963229728653;
    for (var i = 0; i < count; i++) {
      final jitter = ((i * 37) % 100) / 100.0;
      final angle = i * goldenAngle + (isMtg ? 0.4 : 0.0);
      final radius = width * (0.16 + 0.62 * progress) * (0.68 + 0.32 * jitter);
      final pos =
          center +
          Offset(
            math.cos(angle) * radius * 1.08,
            math.sin(angle) * radius * 0.86,
          );
      final particleSize =
          maxSize *
          (0.65 + 0.35 * ((i * 53) % 100) / 100.0) *
          (1 - 0.25 * progress);
      final color = (i.isEven ? primary : secondary).withValues(
        alpha: (isHigh ? 0.95 : 0.62) * fade,
      );
      final paint = Paint()..color = color;
      if (isMtg) {
        // Diamond/rune sparkles for MTG.
        final path = Path()
          ..moveTo(pos.dx, pos.dy - particleSize)
          ..lineTo(pos.dx + particleSize, pos.dy)
          ..lineTo(pos.dx, pos.dy + particleSize)
          ..lineTo(pos.dx - particleSize, pos.dy)
          ..close();
        canvas.drawPath(path, paint);
      } else if (isHigh && i % 3 == 0) {
        // Four-point sparkle for expensive Pokémon cards.
        final r = particleSize * 1.6;
        canvas.drawLine(
          Offset(pos.dx - r, pos.dy),
          Offset(pos.dx + r, pos.dy),
          Paint()
            ..strokeWidth = 1.7
            ..strokeCap = StrokeCap.round
            ..color = color,
        );
        canvas.drawLine(
          Offset(pos.dx, pos.dy - r),
          Offset(pos.dx, pos.dy + r),
          Paint()
            ..strokeWidth = 1.7
            ..strokeCap = StrokeCap.round
            ..color = color,
        );
      } else {
        canvas.drawCircle(pos, particleSize, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ScanFxPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.game != game ||
        oldDelegate.tier != tier ||
        oldDelegate.frameRect != frameRect;
  }
}

class _FixedFrameOverlay extends StatelessWidget {
  const _FixedFrameOverlay({
    required this.frameRect,
    required this.accent,
    required this.secondary,
    required this.animation,
    required this.animated,
    this.statusColor,
  });

  final Rect frameRect;
  final Color accent;
  final Color secondary;
  final Animation<double> animation;
  final bool animated;
  final Color? statusColor;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: CustomPaint(
        painter: _FixedFramePainter(
          frameRect,
          accent,
          secondary,
          animation,
          animated,
          statusColor,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _FixedFramePainter extends CustomPainter {
  _FixedFramePainter(
    this.frameRect,
    this.accent,
    this.secondary,
    this.animation,
    this.animated,
    this.statusColor,
  ) : super(repaint: animation);

  final Rect frameRect;
  final Color accent;
  final Color secondary;
  final Animation<double> animation;
  final bool animated;
  final Color? statusColor;

  @override
  void paint(Canvas canvas, Size size) {
    final outer = Path()..addRect(Offset.zero & size);
    final frame = Path()
      ..addRRect(RRect.fromRectAndRadius(frameRect, const Radius.circular(22)));
    final cutout = Path.combine(PathOperation.difference, outer, frame);
    canvas.drawPath(
      cutout,
      Paint()..color = Colors.black.withValues(alpha: 0.45),
    );

    final status = statusColor;
    final glowColor = status ?? (animated ? secondary : accent);
    final glow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..color = glowColor.withValues(alpha: status != null ? 0.34 : 0.27)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7);
    canvas.drawRRect(
      RRect.fromRectAndRadius(frameRect, const Radius.circular(22)),
      glow,
    );
    final border = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = status ?? Colors.white;
    canvas.drawRRect(
      RRect.fromRectAndRadius(frameRect, const Radius.circular(22)),
      border,
    );

    if (animated) {
      // Subtle game-coloured scan beam travelling inside the frame.
      final rrect = RRect.fromRectAndRadius(
        frameRect,
        const Radius.circular(22),
      );
      canvas.save();
      canvas.clipRRect(rrect);
      final wave = 0.5 - 0.5 * math.cos(animation.value * math.pi * 2);
      final beamY = frameRect.top + 14 + wave * (frameRect.height - 28);
      final beamRect = Rect.fromLTWH(
        frameRect.left,
        beamY - 1.5,
        frameRect.width,
        3,
      );
      final beamPaint = Paint()
        ..shader = LinearGradient(
          colors: [
            accent.withValues(alpha: 0),
            accent.withValues(alpha: 0.85),
            secondary.withValues(alpha: 0.9),
            accent.withValues(alpha: 0),
          ],
          stops: const [0, 0.22, 0.78, 1],
        ).createShader(beamRect);
      canvas.drawRect(beamRect, beamPaint);
      final trailRect = Rect.fromLTWH(
        frameRect.left,
        beamY - 22,
        frameRect.width,
        22,
      );
      canvas.drawRect(
        trailRect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [
              secondary.withValues(alpha: 0.13),
              secondary.withValues(alpha: 0),
            ],
          ).createShader(trailRect),
      );
      canvas.restore();
    }

    final cornerPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round
      ..color = status ?? accent;
    const corner = 26.0;
    final corners = <List<Offset>>[
      [
        Offset(frameRect.left, frameRect.top + corner),
        Offset(frameRect.left, frameRect.top),
        Offset(frameRect.left + corner, frameRect.top),
      ],
      [
        Offset(frameRect.right - corner, frameRect.top),
        Offset(frameRect.right, frameRect.top),
        Offset(frameRect.right, frameRect.top + corner),
      ],
      [
        Offset(frameRect.left, frameRect.bottom - corner),
        Offset(frameRect.left, frameRect.bottom),
        Offset(frameRect.left + corner, frameRect.bottom),
      ],
      [
        Offset(frameRect.right - corner, frameRect.bottom),
        Offset(frameRect.right, frameRect.bottom),
        Offset(frameRect.right, frameRect.bottom - corner),
      ],
    ];
    for (final points in corners) {
      final path = Path()..moveTo(points[0].dx, points[0].dy);
      path.lineTo(points[1].dx, points[1].dy);
      path.lineTo(points[2].dx, points[2].dy);
      canvas.drawPath(path, cornerPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _FixedFramePainter oldDelegate) {
    return oldDelegate.frameRect != frameRect ||
        oldDelegate.accent != accent ||
        oldDelegate.secondary != secondary ||
        oldDelegate.animated != animated ||
        oldDelegate.statusColor != statusColor;
  }
}

class _CameraMessage extends StatelessWidget {
  const _CameraMessage({
    required this.message,
    required this.onClose,
    this.onRetry,
    this.loading = false,
  });

  final String message;
  final VoidCallback onClose;
  final VoidCallback? onRetry;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Stack(
        children: [
          Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (loading)
                    const CircularProgressIndicator(color: Colors.white)
                  else
                    const Icon(
                      Icons.camera_alt_outlined,
                      color: Colors.redAccent,
                      size: 44,
                    ),
                  const SizedBox(height: 16),
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: loading ? Colors.white : Colors.redAccent,
                      fontSize: 15,
                      height: 1.4,
                    ),
                  ),
                  if (onRetry != null) ...[
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: onRetry,
                      child: const Text('Skúsiť znova'),
                    ),
                  ],
                ],
              ),
            ),
          ),
          Positioned(
            top: 8,
            left: 14,
            child: _RoundIconButton(
              icon: Icons.close_rounded,
              onTap: onClose,
              tooltip: tr('Zavrieť'),
            ),
          ),
        ],
      ),
    );
  }
}
