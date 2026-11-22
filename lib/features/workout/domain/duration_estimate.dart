import '../../../core/database/app_database.dart';
import '../../programs/domain/day_entries.dart';
import '../../programs/domain/rep_scheme.dart';
import 'pace_profile.dart';
import 'rest_timing.dart';

/// Time under tension plus getting set up, per set. Rough on purpose: about
/// 3 s per rep and 10 s to get into position.
const setupSeconds = 10;
const secondsPerRep = 3;

/// Reps assumed for a set without a rep target.
const assumedReps = 10;

int workSecondsFor(int? reps) => setupSeconds + (reps ?? assumedReps) * secondsPerRep;

/// One planned set, in the order it is performed, with what decides the rest
/// after it (the same inputs as restSecondsAfterSet).
class EstimateSet {
  const EstimateSet({
    required this.exerciseId,
    this.prescriptionId,
    this.supersetKey,
    this.round = 0,
    this.reps,
    this.setRest,
    this.betweenRest,
    this.afterRoundRest,
    this.nonStop = false,
  });

  final int exerciseId;

  /// The plan entry this set comes from, to add the sets up per exercise.
  final int? prescriptionId;
  final String? supersetKey;
  final int round;
  final int? reps;
  final int? setRest;
  final int? betweenRest;
  final int? afterRoundRest;

  /// No rest between the sets of this exercise.
  final bool nonStop;
}

/// Seconds each of [sets] is expected to take, rest before it included.
///
/// With a [pace] (learned from past workouts) an exercise takes what it took
/// before. Without one, the formula is used: the work of the set plus the
/// rest after the previous set, by the same rules as the workout itself (plan
/// rest, superset rests, default rest, rest between exercises).
List<int> estimateSetSeconds(
  List<EstimateSet> sets, {
  required int defaultRest,
  int exerciseChangeRest = 0,
  PaceProfile pace = PaceProfile.empty,
}) {
  final costs = <int>[];
  var restBefore = 0;
  for (var i = 0; i < sets.length; i++) {
    final s = sets[i];
    costs.add(pace.secondsFor(s.exerciseId) ?? workSecondsFor(s.reps) + restBefore);

    final key = s.supersetKey;
    final next = i + 1 < sets.length ? sets[i + 1] : null;
    if (next == null) break;
    final sameBlockLeft = sets.skip(i + 1).any((o) => key == null
        ? o.supersetKey == null && o.exerciseId == s.exerciseId
        : o.supersetKey == key);
    restBefore = restSecondsAfterSet(
          isSuperset: key != null,
          roundComplete:
              key == null || next.supersetKey != key || next.round != s.round,
          setRest: s.setRest,
          betweenRest: s.betweenRest,
          afterRoundRest: s.afterRoundRest,
          defaultRest: defaultRest,
          endsExercise: !sameBlockLeft,
          exerciseChangeRest: exerciseChangeRest,
          nonStopSet: s.nonStop && sameBlockLeft,
        ) ??
        0;
  }
  return costs;
}

/// Estimated time to do [sets] in order (see [estimateSetSeconds]).
Duration estimateDuration(
  List<EstimateSet> sets, {
  required int defaultRest,
  int exerciseChangeRest = 0,
  PaceProfile pace = PaceProfile.empty,
}) {
  final costs = estimateSetSeconds(sets,
      defaultRest: defaultRest,
      exerciseChangeRest: exerciseChangeRest,
      pace: pace);
  return Duration(seconds: costs.fold(0, (a, b) => a + b));
}

/// Estimated time per plan entry (prescription id): the sets of that exercise
/// with the rest before each, see [estimateSetSeconds]. Together they add up
/// to [estimateDuration] of the whole day.
Map<int, Duration> estimatePerPrescription(
  List<EstimateSet> sets, {
  required int defaultRest,
  int exerciseChangeRest = 0,
  PaceProfile pace = PaceProfile.empty,
}) {
  final costs = estimateSetSeconds(sets,
      defaultRest: defaultRest,
      exerciseChangeRest: exerciseChangeRest,
      pace: pace);
  final seconds = <int, int>{};
  for (var i = 0; i < sets.length; i++) {
    final id = sets[i].prescriptionId;
    if (id != null) seconds[id] = (seconds[id] ?? 0) + costs[i];
  }
  return {for (final e in seconds.entries) e.key: Duration(seconds: e.value)};
}

