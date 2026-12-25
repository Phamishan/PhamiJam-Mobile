import 'package:flutter/material.dart';
import 'package:phamijam/widgets/app_menu_item.dart';
import 'package:phamijam/components/app_flushbar.dart';
import 'package:phamijam/models/friend.dart';
import 'package:phamijam/models/friend_request.dart';
import 'package:phamijam/pages/friend_activity_page.dart';
import 'package:phamijam/pages/friend_profile_page.dart';
import 'package:phamijam/pages/search_profiles_page.dart';
import 'package:phamijam/providers/friends_provider.dart';
import 'package:phamijam/providers/player_provider.dart';
import 'package:phamijam/services/listen_along_service.dart';
import 'package:phamijam/services/presence_service.dart';
import 'package:provider/provider.dart';
import 'package:phamijam/services/log_service.dart';
import 'package:phamijam/services/artist_name.dart';

class FriendsPage extends StatelessWidget {
  const FriendsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final friendsProvider = context.watch<FriendsProvider>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Friends'),
        actions: [
          IconButton(
            icon: const Icon(Icons.dynamic_feed_rounded),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const FriendActivityPage()),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.person_search_rounded),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SearchProfilesPage()),
            ),
          ),
        ],
      ),
      body: !friendsProvider.hasLoadedOnce
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                _Section(
                  title: 'Requests received',
                  children: friendsProvider.received
                      .map((r) => _ReceivedRequestTile(request: r))
                      .toList(),
                ),
                _Section(
                  title: 'Requests sent',
                  children: friendsProvider.sent
                      .map((r) => _SentRequestTile(request: r))
                      .toList(),
                ),
                _Section(
                  title: 'Friends',
                  children: friendsProvider.friends.isEmpty
                      ? [
                          const _EmptyHint(
                            text:
                                "You don't have any friends yet - share your "
                                'profile link from the Profile tab to add some.',
                          ),
                        ]
                      : friendsProvider.friends
                            .map((f) => _FriendTile(friend: f))
                            .toList(),
                ),
              ],
            ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(color: colorScheme.onSurface),
          ),
          const SizedBox(height: 4),
          ...children,
        ],
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({this.photoUrl, this.online});

  final String? photoUrl;
  final bool? online;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final avatar = CircleAvatar(
      backgroundColor: colorScheme.primary,
      backgroundImage: (photoUrl != null && photoUrl!.isNotEmpty)
          ? NetworkImage(photoUrl!)
          : null,
      child: (photoUrl == null || photoUrl!.isEmpty)
          ? Icon(Icons.person_rounded, color: colorScheme.onPrimary)
          : null,
    );
    if (online == null) return avatar;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        avatar,
        Positioned(
          right: -1,
          bottom: -1,
          child: Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: online! ? Colors.green : colorScheme.outlineVariant,
              border: Border.all(color: colorScheme.surface, width: 2),
            ),
          ),
        ),
      ],
    );
  }
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        text,
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant),
      ),
    );
  }
}

class _ReceivedRequestTile extends StatefulWidget {
  const _ReceivedRequestTile({required this.request});

  final FriendRequest request;

  @override
  State<_ReceivedRequestTile> createState() => _ReceivedRequestTileState();
}

class _ReceivedRequestTileState extends State<_ReceivedRequestTile> {
  bool _busy = false;

  Future<void> _respond(bool accept) async {
    setState(() => _busy = true);
    final provider = context.read<FriendsProvider>();
    try {
      if (accept) {
        await provider.acceptFriendRequest(widget.request);
      } else {
        await provider.declineFriendRequest(widget.request.otherUid);
      }
    } catch (error) {
      Log.e('friends', 'respond failed', error);
      if (mounted) {
        AppFlushbar.error(context, "Couldn't respond to request: $error");
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: _Avatar(photoUrl: widget.request.otherPhotoUrl),
      title: Text(widget.request.otherDisplayName),
      subtitle: const Text('Wants to be friends'),
      trailing: _busy
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.check_circle_rounded),
                  color: Colors.green,
                  onPressed: () => _respond(true),
                ),
                IconButton(
                  icon: const Icon(Icons.cancel_rounded),
                  onPressed: () => _respond(false),
                ),
              ],
            ),
    );
  }
}

