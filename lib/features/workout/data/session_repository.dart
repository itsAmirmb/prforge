import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../programs/domain/rep_scheme.dart';
import '../domain/pace_profile.dart';
import '../domain/progressive_loading.dart';
import '../domain/rest_timing.dart';
import '../domain/session_blocks.dart';

/// A deleted set with its mini-sets, kept for Undo.
class DeletedSet {
  const DeletedSet(this.log, this.miniSets);

  final SetLog log;
  final List<MiniSetLog> miniSets;
}

/// Workout session persistence. Every change is written immediately, so an
/// app crash or restart never loses logged data.
class SessionRepository {
  SessionRepository(this._db);

  final AppDatabase _db;

  // ───────── Session lifecycle ─────────

  Stream<WorkoutSession?> watchActiveSession() {
    return (_db.select(_db.workoutSessions)
          ..where((s) => s.status.equalsValue(SessionStatus.inProgress))
          ..orderBy([(s) => OrderingTerm.desc(s.startedAt)])
          ..limit(1))
        .watchSingleOrNull();
  }

  Future<WorkoutSession?> findActiveSession() {
    return (_db.select(_db.workoutSessions)
          ..where((s) => s.status.equalsValue(SessionStatus.inProgress))
          ..orderBy([(s) => OrderingTerm.desc(s.startedAt)])
          ..limit(1))
        .getSingleOrNull();
  }

  /// Starts a session for [dayId] and creates one SetLog per planned set.
  ///
  /// Weights are prefilled from the last completed session of the same
  /// exercise (set by set; the last weight is reused if the plan has more
  /// sets), otherwise from the prescription's target weight. Reps are
  /// prefilled with the target reps. Nothing counts as done until the user
  /// marks the set completed.
  Future<int> startSession(int dayId) {
    return _db.transaction(() async {
      if (await findActiveSession() != null) {
        throw StateError('A workout is already in progress.');
      }
      final day = await (_db.select(_db.workoutDays)
            ..where((d) => d.id.equals(dayId)))
          .getSingle();
      final sessionId = await _db.into(_db.workoutSessions).insert(
            WorkoutSessionsCompanion.insert(
              startedAt: DateTime.now(),
              programId: Value(day.programId),
              workoutDayId: Value(dayId),
            ),
          );
      final prescriptions = await (_db.select(_db.exercisePrescriptions)
            ..where((p) =>
                p.workoutDayId.equals(dayId) & p.isEnabled.equals(true))
            ..orderBy([(p) => OrderingTerm.asc(p.orderIndex)]))
          .get();
      for (final p in prescriptions) {
        final last = await lastPerformance(p.exerciseId);
        for (var i = 0; i < p.targetSets; i++) {
          final double? weight = last.isEmpty
              ? p.targetWeightKg
              : (i < last.length ? last[i] : last.last).weightKg;
          await _db.into(_db.setLogs).insert(
                SetLogsCompanion.insert(
                  sessionId: sessionId,
                  exerciseId: p.exerciseId,
                  setIndex: i,
                  prescriptionId: Value(p.id),
                  setKind: Value(p.setType),
                  weightKg: Value(weight),
                  reps: Value(repsForSet(i,
                      scheme: parseRepScheme(p.repScheme),
                      fallback: p.targetReps)),
                  // Superset membership is snapshotted so history keeps it
                  // after the plan changes.
                  supersetKey: Value(
                      p.supersetGroupId == null ? null : 's${p.supersetGroupId}'),
                  roundIndex: Value(p.supersetGroupId == null ? null : i),
                ),
              );
        }
      }
      return sessionId;
    });
  }

  /// Completes the session. Sets that were never marked done are discarded.
  Future<void> finishSession(int sessionId) {
    return _db.transaction(() async {
      await (_db.delete(_db.setLogs)
            ..where((l) =>
                l.sessionId.equals(sessionId) & l.isCompleted.equals(false)))
          .go();
      await (_db.update(_db.workoutSessions)
            ..where((s) => s.id.equals(sessionId)))
          .write(WorkoutSessionsCompanion(
        status: const Value(SessionStatus.completed),
        completedAt: Value(DateTime.now()),
      ));
    });
  }

  /// Deletes the session and all of its sets (cascade).
  Future<void> discardSession(int sessionId) async {
    await (_db.delete(_db.workoutSessions)..where((s) => s.id.equals(sessionId)))
        .go();
  }

  // ───────── Sets ─────────

