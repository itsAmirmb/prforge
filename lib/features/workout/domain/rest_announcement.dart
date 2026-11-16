import '../../../core/feedback/speech_service.dart';
import '../../../core/utils/format.dart';
import '../../../core/utils/spoken_numbers.dart';

final _arabicScript = RegExp(r'[\u0600-\u06FF]');

/// The weights used last time, said right after the exercise name, set by
/// set and not added up: consecutive sets with the same weight are one group,
/// "3 sets 5, 1 set 7 point 5" (no unit word). Sets without a weight are
/// left out; null when nothing is left.
Utterance? buildLastWeights({
  required List<double?> setWeights,
  required bool persianAvailable,
  SpeechLanguage language = SpeechLanguage.english,
}) {
  final groups = <(double, int)>[];
  for (final w in setWeights) {
    if (w == null || formatWeight(w) == null) continue;
    if (groups.isNotEmpty && groups.last.$1 == w) {
      groups.last = (w, groups.last.$2 + 1);
    } else {
      groups.add((w, 1));
    }
  }
  if (groups.isEmpty) return null;
  final inPersian = language == SpeechLanguage.persian && persianAvailable;
  final text = [
    for (final (w, n) in groups)
      inPersian
          ? '${persianInt(n)} ست ${persianWeight(w)}'
          : '$n ${n == 1 ? 'set' : 'sets'} ${englishWeight(w)}',
  ].join(inPersian ? '، ' : ', ');
  return Utterance(text, inPersian ? 'fa-IR' : 'en-US');
}

/// What to say when a rest is over, for the next set.
///
/// The exercise name comes first, only when [exerciseChanged]; it is read in
/// Persian if it is written in Persian script and [persianAvailable],
/// skipped if the phone has no Persian voice, and read in English otherwise.
/// Then the weight and reps, as chosen in the settings: in English ("12 point
/// 5 kilos, 10 reps") or, when [language] is Persian and the phone has a
/// Persian voice, entirely in Persian words ("دوازده و نیم کیلوگرم، ده
/// تکرار"). Without a Persian voice it falls back to English.
List<Utterance> buildAnnouncement({
  required String exerciseName,
  required bool exerciseChanged,
  required double? weightKg,
  required int? reps,
  required bool sayName,
  required bool sayWeight,
  required bool sayReps,
  required bool persianAvailable,
  SpeechLanguage language = SpeechLanguage.english,
}) {
  final result = <Utterance>[];
  if (sayName && exerciseChanged && exerciseName.trim().isNotEmpty) {
    if (!_arabicScript.hasMatch(exerciseName)) {
      result.add(Utterance(exerciseName.trim(), 'en-US'));
    } else if (persianAvailable) {
      result.add(Utterance(exerciseName.trim(), 'fa-IR'));
    }
  }
  final inPersian = language == SpeechLanguage.persian && persianAvailable;
  final hasWeight = sayWeight && formatWeight(weightKg) != null;
  final hasReps = sayReps && reps != null;
  final parts = inPersian
      ? [
          if (hasWeight) '${persianWeight(weightKg!)} کیلوگرم',
          if (hasReps) '${persianInt(reps)} تکرار',
        ]
      : [
          if (hasWeight) '${englishWeight(weightKg!)} kilos',
          if (hasReps) reps == 1 ? '1 rep' : '$reps reps',
        ];
  if (parts.isNotEmpty) {
    result.add(Utterance(
        parts.join(inPersian ? '، ' : ', '), inPersian ? 'fa-IR' : 'en-US'));
  }
  return result;
}
