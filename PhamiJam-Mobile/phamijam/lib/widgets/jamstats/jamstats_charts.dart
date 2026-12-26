import 'dart:math';

import 'package:flutter/material.dart';
import 'package:phamijam/services/haptics.dart';
import 'package:phamijam/services/wrapped_stats.dart';
import 'package:phamijam/widgets/jamstats/jamstats_style.dart';

class JamHold extends StatelessWidget {
  const JamHold({
    super.key,
    required this.onHold,
    required this.onRelease,
    required this.child,
  });

  final ValueChanged<Offset> onHold;
  final VoidCallback onRelease;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPressStart: (details) => onHold(details.localPosition),
      onLongPressMoveUpdate: (details) => onHold(details.localPosition),
      onLongPressEnd: (_) => onRelease(),
      onLongPressCancel: onRelease,
      child: child,
    );
  }
}

class JamBar {
  const JamBar({required this.label, required this.name, required this.ms});

  final String label;
  final String name;
  final int ms;
}

class JamColumns extends StatefulWidget {
  const JamColumns({
    super.key,
    required this.bars,
    required this.color,
    required this.textColor,
    required this.surface,
    this.labelSize = 11.5,
  });

  final List<JamBar> bars;
  final Color color;
  final Color textColor;
  final Color surface;
  final double labelSize;

  @override
  State<JamColumns> createState() => _JamColumnsState();
}

class _JamColumnsState extends State<JamColumns> {
  int? _touched;

