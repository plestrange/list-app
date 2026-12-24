import 'dart:convert';

import 'package:unorm_dart/unorm_dart.dart' as unorm;

/// The document ID of the remembered item called [name]: its cleaned-up name, so
/// "Red onions" and "red onion" are one item, on both phones and on the web.
///
/// **Frozen.** These IDs are stored, and two phones may run different builds, so
/// any change here would give one thing two keys (it would need a migration).
/// Better plural handling belongs in how suggestions match, never here. The key
/// is never shown, so it needn't be a real word: "cookie" and "cookies" both
/// become "cooky".
String itemKey(String name) {
  // The phone and the web lowercase İ and a final Σ differently. (They also differ
  // on some capitals of rare scripts, such as Cherokee; left alone.)
  final lower = unorm
      .nfc(name)
      .replaceAll('\u0130', 'i')
      .toLowerCase()
      .replaceAll('\u03c2', '\u03c3')
      .replaceAll('\u2019', "'");
  final words = unorm.nfc(lower).trim().split(_spaces);
  words.last = _singular(words.last);

  final key = StringBuffer('i-');
  var bytes = 2;
  for (final rune in words.join(' ').runes) {
    final char = switch (rune) {
      0x25 => '%25',
      0x2f => '%2F',
      _ => String.fromCharCode(rune),
    };
    bytes += utf8.encode(char).length;
    if (bytes > _maxBytes) break;
    key.write(char);
  }
  return key.toString();
}

const _maxBytes = 400;
final _spaces = RegExp(r'\s+');
final _pluralS = RegExp(r'\p{L}s$', unicode: true);
final _es = RegExp(r'(ch|sh|x|ss|zz)es$');

const _irregular = {
  // Not plurals of another thing on a list.
  'glasses': 'glasses',
  'molasses': 'molasses',
  'leaves': 'leaf',
  'loaves': 'loaf',
  'knives': 'knife',
  'halves': 'half',
  'quiches': 'quiche',
  'brioches': 'brioche',
  'canoes': 'canoe',
};

String _singular(String w) {
  String drop(int n) => w.substring(0, w.length - n);
  if (_irregular[w] case final known?) return known;
  if (w.length <= 3) return w;
  if (w.length > 4 && w.endsWith('ies')) return '${drop(3)}y';
  if (w.length > 4 && w.endsWith('ie')) return '${drop(2)}y';
  if (w.length > 5 && w.endsWith('oes')) return drop(2);
  if (_es.hasMatch(w)) return drop(2);
  if (w.endsWith('ss') || w.endsWith('us')) return w;
  return _pluralS.hasMatch(w) ? drop(1) : w;
}
