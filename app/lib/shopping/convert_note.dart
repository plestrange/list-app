import '../notes/markdown_tasks.dart';
import 'item_key.dart';

/// What a note's text becomes as a shopping list: the names to buy (its unticked
/// lines), those only remembered (its ticked ones), and how many lines aren't
/// copied. One name for each thing, as first written; something still to buy isn't
/// also among the remembered.
({List<String> toBuy, List<String> remembered, int leftBehind}) readChecklist(
  String body,
) {
  final toBuy = <String, String>{};
  final ticked = <String, String>{};
  final tasks = scanTasks(body);
  for (final task in tasks) {
    final name = task.text.trim();
    if (name.isEmpty) continue;
    (task.checked ? ticked : toBuy).putIfAbsent(itemKey(name), () => name);
  }
  final written = body.split('\n').where((line) => line.trim().isNotEmpty);
  return (
    toBuy: [...toBuy.values],
    remembered: [
      for (final MapEntry(:key, :value) in ticked.entries)
        if (!toBuy.containsKey(key)) value,
    ],
    leftBehind: written.length - tasks.length,
  );
}