  @override
  Widget build(BuildContext context) {
    final bars = widget.bars;
    if (bars.isEmpty) return const SizedBox.shrink();
    final peak = bars.fold(1, (best, bar) => max(best, bar.ms));
    final marked = _touched ?? bars.indexWhere((bar) => bar.ms == peak);
    final labelSize = widget.labelSize;

    return LayoutBuilder(
      builder: (context, constraints) {
        final slot = constraints.maxWidth / bars.length;
        final barWidth = min(slot - (slot > 12 ? 6 : 2), 64.0);
        final calloutHeight = labelSize * 1.9;
        final axisHeight = labelSize * 1.8;
        final plot = constraints.maxHeight - calloutHeight - axisHeight;
        final callout =
            '${_touched == null ? '' : '${bars[marked].name}: '}'
            '${jamNumber(bars[marked].ms ~/ 60000)} min';
        final calloutStyle = DefaultTextStyle.of(
          context,
        ).style.merge(jamText(labelSize, widget.textColor, strong: true));
        final painter = TextPainter(
          text: TextSpan(text: callout, style: calloutStyle),
          textDirection: TextDirection.ltr,
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final calloutWidth = painter.width + 16;
        painter.dispose();
        final calloutLeft = (slot * (marked + 0.5) - calloutWidth / 2).clamp(
          0.0,
          max<double>(0, constraints.maxWidth - calloutWidth),
        );

        void touch(Offset position) {
          final next = (position.dx / slot).floor().clamp(0, bars.length - 1);
          if (next == _touched) return;
          Haptics.tap();
          setState(() => _touched = next);
        }

        return JamHold(
          onHold: touch,
          onRelease: () => setState(() => _touched = null),
          child: JamReveal(
            builder: (context, t) => Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: axisHeight,
                  child: Container(
                    height: 1,
                    color: widget.textColor.withValues(alpha: 0.25),
                  ),
                ),
                for (final (i, bar) in bars.indexed) ...[
                  Positioned(
                    left: slot * i,
                    width: slot,
                    top: 0,
                    bottom: 0,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Container(
                        margin: EdgeInsets.only(bottom: axisHeight),
                        width: barWidth,
                        height: max(
                          bar.ms == 0 ? 0.0 : 3.0,
                          plot * bar.ms / peak * t,
                        ),
                        decoration: BoxDecoration(
                          color: widget.color.withValues(
                            alpha: i == marked ? 1 : 0.5,
                          ),
                          borderRadius: BorderRadius.vertical(
                            top: Radius.circular(min(6, barWidth / 3)),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (bar.label.isNotEmpty)
                    Positioned(
                      left: slot * (i + 0.5) - 40,
                      width: 80,
                      bottom: 0,
                      child: Text(
                        bar.label,
                        textAlign: TextAlign.center,
                        style: jamText(
                          labelSize,
                          widget.textColor.withValues(
                            alpha: i == marked ? 1 : 0.7,
                          ),
                          strong: i == marked,
                        ),
                      ),
                    ),
                ],
                Positioned(
                  left: calloutLeft,
                  bottom: axisHeight + plot * bars[marked].ms / peak * t + 4,
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(
                        color: widget.surface,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        callout,
                        softWrap: false,
                        style: calloutStyle,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class JamClock extends StatefulWidget {
  const JamClock({
    super.key,
    required this.msByHour,
    required this.color,
    required this.textColor,
  });

  final List<int> msByHour;
  final Color color;
  final Color textColor;

  @override
  State<JamClock> createState() => _JamClockState();
}

class _JamClockState extends State<JamClock> {
  int? _touched;

  void _touch(Offset position, Size size) {
    final offset = position - size.center(Offset.zero);
    final outside = offset.distance > size.shortestSide / 2;
    final turn = (atan2(offset.dx, -offset.dy) / (2 * pi)) % 1;
    final hour = outside ? null : (turn * 24).floor() % 24;
    if (hour == _touched) return;
    Haptics.tap();
    setState(() => _touched = hour);
  }

  @override
  Widget build(BuildContext context) {
    final hours = widget.msByHour;
    final peak = hours.fold(1, max);
    final marked = _touched ?? hours.indexOf(peak);
    Widget tick(Alignment alignment, String label) => Align(
      alignment: alignment,
      child: Text(
        label,
        style: jamText(12, widget.textColor.withValues(alpha: 0.75)),
      ),
    );

    return AspectRatio(
      aspectRatio: 1,
      child: Stack(
        children: [
          tick(Alignment.topCenter, '00:00'),
          tick(Alignment.bottomCenter, '12:00'),
          tick(Alignment.centerRight, '06:00'),
          tick(Alignment.centerLeft, '18:00'),
          Positioned.fill(
            left: 38,
            right: 38,
            top: 21,
            bottom: 21,
            child: Center(
              child: AspectRatio(
                aspectRatio: 1,
                child: LayoutBuilder(
                  builder: (context, constraints) => JamHold(
                    onHold: (position) => _touch(position, constraints.biggest),
                    onRelease: () => setState(() => _touched = null),
                    child: JamReveal(
                      builder: (context, t) => CustomPaint(
                        painter: _ClockPainter(
                          hours: hours,
                          peak: peak,
                          marked: marked,
                          t: t,
                          color: widget.color,
                          track: widget.textColor.withValues(alpha: 0.1),
                        ),
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                WrappedStats.formatHour(marked),
                                style: jamDisplay(23, widget.textColor),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _touched == null
                                    ? 'your top hour'
                                    : '${jamNumber(hours[marked] ~/ 60000)} min',
                                style: jamText(
                                  11.5,
                                  widget.textColor.withValues(alpha: 0.8),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ClockPainter extends CustomPainter {
  const _ClockPainter({
    required this.hours,
    required this.peak,
    required this.marked,
    required this.t,
    required this.color,
    required this.track,
  });

  final List<int> hours;
  final int peak;
  final int marked;
  final double t;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final outer = size.shortestSide / 2;
    final inner = outer * 0.46;
    const step = 2 * pi / 24;

    void wedge(int hour, double radius, Color fill) {
      final start = hour * step - pi / 2 + 0.022;
      const sweep = step - 0.044;
      final path = Path()
        ..arcTo(
          Rect.fromCircle(center: center, radius: radius),
          start,
          sweep,
          true,
        )
        ..arcTo(
          Rect.fromCircle(center: center, radius: inner),
          start + sweep,
          -sweep,
          false,
        )
        ..close();
      canvas.drawPath(path, Paint()..color = fill);
    }

    for (var hour = 0; hour < 24; hour++) {
      wedge(hour, outer, track);
      final ms = hours[hour];
      if (ms == 0) continue;
      wedge(
        hour,
        inner + max(3, (outer - inner) * ms / peak * t),
        hour == marked ? color : color.withValues(alpha: 0.55),
      );
    }
  }

  @override
  bool shouldRepaint(_ClockPainter old) =>
      old.t != t || old.marked != marked || old.hours != hours;
}
