import 'package:phamijam/models/track.dart';

class Playlist {
  final String id;
  final String title;
  final String subtitle;
  final String description;
  final String thumbnailUrl;
  final String? customCoverUrl;
  final List<Track> tracks;
  final bool isFromYoutube;
  final bool isPinned;
  final bool isOwnedByUser;
  final int itemCount;
  final String privacyStatus;

  const Playlist({
    required this.id,
    required this.title,
    required this.subtitle,
    this.description = '',
    required this.thumbnailUrl,
    this.customCoverUrl,
    this.tracks = const [],
    this.isFromYoutube = true,
    this.isPinned = false,
    this.isOwnedByUser = true,
    int? itemCount,
    this.privacyStatus = 'public',
  }) : itemCount = itemCount ?? tracks.length;

  bool get isPrivate => privacyStatus == 'private';

  bool get isMixed => id.startsWith('mixed-');

  String get coverImageUrl =>
      (customCoverUrl != null && customCoverUrl!.isNotEmpty)
      ? customCoverUrl!
      : thumbnailUrl;

  Playlist copyWith({
    String? title,
    String? subtitle,
    String? description,
    String? customCoverUrl,
    bool clearCustomCover = false,
    List<Track>? tracks,
    int? itemCount,
    bool? isPinned,
    String? privacyStatus,
  }) => Playlist(
    id: id,
    title: title ?? this.title,
    subtitle: subtitle ?? this.subtitle,
    description: description ?? this.description,
    thumbnailUrl: thumbnailUrl,
    customCoverUrl: clearCustomCover
        ? null
        : (customCoverUrl ?? this.customCoverUrl),
    tracks: tracks ?? this.tracks,
    isFromYoutube: isFromYoutube,
    isPinned: isPinned ?? this.isPinned,
    isOwnedByUser: isOwnedByUser,
    itemCount: itemCount ?? this.itemCount,
    privacyStatus: privacyStatus ?? this.privacyStatus,
  );
}