  Stream<List<SetLogWithExercise>> watchSessionSets(int sessionId) {
    final l = _db.setLogs;
    final query = _db.select(l).join([
      innerJoin(_db.exercises, _db.exercises.id.equalsExp(l.exerciseId)),
    ])
      ..where(l.sessionId.equals(sessionId))
      ..orderBy([OrderingTerm.asc(l.id)]);
    return query.watch().map((rows) => [
          for (final r in rows)
            SetLogWithExercise(r.readTable(l), r.readTable(_db.exercises)),
        ]);
  }

  Future<void> setWeight(int setId, double? weightKg) async {
    await (_db.update(_db.setLogs)..where((l) => l.id.equals(setId)))
        .write(SetLogsCompanion(weightKg: Value(weightKg)));
  }

  Future<void> setReps(int setId, int? reps) async {
    await (_db.update(_db.setLogs)..where((l) => l.id.equals(setId)))
        .write(SetLogsCompanion(reps: Value(reps)));
  }

  /// Marks a set done / not done. A set needs reps to be marked done.
  Future<void> setCompleted(int setId, bool completed) async {
    final log = await (_db.select(_db.setLogs)..where((l) => l.id.equals(setId)))
        .getSingle();
    if (completed && log.reps == null) {
      throw StateError('Enter reps before completing the set.');
    }
    // Keep the original time when an already-done set is "completed" again.
    final stamp = completed ? (log.completedAt ?? DateTime.now()) : null;
    await (_db.update(_db.setLogs)..where((l) => l.id.equals(setId))).write(
        SetLogsCompanion(
            isCompleted: Value(completed), completedAt: Value(stamp)));
  }

  /// Adds a set at the end of a block, copying weight and reps of the
  /// block's last set for fast entry.
  Future<int> addSet(int sessionId, int exerciseId, int? prescriptionId) async {
    final l = _db.setLogs;
    final block = await (_db.select(l)
          ..where((s) =>
              s.sessionId.equals(sessionId) &
              s.exerciseId.equals(exerciseId) &
              (prescriptionId == null
                  ? s.prescriptionId.isNull()
                  : s.prescriptionId.equals(prescriptionId)))
          ..orderBy([
            (s) => OrderingTerm.desc(s.setIndex),
            (s) => OrderingTerm.desc(s.id),
          ])
          ..limit(1))
        .get();
    final last = block.isEmpty ? null : block.first;
    final lastRound = last?.roundIndex;
    return _db.into(l).insert(
          SetLogsCompanion.insert(
            sessionId: sessionId,
            exerciseId: exerciseId,
            setIndex: (last?.setIndex ?? -1) + 1,
            prescriptionId: Value(prescriptionId),
            setKind: Value(last?.setKind ?? SetKind.normal),
            weightKg: Value(last?.weightKg),
            reps: Value(last?.reps),
            supersetKey: Value(last?.supersetKey),
            roundIndex: Value(lastRound == null ? null : lastRound + 1),
            entryOrder: Value(last?.entryOrder),
          ),
        );
  }

  /// Sets of a session in creation order.
  Future<List<SetLog>> _setsOf(int sessionId) {
    return (_db.select(_db.setLogs)
          ..where((s) => s.sessionId.equals(sessionId))
          ..orderBy([(s) => OrderingTerm.asc(s.id)]))
        .get();
  }

  /// Saves the screen order of the entries (see [entryToken]); every set of
  /// an entry gets the entry's position.
  Future<void> _saveOrder(List<SetLog> sets, List<String> tokens) async {
    for (final s in sets) {
      final position = tokens.indexOf(entryToken(s));
      if (position < 0 || s.entryOrder == position) continue;
      await (_db.update(_db.setLogs)..where((l) => l.id.equals(s.id)))
          .write(SetLogsCompanion(entryOrder: Value(position)));
    }
  }

  /// Puts the entries of a session in the given order.
  Future<void> reorderEntries(int sessionId, List<String> tokens) {
    return _db.transaction(() async {
      await _saveOrder(await _setsOf(sessionId), tokens);
    });
  }

  /// Number of sets for an exercise added during a workout when it has no
  /// history, and their default reps. Weight stays empty.
  static const newExerciseSets = 3;
  static const newExerciseReps = 10;

