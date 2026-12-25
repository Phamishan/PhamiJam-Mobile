import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:phamijam/components/app_flushbar.dart';
import 'package:phamijam/components/changelog_dialog.dart';
import 'package:phamijam/pages/connect_drive_folder_page.dart';
import 'package:phamijam/pages/downloads_page.dart';
import 'package:phamijam/pages/edited_songs_page.dart';
import 'package:phamijam/pages/manage_playlist_visibility_page.dart';
import 'package:phamijam/pages/jamstats_page.dart';
import 'package:phamijam/providers/edited_songs_provider.dart';
import 'package:phamijam/providers/friends_provider.dart';
import 'package:phamijam/providers/library_provider.dart';
import 'package:phamijam/providers/player_provider.dart';
import 'package:phamijam/providers/settings_provider.dart';
import 'package:phamijam/providers/theme_provider.dart';
import 'package:phamijam/services/account_deletion_service.dart';
import 'package:phamijam/services/download_service.dart';
import 'package:phamijam/services/drive_folder_service.dart';
import 'package:phamijam/services/google_auth_service.dart';
import 'package:phamijam/services/google_drive_auth_service.dart';
import 'package:path_provider/path_provider.dart';
import 'package:phamijam/services/log_service.dart';
import 'package:phamijam/services/presence_service.dart';
import 'package:phamijam/services/push_notification_service.dart';
import 'package:phamijam/theme/app_theme.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

const String _logSubmissionEmail = 'phamishan@phamishan.dk';
const int _maxLogEmailBodyChars = 1800;

class _AccentPreset {
  final Color color;
  final String name;
  const _AccentPreset(this.color, this.name);
}

const List<_AccentPreset> _accentColorPresets = [
  _AccentPreset(Color(0xFFE53935), 'Red'),
  _AccentPreset(Color(0xFFF4511E), 'Orange'),
  _AccentPreset(Color(0xFF43A047), 'Green'),
  _AccentPreset(Color(0xFF00897B), 'Teal'),
  _AccentPreset(Color(0xFF1E88E5), 'Blue'),
  _AccentPreset(Color(0xFF5E35B1), 'Indigo'),
  _AccentPreset(Color(0xFF8E24AA), 'Purple'),
  _AccentPreset(Color(0xFFD81B60), 'Pink'),
];

