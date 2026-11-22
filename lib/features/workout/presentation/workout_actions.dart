import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/feedback/feedback_service.dart';
import '../../../core/feedback/speech_service.dart';
import '../../progress/presentation/progress_providers.dart';
import '../../settings/presentation/settings_providers.dart';
import '../domain/rest_announcement.dart';
import '../domain/set_order.dart';
import 'rest_timer_state.dart';
import 'workout_providers.dart';

/// Workout actions shared by the UI and the headset button.
class WorkoutActions {
  WorkoutActions(this._ref);

  final Ref _ref;

  // Exercises whose name was already announced in the current workout: the
  // last weight is said only the first time.
  final Set<int> _introduced = {};
  int? _introducedSession;

  bool _firstEntry(int sessionId, int exerciseId) {
    if (_introducedSession != sessionId) {
      _introducedSession = sessionId;
      _introduced.clear();
    }
    return _introduced.add(exerciseId);
  }

  bool _wasIntroduced(int sessionId, int exerciseId) =>
      _introducedSession == sessionId && _introduced.contains(exerciseId);

  /// Entering a superset: "Superset, A <last weights> and B <last weights>".
  /// Empty when no member name can be spoken.
  Future<List<Utterance>> _supersetIntro({
    required int sessionId,
    required List<SetLog> ordered,
    required String supersetKey,
    required Map<int, String> names,
    required bool persianAvailable,
  }) async {
    final ids = <int>[];
    for (final s in ordered) {
      if (s.supersetKey == supersetKey && !ids.contains(s.exerciseId)) {
        ids.add(s.exerciseId);
      }
    }
    final inPersian =
        _ref.read(userSettingsProvider).speechLanguage ==
                SpeechLanguage.persian &&
            persianAvailable;
    final result = <Utterance>[];
    for (final id in ids) {
      final name = names[id];
      if (name == null) continue;
      final spoken = buildAnnouncement(
        exerciseName: name,
        exerciseChanged: true,
        weightKg: null,
        reps: null,
        sayName: true,
        sayWeight: false,
        sayReps: false,
        persianAvailable: persianAvailable,
      );
      if (spoken.isEmpty) continue;
      if (result.isNotEmpty) {
        result.add(inPersian
            ? const Utterance('و', 'fa-IR')
            : const Utterance('and', 'en-US'));
      }
      result.addAll(spoken);
      final last = await _lastWeightFor(sessionId, id,
          persianAvailable: persianAvailable);
      if (last != null) result.add(last);
    }
    if (result.isEmpty) return result;
    return [
      inPersian
          ? const Utterance('سوپر ست', 'fa-IR')
          : const Utterance('Superset', 'en-US'),
      ...result,
    ];
  }

  /// The weights of the exercise's latest finished session, set by set, to say right after
  /// its name; null when it is not the first time, the setting is off, or
  /// there is no history.
  Future<Utterance?> _lastWeightFor(int sessionId, int exerciseId,
      {required bool persianAvailable}) async {
    final settings = _ref.read(userSettingsProvider);
    final first = _firstEntry(sessionId, exerciseId);
    if (!settings.speakLastWeight || !first) return null;
    final progress = await _ref
        .read(progressRepositoryProvider)
        .watchExercise(exerciseId)
        .first;
    if (progress.points.isEmpty) return null;
    return buildLastWeights(
      setWeights: progress.points.last.setWeights,
      persianAvailable: persianAvailable,
      language: settings.speechLanguage,
    );
  }

  /// Marks [log] done, gives feedback and starts the rest timer.
  Future<void> completeSet(SetLog log) async {
    final repo = _ref.read(sessionRepositoryProvider);
    await repo.setCompleted(log.id, true);
    final settings = _ref.read(userSettingsProvider);
    _ref.read(feedbackServiceProvider).setDone(vibration: settings.vibration);
    final rest = await repo.restAfterCompleting(log.id,
        defaultRest: settings.restSeconds,
        exerciseChangeRest: settings.restBetweenExercises);
    if (rest != null) {
      _ref.read(restTimerProvider.notifier).start(rest);
      unawaited(_announceNewExercise(log));
    } else {
      // No rest (e.g. between the members of a superset): nothing will fire
      // when a rest is over, so announce the next set right away.
      unawaited(announceNext(justDone: log));
    }
  }

  /// Right after a set: if the next set leaves this exercise (or superset)
  /// for another one, says its name now (it is said again, with the reps,
  /// when the rest is over). Inside a superset the rest-over announcement
  /// already covers the switch from one member to the next.
  Future<void> _announceNewExercise(SetLog done) async {
    final settings = _ref.read(userSettingsProvider);
    if (!settings.speakExerciseName) return;
    final entries =
        await _ref.read(sessionEntriesProvider(done.sessionId).future);
    // The stream may not have caught up with the write yet: count [done] as
    // finished ourselves.
    final ordered = [
      for (final s in performingOrder(entries))
        s.id == done.id ? s.copyWith(isCompleted: true) : s,
    ];
    final nextId = currentSetIdOf(ordered);
    if (nextId == null) return;
    final next = ordered.firstWhere((s) => s.id == nextId);
    if (next.exerciseId == done.exerciseId) return;
    if (done.supersetKey != null && next.supersetKey == done.supersetKey) {
      return;
    }
    final names = {
      for (final e in entries)
        for (final b in e.blocks) b.exercise.id: b.exercise.name,
    };
    final name = names[next.exerciseId];
    if (name == null) return;

    final speech = _ref.read(speechServiceProvider);
    final persianAvailable = await speech.persianAvailable;
    final key = next.supersetKey;
    final utterances = key != null
        ? await _supersetIntro(
            sessionId: done.sessionId,
            ordered: ordered,
            supersetKey: key,
            names: names,
            persianAvailable: persianAvailable)
        : buildAnnouncement(
      exerciseName: name,
      exerciseChanged: true,
      weightKg: null,
      reps: null,
      sayName: true,
      sayWeight: false,
      sayReps: false,
      persianAvailable: persianAvailable,
    );
    if (key == null && utterances.isNotEmpty) {
      final last = await _lastWeightFor(done.sessionId, next.exerciseId,
          persianAvailable: persianAvailable);
      if (last != null) utterances.add(last);
    }
    if (utterances.isEmpty) return;
    // Let the tick / headset beep finish first.
    if (settings.sound) {
      await Future<void>.delayed(const Duration(milliseconds: 600));
    }
    await speech.speakAll(utterances);
  }

