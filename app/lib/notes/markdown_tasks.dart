// A list item (perhaps quoted) starting with a box. The markdown package shows a
// checkbox only when a space or tab follows the box, so this does too.
final _task = RegExp(r'^(\s*>)*\s*([-*+]|\d+[.)])\s+\[( |x|X)\](?=[ \t])');
final _fence = RegExp(r'^ {0,3}(`{3,}|~{3,})');

/// One task line: its line number in the body, its number among the boxes the
/// formatted view draws, whether it's ticked or inside a blockquote, and the
/// text after its box.
class TaskLine {
  const TaskLine({
    required this.line,
    required this.index,
    required this.checked,
    required this.quoted,
    required this.text,
  });

  final int line;
  final int index;
  final bool checked;
  final bool quoted;
  final String text;
}

/// Every task in [body], in order, skipping fenced code blocks and counting
/// only the boxes the formatted view draws. `[X]` counts as ticked.
List<TaskLine> scanTasks(String body) {
  final lines = body.split('\n');
  final tasks = <TaskLine>[];
  String? fence;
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
    tasks.add(
      TaskLine(
        line: i,
        index: tasks.length,
        checked: match.group(3) != ' ',
        quoted: match.group(1) != null,
        // The lookahead guarantees one space or tab after the box.
        text: line.substring(match.end + 1),
      ),
    );
  }
  return tasks;
}

/// [body] with its [index]-th task (as [scanTasks] numbers them) ticked or
/// unticked. Returns [body] unchanged when there is no such task.
String toggleTask(String body, int index) {
  if (index < 0) return body;
  final tasks = scanTasks(body);
  if (index >= tasks.length) return body;
  final lines = body.split('\n');
  final line = lines[tasks[index].line];
  // The mark sits just before the closing bracket at the end of the match.
  final at = _task.firstMatch(line)!.end - 2;
  final next = line[at] == ' ' ? 'x' : ' ';
  lines[tasks[index].line] = line.replaceRange(at, at + 1, next);
  return lines.join('\n');
}

/// A piece of a note for the formatted view.
sealed class ViewSegment {
  const ViewSegment();
}

/// Ordinary Markdown, with the indexes of any (quoted) tasks drawn inside it.
class MarkdownSegment extends ViewSegment {
  const MarkdownSegment(this.text, this.taskIndexes);

  final String text;
  final List<int> taskIndexes;
}

/// A run of consecutive task lines outside blockquotes: shown as a checklist
/// whose ticked items fold into a group.
class ChecklistRun extends ViewSegment {
  const ChecklistRun(this.items, this.lines);

  final List<TaskLine> items;

  /// The run's lines as written.
  final List<String> lines;
}

// A task that can fold: an unindented bullet, not numbered, not quoted.
final _plainTask = RegExp(r'^[-*+][ \t]+\[');
// A line that would carry a list on: indented, or a list item of any kind.
final _listy = RegExp(r'^(\s+\S|\s*([-*+]|\d+[.)])(\s|$))');
// Lines that end a list rather than continue it.
final _ender = RegExp(r'^ {0,3}(#{1,6}(\s|$)|>|`{3,}|~{3,})');

/// Cuts [body] into Markdown segments and checklist runs, in order. Joining
/// every segment's lines gives back the body.
///
/// A block of consecutive task lines becomes a run only when folding can't
/// change its shape: every line is an unindented bullet task, the line before
/// doesn't carry a list on into it, and a blank line, the end, a heading, a
/// quote or a code fence follows. Any other task block (sub-tasks, numbered
/// tasks, tasks inside a longer list or with continuation lines) stays in the
/// Markdown with its task indexes, its boxes drawn in place, as quoted tasks
/// do.
List<ViewSegment> splitForView(String body) {
  final lines = body.split('\n');
  final byLine = {for (final t in scanTasks(body)) t.line: t};
  final parts = <ViewSegment>[];
  var text = <String>[];
  var indexes = <int>[];

  void flushText() {
    if (text.isEmpty) return;
    parts.add(MarkdownSegment(text.join('\n'), indexes));
    text = [];
    indexes = [];
  }

  var i = 0;
  while (i < lines.length) {
    final first = byLine[i];
    if (first == null || first.quoted) {
      text.add(lines[i]);
      if (first != null) indexes.add(first.index);
      i++;
      continue;
    }
    // The block of unquoted task lines starting here.
    var end = i;
    while (end < lines.length && byLine[end] != null && !byLine[end]!.quoted) {
      end++;
    }
    final before = i == 0 ? null : lines[i - 1];
    final after = end == lines.length ? null : lines[end];
    final folds =
        [for (var k = i; k < end; k++) lines[k]].every(_plainTask.hasMatch) &&
        (before == null || before.trim().isEmpty || !_listy.hasMatch(before)) &&
        (after == null || after.trim().isEmpty || _ender.hasMatch(after));
    if (folds) {
      flushText();
      parts.add(
        ChecklistRun([
          for (var k = i; k < end; k++) byLine[k]!,
        ], lines.sublist(i, end)),
      );
    } else {
      for (var k = i; k < end; k++) {
        text.add(lines[k]);
        indexes.add(byLine[k]!.index);
      }
    }
    i = end;
  }
  flushText();
  return parts;
}