Color? _parseHexColor(String input) {
  var hex = input.trim().replaceFirst('#', '');
  if (hex.length == 6) hex = 'FF$hex';
  if (hex.length != 8) return null;
  final value = int.tryParse(hex, radix: 16);
  if (value == null) return null;
  return Color(value);
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _signingOut = false;
  bool _deletingAccount = false;
  String _version = '';

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform().then((info) {
      if (mounted) setState(() => _version = info.version);
    });
  }

  Widget _buildAccentColorSwatch({
    required Color displayColor,
    required String label,
    required bool selected,
    required VoidCallback onTap,
    required ColorScheme colorScheme,
    IconData? icon,
  }) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: displayColor,
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? colorScheme.onSurface : Colors.transparent,
                  width: 2,
                ),
              ),
              child: icon != null
                  ? Icon(icon, size: 16, color: Colors.white)
                  : (selected
                        ? const Icon(
                            Icons.check_rounded,
                            size: 16,
                            color: Colors.white,
                          )
                        : null),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAccentColorPicker(ColorScheme colorScheme) {
    return Consumer<ThemeProvider>(
      builder: (context, themeProvider, _) {
        final current = themeProvider.accentColor;
        final isCustom =
            current != null &&
            !_accentColorPresets.any((preset) => preset.color == current);
        return Wrap(
          spacing: 2,
          runSpacing: 2,
          children: [
            _buildAccentColorSwatch(
              displayColor: kBrandGold,
              label: 'Gold (default)',
              selected: current == null,
              onTap: () => themeProvider.setAccentColor(null),
              colorScheme: colorScheme,
            ),
            for (final preset in _accentColorPresets)
              _buildAccentColorSwatch(
                displayColor: preset.color,
                label: preset.name,
                selected: current == preset.color,
                onTap: () => themeProvider.setAccentColor(preset.color),
                colorScheme: colorScheme,
              ),
            _buildAccentColorSwatch(
              displayColor: isCustom
                  ? current
                  : colorScheme.onSurface.withValues(alpha: 0.12),
              label: 'Custom color',
              selected: isCustom,
              icon: isCustom ? null : Icons.colorize_rounded,
              onTap: () => _showCustomColorDialog(
                themeProvider,
                isCustom ? current : null,
              ),
              colorScheme: colorScheme,
            ),
          ],
        );
      },
    );
  }

  Future<void> _showCustomColorDialog(
    ThemeProvider themeProvider,
    Color? initial,
  ) async {
    final controller = TextEditingController(
      text: initial != null
          ? '#${initial.toARGB32().toRadixString(16).substring(2).toUpperCase()}'
          : '',
    );
    Color? preview = initial;
    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) {
          return StatefulBuilder(
            builder: (context, setDialogState) {
              final colorScheme = Theme.of(context).colorScheme;
              return AlertDialog(
                title: const Text('Custom accent color'),
                content: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: preview ?? colorScheme.surfaceContainerHighest,
                        shape: BoxShape.circle,
                        border: Border.all(color: colorScheme.onSurfaceVariant),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: controller,
                        autofocus: true,
                        textCapitalization: TextCapitalization.characters,
                        decoration: const InputDecoration(
                          labelText: 'Hex color',
                          hintText: '#DBA43A',
                        ),
                        onChanged: (value) {
                          setDialogState(() => preview = _parseHexColor(value));
                        },
                      ),
                    ),
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    child: const Text('Cancel'),
                  ),
                  TextButton(
                    onPressed: preview == null
                        ? null
                        : () {
                            themeProvider.setAccentColor(preview);
                            Navigator.of(dialogContext).pop();
                          },
                    child: const Text('Apply'),
                  ),
                ],
              );
            },
          );
        },
      );
    } finally {
      controller.dispose();
    }
  }

  void _showDriveInfo() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Google Drive folder'),
        content: const Text(
          'Connect a folder in your Google Drive to play your own music in '
          "PhamiJam. Drop audio files into that folder using Drive's own "
          'apps, and PhamiJam reads them to build your library.\n\n'
          'There are two ways to connect:\n\n'
          '• Create a folder for me - PhamiJam finds or creates a folder '
          'named "PhamiJam" in your Drive automatically.\n\n'
          '• Insert a share link - paste a link to a folder you already '
          'have, shared as "Anyone with the link".',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }

  static String _videoQualityLabel(VideoQuality quality) {
    switch (quality) {
      case VideoQuality.standard:
        return 'Standard (360p)';
      case VideoQuality.high:
        return "High (YouTube's player, up to 1080p)";
    }
  }

  Future<void> _pickVideoQuality(SettingsProvider settings) async {
    final picked = await showDialog<VideoQuality>(
      context: context,
      builder: (dialogContext) {
        Widget option(VideoQuality quality, String description) {
          final selected = settings.videoQuality == quality;
          return ListTile(
            leading: Icon(
              selected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_unchecked_rounded,
            ),
            title: Text(_videoQualityLabel(quality)),
            subtitle: Text(description),
            onTap: () => Navigator.of(dialogContext).pop(quality),
          );
        }

        return AlertDialog(
          title: const Text('Video quality'),
          contentPadding: const EdgeInsets.fromLTRB(8, 16, 8, 0),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              option(
                VideoQuality.standard,
                "PhamiJam's own video player. Works for every video.",
              ),
              option(
                VideoQuality.high,
                "Sharper video from YouTube's player. Some videos can't be "
                'shown there; those use standard quality instead.',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
          ],
        );
      },
    );
    if (picked != null) await settings.setVideoQuality(picked);
  }

  Future<void> _openDriveFolderSettings() async {
    if (!context.read<LibraryProvider>().hasConnectedDriveFolder) {
      await _connectDriveFolder();
      return;
    }
    final colorScheme = Theme.of(context).colorScheme;
    final choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Google Drive folder'),
        content: Text(
          'Connected · ${context.read<LibraryProvider>().localFiles.length} songs\n\n'
          'Disconnecting removes the folder from PhamiJam on all your '
          'devices. Your files stay in Google Drive, and you can connect '
          'again any time.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop('disconnect'),
            style: TextButton.styleFrom(foregroundColor: colorScheme.error),
            child: const Text('Disconnect'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop('change'),
            child: const Text('Change folder'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (choice == 'change') {
      await _connectDriveFolder();
    } else if (choice == 'disconnect') {
      await _disconnectDriveFolder();
    }
  }

  Future<void> _disconnectDriveFolder() async {
    Log.i('drive', 'disconnecting Drive folder from settings');
    try {
      await DriveFolderService.clearFolderId();
      await GoogleDriveAuthService.signOut();
    } catch (error) {
      Log.e('drive', 'disconnecting Drive folder failed', error);
      if (mounted) {
        AppFlushbar.error(context, "Couldn't disconnect the folder: $error");
      }
      return;
    }
    if (!mounted) return;
    context.read<LibraryProvider>().clearDriveConnection();
    AppFlushbar.success(context, 'Google Drive folder disconnected.');
  }

  Future<void> _connectDriveFolder() async {
    final library = context.read<LibraryProvider>();
    final connected = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const ConnectDriveFolderPage()),
    );
    if (connected == true) {
      await library.refreshLocalFiles();
    }
  }

  Future<void> _confirmAndSignOut() async {
    final colorScheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text(
          "You'll need to sign in again to access your library and playlists.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(foregroundColor: colorScheme.error),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (confirmed == true) await _signOut();
  }

  Future<void> _confirmAndDeleteAccount() async {
    Log.i('settings', 'delete account pressed');
    final colorScheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete your account?'),
        content: const Text(
          'This permanently deletes your PhamiJam account: your profile and '
          'username, listening history and Jamstats, PhamiJam playlists, '
          "friends and settings. It can't be undone.\n\n"
          'Your YouTube playlists and Google Drive files stay in your Google '
          'account.\n\n'
          "You'll be asked to sign in once more to confirm.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(foregroundColor: colorScheme.error),
            child: const Text('Delete account'),
          ),
        ],
      ),
    );
    if (confirmed == true) await _deleteAccount();
  }

  Future<void> _deleteAccount() async {
    setState(() => _deletingAccount = true);
    final player = context.read<PlayerProvider>();
    final friends = context.read<FriendsProvider>();
    final library = context.read<LibraryProvider>();
    try {
      if (player.isPlaying) await player.togglePlayPause();
      friends.stop();
      await AccountDeletionService.deleteAccount();
    } on AccountDeletionCancelled {
      Log.i('account', 'account deletion cancelled at sign-in');
      if (mounted) setState(() => _deletingAccount = false);
      return;
    } catch (error) {
      Log.e('account', 'account deletion failed', error);
      if (!mounted) return;
      setState(() => _deletingAccount = false);
      final message =
          error is FirebaseAuthException && error.code == 'user-mismatch'
          ? 'That was a different account. Sign in with the account you '
                'want to delete.'
          : "Couldn't delete your account: $error";
      AppFlushbar.error(context, message);
      return;
    }

    await PushNotificationService.clearToken();
    await GoogleAuthService.signOut();
    await GoogleDriveAuthService.signOut();
    library.clearDriveConnection();
    library.clearMixedPlaylists();
    if (!mounted) return;
    final rootContext = Navigator.of(context, rootNavigator: true).context;
    Navigator.of(context).popUntil((route) => route.isFirst);
    if (rootContext.mounted) {
      AppFlushbar.success(rootContext, 'Your account was deleted.');
    }
  }

  Future<void> _submitLog() async {
    Log.i('settings', 'submit log pressed');
    final fullReport = await LogService.instance.buildReport();
    if (fullReport.trim().isEmpty) {
      if (mounted) AppFlushbar.error(context, 'No log recorded yet.');
      return;
    }
    final subject = 'PhamiJam Mobile log - ${DateTime.now().toIso8601String()}';

    try {
      final dir = await getTemporaryDirectory();
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final file = File('${dir.path}/phamijam_log_$stamp.txt');
      await file.writeAsString(fullReport, flush: true);
      final result = await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'text/plain')],
          subject: subject,
          text: 'PhamiJam log report - sent to $_logSubmissionEmail',
        ),
      );
      if (result.status != ShareResultStatus.unavailable) return;
    } catch (error) {
      Log.w('settings', 'sharing the log file failed, using email', error);
    }

    final body = await LogService.instance.buildReport(
      maxChars: _maxLogEmailBodyChars,
    );
    final mailtoUri = Uri(
      scheme: 'mailto',
      path: _logSubmissionEmail,
      queryParameters: {'subject': subject, 'body': body},
    );

    final launched = await launchUrl(mailtoUri);
    if (!launched) {
      await Clipboard.setData(ClipboardData(text: fullReport));
      if (mounted) {
        AppFlushbar.error(
          context,
          'No email app found - log copied to clipboard instead. '
          'Paste it into an email to $_logSubmissionEmail.',
        );
      }
    }
  }

  Future<void> _signOut() async {
    setState(() => _signingOut = true);
    context.read<FriendsProvider>().stop();
    await PresenceService.goOffline();
    await PushNotificationService.clearToken();
    try {
      await GoogleAuthService.signOut();
      await GoogleDriveAuthService.signOut();
      await DriveFolderService.clearFolderId();
      await FirebaseAuth.instance.signOut();
      if (!mounted) return;
      context.read<LibraryProvider>().clearDriveConnection();
      context.read<LibraryProvider>().clearMixedPlaylists();
      Navigator.of(context).popUntil((route) => route.isFirst);
    } catch (error) {
      if (mounted) {
        try {
          AppFlushbar.error(context, 'Failed to sign out: $error');
        } catch (_) {}
      }
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Appearance', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Consumer<ThemeProvider>(
              builder: (context, themeProvider, _) {
                return SegmentedButton<AppThemeMode>(
                  segments: const [
                    ButtonSegment(
                      value: AppThemeMode.auto,
                      label: Text('Auto'),
                      icon: Icon(Icons.brightness_auto_rounded),
                    ),
                    ButtonSegment(
                      value: AppThemeMode.light,
                      label: Text('Light'),
                      icon: Icon(Icons.light_mode_rounded),
                    ),
                    ButtonSegment(
                      value: AppThemeMode.dark,
                      label: Text('Dark'),
                      icon: Icon(Icons.dark_mode_rounded),
                    ),
                  ],
                  selected: {themeProvider.mode},
                  showSelectedIcon: false,
                  onSelectionChanged: (selection) =>
                      themeProvider.setMode(selection.first),
                  style: SegmentedButton.styleFrom(
                    backgroundColor: colorScheme.surfaceContainer,
                    foregroundColor: colorScheme.onSurfaceVariant,
                    selectedBackgroundColor: colorScheme.primary,
                    selectedForegroundColor: colorScheme.onPrimary,
                  ),
                );
              },
            ),
            const SizedBox(height: 16),
            Text('Accent color', style: Theme.of(context).textTheme.bodyLarge),
            const SizedBox(height: 10),
            _buildAccentColorPicker(colorScheme),
            const SizedBox(height: 16),
            Consumer<SettingsProvider>(
              builder: (context, settings, _) {
                return _SettingsSwitchTile(
                  icon: Icons.palette_rounded,
                  title: 'Colors from album art',
                  subtitle:
                      'Now Playing takes its colors from the song’s cover',
                  value: settings.artworkColors,
                  onChanged: settings.setArtworkColors,
                );
              },
            ),
            const SizedBox(height: 28),
            Text(
              'Search & Artists',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'Choose search results from YouTube Music or YouTube',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            Consumer<SettingsProvider>(
              builder: (context, settings, _) {
                return Center(
                  child: SegmentedButton<SearchEngine>(
                    segments: const [
                      ButtonSegment(
                        value: SearchEngine.youtubeMusic,
                        label: Text('YouTube Music'),
                        icon: Icon(Icons.music_note_rounded),
                      ),
                      ButtonSegment(
                        value: SearchEngine.youtube,
                        label: Text('YouTube'),
                        icon: Icon(Icons.smart_display_rounded),
                      ),
                    ],
                    selected: {settings.searchEngine},
                    showSelectedIcon: false,
                    onSelectionChanged: (selection) =>
                        settings.setSearchEngine(selection.first),
                    style: SegmentedButton.styleFrom(
                      backgroundColor: colorScheme.surfaceContainer,
                      foregroundColor: colorScheme.onSurfaceVariant,
                      selectedBackgroundColor: colorScheme.primary,
                      selectedForegroundColor: colorScheme.onPrimary,
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 28),
            Text('Player', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Consumer<SettingsProvider>(
              builder: (context, settings, _) {
                return _SettingsSwitchTile(
                  icon: Icons.swipe_rounded,
                  title: 'Swipe to dismiss mini player',
                  subtitle: 'Swipe the mini player away to stop playback',
                  value: settings.miniPlayerSwipeToDismiss,
                  onChanged: settings.setMiniPlayerSwipeToDismiss,
                );
              },
            ),
            const SizedBox(height: 10),
            Consumer<SettingsProvider>(
              builder: (context, settings, _) {
                return _SettingsSwitchTile(
                  icon: Icons.playlist_remove_rounded,
                  title: 'Suggest removing skipped songs',
                  subtitle:
                      "Get asked to remove a playlist song you've skipped early "
                      'several times',
                  value: settings.suggestRemovingSkippedSongs,
                  onChanged: settings.setSuggestRemovingSkippedSongs,
                );
              },
            ),
            const SizedBox(height: 10),
            Consumer<SettingsProvider>(
              builder: (context, settings, _) {
                return _SettingsSwitchTile(
                  icon: Icons.autorenew_rounded,
                  title: 'Autoplay',
                  subtitle: 'Keep playing similar songs when your queue ends',
                  value: settings.autoplayEnabled,
                  onChanged: settings.setAutoplayEnabled,
                );
              },
            ),
            const SizedBox(height: 10),
            Consumer<SettingsProvider>(
              builder: (context, settings, _) {
                return _CrossfadeTile(
                  enabled: settings.crossfadeEnabled,
                  durationMs: settings.crossfadeDurationMs,
                  onEnabledChanged: settings.setCrossfadeEnabled,
                  onDurationChanged: settings.setCrossfadeDurationMs,
                );
              },
            ),
            const SizedBox(height: 10),
            Consumer<SettingsProvider>(
              builder: (context, settings, _) {
                return _SettingsTile(
                  icon: Icons.ondemand_video_rounded,
                  title: 'Video quality',
                  subtitle: _videoQualityLabel(settings.videoQuality),
                  onTap: () => _pickVideoQuality(settings),
                  color: colorScheme.onSurface,
                );
              },
            ),
            const SizedBox(height: 28),
            Text('Library', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            _SettingsTile(
              icon: Icons.playlist_play_rounded,
              title: 'Playlist Visibility',
              subtitle: 'Choose which playlists show on Home and Library',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const ManagePlaylistVisibilityPage(),
                ),
              ),
              color: colorScheme.onSurface,
            ),
            const SizedBox(height: 28),
            Text('Social', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Consumer<SettingsProvider>(
              builder: (context, settings, _) {
                return _SettingsSwitchTile(
                  icon: Icons.dynamic_feed_rounded,
                  title: 'Show activity to friends',
                  subtitle:
                      "Let friends see what you've played in their Activity feed",
                  value: settings.showActivityEnabled,
                  onChanged: (value) async {
                    try {
                      await settings.setShowActivityEnabled(value);
                    } catch (error) {
                      if (mounted) {
                        AppFlushbar.error(
                          context,
                          "Couldn't update activity visibility: $error",
                        );
                      }
                    }
                  },
                );
              },
            ),
            const SizedBox(height: 28),
            Text('Storage', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Consumer<DownloadsProvider>(
              builder: (context, downloads, _) {
                return _SettingsTile(
                  icon: Icons.download_done_rounded,
                  title: 'Downloaded Songs',
                  subtitle:
                      '${downloads.totalTracks} songs · '
                      '${formatDownloadSize(downloads.totalSizeBytes)}',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const DownloadsPage()),
                  ),
                  color: colorScheme.onSurface,
                );
              },
            ),
            const SizedBox(height: 10),
            Consumer<EditedSongsProvider>(
              builder: (context, editedSongs, _) {
                return _SettingsTile(
                  icon: Icons.content_cut_rounded,
                  title: 'Edited Songs',
                  subtitle: '${editedSongs.all.length} songs trimmed',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const EditedSongsPage()),
                  ),
                  color: colorScheme.onSurface,
                );
              },
            ),
            const SizedBox(height: 28),
            Text('App', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            _SettingsTile(
              icon: Icons.auto_awesome_rounded,
              title: 'Jamstats ✨',
              subtitle: 'Your year in PhamiJam, wrapped',
              onTap: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const JamstatsPage())),
              color: colorScheme.onSurface,
            ),
            const SizedBox(height: 10),
            Consumer<LibraryProvider>(
              builder: (context, library, _) {
                return _SettingsTile(
                  icon: Icons.add_to_drive_rounded,
                  title: 'Google Drive folder',
                  subtitle: library.hasConnectedDriveFolder
                      ? 'Connected · ${library.localFiles.length} songs'
                      : 'Play songs from a "PhamiJam" folder in your Drive',
                  onTap: _openDriveFolderSettings,
                  onInfoTap: _showDriveInfo,
                  color: colorScheme.onSurface,
                );
              },
            ),
            const SizedBox(height: 10),
            _SettingsTile(
              icon: Icons.info_rounded,
              title: 'About PhamiJam',
              subtitle: _version.isEmpty ? 'Version' : 'Version $_version',
              onTap: () => showChangelogDialog(context),
              color: colorScheme.onSurface,
            ),
            const SizedBox(height: 10),
            _SettingsTile(
              icon: Icons.bug_report_rounded,
              title: 'Submit log',
              subtitle: 'Send app logs to $_logSubmissionEmail',
              onTap: _submitLog,
              color: colorScheme.onSurface,
            ),
            const SizedBox(height: 10),
            _SettingsTile(
              icon: Icons.logout_rounded,
              title: _signingOut ? 'Signing out...' : 'Sign out',
              subtitle: 'Sign out of PhamiJam on this device',
              onTap: _signingOut ? null : _confirmAndSignOut,
              color: colorScheme.error,
            ),
            const SizedBox(height: 10),
            _SettingsTile(
              icon: Icons.delete_forever_rounded,
              title: _deletingAccount
                  ? 'Deleting account...'
                  : 'Delete account',
              subtitle: 'Permanently delete your PhamiJam account and data',
              onTap: _deletingAccount || _signingOut
                  ? null
                  : _confirmAndDeleteAccount,
              color: colorScheme.error,
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingsTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback? onTap;
  final VoidCallback? onInfoTap;

  const _SettingsTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    this.onTap,
    this.onInfoTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Icon(icon, color: color, size: 22),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: Theme.of(
                        context,
                      ).textTheme.bodyLarge?.copyWith(color: color),
                    ),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              if (onInfoTap != null)
                IconButton(
                  onPressed: onInfoTap,
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    Icons.help_outline_rounded,
                    size: 20,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              if (onTap != null)
                Icon(
                  Icons.chevron_right_rounded,
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingsSwitchTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _SettingsSwitchTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => onChanged(!value),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Icon(icon, color: colorScheme.onSurface, size: 22),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.bodyLarge),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              Switch(
                value: value,
                onChanged: onChanged,
                activeThumbColor: colorScheme.onPrimary,
                inactiveThumbColor: colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CrossfadeTile extends StatelessWidget {
  final bool enabled;
  final int durationMs;
  final ValueChanged<bool> onEnabledChanged;
  final ValueChanged<int> onDurationChanged;

  const _CrossfadeTile({
    required this.enabled,
    required this.durationMs,
    required this.onEnabledChanged,
    required this.onDurationChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final seconds = (durationMs / 1000).round();
    return Material(
      color: colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: () => onEnabledChanged(!enabled),
              child: Row(
                children: [
                  Icon(
                    Icons.compare_arrows_rounded,
                    color: colorScheme.onSurface,
                    size: 22,
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Crossfade',
                          style: Theme.of(context).textTheme.bodyLarge,
                        ),
                        Text(
                          'Smoothly fade between songs as your queue advances',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: enabled,
                    onChanged: onEnabledChanged,
                    activeThumbColor: colorScheme.onPrimary,
                    inactiveThumbColor: colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
            if (enabled)
              Row(
                children: [
                  Expanded(
                    child: Slider(
                      value: durationMs.toDouble(),
                      min: 1000,
                      max: 12000,
                      divisions: 11,
                      label: '${seconds}s',
                      onChanged: (value) => onDurationChanged(value.round()),
                    ),
                  ),
                  SizedBox(
                    width: 32,
                    child: Text(
                      '${seconds}s',
                      textAlign: TextAlign.end,
                      style: TextStyle(color: colorScheme.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
