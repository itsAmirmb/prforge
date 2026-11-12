/// The completed sets of one past workout, for learning the user's pace.
class PaceSession {
  const PaceSession({required this.startedAt, required this.sets});

  final DateTime startedAt;
  final List<PaceSample> sets;
}

class PaceSample {
  const PaceSample({required this.exerciseId, required this.completedAt});

  final int exerciseId;
  final DateTime completedAt;
}

/// Gaps between two finished sets shorter than this are ignored: the sets
/// were ticked together afterwards, which says nothing about the pace.
const _minGapSeconds = 10;

/// Longer gaps (a phone call, a chat) count as this much, so one long break
/// does not take over the average.
const _maxGapSeconds = 20 * 60;

/// Fewer measurements than this for an exercise and its own pace is not used.
const _minSamples = 3;

/// Measurements kept per exercise (the most recent ones).
const _samplesPerExercise = 15;

/// How long a set really takes this user, rest before it included: the time
/// from the previous finished set (or the start of the workout) to this one.
///
/// Learned per exercise, because that is what changes from day to day; an
/// exercise without enough history falls back to the average over all
/// exercises. No history at all means [isEmpty]: use the formula instead.
class PaceProfile {
  const PaceProfile(this._byExercise, this.overall);

  static const empty = PaceProfile({}, null);

  final Map<int, int> _byExercise;

  /// Average seconds per set over everything, or null without history.
  final int? overall;

  bool get isEmpty => overall == null;

  /// Seconds one set of [exerciseId] usually takes, or null without history.
  int? secondsFor(int exerciseId) => _byExercise[exerciseId] ?? overall;
}

/// Builds the profile from past workouts, newest first.
PaceProfile buildPaceProfile(List<PaceSession> sessionsNewestFirst) {
  final perExercise = <int, List<int>>{};
  final all = <int>[];
  for (final session in sessionsNewestFirst) {
    final sets = [...session.sets]
      ..sort((a, b) => a.completedAt.compareTo(b.completedAt));
    var previous = session.startedAt;
    for (final s in sets) {
      final gap = s.completedAt.difference(previous).inSeconds;
      previous = s.completedAt;
      if (gap < _minGapSeconds) continue;
      final seconds = gap > _maxGapSeconds ? _maxGapSeconds : gap;
      all.add(seconds);
      final list = perExercise.putIfAbsent(s.exerciseId, () => <int>[]);
      if (list.length < _samplesPerExercise) list.add(seconds);
    }
  }
  int mean(List<int> v) => (v.reduce((a, b) => a + b) / v.length).round();
  return PaceProfile(
    {
      for (final e in perExercise.entries)
        if (e.value.length >= _minSamples) e.key: mean(e.value),
    },
    all.length >= _minSamples ? mean(all) : null,
  );
}
