/// A note's Markdown as plain text for its card: each checklist shows its
/// unticked items as ☐ lines then "+ N checked", as the note view folds ticked
/// items away; heading, bullet and quote marks dropped, numbered lines kept,
/// blank runs collapsed.
String notePreview(String body) {
  final task = RegExp(r'^[-*+]\s+\[([ xX])\]\s?(.*)$');
  final mark = RegExp(r'^(#{1,6}|[-*+>])\s+');
  final out = <String>[];
  var checked = 0;
  void add(String text) {
    if (text.isEmpty && (out.isEmpty || out.last.isEmpty)) return;
    out.add(text);
  }

  void endRun() {
    if (checked > 0) add('+ $checked checked');
    checked = 0;
  }

  for (final raw in body.replaceAll('\r\n', '\n').split('\n')) {
    final line = raw.trimLeft();
    final t = task.firstMatch(line);
    if (t != null) {
      if (t.group(1) == ' ') {
        add('☐ ${t.group(2)}');
      } else {
        checked++;
      }
      continue;
    }
    endRun();
    add(line.replaceFirst(mark, '').trimRight());
  }
  endRun();
  while (out.isNotEmpty && out.last.isEmpty) {
    out.removeLast();
  }
  return out.join('\n');
}