class _SentRequestTile extends StatefulWidget {
  const _SentRequestTile({required this.request});

  final FriendRequest request;

  @override
  State<_SentRequestTile> createState() => _SentRequestTileState();
}

class _SentRequestTileState extends State<_SentRequestTile> {
  bool _busy = false;

  Future<void> _cancel() async {
    setState(() => _busy = true);
    try {
      await context.read<FriendsProvider>().cancelSentRequest(
        widget.request.otherUid,
      );
    } catch (error) {
      Log.e('friends', 'cancel failed', error);
      if (mounted) {
        AppFlushbar.error(context, "Couldn't cancel request: $error");
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: _Avatar(photoUrl: widget.request.otherPhotoUrl),
      title: Text(widget.request.otherDisplayName),
      subtitle: const Text('Request sent'),
      trailing: _busy
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : TextButton(onPressed: _cancel, child: const Text('Cancel')),
    );
  }
}

class _FriendTile extends StatelessWidget {
  const _FriendTile({required this.friend});

  final Friend friend;

  Future<void> _unfriend(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove friend?'),
        content: Text(
          'You and ${friend.displayName} will no longer be friends.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await context.read<FriendsProvider>().unfriend(friend.uid);
    } catch (error) {
      Log.e('friends', 'unfriend failed', error);
      if (context.mounted) {
        AppFlushbar.error(context, "Couldn't remove friend: $error");
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return StreamBuilder<FriendPresence>(
      stream: PresenceService.watchPresence(friend.uid),
      initialData: FriendPresence.offline,
      builder: (context, presenceSnapshot) {
        final presence = presenceSnapshot.data ?? FriendPresence.offline;

        return StreamBuilder<FriendNowPlaying?>(
          stream: ListenAlongService.watchFriendNowPlaying(friend.uid),
          builder: (context, nowPlayingSnapshot) {
            final nowPlaying = nowPlayingSnapshot.data;
            final isActivelyPlaying =
                presence.online &&
                nowPlaying != null &&
                nowPlaying.isLive &&
                nowPlaying.isPlaying &&
                nowPlaying.currentTrack != null;

            String subtitle;
            if (isActivelyPlaying) {
              final track = nowPlaying.currentTrack!;
              subtitle = track.title.isEmpty
                  ? 'Listening to music'
                  : 'Listening to ${track.title}${track.artist.isEmpty ? '' : ' · ${cleanArtistName(track.artist)}'}';
            } else {
              subtitle = presence.online ? 'Online' : 'Offline';
            }

            return ListTile(
              contentPadding: EdgeInsets.zero,
              leading: _Avatar(
                photoUrl: friend.photoUrl,
                online: presence.online,
              ),
              title: Text(friend.displayName),
              subtitle: Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: isActivelyPlaying
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                ),
              ),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => FriendProfilePage(uid: friend.uid),
                ),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isActivelyPlaying)
                    Consumer<PlayerProvider>(
                      builder: (context, player, _) {
                        final isListeningToThisFriend =
                            player.isListeningAlong &&
                            player.listenAlongFriendUid == friend.uid;
                        return IconButton(
                          icon: Icon(
                            isListeningToThisFriend
                                ? Icons.headphones_rounded
                                : Icons.headphones_outlined,
                            color: isListeningToThisFriend
                                ? colorScheme.primary
                                : null,
                          ),
                          onPressed: () {
                            if (isListeningToThisFriend) {
                              player.stopListenAlong();
                            } else {
                              player.startListenAlong(
                                friend.uid,
                                friendDisplayName: friend.displayName,
                              );
                            }
                          },
                        );
                      },
                    ),
                  PopupMenuButton<String>(
                    tooltip: '',
                    onSelected: (value) {
                      if (value == 'unfriend') _unfriend(context);
                    },
                    itemBuilder: (context) => const [
                      AppMenuItem(
                        value: 'unfriend',
                        child: Text('Remove friend'),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
