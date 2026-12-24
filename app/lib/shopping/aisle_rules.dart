import 'dart:convert';

import 'package:flutter/services.dart';

/// One aisle of the built-in rules: a frozen [key] (stored on a list's aisles
/// as `ruleAisle`), its display [name], and its [phrases] as written in the
/// file, which double as catalog suggestions.
class RuleAisle {
  const RuleAisle({
    required this.key,
    required this.name,
    required this.phrases,
  });

  final String key;
  final String name;
  final List<String> phrases;
}

class _Phrase {
  _Phrase(this.aisleKey, List<String> words)
    : forms = [for (final w in words) _forms(w)];

  final String aisleKey;
  final List<Set<String>> forms;
}

/// The aisle rules: which grocery aisle an item name belongs to.
///
/// First, an aisle's `exact` names: the whole item name, plurals not ignored
/// ("pepper" is the spice, "peppers" are not). Then its `always` words, which
/// decide wherever they appear ("frozen", "canned"); the first in the name wins.
/// Then the phrases.
///
/// A phrase matches when its words appear one after another in the item's
/// words, ignoring case, accents and plurals. The phrase with the most words
/// wins; between equal-length phrases the one matching furthest right wins,
/// because grocery names put the deciding word last ("apple juice"); then the
/// earliest in the file.
class AisleRules {
  AisleRules._(
    this.aisles,
    this.catalog,
    this._always,
    this._exact,
    this._phrases,
  );

  factory AisleRules.fromJson(Map<String, Object?> json) {
    final list = json['aisles'];
    if (list is! List<Object?>) {
      throw const FormatException('aisle rules: "aisles" must be a list');
    }
    final aisles = <RuleAisle>[];
    final phrases = <_Phrase>[];
    final always = <String, String>{};
    final exact = <String, String>{};
    final catalog = <({String phrase, String aisleKey})>[];
    final keys = <String>{};
    for (final entry in list) {
      if (entry is! Map<String, Object?>) {
        throw const FormatException('aisle rules: each aisle must be a map');
      }
      final key = entry['key'];
      final name = entry['name'];
      if (key is! String || key.isEmpty) {
        throw const FormatException('aisle rules: an aisle needs a "key"');
      }
      if (name is! String || name.isEmpty) {
        throw FormatException('aisle rules: "$key" needs a "name"');
      }
      if (!keys.add(key)) {
        throw FormatException('aisle rules: duplicate key "$key"');
      }
      for (final (_, words) in _texts(entry, key, 'always')) {
        for (final word in words) {
          always.putIfAbsent(word, () => key);
        }
      }
      for (final (written, words) in _texts(entry, key, 'exact')) {
        exact.putIfAbsent(words.join(' '), () => key);
        catalog.add((phrase: written, aisleKey: key));
      }
      final written = <String>[];
      for (final (phrase, words) in _texts(entry, key, 'phrases')) {
        written.add(phrase);
        phrases.add(_Phrase(key, words));
        catalog.add((phrase: phrase, aisleKey: key));
      }
      aisles.add(
        RuleAisle(key: key, name: name, phrases: List.unmodifiable(written)),
      );
    }
    return AisleRules._(
      List.unmodifiable(aisles),
      List.unmodifiable(catalog),
      always,
      exact,
      phrases,
    );
  }

  /// The texts in [field] of the aisle [key], each as written and as words.
  /// Only `phrases` is required.
  static List<(String, List<String>)> _texts(
    Map<String, Object?> entry,
    String key,
    String field,
  ) {
    final list = entry[field];
    if (list == null && field != 'phrases') return const [];
    if (list is! List<Object?>) {
      throw FormatException('aisle rules: "$key" $field must be a list');
    }
    return [
      for (final text in list)
        if (text is! String)
          throw FormatException('aisle rules: "$key" has a non-text in $field')
        else
          switch (nameWords(text)) {
            [] => throw FormatException(
              'aisle rules: "$key" $field has "$text", which is empty',
            ),
            final words => (text, words),
          },
    ];
  }

  /// Reads `assets/aisle_rules.json` from [bundle], or the app's bundle.
  static Future<AisleRules> load([AssetBundle? bundle]) async {
    final text = await (bundle ?? rootBundle).loadString(
      'assets/aisle_rules.json',
    );
    final json = jsonDecode(text);
    if (json is! Map<String, Object?>) {
      throw const FormatException('aisle rules: the file must be an object');
    }
    return AisleRules.fromJson(json);
  }

  /// The rule aisles, in file order.
  final List<RuleAisle> aisles;

