/// URL validation helpers shared by the app WebView and the update downloader.
library;

/// True only for https URLs with a non-empty host.
///
/// Cleartext links are rejected everywhere: the WebView, the isolated
/// in-app browser and the system browser hand-off.
bool isHttpsUrl(String rawUrl) {
  final uri = Uri.tryParse(rawUrl.trim());
  return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;
}

/// True only for the bundled Raritio page loaded into the main WebView.
///
/// Everything else (file://, content://, intent://, javascript:, other
/// https/http pages) must never navigate inside the privileged WebView that
/// exposes the flutterBridge JavaScript channel.
bool isAllowedAppAssetUrl(String rawUrl) {
  final uri = Uri.tryParse(rawUrl.trim());
  if (uri == null) return false;
  if (uri.scheme == 'about') {
    return uri.toString() == 'about:blank';
  }
  if (uri.scheme != 'file') return false;
  final path = uri.path.toLowerCase();
  return path.endsWith('/flutter_assets/assets/web_assets/index.html') ||
      path.endsWith('/assets/web_assets/index.html');
}

/// APK updates may only be downloaded from Raritio's GitHub releases.
bool isTrustedReleaseUrl(String rawUrl) {
  final uri = Uri.tryParse(rawUrl.trim());
  if (uri == null || uri.scheme != 'https') return false;
  if (uri.host.toLowerCase() != 'github.com') return false;
  final path = uri.path.toLowerCase();
  return path.startsWith('/zdenoiva/raritio/releases/download/');
}
