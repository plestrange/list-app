// A list item (perhaps quoted) starting with a box. The markdown package shows a
// checkbox only when a space or tab follows the box, so this does too.
final _task = RegExp(r'^(\s*>)*\s*([-*+]|\d+[.)])\s+\[( |x|X)\](?=[ \t])');
final _fence = RegExp(r'^ {0,3}(`{3,}|~{3,})');

/// [body] with its [index]-th task (counting from 0, in order, skipping fenced
/// code blocks, counting only the boxes the formatted view draws) checked or
/// unchecked. `[X]` counts as checked. Returns [body]
/// unchanged when there is no such task.
String toggleTask(String body, int index) {
  if (index < 0) return body;
  final lines = body.split('\n');
  String? fence;
  var seen = 0;
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final opening = _fence.firstMatch(line)?.group(1);
    if (fence != null) {
      // A fence closes with the same character, at least as many times.
      if (opening != null &&
          opening[0] == fence[0] &&
          opening.length >= fence.length &&
          line.trim() == opening) {
        fence = null;
      }
      continue;
    }
    if (opening != null) {
      fence = opening;
      continue;
    }
    final match = _task.firstMatch(line);
    if (match == null) continue;
    if (seen++ != index) continue;
    // The mark sits just before the closing bracket at the end of the match.
    final at = match.end - 2;
    final next = line[at] == ' ' ? 'x' : ' ';
    lines[i] = line.replaceRange(at, at + 1, next);
    return lines.join('\n');
  }
  return body;
}
