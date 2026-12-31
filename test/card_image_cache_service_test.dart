import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:raritio/services/card_image_cache_service.dart';

const String _scryfallA =
    'https://cards.scryfall.io/normal/front/a/aa/test-a.jpg?1';
const String _scryfallB =
    'https://cards.scryfall.io/normal/front/b/bb/test-b.jpg?2';
const String _tcgdex =
    'https://assets.tcgdex.net/en/sv/sv03.5/006/high.webp';

String _encodeUrl(String url) {
  return base64Url
      .encode(utf8.encode(url))
      .replaceAll('+', '-')
      .replaceAll('/', '_')
      .replaceAll('=', '');
}

Future<({int status, Uint8List body, String type, String cache})> _get(
  String url, {
  String method = 'GET',
}) async {
  final client = HttpClient();
  try {
    final request = await client.openUrl(method, Uri.parse(url));
    final response = await request.close();
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response) {
      builder.add(chunk);
    }
    return (
      status: response.statusCode,
      body: builder.takeBytes(),
      type: response.headers.contentType?.mimeType ?? '',
      cache: response.headers.value(HttpHeaders.cacheControlHeader) ?? '',
    );
  } finally {
    client.close(force: true);
  }
}

void main() {
  late Directory tempDir;
  late CardImageCacheService service;
  late Map<String, int> calls;
  late Uint8List Function(String url) bytesFor;

  Future<void> startService({int? limit}) async {
    service = CardImageCacheService(
      baseDir: tempDir,
      maxCacheBytes: limit ?? 500 * 1024 * 1024,
      downloader: (uri) async {
        final url = uri.toString();
        calls[url] = (calls[url] ?? 0) + 1;
        final bytes = bytesFor(url);
        if (bytes.isEmpty) return null;
        return DownloadedImage(bytes, url.endsWith('.webp') ? 'image/webp' : 'image/jpeg');
      },
    );
    await service.start();
  }

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('raritio_img_cache_test_');
    calls = {};
    bytesFor = (url) => Uint8List.fromList(List<int>.generate(64, (i) => i));
  });

  tearDown(() async {
    await service.stop();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test('allowed CDN URLs are downloaded once and then served from disk', () async {
    await startService();
    expect(service.isRunning, isTrue);
    expect(service.baseUrl, startsWith('http://127.0.0.1:'));

    final first = await _get('${service.baseUrl}/remote/${_encodeUrl(_scryfallA)}');
    expect(first.status, 200);
    expect(first.type, 'image/jpeg');
    expect(first.cache, 'no-store');
    expect(first.body, bytesFor(_scryfallA));
    expect(calls[_scryfallA], 1);

    final second = await _get('${service.baseUrl}/remote/${_encodeUrl(_scryfallA)}');
    expect(second.status, 200);
    expect(second.body, first.body);
    expect(calls[_scryfallA], 1, reason: 'second hit must come from disk cache');

    final head = await _get(
      '${service.baseUrl}/remote/${_encodeUrl(_scryfallA)}',
      method: 'HEAD',
    );
    expect(head.status, 200);
    expect(head.body, isEmpty);
  });

  test('webp images from TCGdex keep their content type', () async {
    await startService();
    final response = await _get('${service.baseUrl}/remote/${_encodeUrl(_tcgdex)}');
    expect(response.status, 200);
    expect(response.type, 'image/webp');
    expect(response.body, bytesFor(_tcgdex));
  });

  test('the loopback server rejects bad tokens, hosts and URLs', () async {
    await startService();
    final base = service.baseUrl;
    final origin = base.substring(0, base.lastIndexOf('/'));
    final token = base.substring(base.lastIndexOf('/') + 1);

    final noToken = await _get('$origin/remote/${_encodeUrl(_scryfallA)}');
    expect(noToken.status, 403);
    final zeros = '0' * token.length;
    final wrongToken = await _get(
      '$origin/$zeros/remote/${_encodeUrl(_scryfallA)}',
    );
    expect(wrongToken.status, 403);

    final foreignHost = await _get(
      '$base/remote/${_encodeUrl('https://evil.example.com/card.png')}',
    );
    expect(foreignHost.status, 403);
    final httpUrl = await _get(
      '$base/remote/${_encodeUrl('http://cards.scryfall.io/normal/front/a.jpg')}',
    );
    expect(httpUrl.status, 403);
    final weirdPort = await _get(
      '$base/remote/${_encodeUrl('https://cards.scryfall.io:8443/a.jpg')}',
    );
    expect(weirdPort.status, 403);
    final malformed = await _get('$base/remote/%%%not-base64');
    expect(malformed.status, 400);
    expect(calls, isEmpty, reason: 'rejected URLs must never be downloaded');

    final post = await _get('$base/remote/${_encodeUrl(_scryfallA)}', method: 'POST');
    expect(post.status, 405);
  });

  test('failed downloads are not cached', () async {
    await startService();
    bytesFor = (_) => Uint8List(0);
    final failed = await _get('${service.baseUrl}/remote/${_encodeUrl(_scryfallA)}');
    expect(failed.status, 404);
    expect(calls[_scryfallA], 1);

    bytesFor = (url) => Uint8List.fromList([1, 2, 3, 4]);
    final retried = await _get('${service.baseUrl}/remote/${_encodeUrl(_scryfallA)}');
    expect(retried.status, 200);
    expect(retried.body, [1, 2, 3, 4]);
    expect(calls[_scryfallA], 2);
  });

  test('least recently used images are pruned above the byte limit', () async {
    await startService(limit: 100);
    bytesFor = (_) => Uint8List.fromList(List<int>.filled(60, 7));

    for (final url in [_scryfallA, _scryfallB, _tcgdex]) {
      final response = await _get('${service.baseUrl}/remote/${_encodeUrl(url)}');
      expect(response.status, 200);
    }
    final cacheDir = Directory('${tempDir.path}${Platform.pathSeparator}image_cache');
    File fileFor(String url, String ext) {
      final key = sha256.convert(utf8.encode(url)).toString();
      return File('${cacheDir.path}${Platform.pathSeparator}$key$ext');
    }

    final fileA = fileFor(_scryfallA, '.jpg');
    final fileB = fileFor(_scryfallB, '.jpg');
    final fileC = fileFor(_tcgdex, '.webp');
    expect(fileA.existsSync(), isTrue);
    expect(fileB.existsSync(), isTrue);
    expect(fileC.existsSync(), isTrue);
    final now = DateTime.now();
    // A is oldest, B middle, C newest.
    await fileA.setLastModified(now.subtract(const Duration(minutes: 3)));
    await fileB.setLastModified(now.subtract(const Duration(minutes: 2)));
    await fileC.setLastModified(now.subtract(const Duration(minutes: 1)));

    await service.prune();
    // 3 x 60 bytes > 100: both A and B have to go, only the newest C stays.
    expect(fileA.existsSync(), isFalse);
    expect(fileB.existsSync(), isFalse);
    expect(fileC.existsSync(), isTrue);
    expect(service.usedBytes, 60);

    // C is still a cache hit, A is downloaded again.
    final hitC = await _get('${service.baseUrl}/remote/${_encodeUrl(_tcgdex)}');
    expect(hitC.status, 200);
    expect(calls[_tcgdex], 1);

    final missA = await _get('${service.baseUrl}/remote/${_encodeUrl(_scryfallA)}');
    expect(missA.status, 200);
    expect(calls[_scryfallA], 2);
  });

  test('custom card photos are stored, served and never evicted by pruning', () async {
    await startService(limit: 10);
    final id = CardImageCacheService.customPhotoIdForCard('sv3pt5-94');
    final photo = Uint8List.fromList(List<int>.generate(500, (i) => i % 251));
    final ref = await service.saveCustomPhoto(id, photo);
    expect(ref, 'raritio-custom://$id');

    final served = await _get('${service.baseUrl}/photo/$id');
    expect(served.status, 200);
    expect(served.type, 'image/jpeg');
    expect(served.cache, 'no-store');
    expect(served.body, photo);

    // A tiny remote cache limit must not delete user photos.
    bytesFor = (_) => Uint8List.fromList(List<int>.filled(60, 1));
    final remote = await _get('${service.baseUrl}/remote/${_encodeUrl(_scryfallA)}');
    expect(remote.status, 200);
    await service.prune();
    final stillThere = await _get('${service.baseUrl}/photo/$id');
    expect(stillThere.status, 200);
    expect(stillThere.body, photo);

    // Invalid ids cannot escape the photo folder.
    final traversal = await _get('${service.baseUrl}/photo/..%2F..%2Fsecret');
    expect(traversal.status, 404);
    final unknown = await _get('${service.baseUrl}/photo/${'a' * 24}');
    expect(unknown.status, 404);
    final badId = await service.saveCustomPhoto('../evil', photo);
    expect(badId, isNull);
    final tooLarge = await service.saveCustomPhoto(id, Uint8List(0));
    expect(tooLarge, isNull);
  });

  test('legacy data-URI custom photos are migrated into the photo store', () async {
    await startService();
    final photo = Uint8List.fromList(List<int>.generate(120, (i) => i));
    final state = <String, dynamic>{
      'binders': [
        {
          'id': 'b1',
          'cards': [
            {
              'id': 'sv3pt5-94',
              'game': 'pokemon',
              'language': 'en',
              'customImage': true,
              'imageUri': 'data:image/jpeg;base64,${base64Encode(photo)}',
            },
          ],
        },
      ],
    };
    final migrated = await service.migrateLegacyCustomPhotos(state);
    expect(migrated, 1);
    final card =
        (((state['binders'] as List).first as Map)['cards'] as List)[0] as Map;
    final id = CardImageCacheService.customPhotoIdForCard('sv3pt5-94');
    expect(card['imageUri'], 'raritio-custom://$id');
    expect(card['customImage'], isTrue);

    final served = await _get('${service.baseUrl}/photo/$id');
    expect(served.status, 200);
    expect(served.body, photo);

    // Running the migration again is a no-op.
    expect(await service.migrateLegacyCustomPhotos(state), 0);
  });

  test('custom photos travel in backups and are restored on another phone', () async {
    await startService();
    final id = CardImageCacheService.customPhotoIdForCard('sv3pt5-151');
    final photo = Uint8List.fromList(List<int>.generate(80, (i) => 255 - i));
    await service.saveCustomPhoto(id, photo);
    final state = <String, dynamic>{
      'binders': [
        {
          'cards': [
            {'id': 'sv3pt5-151', 'imageUri': 'raritio-custom://$id', 'customImage': true},
          ],
        },
        {
          'cards': [
            {'id': 'other', 'imageUri': 'raritio-custom://${'b' * 24}'},
          ],
        },
      ],
    };
    expect(
      CardImageCacheService.collectCustomPhotoIds(state),
      {id, 'b' * 24},
    );
    final photos = await service.collectPhotosForBackup(state);
    expect(photos.keys.toList(), [id]);
    expect(base64Decode(photos[id]!), photo);

    // Restore on a second phone (separate base dir + fresh service).
    await service.stop();
    final otherDir = await Directory.systemTemp.createTemp('raritio_img_restore_');
    final other = CardImageCacheService(baseDir: otherDir);
    try {
      await other.start();
      final restored = await other.restorePhotosFromBackup({
        ...photos,
        '../../evil': 'AAAA',
        'c' * 24: 'not-base64!!',
      });
      expect(restored, 1);
      final served = await _get('${other.baseUrl}/photo/$id');
      expect(served.status, 200);
      expect(served.body, photo);
      final stats = await other.stats();
      expect(stats.photoCount, 1);
      expect(stats.photoBytes, photo.length);
      await other.stop();
    } finally {
      // Re-create a stopped service so tearDown has something to stop.
      service = CardImageCacheService(baseDir: tempDir);
      try {
        await otherDir.delete(recursive: true);
      } catch (_) {}
    }
  });

  test('whitelist accepts only https card CDNs on the default port', () {
    for (final url in [
      'https://images.pokemontcg.io/sv3pt5/94_hires.png',
      'https://assets.tcgdex.net/en/sv/sv03.5/006/high.webp',
      'https://cards.scryfall.io/normal/front/7/6/card.jpg?1783903008',
      'https://product-images.tcgplayer.com/fit-in/600x600/123.jpg',
    ]) {
      expect(CardImageCacheService.isAllowedImageUrl(Uri.parse(url)), isTrue, reason: url);
    }
    for (final url in [
      'http://images.pokemontcg.io/sv3pt5/94.png',
      'https://images.pokemontcg.io.evil.example/94.png',
      'https://images.pokemontcg.io:8443/94.png',
      'https://user@images.pokemontcg.io/94.png',
      'https://example.com/94.png',
      'file:///sdcard/94.png',
    ]) {
      expect(CardImageCacheService.isAllowedImageUrl(Uri.parse(url)), isFalse, reason: url);
    }
  });

  test('clear cache removes downloaded images but keeps custom photos', () async {
    await startService();
    final id = CardImageCacheService.customPhotoIdForCard('sv3pt5-25');
    await service.saveCustomPhoto(id, Uint8List.fromList([1, 2, 3]));
    await _get('${service.baseUrl}/remote/${_encodeUrl(_scryfallA)}');
    expect(service.usedBytes, greaterThan(0));
    final freed = await service.clearCache();
    expect(freed, greaterThan(0));
    expect(service.usedBytes, 0);
    final stats = await service.stats();
    expect(stats.usedBytes, 0);
    expect(stats.photoCount, 1);
    final photo = await _get('${service.baseUrl}/photo/$id');
    expect(photo.status, 200);
    final image = await _get('${service.baseUrl}/remote/${_encodeUrl(_scryfallA)}');
    expect(image.status, 200);
    expect(calls[_scryfallA], 2);
  });
}
