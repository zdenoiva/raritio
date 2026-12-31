import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Result of a successful remote image download (used by the injectable
/// downloader in tests).
class DownloadedImage {
  const DownloadedImage(this.bytes, this.contentType);

  final Uint8List bytes;
  final String contentType;
}

typedef ImageDownloader = Future<DownloadedImage?> Function(Uri uri);

class ImageCacheStats {
  const ImageCacheStats({
    required this.usedBytes,
    required this.limitBytes,
    required this.photoBytes,
    required this.photoCount,
  });

  final int usedBytes;
  final int limitBytes;
  final int photoBytes;
  final int photoCount;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'usedBytes': usedBytes,
    'limitBytes': limitBytes,
    'photoBytes': photoBytes,
    'photoCount': photoCount,
  };
}

/// Persistent local store for card images.
///
/// Remote card artwork (Pokemon TCG, TCGdex, Scryfall, TCGPlayer) is downloaded
/// once through a loopback-only HTTP server, stored in the app's private
/// directory and served to the WebView on every later launch - even without
/// internet, after the WebView cache was cleared or after an app update.
/// Downloaded images are kept under [maxCacheBytes] with LRU eviction.
///
/// The user's own card photos (for cards without online artwork) live in the
/// same store, bypass the LRU limit (they are user data, not a cache) and are
/// included in PIN backups.
class CardImageCacheService {
  CardImageCacheService({
    this.maxCacheBytes = 500 * 1024 * 1024,
    this.baseDir,
    this.downloader,
  });

  static const String customScheme = 'raritio-custom://';
  static const int maxImageBytes = 16 * 1024 * 1024;
  static const Set<String> allowedHosts = <String>{
    'images.pokemontcg.io',
    'product-images.tcgplayer.com',
    'assets.tcgdex.net',
    'cards.scryfall.io',
    'images.scryfall.io',
  };
  static const List<String> _imageExtensions = <String>[
    '.png',
    '.jpg',
    '.jpeg',
    '.webp',
    '.gif',
    '.avif',
  ];
  static final RegExp _photoIdPattern = RegExp(r'^[a-f0-9]{16,64}$');
  static final RegExp _customRefPattern = RegExp(
    r'^raritio-custom://([a-f0-9]{16,64})$',
  );

  final int maxCacheBytes;
  final Directory? baseDir;
  final ImageDownloader? downloader;
  final Random _random = Random.secure();

  HttpServer? _server;
  HttpClient? _client;
  String _token = '';
  String _baseUrl = '';
  Directory? _cacheDir;
  Directory? _photoDir;
  Timer? _pruneTimer;
  Future<void>? _pruneFuture;
  final Map<String, Future<File?>> _inflight = <String, Future<File?>>{};
  final Map<String, Uint8List> _audioCache = <String, Uint8List>{};
  static const Map<String, String> _audioAssets = <String, String>{
    'classic.ogg': 'assets/web_assets/audio/classic.ogg',
    'poke.ogg': 'assets/web_assets/audio/poke.ogg',
    'magic.ogg': 'assets/web_assets/audio/magic.ogg',
    'stone.ogg': 'assets/web_assets/audio/stone.ogg',
    'glass.ogg': 'assets/web_assets/audio/glass.ogg',
  };
  int _usedBytes = 0;
  bool _started = false;

  bool get isRunning => _server != null && _baseUrl.isNotEmpty;
  String get baseUrl => _baseUrl;
  int get usedBytes => _usedBytes;

  /// Generates the stable photo id of a card. Photo files use this id, so
  /// retaking a photo replaces the old one and every copy of the card shares it.
  static String customPhotoIdForCard(
    String cardId, {
    String game = 'pokemon',
    String language = 'en',
  }) {
    final digest = sha256
        .convert(utf8.encode('$cardId|${game.toLowerCase()}|${language.toLowerCase()}'))
        .toString();
    return digest.substring(0, 24);
  }

  static String? customPhotoIdOf(String? uri) {
    final match = _customRefPattern.firstMatch((uri ?? '').trim());
    return match?.group(1);
  }

  static String customRef(String id) => '$customScheme$id';

  /// True when [uri] is an HTTPS image URL from one of the supported card CDNs.
  static bool isAllowedImageUrl(Uri uri) {
    if (uri.scheme != 'https') return false;
    if (uri.userInfo.isNotEmpty) return false;
    if (uri.hasPort && uri.port != 443) return false;
    return allowedHosts.contains(uri.host.toLowerCase());
  }

