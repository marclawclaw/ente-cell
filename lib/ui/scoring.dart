/// What the score and the leaderboard have in common.
library;

import 'dart:math';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../data/backend.dart';
import '../game/score.dart';
import 'common.dart';

const gold = Color(0xFFFFC107);
const silver = Color(0xFFB0BEC5);
const bronze = Color(0xFFCD8B5A);

String formatPoints(int points) => NumberFormat.decimalPattern().format(points);

/// Finds the faces of people in past games. Somebody who was new then has an ID by
/// now; somebody who has since been deleted has none.
class KnownPeople {
  KnownPeople(Iterable<PersonInfo> people)
    : _ids = {for (final person in people) person.id},
      _byName = {
        for (final person in people) person.name.toLowerCase(): person.id,
      };

  static final none = KnownPeople(const []);

  final Set<String> _ids;
  final Map<String, String> _byName;

  String? idOf(ScoredPerson person) =>
      _ids.contains(person.id) ? person.id : _byName[person.name.toLowerCase()];
}

/// The people of a game with their faces, as many as fit.
class PeopleStrip extends StatelessWidget {
  const PeopleStrip({
    super.key,
    required this.backend,
    required this.known,
    required this.people,
    this.most = 12,
  });

  final Backend backend;
  final KnownPeople known;
  final List<ScoredPerson> people;
  final int most;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final more = people.length - most;
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 12,
      runSpacing: 12,
      children: [
        for (final person in people.take(most))
          SizedBox(
            width: 72,
            child: Column(
              children: [
                PersonAvatar(backend: backend, known: known, person: person),
                const SizedBox(height: 4),
                Text(
                  person.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.labelLarge,
                ),
                Text(count(person.faces, 'face'), style: text.bodySmall),
              ],
            ),
          ),
        if (more > 0)
          SizedBox(
            width: 72,
            height: 56,
            child: Center(child: Text('+$more', style: text.titleMedium)),
          ),
      ],
    );
  }
}

class PersonAvatar extends StatelessWidget {
  const PersonAvatar({
    super.key,
    required this.backend,
    required this.known,
    required this.person,
    this.size = 56,
  });

  final Backend backend;
  final KnownPeople known;
  final ScoredPerson person;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colours = Theme.of(context).colorScheme;
    final id = known.idOf(person);
    return ClipOval(
      child: SizedBox.square(
        dimension: size,
        child: id != null
            ? FetchedImage(id: id, fetch: () => backend.personFace(id))
            : ColoredBox(
                color: colours.secondaryContainer,
                child: Center(
                  child: Text(
                    person.name.characters.take(1).toString().toUpperCase(),
                    style: TextStyle(
                      fontSize: size * 0.4,
                      color: colours.onSecondaryContainer,
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

/// Falls once over the whole screen. Not for those who asked for less motion.
class Confetti extends StatefulWidget {
  const Confetti({super.key});

  @override
  State<Confetti> createState() => _ConfettiState();
}

class _ConfettiState extends State<Confetti>
    with SingleTickerProviderStateMixin {
  late final _fall = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3500),
  )..forward();

  @override
  void dispose() {
    _fall.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: MediaQuery.disableAnimationsOf(context)
        ? const SizedBox.expand()
        : CustomPaint(
            size: Size.infinite,
            painter: _ConfettiPainter(
              _fall,
              Theme.of(context).colorScheme.primary,
            ),
          ),
  );
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.fall, Color own)
    : _colours = [own, gold, const Color(0xFFFF6B6B), const Color(0xFF4DABF7)],
      super(repaint: fall);

  final Animation<double> fall;
  final List<Color> _colours;

  @override
  void paint(Canvas canvas, Size size) {
    if (fall.isCompleted) return;
    // The same pieces in every frame.
    final random = Random(7);
    for (var i = 0; i < 120; i++) {
      final x = random.nextDouble(), late = random.nextDouble() * 0.4;
      final sway = random.nextDouble() * 2 * pi, turns = random.nextDouble();
      final time = (fall.value - late) / 0.6;
      if (time <= 0 || time >= 1) continue;
      canvas
        ..save()
        ..translate(
          x * size.width + sin(time * 6 + sway) * 24,
          -20 + time * (size.height + 40),
        )
        ..rotate((time * 4 + turns) * 2 * pi)
        ..drawRect(
          const Rect.fromLTWH(-5, -3, 10, 6),
          Paint()
            ..color = _colours[i % _colours.length].withValues(
              alpha: min(1, (1 - time) * 3),
            ),
        )
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => false;
}
