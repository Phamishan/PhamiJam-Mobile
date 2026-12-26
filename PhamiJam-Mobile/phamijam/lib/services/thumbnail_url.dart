final RegExp _googleSize = RegExp(r'^(w\d+-h\d+|s\d+)');
final RegExp _ytimgSmall = RegExp(r'/(default|mqdefault)\.jpg$');

String hiResThumbnail(String url, {int size = 1080}) {
  if (url.isEmpty) return url;
  final uri = Uri.tryParse(url);
  if (uri == null) return url;
  final host = uri.host;

  if (host.endsWith('googleusercontent.com') || host.endsWith('ggpht.com')) {
    final eq = url.lastIndexOf('=');
    if (eq == -1) return url;
    final params = url.substring(eq + 1);
    final match = _googleSize.firstMatch(params);
    if (match == null) return url;
    final resized = match.group(1)!.startsWith('s')
        ? 's$size'
        : 'w$size-h$size';
    return '${url.substring(0, eq + 1)}$resized${params.substring(match.end)}';
  }

  if (host.endsWith('ytimg.com') && _ytimgSmall.hasMatch(uri.path)) {
    return uri
        .replace(
          path: uri.path.replaceFirst(_ytimgSmall, '/hqdefault.jpg'),
          query: '',
        )
        .toString()
        .replaceFirst(RegExp(r'\?$'), '');
  }
  return url;
}

final RegExp _letterboxedYouTube = RegExp(
  r'^https?://i\d*\.ytimg\.com/vi(?:_webp)?/[^/?]+/'
  r'(?:default|hqdefault|sddefault|0)\.(?:jpg|webp)$',
);

bool isLetterboxedYouTube(String url) => _letterboxedYouTube.hasMatch(url);
