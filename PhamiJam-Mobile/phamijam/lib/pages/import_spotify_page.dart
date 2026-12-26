import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phamijam/components/app_flushbar.dart';
import 'package:phamijam/models/playlist.dart';
import 'package:phamijam/services/log_service.dart';
import 'package:phamijam/services/playlist_converter.dart';
import 'package:phamijam/services/song_match_service.dart';
import 'package:phamijam/services/spotify_playlist_service.dart';
import 'package:phamijam/widgets/network_thumbnail.dart';

class ImportSpotifyPage extends StatefulWidget {
  const ImportSpotifyPage({super.key});

  @override
  State<ImportSpotifyPage> createState() => _ImportSpotifyPageState();
}

class _ImportSpotifyPageState extends State<ImportSpotifyPage> {
  final PlaylistConverter _converter = PlaylistConverter.instance;
  final TextEditingController _linkController = TextEditingController();

  bool _onlyProblems = false;

  @override
  void dispose() {
    _linkController.dispose();
    super.dispose();
  }

  void _convert() {
    final link = _linkController.text.trim();
    if (link.isEmpty || _converter.isLoading || _converter.isSaving) return;
    FocusScope.of(context).unfocus();
    setState(() => _onlyProblems = false);
    unawaited(_converter.start(link));
  }

  Future<void> _save() async {
    try {
      final Playlist playlist = await _converter.save();
      _converter.clear();
      if (!mounted) return;
      Navigator.of(context).pop(playlist);
    } catch (error) {
      Log.e('converter', 'saving converted playlist failed', error);
      if (!mounted) return;
      AppFlushbar.error(context, "Couldn't save the playlist. Try again.");
    }
  }

  static String _songs(int count) => count == 1 ? '1 song' : '$count songs';

  static bool _isProblem(ConversionItem item) =>
      item.status == MatchStatus.unsure ||
      item.status == MatchStatus.notFound ||
      item.status == MatchStatus.failed;

