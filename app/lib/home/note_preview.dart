import '../notes/markdown_tasks.dart';

/// A note's Markdown as plain text for its card, matching the note view: each
/// checklist that folds shows its unticked items as ☐ lines then "+ N
/// checked"; other tasks show as ☐/☑ in place. Heading, bullet and quote marks
/// dropped, numbered lines kept, blank runs collapsed.
String notePreview(String body) {
  final task = RegExp(r'^((\d+[.)])\s+)?(?:[-*+]\s+)?\[([ xX])\]\s?(.*)$');
  final mark = RegExp(r'^(#{1,6}|[-*+>])\s+');
  final out = <String>[];
  void add(String text) {
    if (text.isEmpty && (out.isEmpty || out.last.isEmpty)) return;
    out.add(text);
  }

  for (final part in splitForView(body.replaceAll('\r\n', '\n'))) {
    switch (part) {
      case ChecklistRun(:final items):
        for (final t in items) {
          if (!t.checked) add('☐ ${t.text}');
        }
        final checked = items.where((t) => t.checked).length;
        if (checked > 0) add('+ $checked checked');
      case MarkdownSegment(:final text):
        for (final raw in text.split('\n')) {
          var line = raw.trimLeft();
          while (line.startsWith('>')) {
            line = line.substring(1).trimLeft();
          }
          final t = task.firstMatch(
            line.replaceFirst(RegExp(r'^[-*+]\s+(?=\[)'), ''),
          );
          if (t != null) {
            final number = t.group(2) == null ? '' : '${t.group(2)} ';
            add('$number${t.group(3) == ' ' ? '☐' : '☑'} ${t.group(4)}');
          } else {
            add(line.replaceFirst(mark, '').trimRight());
          }
        }
    }
  }
  while (out.isNotEmpty && out.last.isEmpty) {
    out.removeLast();
  }
  return out.join('\n');
}
