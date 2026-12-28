import 'review.dart';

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
  });

  factory Score.of(
    Review review,
    Iterable<PlannedChange> saved,
    Duration played,
  ) {
    var facesSorted = 0, photos = 0, people = 0, newPeople = 0, ignored = 0;
    for (final change in saved) {
      if (change.decision is IgnoreCell) {
        ignored += change.groupIds.length;
        continue;
      }
      people++;
      if (change.decision is AssignNew) newPeople++;
      facesSorted += change.groupIds.length;
      for (final item in change.items) {
        photos += item.faces.fold(0, (sum, face) => sum + face.photos);
      }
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
    );
  }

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
  );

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
  };
}