  Future<void> start() async {
    if (_started) return;
    _started = true;
    try {
      final root = baseDir ?? await getApplicationSupportDirectory();
      _cacheDir = Directory(p.join(root.path, 'image_cache'));
      _photoDir = Directory(p.join(root.path, 'card_photos'));
      await _cacheDir!.create(recursive: true);
      await _photoDir!.create(recursive: true);
      _usedBytes = await _measureDirectory(_cacheDir!);
      _token = List<String>.generate(
        16,
        (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.autoCompress = false;
      _server = server;
      _baseUrl = 'http://127.0.0.1:${server.port}/$_token';
      _client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 10)
        ..idleTimeout = const Duration(seconds: 15)
        ..userAgent = 'RaritioTCG/1.0';
      unawaited(
        server.forEach((request) {
          unawaited(_handleRequest(request));
        }).catchError((Object _) {}),
      );
      unawaited(prune());
    } catch (_) {
      await stop();
    }
  }

  Future<void> stop() async {
    _pruneTimer?.cancel();
    _pruneTimer = null;
    final server = _server;
    _server = null;
    _baseUrl = '';
    try {
      await server?.close(force: true);
    } catch (_) {}
    _client?.close(force: true);
    _client = null;
  }

  // ---------------------------------------------------------------------------
  // HTTP server
  // ---------------------------------------------------------------------------

  Future<void> _handleRequest(HttpRequest request) async {
    final response = request.response;
    try {
      final segments = request.uri.pathSegments;
      final knownRoute = segments.length == 3 &&
          _constantTimeEquals(segments[0], _token);
      final isAudio = knownRoute && segments[1] == 'audio';
      if (isAudio && request.method == 'OPTIONS') {
        _setAudioCors(response);
        response.statusCode = HttpStatus.noContent;
        await response.close();
        return;
      }
      if (request.method != 'GET' && request.method != 'HEAD') {
        await _plain(response, HttpStatus.methodNotAllowed, 'Method not allowed');
        return;
      }
      if (!knownRoute) {
        await _plain(response, HttpStatus.forbidden, 'Forbidden');
        return;
      }
      if (segments[1] == 'remote') {
        await _serveRemote(request, segments[2]);
      } else if (segments[1] == 'photo') {
        await _servePhoto(request, segments[2]);
      } else if (segments[1] == 'audio') {
        await _serveAudio(request, segments[2]);
      } else {
        await _plain(response, HttpStatus.notFound, 'Not found');
      }
    } catch (_) {
      try {
        await _plain(response, HttpStatus.internalServerError, 'Error');
      } catch (_) {}
    }
  }

  void _setAudioCors(HttpResponse response) {
    response.headers.set(HttpHeaders.accessControlAllowOriginHeader, '*');
    response.headers.set(
      HttpHeaders.accessControlAllowMethodsHeader,
      'GET, HEAD, OPTIONS',
    );
    response.headers.set(HttpHeaders.accessControlAllowHeadersHeader, '*');
    response.headers.set('Access-Control-Allow-Private-Network', 'true');
  }

  Future<void> _serveAudio(HttpRequest request, String name) async {
    final response = request.response;
    _setAudioCors(response);
    final asset = _audioAssets[name];
    if (asset == null) {
      await _plain(response, HttpStatus.notFound, 'Not found');
      return;
    }
    var bytes = _audioCache[name];
    if (bytes == null) {
      try {
        final data = await rootBundle.load(asset);
        bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
        _audioCache[name] = bytes;
      } catch (_) {
        await _plain(response, HttpStatus.notFound, 'Not found');
        return;
      }
    }
    response.statusCode = HttpStatus.ok;
    response.headers.set(HttpHeaders.contentTypeHeader, 'audio/ogg');
    response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    response.headers.set('X-Content-Type-Options', 'nosniff');
    response.contentLength = bytes.length;
    if (request.method != 'HEAD') {
      response.add(bytes);
    }
    await response.close();
  }

  Future<void> _serveRemote(HttpRequest request, String encoded) async {
    String url;
    try {
      url = utf8.decode(base64Url.decode(base64Url.normalize(encoded)));
    } catch (_) {
      await _plain(request.response, HttpStatus.badRequest, 'Bad image');
      return;
    }
    final uri = Uri.tryParse(url);
    if (url.length > 2048 || uri == null || !isAllowedImageUrl(uri)) {
      await _plain(request.response, HttpStatus.forbidden, 'Forbidden');
      return;
    }
    final key = _cacheKey(url);
    var file = _findCachedFile(key);
    if (file == null) {
      file = await _download(url, uri, key);
    } else {
      // Mark as recently used so LRU keeps images that are still being viewed.
      try {
        await file.setLastModified(DateTime.now());
      } catch (_) {}
    }
    if (file == null) {
      await _plain(request.response, HttpStatus.notFound, 'Image unavailable');
      return;
    }
    await _serveFile(request, file, _mimeForPath(file.path));
  }

  Future<void> _servePhoto(HttpRequest request, String id) async {
    if (!_photoIdPattern.hasMatch(id)) {
      await _plain(request.response, HttpStatus.notFound, 'Not found');
      return;
    }
    final dir = _photoDir;
    final file = dir == null ? null : File(p.join(dir.path, '$id.jpg'));
    if (file == null || !await file.exists()) {
      await _plain(request.response, HttpStatus.notFound, 'Not found');
      return;
    }
    await _serveFile(request, file, 'image/jpeg');
  }

  Future<void> _serveFile(
    HttpRequest request,
    File file,
    String contentType,
  ) async {
    final response = request.response;
    final length = await file.length();
    response.statusCode = HttpStatus.ok;
    response.headers.set(HttpHeaders.contentTypeHeader, contentType);
    // Our own directory (size, LRU) is the only cache; never let the WebView
    // keep a second hidden copy that would survive "clear cache".
    response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    response.headers.set('X-Content-Type-Options', 'nosniff');
    response.contentLength = length;
    if (request.method != 'HEAD') {
      await response.addStream(file.openRead());
    }
    await response.close();
  }

  Future<void> _plain(HttpResponse response, int status, String message) async {
    response.statusCode = status;
    response.headers.contentType = ContentType.text;
    response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    response.write(message);
    await response.close();
  }

  bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  // ---------------------------------------------------------------------------
  // Download + on-disk cache
  // ---------------------------------------------------------------------------

  String _cacheKey(String url) => sha256.convert(utf8.encode(url)).toString();

  File? _findCachedFile(String key) {
    final dir = _cacheDir;
    if (dir == null) return null;
    for (final ext in _imageExtensions) {
      final file = File(p.join(dir.path, '$key$ext'));
      if (file.existsSync()) return file;
    }
    return null;
  }

  Future<File?> _download(String url, Uri uri, String key) {
    final existing = _inflight[key];
    if (existing != null) return existing;
    final future = _performDownload(uri, key);
    _inflight[key] = future;
    return future.whenComplete(() {
      _inflight.remove(key);
    });
  }

  Future<File?> _performDownload(Uri uri, String key) async {
    final dir = _cacheDir;
    if (dir == null) return null;
    File? part;
    try {
      final downloader = this.downloader;
      final Uint8List bytes;
      final String contentType;
      if (downloader != null) {
        final result = await downloader(
          uri,
        ).timeout(const Duration(seconds: 25));
        if (result == null) return null;
        bytes = result.bytes;
        contentType = result.contentType;
      } else {
        final client = _client;
        if (client == null) return null;
        final request = await client
            .getUrl(uri)
            .timeout(const Duration(seconds: 12));
        request.headers.set(HttpHeaders.acceptHeader, 'image/*');
        request.followRedirects = true;
        request.maxRedirects = 3;
        final response = await request.close().timeout(
          const Duration(seconds: 20),
        );
        if (response.statusCode != HttpStatus.ok) {
          await response.drain<void>();
          return null;
        }
        contentType = response.headers.contentType?.mimeType ?? '';
        if (!contentType.startsWith('image/')) {
          await response.drain<void>();
          return null;
        }
        final builder = BytesBuilder(copy: false);
        await for (final chunk in response.timeout(
          const Duration(seconds: 20),
        )) {
          builder.add(chunk);
          if (builder.length > maxImageBytes) return null;
        }
        bytes = builder.takeBytes();
      }
      if (bytes.isEmpty || bytes.length > maxImageBytes) return null;
      if (contentType.isNotEmpty && !contentType.startsWith('image/')) {
        return null;
      }
      final ext =
          _extensionForUrl(uri) ?? _extensionForMime(contentType) ?? '.jpg';
      final file = File(p.join(dir.path, '$key$ext'));
      part = File('${file.path}.part');
      await part.writeAsBytes(bytes, flush: true);
      await part.rename(file.path);
      part = null;
      _usedBytes += bytes.length;
      _schedulePrune();
      return file;
    } catch (_) {
      try {
        if (part != null && await part.exists()) await part.delete();
      } catch (_) {}
      return null;
    }
  }

  String? _extensionForUrl(Uri uri) {
    final path = uri.path.toLowerCase();
    for (final ext in _imageExtensions) {
      if (path.endsWith(ext)) return ext;
    }
    return null;
  }

  String? _extensionForMime(String mime) {
    switch (mime.toLowerCase()) {
      case 'image/png':
        return '.png';
      case 'image/webp':
        return '.webp';
      case 'image/gif':
        return '.gif';
      case 'image/avif':
        return '.avif';
      case 'image/jpeg':
      case 'image/jpg':
        return '.jpg';
    }
    return null;
  }

  String _mimeForPath(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.gif')) return 'image/gif';
    if (lower.endsWith('.avif')) return 'image/avif';
    return 'image/jpeg';
  }

  Future<int> _measureDirectory(Directory dir) async {
    var total = 0;
    try {
      if (!await dir.exists()) return 0;
      await for (final entity in dir.list()) {
        if (entity is File && !entity.path.endsWith('.part')) {
          try {
            total += await entity.length();
          } catch (_) {}
        }
      }
    } catch (_) {}
    return total;
  }

  void _schedulePrune() {
    if (_pruneTimer != null) return;
    _pruneTimer = Timer(const Duration(seconds: 1), () {
      _pruneTimer = null;
      unawaited(prune());
    });
  }

  /// Deletes the least recently used downloaded images until the cache is
  /// within [maxCacheBytes]. Custom photos are never touched.
  Future<void> prune() {
    final running = _pruneFuture;
    if (running != null) return running;
    final future = _pruneNow();
    _pruneFuture = future;
    return future.whenComplete(() {
      _pruneFuture = null;
    });
  }

  Future<void> _pruneNow() async {
    final dir = _cacheDir;
    if (dir == null) return;
    final entries = <({File file, int size, DateTime modified})>[];
    final cutoff = DateTime.now().subtract(const Duration(minutes: 10));
    try {
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        try {
          if (entity.path.endsWith('.part')) {
            final stat = await entity.stat();
            if (stat.modified.isBefore(cutoff)) await entity.delete();
            continue;
          }
          final stat = await entity.stat();
          entries.add((file: entity, size: stat.size, modified: stat.modified));
        } catch (_) {}
      }
    } catch (_) {
      return;
    }
    entries.sort((a, b) => a.modified.compareTo(b.modified));
    var total = entries.fold<int>(0, (sum, entry) => sum + entry.size);
    var index = 0;
    while (total > maxCacheBytes && index < entries.length) {
      final entry = entries[index++];
      try {
        await entry.file.delete();
        total -= entry.size;
      } catch (_) {}
    }
    _usedBytes = total;
  }

