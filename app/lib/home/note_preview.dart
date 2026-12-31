import '../notes/markdown_tasks.dart';
import '../notes/short_links.dart';

/// Before a sub-item, for each level: about as wide as the box above it.
const _indent = '    ';

/// A note's Markdown as plain text for its card, matching the note view: each
/// checklist that folds shows its open items as ☐ lines (☑ for a ticked one
/// with an open one under it), sub-items indented, then "+ N checked"; other
/// tasks show as ☐/☑ in place. Heading, bullet and quote marks dropped, numbered
/// lines kept, blank runs collapsed, bare links shortened except in fenced code.
String notePreview(String body) {
  // A list item with a box, as the view's task pattern: a marker, then a
  // space or tab after the box.
  final task = RegExp(r'^(?:(\d+[.)])|[-*+])\s+\[([ xX])\][ \t](.*)$');
  final mark = RegExp(r'^(#{1,6}|[-*+>])\s+');
  final out = <String>[];
  void add(String text) {
    if (text.isEmpty && (out.isEmpty || out.last.isEmpty)) return;
    out.add(text);
  }

  for (final part in splitForView(body.replaceAll('\r\n', '\n'))) {
    switch (part) {
      case ChecklistRun(
        :final items,
        :final open,
        :final depths,
        :final checkedCount,
      ):
        for (final at in open) {
          add(
            '${_indent * depths[at]}${items[at].checked ? '☑' : '☐'} ${shortenLinks(items[at].text)}',
          );
        }
        if (checkedCount > 0) add('+ $checkedCount checked');
      case MarkdownSegment(:final text):
        final fences = FenceTracker();
        for (final raw in text.split('\n')) {
          final code = fences.covers(raw);
          String shown(String text) => code ? text : shortenLinks(text);
          var line = raw.trimLeft();
          while (line.startsWith('>')) {
            line = line.substring(1).trimLeft();
          }
          final t = task.firstMatch(line);
          if (t != null) {
            final number = t.group(1) == null ? '' : '${t.group(1)} ';
            add(
              '$number${t.group(2) == ' ' ? '☐' : '☑'} ${shown(t.group(3)!)}',
            );
          } else {
            add(shown(line.replaceFirst(mark, '').trimRight()));
          }
        }
    }
  }
  while (out.isNotEmpty && out.last.isEmpty) {
    out.removeLast();
  }
  return out.join('\n');
}
