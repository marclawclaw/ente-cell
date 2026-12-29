import 'dart:math';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../game/timeline.dart';
import 'common.dart';
import 'scoring.dart';

/// How far the player has come in giving every face a name.
class TimelineScreen extends StatelessWidget {
  const TimelineScreen({super.key, required this.timeline, this.today});

  final Timeline timeline;

  /// Tests set it.
  final DateTime? today;

  @override
  Widget build(BuildContext context) {
    final rows = _rows();
    final counted = timeline.counted;
    return Scaffold(
      appBar: AppBar(title: const Text('Timeline')),
      body: rows.isEmpty
          ? const Message(
              icon: Icons.timeline,
              text: 'Nothing yet. Your timeline begins with your first game.',
            )
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: rows.length + 1,
              itemBuilder: (context, index) => index == 0
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 16,
                      children: [
                        _summary(context),
                        if (counted.isNotEmpty)
                          _Chart(
                            days: counted,
                            today: Timeline.dayOf(today ?? DateTime.now()),
                          ),
                        const SizedBox.shrink(),
                      ],
                    )
                  : _day(context, rows, index - 1),
            ),
    );
  }

  /// What to list, newest first: each day with what happened, in words.
  List<(TimelineDay, String)> _rows() {
    final rows = <(TimelineDay, String)>[];
    int? before;
    for (final day in timeline.days) {
      final left = day.left;
      final change = left == null || before == null ? null : left - before;
      final what = day.sortedAny
          ? [
              if (day.named > 0) '${count(day.named, 'face')} named',
              if (day.newPeople > 0)
                count(day.newPeople, 'new person', 'new people'),
              if (day.ignored > 0) '${day.ignored} ignored',
            ].join(', ')
          : switch (change) {
              null => 'First count of your faces',
              // Counted again, to the same number.
              0 => null,
              > 0 => '${count(change, 'more face', 'more faces')} to name',
              // Named in Ente itself, or the pictures are gone.
              _ => '${count(-change, 'face')} fewer to name',
            };
      if (what != null) rows.add((day, what));
      before = left ?? before;
    }
    return rows.reversed.toList();
  }

  Widget _summary(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final left = timeline.left;
    Widget figure(int value, String what) => Expanded(
      child: Column(
        children: [
          Text(formatPoints(value), style: text.titleLarge),
          Text(what, textAlign: TextAlign.center, style: text.bodySmall),
        ],
      ),
    );
    return Card.filled(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            if (left != null) ...[
              Text(
                left == 0 ? 'All done!' : formatPoints(left),
                style: text.displayMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                left == 0
                    ? 'No face is left to name'
                    : '${left == 1 ? 'face' : 'faces'} left to name',
                style: text.bodyMedium,
              ),
              const SizedBox(height: 16),
            ],
            Row(
              children: [
                figure(timeline.named, 'named'),
                figure(timeline.newPeople, 'new people'),
                figure(timeline.ignored, 'ignored'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _day(BuildContext context, List<(TimelineDay, String)> rows, int at) {
    final theme = Theme.of(context);
    final (day, what) = rows[at];
    final newMonth =
        at == 0 ||
        rows[at - 1].$1.day.month != day.day.month ||
        rows[at - 1].$1.day.year != day.day.year;
    final colour = theme.colorScheme.primary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (newMonth)
          Padding(
            padding: const EdgeInsets.only(top: 16, bottom: 8),
            child: Text(
              DateFormat('MMMM y').format(day.day),
              style: theme.textTheme.titleMedium,
            ),
          ),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              SizedBox(
                width: 16,
                child: CustomPaint(
                  painter: _RailPainter(
                    dot: colour,
                    line: theme.colorScheme.outlineVariant,
                    filled: day.sortedAny,
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        DateFormat('EEE d MMM').format(day.day),
                        style: theme.textTheme.bodySmall,
                      ),
                      Text(what, style: theme.textTheme.bodyLarge),
                    ],
                  ),
                ),
              ),
              if (day.left case final left?)
                Center(
                  child: Text(
                    '${formatPoints(left)} left',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The line down the side, with a dot for the day: full if the player sorted.
class _RailPainter extends CustomPainter {
  _RailPainter({required this.dot, required this.line, required this.filled});

  final Color dot, line;
  final bool filled;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.center(Offset.zero);
    final rail = Paint()
      ..color = line
      ..strokeWidth = 2;
    canvas
      ..drawLine(Offset(middle.dx, 0), middle - const Offset(0, 9), rail)
      ..drawLine(
        middle + const Offset(0, 9),
        Offset(middle.dx, size.height),
        rail,
      )
      ..drawCircle(
        middle,
        5,
        Paint()
          ..color = dot
          ..strokeWidth = 2
          ..style = filled ? PaintingStyle.fill : PaintingStyle.stroke,
      );
  }

  @override
  bool shouldRepaint(_RailPainter old) =>
      old.dot != dot || old.line != line || old.filled != filled;
}

/// The faces left over time. A touch tells the count of a day.
class _Chart extends StatefulWidget {
  const _Chart({required this.days, required this.today});

  /// Those with a count, oldest first.
  final List<TimelineDay> days;
  final DateTime today;

  @override
  State<_Chart> createState() => _ChartState();
}

class _ChartState extends State<_Chart> {
  static const _height = 180.0;

  /// The day being touched, counted from the first one.
  int? _touched;

  DateTime get _first => widget.days.first.day;

  /// A clock that was set back must not put the end before the beginning.
  late final int _length =
      max(
        widget.today.difference(_first).inDays,
        widget.days.last.day.difference(_first).inDays,
      ) +
      1;

  /// The count at the end of a day, which stays until the next one.
  int _leftOn(int day) => widget.days
      .lastWhere((one) => one.day.difference(_first).inDays <= day)
      .left!;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colours = theme.colorScheme;
    final small = theme.textTheme.bodySmall!;
    final days = widget.days;
    final start = days.first.before ?? days.first.left!;
    final axis = axisFor([start, for (final day in days) day.left!]);
    final labels = [
      for (final value in axis)
        TextPainter(
          text: TextSpan(text: formatPoints(value), style: small),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(),
    ];
    final side = labels.map((label) => label.width).reduce(max) + 8;
    final shown = _touched ?? _length - 1;
    final date = _first.add(Duration(days: shown));
    final format = DateFormat(
      _first.year == widget.today.year ? 'd MMM' : 'd MMM y',
    );
    String name(DateTime day) =>
        day == widget.today ? 'Today' : format.format(day);
    return Card.filled(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Faces left to name', style: theme.textTheme.titleMedium),
            Text(
              '${name(date)}: ${formatPoints(_leftOn(shown))}',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, size) {
                void touch(Offset at) {
                  final share =
                      (at.dx - side) /
                      (size.maxWidth - side - _ChartPainter._edge);
                  // A count is that of the end of its day.
                  setState(
                    () => _touched = ((share * _length).round() - 1).clamp(
                      0,
                      _length - 1,
                    ),
                  );
                }

                void letGo() => setState(() => _touched = null);
                return Semantics(
                  label:
                      'Chart of the faces left to name, from '
                      '${formatPoints(start)} on ${format.format(_first)} to '
                      '${formatPoints(days.last.left!)} now',
                  child: GestureDetector(
                    key: const ValueKey('chart'),
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (details) => touch(details.localPosition),
                    onHorizontalDragUpdate: (details) =>
                        touch(details.localPosition),
                    onHorizontalDragEnd: (_) => letGo(),
                    child: CustomPaint(
                      size: Size(size.maxWidth, _height),
                      painter: _ChartPainter(
                        points: _points(start),
                        length: _length,
                        axis: axis,
                        labels: labels,
                        side: side,
                        marked: Offset(shown + 1.0, _leftOn(shown).toDouble()),
                        touched: _touched != null,
                        line: colours.primary,
                        grid: colours.outlineVariant,
                        surface: colours.surfaceContainerHighest,
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 4),
            Padding(
              padding: EdgeInsets.only(left: side),
              child: Row(
                mainAxisAlignment: _length == 1
                    ? MainAxisAlignment.center
                    : MainAxisAlignment.spaceBetween,
                children: [
                  if (_length > 1) Text(format.format(_first), style: small),
                  Text(
                    name(_first.add(Duration(days: _length - 1))),
                    style: small,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Days and counts. The line stays level but for the days that changed it.
  List<Offset> _points(int start) {
    final points = <Offset>[];
    var before = start.toDouble();
    for (final day in widget.days) {
      final at = day.day.difference(_first).inDays.toDouble();
      points
        ..add(Offset(at, before))
        ..add(Offset(at + 1, before = day.left!.toDouble()));
    }
    return points..add(Offset(_length.toDouble(), before));
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter({
    required this.points,
    required this.length,
    required this.axis,
    required this.labels,
    required this.side,
    required this.marked,
    required this.touched,
    required this.line,
    required this.grid,
    required this.surface,
  });

  final List<Offset> points;
  final int length;
  final List<int> axis;
  final List<TextPainter> labels;

  /// The room for the labels.
  final double side;
  final Offset marked;
  final bool touched;
  final Color line, grid, surface;

  /// Room for half a label, and for the mark.
  static const _edge = 8.0;

  @override
  void paint(Canvas canvas, Size size) {
    final low = axis.first, high = axis.last;
    Offset place(Offset point) => Offset(
      side + point.dx / length * (size.width - side - _edge),
      _edge + (high - point.dy) / (high - low) * (size.height - 2 * _edge),
    );
    final thin = Paint()..color = grid;
    for (final (index, value) in axis.indexed) {
      final y = place(Offset(0, value.toDouble())).dy;
      canvas.drawLine(Offset(side, y), Offset(size.width, y), thin);
      final label = labels[index];
      label.paint(canvas, Offset(side - 8 - label.width, y - label.height / 2));
    }
    final at = place(marked);
    if (touched) {
      canvas.drawLine(
        Offset(at.dx, _edge),
        Offset(at.dx, size.height - _edge),
        Paint()
          ..color = line.withValues(alpha: 0.5)
          ..strokeWidth = 1,
      );
    }
    canvas
      ..drawPath(
        Path()..addPolygon([for (final point in points) place(point)], false),
        Paint()
          ..color = line
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      )
      ..drawCircle(at, 7, Paint()..color = surface)
      ..drawCircle(at, 5, Paint()..color = line);
  }

  /// The labels are laid out anew by every build.
  @override
  bool shouldRepaint(_ChartPainter old) => true;
}