  // ---------------------------------------------------------------------------
  // Custom photos + backups
  // ---------------------------------------------------------------------------

  /// Saves a user's own card photo and returns its `raritio-custom://` reference.
  Future<String?> saveCustomPhoto(String id, Uint8List bytes) async {
    if (!_started) await start();
    final dir = _photoDir;
    if (dir == null ||
        !_photoIdPattern.hasMatch(id) ||
        bytes.isEmpty ||
        bytes.length > maxImageBytes) {
      return null;
    }
    try {
      await dir.create(recursive: true);
      final file = File(p.join(dir.path, '$id.jpg'));
      final part = File('${file.path}.part');
      await part.writeAsBytes(bytes, flush: true);
      await part.rename(file.path);
      return customRef(id);
    } catch (_) {
      return null;
    }
  }

  /// Converts old data-URI custom photos in [state] to stored photo files and
  /// rewrites their `imageUri` to `raritio-custom://<id>`. Returns how many
  /// photos were migrated.
  Future<int> migrateLegacyCustomPhotos(Map<String, dynamic> state) async {
    var migrated = 0;
    Future<void> visit(Object? node) async {
      if (node is Map) {
        final image = node['imageUri'];
        if (node['customImage'] == true &&
            image is String &&
            image.startsWith('data:image/')) {
          final comma = image.indexOf(',');
          if (comma > 0) {
            try {
              final bytes = base64Decode(
                image.substring(comma + 1).replaceAll(RegExp(r'\s+'), ''),
              );
              final cardId = (node['id'] ?? '').toString();
              if (cardId.isNotEmpty &&
                  bytes.isNotEmpty &&
                  bytes.length <= maxImageBytes) {
                final id = customPhotoIdForCard(
                  cardId,
                  game: (node['game'] ?? 'pokemon').toString(),
                  language: (node['language'] ?? 'en').toString(),
                );
                final ref = await saveCustomPhoto(id, bytes);
                if (ref != null) {
                  node['imageUri'] = ref;
                  migrated += 1;
                }
              }
            } catch (_) {}
          }
        }
        for (final value in node.values) {
          await visit(value);
        }
      } else if (node is List) {
        for (final value in node) {
          await visit(value);
        }
      }
    }

    await visit(state);
    return migrated;
  }

