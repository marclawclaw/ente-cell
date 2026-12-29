import 'clock.dart';
import 'review.dart';

/// Somebody who was given faces in a game.
class ScoredPerson {
  const ScoredPerson({
    required this.name,
    required this.faces,
    required this.photos,
    this.id,
  });

  factory ScoredPerson.fromJson(Map<String, dynamic> json) => ScoredPerson(
    id: json['id'] as String?,
    name: json['name'] as String,
    faces: json['faces'] as int,
    photos: json['photos'] as int,
  );

  /// None for somebody who was new in this game.
  final String? id;
  final String name;
  final int faces;
  final int photos;

  ScoredPerson operator +(ScoredPerson other) => ScoredPerson(
    id: id ?? other.id,
    name: name,
    faces: faces + other.faces,
    photos: photos + other.photos,
  );

  static int mostFacesFirst(ScoredPerson a, ScoredPerson b) {
    final byFaces = b.faces.compareTo(a.faces);
    return byFaces != 0 ? byFaces : a.name.compareTo(b.name);
  }

  Map<String, dynamic> toJson() => {
    'id': ?id,
    'name': name,
    'faces': faces,
    'photos': photos,
  };
}

/// The result of a game, worked out from what was really saved.
class Score {
  const Score({
    required this.played,
    required this.facesSorted,
    required this.photosSorted,
    required this.peopleSorted,
    required this.newPeople,
    required this.facesIgnored,
    required this.merges,
    required this.skipped,
    required this.corrections,
    required this.decisions,
    this.length = GameLength.unlimited,
    this.at,
    this.people = const [],
  });

  factory Score.of(
    Review review,
    Iterable<PlannedChange> saved,
    Duration played, {
    GameLength length = GameLength.unlimited,
    DateTime? at,
  }) {
    final persons = <ScoredPerson>[];
    var facesSorted = 0, photos = 0, people = 0, newPeople = 0, ignored = 0;
    for (final change in saved) {
      if (change.decision is IgnoreCell) {
        ignored += change.groupIds.length;
        continue;
      }
      people++;
      if (change.decision is AssignNew) newPeople++;
      facesSorted += change.groupIds.length;
      final theirs = change.items
          .expand((item) => item.faces)
          .fold(0, (sum, face) => sum + face.photos);
      photos += theirs;
      final (id, name) = switch (change.decision) {
        AssignExisting(:final id, :final name) => (id, name),
        AssignNew(:final name) => (null, name.trim()),
        _ => (null, ''),
      };
      persons.add(
        ScoredPerson(
          id: id,
          name: name,
          faces: change.groupIds.length,
          photos: theirs,
        ),
      );
    }
    return Score(
      played: played,
      facesSorted: facesSorted,
      photosSorted: photos,
      peopleSorted: people,
      newPeople: newPeople,
      facesIgnored: ignored,
      merges: review.merges,
      skipped: review.skippedInGame,
      corrections: review.corrections,
      decisions: review.merges + review.items.length,
      length: length,
      at: at,
      people: persons..sort(ScoredPerson.mostFacesFirst),
    );
  }

  /// Scores of earlier versions of the app lack the last three.
  factory Score.fromJson(Map<String, dynamic> json) => Score(
    played: Duration(milliseconds: json['played'] as int),
    facesSorted: json['facesSorted'] as int,
    photosSorted: json['photosSorted'] as int,
    peopleSorted: json['peopleSorted'] as int,
    newPeople: json['newPeople'] as int,
    facesIgnored: json['facesIgnored'] as int,
    merges: json['merges'] as int,
    skipped: json['skipped'] as int,
    corrections: json['corrections'] as int,
    decisions: json['decisions'] as int,
    length:
        GameLength.values.asNameMap()[json['length']] ??
        _lengthOf(Duration(milliseconds: json['played'] as int)),
    at: switch (json['at']) {
      final int at => DateTime.fromMillisecondsSinceEpoch(at),
      _ => null,
    },
    people: [
      for (final person in json['people'] as List<dynamic>? ?? const [])
        ScoredPerson.fromJson(person as Map<String, dynamic>),
    ],
  );

  /// A game that ran out of time was played for exactly its length.
  static GameLength _lengthOf(Duration played) => GameLength.values.firstWhere(
    (length) => length.limit == played,
    orElse: () => GameLength.unlimited,
  );

  static const pointsPerFace = 100, pointsPerNew = 50, pointsPerIgnored = 25;

  final GameLength length;

  /// When the game was saved.
  final DateTime? at;

  /// Those with the most faces first.
  final List<ScoredPerson> people;

  /// What the game is worth on the leaderboard. Mistakes cost their share.
  int get points =>
      ((facesSorted * pointsPerFace +
                  newPeople * pointsPerNew +
                  facesIgnored * pointsPerIgnored) *
              accuracy)
          .round();

  final Duration played;

  /// Face groups given to a person.
  final int facesSorted;
  final int photosSorted;
  final int peopleSorted;
  final int newPeople;
  final int facesIgnored;
  final int merges;
  final int skipped;

  /// Changes made during the review.
  final int corrections;

  /// What the review could have changed: every merge and every cell.
  final int decisions;

  /// Share of the game's decisions that survived the review, 0 to 1.
  double get accuracy {
    if (decisions == 0) return 1;
    return (1 - corrections / decisions).clamp(0, 1).toDouble();
  }

  Map<String, dynamic> toJson() => {
    'played': played.inMilliseconds,
    'facesSorted': facesSorted,
    'photosSorted': photosSorted,
    'peopleSorted': peopleSorted,
    'newPeople': newPeople,
    'facesIgnored': facesIgnored,
    'merges': merges,
    'skipped': skipped,
    'corrections': corrections,
    'decisions': decisions,
    'length': length.name,
    'at': ?at?.millisecondsSinceEpoch,
    'people': [for (final person in people) person.toJson()],
  };
}
