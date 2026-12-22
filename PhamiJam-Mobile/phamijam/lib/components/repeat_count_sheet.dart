import 'package:flutter/material.dart';
import 'package:phamijam/providers/player_provider.dart';
import 'package:phamijam/services/haptics.dart';
import 'package:provider/provider.dart';

const List<int> _repeatCountPresets = [2, 3, 5, 10];

Future<void> showRepeatCountSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => const _RepeatCountSheet(),
  );
}

class _RepeatCountSheet extends StatelessWidget {
  const _RepeatCountSheet();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Consumer<PlayerProvider>(
      builder: (context, player, _) {
        final track = player.currentTrack;
        final total = player.repeatCountTotal;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Repeat this song',
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
                if (track != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: colorScheme.onSurfaceVariant),
                  ),
                ],
                const SizedBox(height: 6),
                Text(
                  total != null
                      ? 'Playing ${player.repeatCountCurrent} of $total, '
                            'then the next song.'
                      : 'Plays it this many times in total, then moves on.',
                  style: TextStyle(
                    color: total != null
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    for (final times in _repeatCountPresets) ...[
                      if (times != _repeatCountPresets.first)
                        const SizedBox(width: 10),
                      Expanded(
                        child: _CountButton(
                          times: times,
                          selected: total == times,
                          onTap: track == null
                              ? null
                              : () {
                                  Haptics.tap();
                                  player.repeatCurrentTrack(times);
                                  Navigator.of(context).pop();
                                },
                        ),
                      ),
                    ],
                  ],
                ),
                if (total != null) ...[
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 52,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Haptics.tap();
                        player.cancelRepeatCount();
                        Navigator.of(context).pop();
                      },
                      icon: const Icon(Icons.close_rounded),
                      label: const Text('Stop repeating'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _CountButton extends StatelessWidget {
  const _CountButton({
    required this.times,
    required this.selected,
    required this.onTap,
  });

  final int times;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 72,
      child: Material(
        color: selected
            ? colorScheme.primary
            : colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Center(
            child: Text(
              '$times×',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w800,
                color: selected ? colorScheme.onPrimary : colorScheme.onSurface,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
