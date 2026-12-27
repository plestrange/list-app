// A list item (perhaps quoted) starting with a box. The markdown package shows a
// checkbox only when a space or tab follows the box, so this does too.
final _task = RegExp(r'^(\s*>)*\s*([-*+]|\d+[.)])\s+\[( |x|X)\](?=[ \t])');
final _fence = RegExp(r'^ {0,3}(`{3,}|~{3,})');

/// Follows a text's lines, in order, in and out of fenced code blocks.
class FenceTracker {
  String? _open;

  /// Whether [line], the next one, is in a fenced block or opens or closes it.
  bool covers(String line) {
    final mark = _fence.firstMatch(line)?.group(1);
    final open = _open;
    if (open == null) {
      _open = mark;
      return mark != null;
    }
    // A fence closes with the same character, at least as many times.
    if (mark != null &&
        mark[0] == open[0] &&
        mark.length >= open.length &&
        line.trim() == mark) {
      _open = null;
    }
    return true;
  }
}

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
  final fences = FenceTracker();
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (fences.covers(line)) continue;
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
  const ChecklistRun(this.items, this.lines, this.depths);

  final List<TaskLine> items;

  /// The run's lines as written.
  final List<String> lines;

  /// How deep each item sits: 0 at the top level.
  final List<int> depths;

  /// The position just past the item at [at] and everything under it.
  int groupEnd(int at) {
    var end = at + 1;
    while (end < items.length && depths[end] > depths[at]) {
      end++;
    }
    return end;
  }

  /// Whether the item at [at] shows in the open part: it's unticked, or
  /// something under it is (which folding would hide).
  bool isOpen(int at) =>
      items.getRange(at, groupEnd(at)).any((item) => !item.checked);

  /// The positions of the items in the open part.
  List<int> get open => [
    for (var at = 0; at < items.length; at++)
      if (isOpen(at)) at,
  ];

  /// The rows of the "N checked" group, in order. A label is the name of an
  /// item still in the open part, shown above the folded ones under it.
  List<({int at, bool label})> get folded => [
    for (var at = 0; at < items.length; at++)
      if (!isOpen(at))
        (at: at, label: false)
      else if ([for (var k = at + 1; k < groupEnd(at); k++) k]
          .any((k) => !isOpen(k)))
        (at: at, label: true),
  ];

  int get checkedCount => folded.where((row) => !row.label).length;
}

/// The column [line]'s text starts at: its leading spaces, a tab going on to
/// the next multiple of 4.
int indentOf(String line) => _columns(line, 0, 0).column;

/// The column a bullet task's box starts at. Something indented at least this
/// far, below it, is under it.
int contentColumnOf(String line) {
  final marker = _columns(line, 0, 0);
  return _columns(line, marker.at + 1, marker.column + 1).column;
}

/// Skips the spaces and tabs in [line] from [at], which is at [column].
({int at, int column}) _columns(String line, int at, int column) {
  while (at < line.length && (line[at] == ' ' || line[at] == '\t')) {
    column += line[at] == '\t' ? 4 - column % 4 : 1;
    at++;
  }
  return (at: at, column: column);
}

/// How deep Markdown nests each of [lines], all bullet tasks, or null if it
/// would draw one of them as plain text for being indented too far.
List<int>? _depthsOf(List<String> lines) {
  final parents = <int>[]; // content columns
  final depths = <int>[];
  for (final line in lines) {
    final indent = indentOf(line);
    while (parents.isNotEmpty && indent < parents.last) {
      parents.removeLast();
    }
    if (parents.isNotEmpty && indent > parents.last + 3) return null;
    depths.add(parents.length);
    parents.add(contentColumnOf(line));
  }
  return depths;
}

// A task that can be in a run: a bullet, not numbered, not quoted.
final _bulletTask = RegExp(r'^[ \t]*[-*+][ \t]+\[');
// A line that would carry a list on: indented, or a list item of any kind.
final _listy = RegExp(r'^(\s+\S|\s*([-*+]|\d+[.)])(\s|$))');
// Lines that end a list rather than continue it.
final _ender = RegExp(r'^ {0,3}(#{1,6}(\s|$)|>|`{3,}|~{3,})');

/// Cuts [body] into Markdown segments and checklist runs, in order. Joining
/// every segment's lines gives back the body.
///
/// A block of consecutive task lines becomes a run only when folding can't
/// change its shape: every line is a bullet task, the first one unindented,
/// the line before doesn't carry a list on into it, and a blank line, the end,
/// a heading, a quote or a code fence follows. Any other task block (numbered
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
    final block = lines.sublist(i, end);
    final depths =
        indentOf(block.first) == 0 && block.every(_bulletTask.hasMatch)
        ? _depthsOf(block)
        : null;
    final folds =
        depths != null &&
        (before == null || before.trim().isEmpty || !_listy.hasMatch(before)) &&
        (after == null || after.trim().isEmpty || _ender.hasMatch(after));
    if (folds) {
      flushText();
      parts.add(
        ChecklistRun([for (var k = i; k < end; k++) byLine[k]!], block, depths),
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
