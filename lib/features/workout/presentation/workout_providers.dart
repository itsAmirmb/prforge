import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/database/app_database.dart';
import '../data/mini_set_repository.dart';
import '../data/session_repository.dart';
import '../domain/pace_profile.dart';
import '../domain/session_blocks.dart';
import '../domain/set_order.dart';

final sessionRepositoryProvider = Provider<SessionRepository>(
  (ref) => SessionRepository(ref.watch(databaseProvider)),
);

/// The in-progress session, if any (drives the "Resume workout" bar).
final activeSessionProvider = StreamProvider<WorkoutSession?>(
  (ref) => ref.watch(sessionRepositoryProvider).watchActiveSession(),
);

final sessionEntriesProvider =
    StreamProvider.autoDispose.family<List<SessionEntry>, int>(
  (ref, sessionId) => ref
      .watch(sessionRepositoryProvider)
      .watchSessionSets(sessionId)
      .map(groupIntoEntries),
);

/// How long this user takes per exercise, learned from past workouts. Used
/// by the time estimates.
final paceProfileProvider = FutureProvider.autoDispose<PaceProfile>((ref) async =>
    buildPaceProfile(
        await ref.watch(sessionRepositoryProvider).recentPaceSessions()));

/// Last completed performance of an exercise (for the "Last:" line).
final lastPerformanceProvider =
    FutureProvider.autoDispose.family<List<SetLog>, int>(
  (ref, exerciseId) =>
      ref.watch(sessionRepositoryProvider).lastPerformance(exerciseId),
);

final miniSetRepositoryProvider = Provider<MiniSetRepository>(
  (ref) => MiniSetRepository(ref.watch(databaseProvider)),
);

/// Mini-sets of a session grouped by their main set (SetLog id).
final miniSetsBySetProvider =
    StreamProvider.autoDispose.family<Map<int, List<MiniSetLog>>, int>(
  (ref, sessionId) =>
      ref.watch(miniSetRepositoryProvider).watchForSession(sessionId).map((all) {
    final bySet = <int, List<MiniSetLog>>{};
    for (final m in all) {
      bySet.putIfAbsent(m.setLogId, () => <MiniSetLog>[]).add(m);
    }
    return bySet;
  }),
);

/// The set to do next in a session (highlighted and scrolled to).
final currentSetIdProvider = Provider.autoDispose.family<int?, int>(
  (ref, sessionId) => currentSetIdOf(
    performingOrder(
        ref.watch(sessionEntriesProvider(sessionId)).value ?? const []),
  ),
);