  /// Completes the set to do next in the active workout (the highlighted
  /// one). Does nothing without a workout, or if that set has no reps.
  Future<void> completeCurrentSet() async {
    final session =
        await _ref.read(sessionRepositoryProvider).findActiveSession();
    if (session == null) return;
    final entries =
        await _ref.read(sessionEntriesProvider(session.id).future);
    final ordered = performingOrder(entries);
    final currentId = currentSetIdOf(ordered);
    if (currentId == null) return;
    final current = ordered.firstWhere((s) => s.id == currentId);
    if (current.reps == null) return;
    await completeSet(current);
    _ref
        .read(feedbackServiceProvider)
        .setDoneAudible(sound: _ref.read(userSettingsProvider).sound);
  }

  /// Speaks the next set when a rest is over, or right after a set when there
  /// is no rest (see Settings > Voice). Pass [justDone] when called straight
  /// after completing a set: the entries stream may not have caught up with
  /// the write yet, so that set is counted as finished here.
  Future<void> announceNext({SetLog? justDone}) async {
    final settings = _ref.read(userSettingsProvider);
    if (!(settings.speakReps ||
        settings.speakWeight ||
        settings.speakExerciseName)) {
      return;
    }
    final session =
        await _ref.read(sessionRepositoryProvider).findActiveSession();
    if (session == null) return;
    final entries =
        await _ref.read(sessionEntriesProvider(session.id).future);
    final ordered = [
      for (final s in performingOrder(entries))
        justDone != null && s.id == justDone.id
            ? s.copyWith(isCompleted: true)
            : s,
    ];
    final nextId = currentSetIdOf(ordered);
    if (nextId == null) return;
    final next = ordered.firstWhere((s) => s.id == nextId);

    SetLog? previous = justDone;
    if (previous == null) {
      for (final s in ordered) {
        final t = s.completedAt;
        if (!s.isCompleted || t == null) continue;
        final p = previous?.completedAt;
        if (p == null || t.isAfter(p)) previous = s;
      }
    }
    final names = {
      for (final e in entries)
        for (final b in e.blocks) b.exercise.id: b.exercise.name,
    };
    final name = names[next.exerciseId];
    if (name == null) return;

    final speech = _ref.read(speechServiceProvider);
    final persianAvailable = settings.speakExerciseName ||
            settings.speechLanguage == SpeechLanguage.persian
        ? await speech.persianAvailable
        : false;
    final changed =
        previous == null || previous.exerciseId != next.exerciseId;
    // Entering a superset (not yet announced after the set): say "Superset"
    // and all its exercises with their last weights, then the first set.
    final key = next.supersetKey;
    final enteringSuperset = changed &&
        key != null &&
        previous?.supersetKey != key &&
        settings.speakExerciseName &&
        !_wasIntroduced(session.id, next.exerciseId);
    final intro = enteringSuperset
        ? await _supersetIntro(
            sessionId: session.id,
            ordered: ordered,
            supersetKey: key!,
            names: names,
            persianAvailable: persianAvailable)
        : const <Utterance>[];
    final utterances = buildAnnouncement(
      exerciseName: name,
      exerciseChanged: changed && intro.isEmpty,
      weightKg: next.weightKg,
      reps: next.reps,
      sayName: settings.speakExerciseName,
      sayWeight: settings.speakWeight,
      sayReps: settings.speakReps,
      language: settings.speechLanguage,
      persianAvailable: persianAvailable,
    );
    // The name is the first utterance, when it is spoken at all.
    final nameSpoken = changed &&
        buildAnnouncement(
          exerciseName: name,
          exerciseChanged: true,
          weightKg: null,
          reps: null,
          sayName: settings.speakExerciseName,
          sayWeight: false,
          sayReps: false,
          persianAvailable: persianAvailable,
        ).isNotEmpty;
    if (intro.isNotEmpty) {
      utterances.insertAll(0, intro);
    } else if (nameSpoken) {
      final last = await _lastWeightFor(session.id, next.exerciseId,
          persianAvailable: persianAvailable);
      if (last != null) utterances.insert(1, last);
    }
    // Let the rest-over beep finish first.
    if (settings.sound) {
      await Future<void>.delayed(const Duration(milliseconds: 600));
    }
    await speech.speakAll(utterances);
  }
}

final workoutActionsProvider =
    Provider<WorkoutActions>((ref) => WorkoutActions(ref));
