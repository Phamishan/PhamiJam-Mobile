import 'package:flutter/material.dart';
import 'package:phamijam/services/haptics.dart';
import 'package:phamijam/widgets/glass_surface.dart';

class BottomNavItem {
  final IconData icon;
  final String label;
  const BottomNavItem(this.icon, this.label);
}

const List<BottomNavItem> kBottomNavItems = [
  BottomNavItem(Icons.home_rounded, 'Home'),
  BottomNavItem(Icons.search_rounded, 'Search'),
  BottomNavItem(Icons.library_music_rounded, 'Library'),
  BottomNavItem(Icons.person_rounded, 'Profile'),
];

const int _kSearchIndex = 1;
const List<int> _kCapsuleTabs = [0, 2, 3];
const double _kBarHeight = 60;

class AppBottomNavBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;
  final bool collapsed;
  final VoidCallback? onExpand;
  final Widget? inlinePlayer;

  const AppBottomNavBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
    this.collapsed = false,
    this.onExpand,
    this.inlinePlayer,
  });

  static const _gap = 12.0;

  void _select(int index) {
    if (index != currentIndex) Haptics.tap();
    onTap(index);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
        child: SizedBox(
          height: _kBarHeight,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final available = constraints.maxWidth - _kBarHeight - _gap;
              final playerWidth = available - _kBarHeight - _gap;
              return TweenAnimationBuilder<double>(
                tween: Tween(end: collapsed ? 1 : 0),
                duration: const Duration(milliseconds: 380),
                curve: Curves.easeOutCubic,
                builder: (context, t, _) {
                  final capsuleWidth =
                      available - (available - _kBarHeight) * t;
                  final playerSlot = available - capsuleWidth - _gap;
                  return Row(
                    children: [
                      SizedBox(width: capsuleWidth, child: _buildTabCapsule(t)),
                      if (playerSlot > 0) ...[
                        const SizedBox(width: _gap),
                        SizedBox(
                          width: playerSlot,
                          child: Opacity(
                            opacity: t,
                            child: ClipRect(
                              clipBehavior: t < 1 ? Clip.hardEdge : Clip.none,
                              child: OverflowBox(
                                alignment: Alignment.centerLeft,
                                minWidth: playerWidth,
                                maxWidth: playerWidth,
                                child: inlinePlayer ?? const SizedBox(),
                              ),
                            ),
                          ),
                        ),
                      ],
                      const Spacer(),
                      SizedBox.square(
                        dimension: _kBarHeight,
                        child: _buildSearchButton(),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildTabCapsule(double t) {
    final selectedSlot = _kCapsuleTabs.indexOf(currentIndex);
    final Widget content;
    if (t > 0.5) {
      final shown = currentIndex == _kSearchIndex ? 0 : currentIndex;
      content = _NavIcon(
        key: const ValueKey('collapsed'),
        item: kBottomNavItems[shown],
        selected: currentIndex == shown,
        onTap: () {
          Haptics.tap();
          onExpand?.call();
        },
      );
    } else {
      content = Stack(
        key: const ValueKey('expanded'),
        children: [
          _SelectionPill(slot: selectedSlot, slotCount: _kCapsuleTabs.length),
          Row(
            children: [
              for (final index in _kCapsuleTabs)
                Expanded(
                  child: _NavIcon(
                    item: kBottomNavItems[index],
                    selected: currentIndex == index,
                    onTap: () => _select(index),
                  ),
                ),
            ],
          ),
        ],
      );
    }
    return GlassSurface(
      borderRadius: BorderRadius.circular(_kBarHeight / 2),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 160),
          child: content,
        ),
      ),
    );
  }

  Widget _buildSearchButton() {
    return GlassSurface(
      borderRadius: BorderRadius.circular(_kBarHeight / 2),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Stack(
          children: [
            _SelectionPill(
              slot: currentIndex == _kSearchIndex ? 0 : -1,
              slotCount: 1,
            ),
            _NavIcon(
              item: kBottomNavItems[_kSearchIndex],
              selected: currentIndex == _kSearchIndex,
              onTap: () => _select(_kSearchIndex),
            ),
          ],
        ),
      ),
    );
  }
}

class _SelectionPill extends StatelessWidget {
  final int slot;
  final int slotCount;

  const _SelectionPill({required this.slot, required this.slotCount});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final visible = slot >= 0;
    final x = slotCount <= 1
        ? 0.0
        : -1 + 2 * (visible ? slot : 0) / (slotCount - 1);
    return Positioned.fill(
      child: AnimatedAlign(
        alignment: Alignment(x, 0),
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutBack,
        child: FractionallySizedBox(
          widthFactor: 1 / slotCount,
          heightFactor: 1,
          child: AnimatedOpacity(
            opacity: visible ? 1 : 0,
            duration: const Duration(milliseconds: 180),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colorScheme.onSurface.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(_kBarHeight / 2),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavIcon extends StatelessWidget {
  final BottomNavItem item;
  final bool selected;
  final VoidCallback onTap;

  const _NavIcon({
    super.key,
    required this.item,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: AnimatedScale(
            scale: selected ? 1.08 : 1,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            child: TweenAnimationBuilder<Color?>(
              tween: ColorTween(
                end: selected ? colorScheme.primary : colorScheme.onSurface,
              ),
              duration: const Duration(milliseconds: 200),
              builder: (context, color, _) =>
                  Icon(item.icon, size: 27, color: color),
            ),
          ),
        ),
      ),
    );
  }
}
