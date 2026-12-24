import 'dart:convert';

import 'package:unorm_dart/unorm_dart.dart' as unorm;

/// The document ID of the remembered item called [name]: its cleaned-up name, so
/// "Red onions" and "red onion" are one item, on both phones and on the web.
///
/// **Frozen.** These IDs are stored, and two phones may run different builds, so
/// any change here would give one thing two keys (it would need a migration).
/// Better plural handling belongs in how suggestions match, never here. The key
/// is never shown, so it needn't be a real word: singular and plural are trimmed to
/// one stem ("cookie" and "cookies" both become "cooky", "axe" and "axes" "ax").
String itemKey(String name) {
  final words = _cleanWords(name);
  if (!_ownItems.contains(words.join(' '))) {
    words.last = _stem(words.last);
  }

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

/// True for a name that never merges with its singular or plural, because the two
/// are different things: pepper (the spice) and peppers, a glass and glasses, mint
/// (the herb) and mints. Only the whole name: wine glasses are wine glass.
/// Looser matching must leave these alone too.
bool isOwnItem(String name) => _ownItems.contains(_cleanWords(name).join(' '));

const _ownItems = {'pepper', 'peppers', 'glass', 'glasses', 'mint', 'mints'};

List<String> _cleanWords(String name) {
  // The phone and the web lowercase İ and a final Σ differently. (They also differ
  // on some capitals of rare scripts, such as Cherokee; left alone.)
  final lower = unorm
      .nfc(name)
      .replaceAll('\u0130', 'i')
      .toLowerCase()
      .replaceAll('\u03c2', '\u03c3')
      .replaceAll(_unseen, '')
      .replaceAll(_apostrophes, "'");
  final whole = unorm.nfc(lower).trim();
  // "Lay's" is "Lays", and "eggs." is "eggs".
  final bare = whole.replaceAll("'", '').replaceFirst(_endMarks, '').trim();
  return (bare.isEmpty ? whole : bare).split(_spaces);
}

const _maxBytes = 400;
final _spaces = RegExp(r'\s+');
final _apostrophes = RegExp('[\u2018\u2019\u02bc\u0060\u00b4]');
final _unseen = RegExp('[\u200b\u2060\ufeff\u00ad]'); // zero-width, soft hyphen
final _endMarks = RegExp('[.,;:!?\u2026]+\$');
// A digit too: 2x4s.
final _pluralS = RegExp(r'[\p{L}\p{Nd}]s$', unicode: true);
final _es = RegExp(r'(ch|sh|x|ss|zz)es$');
final _silentE = RegExp(r'(ch|sh|s|z)e$');

const _irregular = {
  // Not plurals, or not of another thing on a list.
  'molasses': 'molasses',
  'clothes': 'clothes',
  'lens': 'lens',
  'canvas': 'canvas',
  'iris': 'iris',
  'thermos': 'thermos',
  'trellis': 'trellis',
  'atlas': 'atlas',
  'clevis': 'clevis',
  'christmas': 'christmas',
  'clematis': 'clematis',
  'amaryllis': 'amaryllis',
  'leaves': 'leaf',
  'loaves': 'loaf',
  'halves': 'half',
  'shelves': 'shelf',
  'bookshelves': 'bookshelf',
  'scarves': 'scarf',
  'calves': 'calf',
  'hooves': 'hoof',
  'wolves': 'wolf',
  'knives': 'knife',
  'pocketknives': 'pocketknife',
  'penknives': 'penknife',
  'jackknives': 'jackknife',
  'meatloaves': 'meatloaf',
  // Plurals the rules below would miss.
  'quizzes': 'quiz',
  'menus': 'menu',
  'yuzus': 'yuzu',
  'tofus': 'tofu',
  'tiramisus': 'tiramisu',
  'tutus': 'tutu',
  'mice': 'mous', // what "mouse" is trimmed to
  'aas': 'aa',
  'pjs': 'pj',
  'tvs': 'tv',
  'cds': 'cd',
};

String _stem(String w) => _irregular[w] ?? _trimEnding(_dropPlural(w));

String _dropPlural(String w) {
  String drop(int n) => w.substring(0, w.length - n);
  if (w.length <= 3) return w;
  if (w.length > 4 && w.endsWith('ies')) return '${drop(3)}y';
  if (w.length > 5 && w.endsWith('oes')) return drop(2);
  if (_es.hasMatch(w)) return drop(2);
  if (w.endsWith('ss') || w.endsWith('us')) return w;
  return _pluralS.hasMatch(w) ? drop(1) : w;
}

/// Makes a singular meet what [_dropPlural] leaves of its plural, where English
/// doesn't say which it was: "axes" is from "axe" or "ax", "buses" from "bus".
String _trimEnding(String w) {
  String drop(int n) => w.substring(0, w.length - n);
  final n = w.length;
  if (n > 3 && w.endsWith('ie')) return '${drop(2)}y';
  if (n > 3 && w.endsWith('i')) return '${drop(1)}y';
  if (n > 4 && w.endsWith('oe')) return drop(1);
  if (n > 2 && w.endsWith('xe')) return drop(1);
  if (n > 3 && _silentE.hasMatch(w)) return drop(1);
  return w;
}