  /// Adds an exercise at the end of a running workout. Sets, weights and reps
  /// copy its last finished performance, else [newExerciseSets] sets of
  /// [newExerciseReps]. If it was already added this way, one more set is
  /// added to it instead.
  Future<void> addExercise(int sessionId, int exerciseId) {
    return _db.transaction(() async {
      final existing = await _setsOf(sessionId);
      final tokens = orderedTokens(existing);
      final token = 'p:${-exerciseId}';
      if (tokens.contains(token)) {
        await addSet(sessionId, exerciseId, null);
        return;
      }
      // Make every position explicit, then put the new exercise last.
      await _saveOrder(existing, tokens);
      final last = await lastPerformance(exerciseId);
      final count = last.isEmpty ? newExerciseSets : last.length;
      for (var i = 0; i < count; i++) {
        await _db.into(_db.setLogs).insert(
              SetLogsCompanion.insert(
                sessionId: sessionId,
                exerciseId: exerciseId,
                setIndex: i,
                weightKg: Value(last.isEmpty ? null : last[i].weightKg),
                reps: Value(last.isEmpty ? newExerciseReps : last[i].reps),
                entryOrder: Value(tokens.length),
              ),
            );
      }
    });
  }

  /// Adds one more set to every member of a superset (a new round).
  Future<void> addRound(int sessionId, List<ExerciseBlock> members) {
    return _db.transaction(() async {
      for (final m in members) {
        await addSet(sessionId, m.exercise.id, m.prescriptionId);
      }
    });
  }

  /// Applies stepped loading to the unfinished sets of one block: the first
  /// [setsAtNewWeight] sets get [newWeight], the rest [previousWeight].
  /// Completed sets are never touched; reps are left as they are. Each set
  /// stays an independent SetLog.
  Future<void> applyProgressiveLoading({
    required int sessionId,
    required int exerciseId,
    required int? prescriptionId,
    required double previousWeight,
    required double newWeight,
    required int setsAtNewWeight,
  }) {
    return _db.transaction(() async {
      final l = _db.setLogs;
      final editable = await (_db.select(l)
            ..where((s) =>
                s.sessionId.equals(sessionId) &
                s.exerciseId.equals(exerciseId) &
                (prescriptionId == null
                    ? s.prescriptionId.isNull()
                    : s.prescriptionId.equals(prescriptionId)) &
                s.isCompleted.equals(false))
            ..orderBy([
              (s) => OrderingTerm.asc(s.setIndex),
              (s) => OrderingTerm.asc(s.id),
            ]))
          .get();
      if (editable.isEmpty) {
        throw StateError('There are no unfinished sets to update.');
      }
      final plan = planProgressiveLoading(
        totalSets: editable.length,
        previousWeight: previousWeight,
        newWeight: newWeight,
        setsAtNewWeight: setsAtNewWeight,
      );
      for (var i = 0; i < editable.length; i++) {
        await (_db.update(l)..where((s) => s.id.equals(editable[i].id))).write(
          SetLogsCompanion(weightKg: Value(plan[i].weight)),
        );
      }
    });
  }

  /// Deletes a set (and, through cascade, its mini-sets) and returns both so
  /// the caller can offer Undo.
  Future<DeletedSet> deleteSet(int setId) async {
    final log = await (_db.select(_db.setLogs)..where((l) => l.id.equals(setId)))
        .getSingle();
    final minis = await (_db.select(_db.miniSetLogs)
          ..where((m) => m.setLogId.equals(setId))
          ..orderBy([
            (m) => OrderingTerm.asc(m.miniSetIndex),
            (m) => OrderingTerm.asc(m.id),
          ]))
        .get();
    await (_db.delete(_db.setLogs)..where((l) => l.id.equals(setId))).go();
    return DeletedSet(log, minis);
  }

  /// Re-inserts a set returned by [deleteSet] with its mini-sets (same ids).
  Future<void> restoreSet(DeletedSet deleted) {
    return _db.transaction(() async {
      await _db.into(_db.setLogs).insert(deleted.log);
      for (final m in deleted.miniSets) {
        await _db.into(_db.miniSetLogs).insert(m);
      }
    });
  }

  // ───────── Pace ─────────