/// Time left in a running workout: the sets still to do ([todo], in order).
/// The next set is already under way: with a learned pace the time since the
/// last finished set ([sinceLastSet]) is part of it; with the formula the rest
/// that is still running ([restRemaining]) is.
Duration estimateRemaining(
  List<EstimateSet> todo, {
  required int defaultRest,
  int exerciseChangeRest = 0,
  PaceProfile pace = PaceProfile.empty,
  Duration sinceLastSet = Duration.zero,
  Duration restRemaining = Duration.zero,
}) {
  if (todo.isEmpty) return Duration.zero;
  final costs = estimateSetSeconds(todo,
      defaultRest: defaultRest,
      exerciseChangeRest: exerciseChangeRest,
      pace: pace);
  var total = costs.fold(0, (a, b) => a + b);
  if (pace.secondsFor(todo.first.exerciseId) != null) {
    final spent = sinceLastSet.inSeconds;
    total -= spent < costs.first ? spent : costs.first;
  } else {
    total += restRemaining.inSeconds;
  }
  return Duration(seconds: total < 0 ? 0 : total);
}

/// The sets of a workout day in performing order, as startSession will
/// create them: a lone exercise set by set, a superset round by round.
/// Disabled exercises are skipped. [prescriptions] must be sorted by plan
/// order.
List<EstimateSet> estimateSetsForPlan(
  List<ExercisePrescription> allPrescriptions,
  Map<int, SupersetGroup> groups,
) {
  final prescriptions = [
    for (final p in allPrescriptions)
      if (p.isEnabled) p,
  ];
  EstimateSet make(ExercisePrescription p, int i, {SupersetGroup? group}) =>
      EstimateSet(
        exerciseId: p.exerciseId,
        prescriptionId: p.id,
        supersetKey:
            p.supersetGroupId == null ? null : 's${p.supersetGroupId}',
        round: i,
        reps: repsForSet(i,
            scheme: parseRepScheme(p.repScheme), fallback: p.targetReps),
        setRest: p.restSeconds,
        betweenRest: group?.restBetweenSeconds,
        afterRoundRest: group?.restAfterRoundSeconds,
        nonStop: p.isNonStop,
      );

  final result = <EstimateSet>[];
  for (final entry in toEntries(prescriptions, (p) => p.supersetGroupId)) {
    final groupId = entry.first.supersetGroupId;
    if (groupId == null) {
      for (var i = 0; i < entry.first.targetSets; i++) {
        result.add(make(entry.first, i));
      }
      continue;
    }
    final group = groups[groupId];
    final rounds = entry.map((p) => p.targetSets).fold(0, (a, b) => a > b ? a : b);
    for (var round = 0; round < rounds; round++) {
      for (final member in entry) {
        if (round < member.targetSets) {
          result.add(make(member, round, group: group));
        }
      }
    }
  }
  return result;
}

/// The sets of a running workout that are still to do, [ordered] in
/// performing order. Rests come from the plan the workout was started from
/// ([prescriptions], [groups]); sets added during the workout have none.
List<EstimateSet> estimateSetsForSession(
  List<SetLog> ordered, {
  required Map<int, ExercisePrescription> prescriptions,
  required Map<int, SupersetGroup> groups,
}) {
  return [
    for (final s in ordered)
      if (!s.isCompleted)
        () {
          final key = s.supersetKey;
          final group =
              key == null ? null : groups[int.tryParse(key.substring(1))];
          return EstimateSet(
            exerciseId: s.exerciseId,
            supersetKey: key,
            round: s.roundIndex ?? s.setIndex,
            reps: s.reps,
            setRest: prescriptions[s.prescriptionId]?.restSeconds,
            betweenRest: group?.restBetweenSeconds,
            afterRoundRest: group?.restAfterRoundSeconds,
            nonStop: prescriptions[s.prescriptionId]?.isNonStop ?? false,
          );
        }(),
  ];
}

/// "~55 min" or "~1 h 05 min", rounded up to a multiple of [roundToMinutes].
String formatEstimate(Duration d, {int roundToMinutes = 1}) {
  final exact = (d.inSeconds / 60).ceil();
  final minutes = exact <= 0
      ? 1
      : ((exact / roundToMinutes).ceil() * roundToMinutes);
  if (minutes < 60) return '~$minutes min';
  final h = minutes ~/ 60;
  final m = minutes % 60;
  return m == 0 ? '~$h h' : '~$h h ${m.toString().padLeft(2, '0')} min';
}
