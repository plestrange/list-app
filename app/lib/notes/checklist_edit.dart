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

/// A changed text, and the task index of the item to edit next.
typedef ItemEdit = ({String body, int index});

/// The [index]-th task's text. A Windows line end isn't part of it.
String itemText(String body, int index) =>
    _withoutReturn(scanTasks(body)[index].text);

/// [body] with its [index]-th task's text replaced by [text].
String setItemText(String body, int index, String text) {
  final task = scanTasks(body)[index];
  final lines = body.split('\n');
  final line = lines[task.line];
  lines[task.line] =
      line.substring(0, line.length - task.text.length) +
      text +
      (task.text.endsWith('\r') ? '\r' : '');
  return lines.join('\n');
}

/// Adds a blank item at the end of the checklist holding task [index], or above
/// everything in it when [atTop].
ItemEdit addItem(String body, int index, {bool atTop = false}) {
  final list = _Lines.of(body, index)!;
  if (atTop) {
    final added = list.lines.first.blankLike(0);
    list.lines.insert(0, added);
    return list.write(added);
  }
  final last = list.lines.lastWhere((line) => line.depth == 0);
  final added = last.blankLike(0);
  list.lines.add(added);
  return list.write(added);
}

/// Splits item [index] into [before] and a new item holding [after], as Enter
/// does. With nothing before the cut, a blank item goes above instead.
ItemEdit splitItem(String body, int index, String before, String after) {
  final list = _Lines.of(body, index)!;
  final item = list.lines[list.at];
  if (before.isEmpty && after.isNotEmpty) {
    item.text = after;
    final blank = item.blankLike(item.depth);
    list.lines.insert(list.at, blank);
    return list.write(blank);
  }
  item.text = before;
  final end = list.run.groupEnd(list.at);
  final openBelow = [for (var k = list.at + 1; k < end; k++) k]
      .any(list.run.isOpen);
  // Below its open sub-items the new item would look like it took them.
  final added = item.blankLike(item.depth + (openBelow ? 1 : 0))..text = after;
  list.lines.insert(openBelow ? list.at + 1 : end, added);
  return list.write(added);
}

/// Removes item [index], moving anything under it out one level. The index in
/// the result is the open item above it, if there is one.
({String body, int? index}) removeItem(String body, int index) {
  final list = _Lines.of(body, index)!;
  final end = list.run.groupEnd(list.at);
  for (var k = list.at + 1; k < end; k++) {
    list.lines[k].depth--;
  }
  list.lines.removeAt(list.at);
  final next = list.join();
  for (var k = list.at - 1; k >= 0; k--) {
    final above = findInRun(next, list.first + k)!;
    if (above.run.isOpen(above.at)) return (body: next, index: list.first + k);
  }
  return (body: next, index: null);
}

/// Puts item [index], with everything under it, under the item above it on
/// screen; null when there is none at its level.
ItemEdit? indentItem(String body, int index) {
  final list = _Lines.of(body, index)!;
  final depths = list.run.depths;
  for (var k = list.at - 1; k >= 0 && depths[k] >= depths[list.at]; k--) {
    if (depths[k] == depths[list.at] && list.run.isOpen(k)) {
      return list.moveGroup(list.run.groupEnd(k), depths[k] + 1);
    }
  }
  return null;
}

/// Moves item [index], with everything under it, out one level, to just after
/// its old parent's group; null at the top level.
ItemEdit? outdentItem(String body, int index) {
  final list = _Lines.of(body, index)!;
  final depths = list.run.depths;
  if (depths[list.at] == 0) return null;
  var parent = list.at - 1;
  while (depths[parent] >= depths[list.at]) {
    parent--;
  }
  return list.moveGroup(list.run.groupEnd(parent), depths[parent]);
}

/// Moves item [index], with everything under it, to just above the open item
/// [before], at that item's level; null moves it to the end of the checklist,
/// at the top level. Its old place keeps its old level.
String moveItem(String body, int index, {required int? before}) {
  final list = _Lines.of(body, index)!;
  final run = list.run;
  final to = before == null ? null : before - list.first;
  final end = run.groupEnd(list.at);
  final below = run.open.where((k) => k >= end).firstOrNull;
  if (to == below || (to != null && to >= list.at && to < end)) return body;
  return list
      .moveGroup(to ?? run.items.length, to == null ? 0 : run.depths[to])
      .body;
}