  /// Everything worth suggesting, as written, with its aisle, in file order.
  final List<({String phrase, String aisleKey})> catalog;
  final Map<String, String> _always;
  final Map<String, String> _exact;
  final List<_Phrase> _phrases;

  RuleAisle? aisle(String key) {
    for (final a in aisles) {
      if (a.key == key) return a;
    }
    return null;
  }

  /// The key of the rule aisle [itemName] belongs to, or null.
  String? match(String itemName) {
    final name = nameWords(itemName);
    if (_exact[name.join(' ')] case final key?) return key;
    for (final word in name) {
      if (_always[word] case final key?) return key;
    }
    final words = [for (final w in name) _forms(w)];
    _Phrase? best;
    var bestEnd = -1;
    // Strict comparisons keep the earliest phrase in the file on a full tie.
    for (final phrase in _phrases) {
      final end = _lastEnd(phrase.forms, words);
      if (end < 0) continue;
      if (best == null ||
          phrase.forms.length > best.forms.length ||
          (phrase.forms.length == best.forms.length && end > bestEnd)) {
        best = phrase;
        bestEnd = end;
      }
    }
    return best?.aisleKey;
  }
}

/// Where the last match of [phrase] ends in [words] (exclusive), or -1.
int _lastEnd(List<Set<String>> phrase, List<Set<String>> words) {
  for (var start = words.length - phrase.length; start >= 0; start--) {
    var all = true;
    for (var i = 0; i < phrase.length; i++) {
      if (!_meet(phrase[i], words[start + i])) {
        all = false;
        break;
      }
    }
    if (all) return start + phrase.length;
  }
  return -1;
}

bool _meet(Set<String> a, Set<String> b) => a.any(b.contains);

/// True when two normalised words match under the plural rule.
bool sameWord(String a, String b) => _meet(_forms(a), _forms(b));

/// True when two item names match word for word under the plural rule.
bool sameName(String a, String b) {
  final x = nameWords(a), y = nameWords(b);
  if (x.isEmpty || x.length != y.length) return false;
  for (var i = 0; i < x.length; i++) {
    if (!sameWord(x[i], y[i])) return false;
  }
  return true;
}

/// A word and the singular forms it might be the plural of.
Set<String> _forms(String w) {
  final forms = {w};
  if (w.length > 3 && w.endsWith('s') && !w.endsWith('ss')) {
    forms.add(w.substring(0, w.length - 1));
    if (w.endsWith('es')) forms.add(w.substring(0, w.length - 2));
    if (w.endsWith('ies')) {
      final stem = w.substring(0, w.length - 3);
      forms
        ..add('${stem}y')
        ..add('${stem}ie');
    }
    if (w.endsWith('ves')) {
      final stem = w.substring(0, w.length - 3);
      forms
        ..add('${stem}f')
        ..add('${stem}fe');
    }
  }
  return forms;
}

const _fold = {
  'à': 'a',
  'á': 'a',
  'â': 'a',
  'ä': 'a',
  'ã': 'a',
  'å': 'a',
  'ç': 'c',
  'è': 'e',
  'é': 'e',
  'ê': 'e',
  'ë': 'e',
  'ì': 'i',
  'í': 'i',
  'î': 'i',
  'ï': 'i',
  'ñ': 'n',
  'ò': 'o',
  'ó': 'o',
  'ô': 'o',
  'ö': 'o',
  'õ': 'o',
  'ø': 'o',
  'ù': 'u',
  'ú': 'u',
  'û': 'u',
  'ü': 'u',
  'ý': 'y',
  'ÿ': 'y',
  'ł': 'l',
  'œ': 'oe',
  'æ': 'ae',
  'ß': 'ss',
  'č': 'c',
  'š': 's',
  'ž': 'z',
};
final _combining = RegExp('[\u0300-\u036f]');
final _apostrophe = RegExp("['\u2019]");
final _other = RegExp(r'[^\p{L}\p{Nd}&]+', unicode: true);

/// An item name as matching sees it: lowercase words with accents folded,
/// apostrophes dropped ("M&M's" → "m&ms"), a lone "&" read as "and", and
/// other punctuation as spaces.
/// For matching and suggestions only, not the remembered-item key.
List<String> nameWords(String name) {
  final lower = name.toLowerCase().replaceAll(_combining, '');
  final folded = StringBuffer();
  for (final rune in lower.runes) {
    final c = String.fromCharCode(rune);
    folded.write(_fold[c] ?? c);
  }
  return folded
      .toString()
      .replaceAll(_apostrophe, '')
      .replaceAll(_other, ' ')
      .split(' ')
      .where((w) => w.isNotEmpty)
      // "Half & Half" reads as "half and half".
      .map((w) => w == '&' ? 'and' : w)
      .toList();
}