  /// Collects every custom photo id referenced anywhere in [value].
  static Set<String> collectCustomPhotoIds(Object? value) {
    final ids = <String>{};
    void walk(Object? node) {
      if (node is Map) {
        for (final entry in node.values) {
          walk(entry);
        }
      } else if (node is List) {
        for (final entry in node) {
          walk(entry);
        }
      } else if (node is String) {
        final id = customPhotoIdOf(node);
        if (id != null) ids.add(id);
      }
    }

    walk(value);
    return ids;
  }

  /// Returns the referenced custom photos as `{id: base64(jpeg)}` for backups.
  Future<Map<String, String>> collectPhotosForBackup(Object? state) async {
    final photos = <String, String>{};
    if (_photoDir == null) await start();
    final dir = _photoDir;
    if (dir == null) return photos;
    for (final id in collectCustomPhotoIds(state)) {
      try {
        final file = File(p.join(dir.path, '$id.jpg'));
        if (await file.exists()) {
          final bytes = await file.readAsBytes();
          if (bytes.isNotEmpty && bytes.length <= maxImageBytes) {
            photos[id] = base64Encode(bytes);
          }
        }
      } catch (_) {}
    }
    return photos;
  }

  /// Writes custom photos from a backup envelope back into the photo store.
  Future<int> restorePhotosFromBackup(Object? photos) async {
    if (photos is! Map) return 0;
    await start();
    var restored = 0;
    for (final entry in photos.entries) {
      final id = entry.key.toString();
      final value = entry.value;
      if (!_photoIdPattern.hasMatch(id) || value is! String) continue;
      try {
        final bytes = base64Decode(value);
        if (bytes.isEmpty || bytes.length > maxImageBytes) continue;
        final ref = await saveCustomPhoto(id, bytes);
        if (ref != null) restored += 1;
      } catch (_) {}
    }
    return restored;
  }

  // ---------------------------------------------------------------------------
  // Stats + clearing (Settings)
  // ---------------------------------------------------------------------------

  Future<ImageCacheStats> stats() async {
    var photoBytes = 0;
    var photoCount = 0;
    final dir = _photoDir;
    if (dir != null) {
      try {
        await for (final entity in dir.list()) {
          if (entity is File && !entity.path.endsWith('.part')) {
            try {
              photoBytes += await entity.length();
              photoCount += 1;
            } catch (_) {}
          }
        }
      } catch (_) {}
    }
    return ImageCacheStats(
      usedBytes: _usedBytes,
      limitBytes: maxCacheBytes,
      photoBytes: photoBytes,
      photoCount: photoCount,
    );
  }

  /// Deletes downloaded card images (custom photos stay). Returns freed bytes.
  Future<int> clearCache() async {
    final dir = _cacheDir;
    if (dir == null) return 0;
    var freed = 0;
    try {
      await for (final entity in dir.list()) {
        if (entity is File) {
          try {
            final size = await entity.length();
            await entity.delete();
            freed += size;
          } catch (_) {}
        }
      }
    } catch (_) {}
    _usedBytes = 0;
    return freed;
  }
}
