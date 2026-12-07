import 'dart:io';

final bool useYouTubeEmbed =
    Platform.isIOS || const bool.fromEnvironment('PHAMIJAM_YOUTUBE_EMBED');
final bool downloadsSupported = !useYouTubeEmbed;
final bool crossfadeSupported = !useYouTubeEmbed;
