/// A note's Markdown as plain text for its card: tick boxes as ☐/☑, heading,
/// bullet and quote marks dropped, numbered lines kept, blank runs collapsed.
String notePreview(String body) {
  final task = RegExp(r'^[-*+]\s+\[([ xX])\]\s?(.*)$');
  final mark = RegExp(r'^(#{1,6}|[-*+>])\s+');
  final out = <String>[];
  for (final raw in body.replaceAll('\r\n', '\n').split('\n')) {
    final line = raw.trimLeft();
    final t = task.firstMatch(line);
    final String text;
    if (t != null) {
      text = '${t.group(1) == ' ' ? '☐' : '☑'} ${t.group(2)}';
    } else {
      text = line.replaceFirst(mark, '').trimRight();
    }
    if (text.isEmpty && (out.isEmpty || out.last.isEmpty)) continue;
    out.add(text);
  }
  while (out.isNotEmpty && out.last.isEmpty) {
    out.removeLast();
  }
  return out.join('\n');
}
