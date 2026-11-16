import '../../../core/database/app_database.dart';
import 'progress.dart';

/// An exercise that has stopped progressing at its current top weight.
class Plateau {
  const Plateau({
    required this.weight,
    required this.sessions,
    required this.weeks,
    required this.identical,
  });

  /// The top weight that has not gone up.
  final double weight;

  /// Finished sessions since the numbers last improved (that one included).
  final int sessions;

  /// Whole weeks from that session until now.
  final int weeks;

  /// Every one of those sessions had exactly the same sets and reps.
  final bool identical;
}

/// Finds a plateau: no progress for at least [minWeeks] weeks and
/// [minSessions] sessions.
///
/// Progress means a heavier top weight, or more volume (weight x reps over all
/// sets: more reps, an extra set, or a heavier lighter set) at the same top
/// weight. The plateau starts at the last session that progressed, so adding
/// reps at the same weight (double progression) is never nagged about, and a
/// weaker day does not reset it.
///
/// [points] are oldest first. [currentWeight] is the heaviest weight already
/// planned in the workout in progress; if it is higher the weight is being
/// increased right now, so there is nothing to point out. Bodyweight
/// exercises (no weight) never plateau here.
Plateau? detectPlateau(
  List<SessionPoint> points, {
  required DateTime now,
  double? currentWeight,
  int minSessions = 3,
  int minWeeks = 2,
}) {
  if (points.isEmpty) return null;
  final weight = points.last.maxWeight;
  if (weight == null) return null;
  if (currentWeight != null && currentWeight > weight) return null;

  // The latest run of sessions at this top weight.
  var start = points.length - 1;
  while (start > 0 && points[start - 1].maxWeight == weight) {
    start--;
  }
  // The last session in it that did more than all before it.
  var baseline = start;
  var best = points[start].volumeKg;
  for (var i = start + 1; i < points.length; i++) {
    if (points[i].volumeKg > best + 0.001) {
      best = points[i].volumeKg;
      baseline = i;
    }
  }

  final sessions = points.length - baseline;
  final weeks = now.difference(points[baseline].date).inDays ~/ 7;
  if (sessions < minSessions || weeks < minWeeks) return null;

  final pattern = patternText(points[baseline].segments);
  final identical = points
      .skip(baseline)
      .every((p) => patternText(p.segments) == pattern);
  return Plateau(
      weight: weight, sessions: sessions, weeks: weeks, identical: identical);
}

/// Heaviest weight among [sets], null if none has a weight.
double? heaviestWeight(Iterable<SetLog> sets) {
  double? best;
  for (final s in sets) {
    final w = s.weightKg;
    if (w != null && (best == null || w > best)) best = w;
  }
  return best;
}
