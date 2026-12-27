import 'markdown_tasks.dart';

/// The checklist run holding the [index]-th task of [body], and the task's
/// position in it; null when there's no such task or it isn't in a run.
({ChecklistRun run, int at})? findInRun(String body, int index) {
  for (final part in splitForView(body)) {
    if (part is! ChecklistRun) continue;
    final at = index - part.items.first.index;
    if (at >= 0 && at < part.items.length) return (run: part, at: at);
  }
  return null;
}

/// [body] with its [index]-th task ticked or unticked, along with everything
/// under it. Unticking also unticks the items it sits under. A task outside a
/// checklist run changes alone.
String tickItem(String body, int index) {
  final found = findInRun(body, index);
  if (found == null) return toggleTask(body, index);
  final (:run, :at) = found;
  final tick = !run.items[at].checked;
  final change = [for (var k = at; k < run.groupEnd(at); k++) k];
  if (!tick) {
    var depth = run.depths[at];
    for (var k = at - 1; k >= 0 && depth > 0; k--) {
      if (run.depths[k] >= depth) continue;
      depth = run.depths[k];
      change.add(k);
    }
  }
  var next = body;
  for (final k in change) {
    if (run.items[k].checked != tick) {
      next = toggleTask(next, run.items[k].index);
    }
  }
  return next;
}