  /// Completed sets of the most recent completed sessions, for learning how
  /// long this user takes per exercise (see buildPaceProfile). Newest first.
  Future<List<PaceSession>> recentPaceSessions({int limit = 12}) async {
    final sessions = await (_db.select(_db.workoutSessions)
          ..where((s) => s.status.equalsValue(SessionStatus.completed))
          ..orderBy([(s) => OrderingTerm.desc(s.startedAt)])
          ..limit(limit))
        .get();
    if (sessions.isEmpty) return const [];
    final logs = await (_db.select(_db.setLogs)
          ..where((l) =>
              l.sessionId.isIn([for (final s in sessions) s.id]) &
              l.isCompleted.equals(true) &
              l.completedAt.isNotNull()))
        .get();
    return [
      for (final s in sessions)
        PaceSession(
          startedAt: s.startedAt,
          sets: [
            for (final l in logs)
              if (l.sessionId == s.id)
                PaceSample(
                    exerciseId: l.exerciseId, completedAt: l.completedAt!),
          ],
        ),
    ];
  }

  // ───────── Rest ─────────

  /// Seconds to rest after [setId] was completed, or null for no timer.
  /// Uses the plan's rest and, inside a superset, the group's rest values
  /// (between members, and after the last set of a round).
  Future<int?> restAfterCompleting(int setId,
      {int defaultRest = defaultRestSeconds,
      int exerciseChangeRest = 0}) async {
    final log = await (_db.select(_db.setLogs)..where((l) => l.id.equals(setId)))
        .getSingleOrNull();
    if (log == null || !log.isCompleted) return null;

    // Sets still to do in this workout: the exercise (or superset) just
    // finished, with something else left, means "between two exercises".
    final remaining = await (_db.select(_db.setLogs)
          ..where((l) =>
              l.sessionId.equals(log.sessionId) & l.isCompleted.equals(false)))
        .get();
    final key0 = log.supersetKey;
    final sameBlockLeft = remaining.any((s) => key0 == null
        ? s.supersetKey == null && s.exerciseId == log.exerciseId
        : s.supersetKey == key0);
    final endsExercise = remaining.isNotEmpty && !sameBlockLeft;

    final prescriptionId = log.prescriptionId;
    final prescription = prescriptionId == null
        ? null
        : await (_db.select(_db.exercisePrescriptions)
              ..where((p) => p.id.equals(prescriptionId)))
            .getSingleOrNull();

    final key = log.supersetKey;
    if (key == null) {
      return restSecondsAfterSet(
          isSuperset: false,
          roundComplete: true,
          setRest: prescription?.restSeconds,
          defaultRest: defaultRest,
          endsExercise: endsExercise,
          exerciseChangeRest: exerciseChangeRest,
          nonStopSet: prescription?.isNonStop == true && sameBlockLeft);
    }

    // The key is 's{groupId}' (see startSession).
    final groupId = int.tryParse(key.substring(1));
    final group = groupId == null
        ? null
        : await (_db.select(_db.supersetGroups)
              ..where((g) => g.id.equals(groupId)))
            .getSingleOrNull();
    final round = log.roundIndex ?? log.setIndex;
    final members = await (_db.select(_db.setLogs)
          ..where((l) =>
              l.sessionId.equals(log.sessionId) & l.supersetKey.equals(key)))
        .get();
    final roundComplete = members
        .where((s) => (s.roundIndex ?? s.setIndex) == round)
        .every((s) => s.isCompleted);

    return restSecondsAfterSet(
      isSuperset: true,
      roundComplete: roundComplete,
      setRest: prescription?.restSeconds,
      betweenRest: group?.restBetweenSeconds,
      afterRoundRest: group?.restAfterRoundSeconds,
      defaultRest: defaultRest,
      endsExercise: endsExercise,
      exerciseChangeRest: exerciseChangeRest,
    );
  }

  // ───────── History lookup ─────────

  /// Completed sets of the most recent completed session that contains the
  /// exercise, ordered by set index. Empty if there is no history.
  Future<List<SetLog>> lastPerformance(int exerciseId) async {
    final l = _db.setLogs;
    final s = _db.workoutSessions;
    final latest = await (_db.select(l).join([
      innerJoin(s, s.id.equalsExp(l.sessionId)),
    ])
          ..where(l.exerciseId.equals(exerciseId) &
              l.isCompleted.equals(true) &
              s.status.equalsValue(SessionStatus.completed))
          ..orderBy([OrderingTerm.desc(s.startedAt), OrderingTerm.desc(s.id)])
          ..limit(1))
        .getSingleOrNull();
    if (latest == null) return const [];
    return (_db.select(l)
          ..where((x) =>
              x.sessionId.equals(latest.read(s.id)!) &
              x.exerciseId.equals(exerciseId) &
              x.isCompleted.equals(true))
          ..orderBy([
            (x) => OrderingTerm.asc(x.setIndex),
            (x) => OrderingTerm.asc(x.id),
          ]))
        .get();
  }
}
