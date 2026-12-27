import 'package:flutter/services.dart';

import 'checklist_edit.dart';
import 'markdown_tasks.dart';

// Quote marks and spaces, then a bullet or number if there is one.
final _lead = RegExp(r'^((?:\s*>)*)(\s*)((?:[-*+]|\d+[.)])(?:[ \t]+|$))?');
final _fenceLine = RegExp(r'^ {0,3}(`{3,}|~{3,})');
final _bulletHead = RegExp(r'^[ \t]*[-*+][ \t]+(?=\[)');

/// Makes the line of [body] at [offset] a checklist item. `index` is its task
/// index if it can be edited in place; otherwise (a numbered, quoted or mixed
/// list, or code) editing goes on in the raw text at `cursor`, the end of the
/// line.
({String body, int? index, int cursor}) startChecklist(
  String body,
  int offset,
) {
  final lines = body.split('\n');
  final at = '\n'.allMatches(body.substring(0, offset)).length;
  final line = lines[at];

  ({String body, int? index, int cursor}) result(List<String> lines, int at) {
    final next = lines.join('\n');
    int? index;
    for (final task in scanTasks(next)) {
      if (task.line == at) index = task.index;
    }
    var cursor = at;
    for (final line in lines.take(at + 1)) {
      cursor += line.length;
    }
    return (
      body: next,
      index: index == null || findInRun(next, index) == null ? null : index,
      cursor: lines[at].endsWith('\r') ? cursor - 1 : cursor,
    );
  }

  bool isTask(List<String> lines) =>
      scanTasks(lines.join('\n')).any((task) => task.line == at);

  final inCode =
      _fenceLine.hasMatch(line) || !isTask([...lines]..[at] = '- [ ] x');
  if (inCode || isTask(lines)) return result(lines, at);

  final lead = _lead.firstMatch(line)!;
  final (quote, spaces, marker) = (lead[1]!, lead[2]!, lead[3]);
  final text = line.substring(lead.end);
  final plain = quote.isEmpty && marker == null;
  lines[at] = switch (marker) {
    null when plain => '- [ ] $text',
    null => '$quote$spaces- [ ] $text',
    _ =>
      '$quote$spaces${marker.trimRight() == marker ? '$marker ' : marker}'
          '[ ] $text',
  };
  final joined = result(lines, at);
  if (joined.index != null || !plain) return joined;
  // The text around it would run into the list: set it apart.
  for (final (before, after) in [(true, false), (false, true), (true, true)]) {
    final apart = result([
      ...lines.take(at),
      if (before) '',
      lines[at],
      if (after) '',
      ...lines.skip(at + 1),
    ], before ? at + 1 : at);
    if (apart.index != null) return apart;
  }
  return joined;
}

/// Makes Enter at the end of a `- [ ]` line start the next one, and on a blank
/// one remove the box.
class ChecklistEnterFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final (old, text) = (oldValue.text, newValue.text);
    final at = newValue.selection.baseOffset - 1;
    if (!newValue.selection.isCollapsed ||
        at < 0 ||
        text.length != old.length + 1 ||
        text[at] != '\n' ||
        old != text.replaceRange(at, at + 1, '') ||
        (at < old.length && old[at] != '\n')) {
      return newValue;
    }
    final start = at == 0 ? 0 : old.lastIndexOf('\n', at - 1) + 1;
    final line = old.substring(start, at);
    final head = _bulletHead.stringMatch(line);
    if (head == null) return newValue;
    final number = '\n'.allMatches(old.substring(0, start)).length;
    final task = scanTasks(old)
        .where((task) => task.line == number)
        .firstOrNull;
    if (task == null) return newValue;
    if (task.text.trim().isEmpty) {
      return TextEditingValue(
        text: old.replaceRange(start, at, ''),
        selection: TextSelection.collapsed(offset: start),
      );
    }
    final next = '\n$head[ ] ';
    return TextEditingValue(
      text: old.replaceRange(at, at, next),
      selection: TextSelection.collapsed(offset: at + next.length),
    );
  }
}
