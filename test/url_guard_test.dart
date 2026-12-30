import 'package:flutter_test/flutter_test.dart';
import 'package:raritio/services/update_service.dart';
import 'package:raritio/utils/url_guard.dart';

void main() {
  group('WebView navigation guard', () {
    test('allows only the bundled app page and about:blank', () {
      expect(
        isAllowedAppAssetUrl(
          'file:///android_asset/flutter_assets/assets/web_assets/index.html',
        ),
        isTrue,
      );
      expect(
        isAllowedAppAssetUrl(
          'file:///android_asset/assets/web_assets/index.html',
        ),
        isTrue,
      );
      expect(
        isAllowedAppAssetUrl(
          'file:///android_asset/flutter_assets/assets/web_assets/index.html#binder',
        ),
        isTrue,
      );
      expect(isAllowedAppAssetUrl('about:blank'), isTrue);
    });

    test('blocks other file, content, intent and javascript URLs', () {
      expect(isAllowedAppAssetUrl('file:///etc/passwd'), isFalse);
      expect(
        isAllowedAppAssetUrl(
          'file:///android_asset/flutter_assets/assets/web_assets/other.html',
        ),
        isFalse,
      );
      expect(isAllowedAppAssetUrl('content://com.example.provider/x'), isFalse);
      expect(isAllowedAppAssetUrl('intent://scan/#Intent;scheme=zxing;end'), isFalse);
      expect(isAllowedAppAssetUrl('javascript:alert(1)'), isFalse);
      expect(isAllowedAppAssetUrl('https://example.com/'), isFalse);
      expect(isAllowedAppAssetUrl('data:text/html,<script>alert(1)</script>'), isFalse);
      expect(isAllowedAppAssetUrl('not a url'), isFalse);
    });
  });

  group('HTTPS URL guard', () {
    test('accepts https URLs with a host and rejects cleartext', () {
      expect(isHttpsUrl('https://zdenoiva.github.io/raritio/'), isTrue);
      expect(isHttpsUrl('http://example.com/path?q=1'), isFalse);
    });

    test('rejects non-https schemes and missing hosts', () {
      expect(isHttpsUrl('javascript:alert(1)'), isFalse);
      expect(isHttpsUrl('file:///etc/passwd'), isFalse);
      expect(isHttpsUrl('intent://x'), isFalse);
      expect(isHttpsUrl('https://'), isFalse);
      expect(isHttpsUrl(''), isFalse);
    });
  });

  group('Release update validation', () {
    UpdateInfo validInfo({
      String version = '0.9.0',
      int versionCode = 900,
      String apkUrl =
          'https://github.com/zdenoiva/raritio/releases/download/v0.9.0/raritio-0.9.0.apk',
      String sha256 =
          'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
      int size = 120 * 1024 * 1024,
    }) {
      return UpdateInfo(
        version: version,
        versionCode: versionCode,
        apkUrl: apkUrl,
        sha256: sha256,
        changelog: const [],
        size: size,
      );
    }

    test('accepts the expected GitHub release metadata', () {
      expect(isValidUpdateInfo(validInfo()), isTrue);
    });

    test('rejects untrusted hosts, http URLs and non-release paths', () {
      expect(
        isValidUpdateInfo(
          validInfo(
            apkUrl: 'https://evil.example.com/raritio-0.9.0.apk',
          ),
        ),
        isFalse,
      );
      expect(
        isValidUpdateInfo(
          validInfo(
            apkUrl:
                'http://github.com/zdenoiva/raritio/releases/download/v0.9.0/raritio.apk',
          ),
        ),
        isFalse,
      );
      expect(
        isValidUpdateInfo(
          validInfo(
            apkUrl: 'https://github.com/other/repo/releases/download/v0.9.0/a.apk',
          ),
        ),
        isFalse,
      );
    });

    test('rejects bad version, hash and size values', () {
      expect(isValidUpdateInfo(validInfo(version: '../0.9.0')), isFalse);
      expect(isValidUpdateInfo(validInfo(versionCode: 0)), isFalse);
      expect(isValidUpdateInfo(validInfo(sha256: 'abc')), isFalse);
      expect(isValidUpdateInfo(validInfo(sha256: 'z' * 64)), isFalse);
      expect(isValidUpdateInfo(validInfo(size: 0)), isFalse);
      expect(
        isValidUpdateInfo(validInfo(size: UpdateService.maxApkBytes + 1)),
        isFalse,
      );
    });
  });

  test('trusted release URL requires https GitHub Raritio release path', () {
    expect(
      isTrustedReleaseUrl(
        'https://github.com/zdenoiva/raritio/releases/download/v0.8.19/raritio-0.8.19.apk',
      ),
      isTrue,
    );
    expect(
      isTrustedReleaseUrl(
        'https://github.com/zdenoiva/raritio/releases/download/../../evil',
      ),
      isFalse,
    );
    expect(
      isTrustedReleaseUrl('https://raw.githubusercontent.com/zdenoiva/raritio/main/latest.json'),
      isFalse,
    );
    expect(isTrustedReleaseUrl('ftp://github.com/zdenoiva/raritio/releases/download/x'), isFalse);
  });
}
