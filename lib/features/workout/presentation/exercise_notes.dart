import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/database/app_database.dart';
import '../../exercises/presentation/exercise_providers.dart';

/// The plan's note for a prescription (e.g. "2 × (2×10, 10s rest)").
final planNoteProvider = FutureProvider.autoDispose.family<String?, int>(
  (ref, prescriptionId) async {
    final db = ref.watch(databaseProvider);
    final row = await (db.select(db.exercisePrescriptions)
          ..where((p) => p.id.equals(prescriptionId)))
        .getSingleOrNull();
    return row?.notes;
  },
);

/// Notes to read while training: the plan's note for this exercise and the
/// exercise's own note. Both are edited in their usual screens.
class ExerciseNotes extends ConsumerWidget {
  const ExerciseNotes({
    super.key,
    required this.exercise,
    required this.prescriptionId,
    this.showName = false,
  });

  final Exercise exercise;
  final int? prescriptionId;
  final bool showName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plan = prescriptionId == null
        ? null
        : ref.watch(planNoteProvider(prescriptionId!)).value;
    final notes = [
      for (final n in [plan, exercise.notes])
        if (n != null && n.trim().isNotEmpty) n.trim(),
    ];
    final own = exercise.notes?.trim() ?? '';

    final style = Theme.of(context).textTheme.bodySmall;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final n in notes)
            // The exercise's own note can be edited right here.
            InkWell(
              onTap: n == own
                  ? () => showExerciseNoteDialog(context, ref, exercise)
                  : null,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 1),
                    child: Icon(Icons.notes, size: 16),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                      child: Text(showName ? '${exercise.name}: $n' : n,
                          style: style)),
                  if (n == own)
                    const Padding(
                      padding: EdgeInsets.only(left: 6),
                      child: Icon(Icons.edit_outlined, size: 14),
                    ),
                ],
              ),
            ),
          if (own.isEmpty)
            TextButton.icon(
              style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 4)),
              icon: const Icon(Icons.edit_note, size: 18),
              label: Text(showName ? 'Note: ${exercise.name}' : 'Add note'),
              onPressed: () => showExerciseNoteDialog(context, ref, exercise),
            ),
        ],
      ),
    );
  }
}

/// Edits the exercise's own note (kept with the exercise: it is shown in
/// every workout and program that uses it). Saving empty text removes it.
Future<void> showExerciseNoteDialog(
    BuildContext context, WidgetRef ref, Exercise exercise) async {
  final controller = TextEditingController(text: exercise.notes);
  final text = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(exercise.name),
      content: TextField(
        controller: controller,
        autofocus: true,
        minLines: 2,
        maxLines: 6,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
            labelText: 'Note', hintText: 'e.g. seat 4, grip width'),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Save')),
      ],
    ),
  );
  controller.dispose();
  if (text == null) return;
  await ref.read(exerciseRepositoryProvider).setNotes(exercise.id, text);
}