  static String _formatDuration(int seconds) {
    if (seconds <= 0) return '';
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  Widget _buildLinkField() {
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _linkController,
            keyboardType: TextInputType.url,
            autocorrect: false,
            textInputAction: TextInputAction.go,
            onSubmitted: (_) => _convert(),
            decoration: const InputDecoration(
              hintText: 'Spotify playlist link',
              prefixIcon: Icon(Icons.link_rounded),
            ),
          ),
        ),
        const SizedBox(width: 10),
        FilledButton(
          onPressed: _converter.isLoading || _converter.isSaving
              ? null
              : _convert,
          child: const Text('Import'),
        ),
      ],
    );
  }

  Widget _buildMessage(String message) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ),
    );
  }

  Widget _buildSummary(ColorScheme colorScheme, SpotifyPlaylist playlist) {
    final items = _converter.items;
    final done = items.length - _converter.count(MatchStatus.waiting);
    final problems = items.where(_isProblem).length;
    final failed = _converter.count(MatchStatus.failed);
    final secondary = TextStyle(color: colorScheme.onSurfaceVariant);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          playlist.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 2),
        Text(
          _converter.isMatching
              ? 'Finding songs on YouTube Music: $done of ${items.length}'
              : '${_converter.includedCount} of ${_songs(items.length)} '
                    'selected',
          style: secondary,
        ),
        if (_converter.isMatching) ...[
          const SizedBox(height: 10),
          LinearProgressIndicator(
            value: items.isEmpty ? null : done / items.length,
            minHeight: 3,
            borderRadius: BorderRadius.circular(2),
          ),
        ],
        if (playlist.mayBeCutOff) ...[
          const SizedBox(height: 8),
          Text(
            'Spotify only shares the first ${SpotifyPlaylist.maxTracks} songs '
            'of a playlist. If yours is longer, split it into smaller '
            'playlists on Spotify and import each one.',
            style: secondary.copyWith(fontSize: 13),
          ),
        ],
        if (problems > 0) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              ChoiceChip(
                label: Text('All · ${items.length}'),
                selected: !_onlyProblems,
                onSelected: (_) => setState(() => _onlyProblems = false),
              ),
              ChoiceChip(
                label: Text('Needs checking · $problems'),
                selected: _onlyProblems,
                onSelected: (_) => setState(() => _onlyProblems = true),
              ),
              if (failed > 0 && !_converter.isMatching)
                ActionChip(
                  avatar: const Icon(Icons.refresh_rounded, size: 18),
                  label: Text('Retry $failed failed'),
                  onPressed: _converter.isSaving
                      ? null
                      : _converter.retryFailed,
                ),
            ],
          ),
        ],
        const SizedBox(height: 8),
      ],
    );
  }

  String _resultLabel(ConversionItem item) {
    switch (item.status) {
      case MatchStatus.waiting:
        return 'Waiting...';
      case MatchStatus.notFound:
        return 'Not found on YouTube Music';
      case MatchStatus.failed:
        return 'Search failed';
      case MatchStatus.matched:
        return '${item.selected!.title} · ${item.selected!.artistLabel}';
      case MatchStatus.unsure:
        return 'Is this right?  ${item.selected!.title} · '
            '${item.selected!.artistLabel}';
    }
  }

  Widget _buildThumbnail(SongCandidate? song) => NetworkThumbnail(
    url: song?.thumbnailUrl ?? '',
    width: 44,
    height: 44,
    borderRadius: BorderRadius.circular(8),
  );

  Future<void> _chooseVersion(ConversionItem item) async {
    final chosen = await showModalBottomSheet<SongCandidate>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        final colorScheme = Theme.of(sheetContext).colorScheme;
        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text(
                    '${item.source.title} · ${item.source.artistLabel}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(sheetContext).textTheme.titleMedium,
                  ),
                ),
                for (final candidate in item.candidates)
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                    leading: _buildThumbnail(candidate),
                    title: Text(
                      candidate.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      [
                        candidate.artistLabel,
                        _formatDuration(candidate.durationSeconds),
                      ].where((part) => part.isNotEmpty).join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: candidate.videoId == item.selected?.videoId
                        ? Icon(Icons.check_rounded, color: colorScheme.primary)
                        : null,
                    onTap: () => Navigator.of(sheetContext).pop(candidate),
                  ),
              ],
            ),
          ),
        );
      },
    );
    if (chosen != null) _converter.choose(item, chosen);
  }

  Widget _buildItem(ColorScheme colorScheme, ConversionItem item) {
    final hasSong = item.selected != null;
    final isMissing =
        item.status == MatchStatus.notFound ||
        item.status == MatchStatus.failed;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: _buildThumbnail(item.selected),
      title: Text(
        '${item.source.title} · ${item.source.artistLabel}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        _resultLabel(item),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: isMissing
              ? colorScheme.error
              : item.status == MatchStatus.unsure
              ? colorScheme.primary
              : colorScheme.onSurfaceVariant,
        ),
      ),
      onTap: hasSong && !_converter.isSaving
          ? () => _chooseVersion(item)
          : null,
      trailing: hasSong
          ? Checkbox(
              value: item.included,
              onChanged: _converter.isSaving
                  ? null
                  : (value) => _converter.setIncluded(item, value ?? false),
            )
          : null,
    );
  }

  Widget _buildBody(ColorScheme colorScheme) {
    if (_converter.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    final error = _converter.error;
    if (error != null) return _buildMessage(error);

    final playlist = _converter.playlist;
    if (playlist == null) {
      return _buildMessage(
        'In Spotify, open a public playlist, tap Share, then "Copy link" and '
        'paste it above.\n\nPhamiJam finds the songs on YouTube Music and '
        'saves them as a new playlist.',
      );
    }

    final hasProblems = _converter.items.any(_isProblem);
    final visible = _onlyProblems && hasProblems
        ? _converter.items.where(_isProblem).toList()
        : _converter.items;
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(child: _buildSummary(colorScheme, playlist)),
        SliverList.builder(
          itemCount: visible.length,
          itemBuilder: (_, index) => _buildItem(colorScheme, visible[index]),
        ),
        const SliverPadding(padding: EdgeInsets.only(bottom: 16)),
      ],
    );
  }

  Widget? _buildSaveBar() {
    if (_converter.playlist == null) return null;
    final included = _converter.includedCount;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton(
          onPressed:
              _converter.isMatching || _converter.isSaving || included == 0
              ? null
              : _save,
          child: Text(
            _converter.isSaving ? 'Saving...' : 'Save ${_songs(included)}',
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: _converter,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: const Text('Import from Spotify')),
        body: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Column(
            children: [
              _buildLinkField(),
              const SizedBox(height: 16),
              Expanded(child: _buildBody(colorScheme)),
            ],
          ),
        ),
        bottomNavigationBar: _buildSaveBar(),
      ),
    );
  }
}