/// The open item that row [from] of [run]'s open rows lands above when moved to
/// row [to] (counted with [from] taken out), or null for the end. A landing
/// among the item's own sub-items is its old place when [dragged] there. Moved
/// down a step by a screen reader, it goes past the next item instead.
int? landingBefore(
  ChecklistRun run,
  int from,
  int to, {
  required bool dragged,
}) {
  final at = run.open[from];
  final end = run.groupEnd(at);
  final others = [...run.open]..removeAt(from);
  int? before = to < others.length ? others[to] : null;
  final below = others.where((k) => k >= end);
  if (dragged) {
    if (before != null && before > at && before < end) {
      before = below.firstOrNull;
    }
  } else if (to > from &&
      before != null &&
      before <= (below.firstOrNull ?? end)) {
    before = below.skip(1).firstOrNull;
  }
  return before == null ? null : run.items[before].index;
}

String _withoutReturn(String s) =>
    s.endsWith('\r') ? s.substring(0, s.length - 1) : s;

String _spacesBefore(String line) => RegExp(r'^[ \t]*').stringMatch(line)!;

/// One line of a checklist being changed.
class _Line {
  _Line(this.head, this.text, this.depth, this.ending, {this.isNew = false});

  /// Everything before the text: spaces, marker, box and the space after it.
  String head;
  String text;
  int depth;

  /// '\r' or nothing; null to take the ending its new place calls for.
  final String? ending;
  final bool isNew;

  /// A blank, unticked item at [depth] with this one's marker and ending.
  _Line blankLike(int depth) =>
      _Line('${head.trimLeft()[0]} [ ] ', '', depth, null, isNew: true);
}

/// A checklist run taken apart to be changed and written back.
class _Lines {
  _Lines(this._body, this.run, this.at, this.lines);

  /// The checklist holding task [index]; null when it isn't in one.
  static _Lines? of(String body, int index) {
    final found = findInRun(body, index);
    if (found == null) return null;
    final (:run, :at) = found;
    return _Lines(body, run, at, [
      for (final (k, raw) in run.lines.indexed)
        _Line(
          raw.substring(0, raw.length - run.items[k].text.length),
          _withoutReturn(run.items[k].text),
          run.depths[k],
          k == run.lines.length - 1 ? null : (raw.endsWith('\r') ? '\r' : ''),
        ),
    ]);
  }

  final String _body;
  final ChecklistRun run;

  /// The item's position in the run.
  final int at;
  final List<_Line> lines;

  /// The task index of the run's first item.
  int get first => run.items.first.index;

  /// Moves the item and everything under it to before position [to] (not one
  /// inside the group), at [depth].
  ItemEdit moveGroup(int to, int depth) {
    final item = lines[at];
    final end = run.groupEnd(at);
    final group = lines.sublist(at, end);
    final by = depth - item.depth;
    for (final line in group) {
      line.depth += by;
    }
    lines.removeRange(at, end);
    lines.insertAll(to >= end ? to - group.length : to, group);
    return write(item);
  }

  ItemEdit write(_Line next) =>
      (body: join(), index: first + lines.indexOf(next));

  /// The body with these lines in the run's place.
  String join() {
    _indent();
    final lastEnding = run.lines.last.endsWith('\r') ? '\r' : '';
    final between = run.lines.length > 1
        ? (run.lines.first.endsWith('\r') ? '\r' : '')
        : (_body.contains('\r\n') ? '\r' : '');
    final all = _body.split('\n');
    all.replaceRange(run.items.first.line, run.items.last.line + 1, [
      for (final (k, line) in lines.indexed)
        line.head +
            line.text +
            (k == lines.length - 1 ? lastEnding : line.ending ?? between),
    ]);
    return all.join('\n');
  }

  /// Gives every line spaces that Markdown reads as its depth, keeping its own
  /// where they still do.
  void _indent() {
    // By depth: the last line at that depth, under the current parent.
    final above = <_Line>[];
    for (final (k, line) in lines.indexed) {
      final parent = line.depth == 0 ? null : above[line.depth - 1];
      final sibling = above.length > line.depth ? above[line.depth] : null;
      final from = parent == null ? 0 : contentColumnOf(parent.head);
      bool fits(String spaces) {
        if (k == 0) return spaces.isEmpty;
        final column = indentOf(spaces);
        return column >= from &&
            column <= from + 3 &&
            (sibling == null || column < contentColumnOf(sibling.head));
      }

      final below = lines
          .skip(k + 1)
          .takeWhile((l) => l.depth >= line.depth)
          .where((l) => l.depth == line.depth && !l.isNew)
          .firstOrNull;
      final spaces = [
        if (!line.isNew) _spacesBefore(line.head),
        if (sibling != null) _spacesBefore(sibling.head),
        if (below != null) _spacesBefore(below.head),
      ].firstWhere(fits, orElse: () => ' ' * from);
      line.head = spaces + line.head.trimLeft();
      above
        ..length = line.depth
        ..add(line);
    }
  }
}
