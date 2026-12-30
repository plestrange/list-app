import '../data/models.dart';

class SearchHit {
  const SearchHit(this.page, this.snippet);

  final Page page;

  /// The text around the first match in the body, cut with "…" where it is
  /// shortened. Empty when only the title matched.
  final String snippet;
}

const _context = 40;

/// The pages [Page.showsFor] [uid] at [now] whose title or body contains [query],
/// ignoring case, in the order given. A blank [query] matches nothing.
List<SearchHit> searchPages(
  List<Page> pages,
  String query, {
  required String uid,
  required DateTime now,
}) {
  final q = query.trim();
  if (q.isEmpty) return const [];
  // Matched on the original text: lowercasing can change a string's length
  // ("İ"), which would shift every offset.
  final pattern = RegExp(RegExp.escape(q), caseSensitive: false, unicode: true);
  final hits = <SearchHit>[];
  for (final p in pages) {
    if (!p.showsFor(uid, now)) continue;
    final inTitle = pattern.hasMatch(p.title);
    final m = pattern.firstMatch(p.body);
    if (!inTitle && m == null) continue;
    hits.add(SearchHit(p, m == null ? '' : _snippet(p.body, m.start, m.end)));
  }
  return hits;
}

String _snippet(String body, int matchStart, int matchEnd) {
  var start = matchStart - _context < 0 ? 0 : matchStart - _context;
  var end = matchEnd + _context > body.length
      ? body.length
      : matchEnd + _context;
  // Never cut a surrogate pair in half.
  if (start > 0 && _isLow(body.codeUnitAt(start))) start++;
  if (end < body.length && _isHigh(body.codeUnitAt(end - 1))) end--;
  final text = body.substring(start, end).replaceAll(RegExp(r'\s+'), ' ');
  return '${start > 0 ? '…' : ''}$text${end < body.length ? '…' : ''}';
}

bool _isLow(int u) => u >= 0xDC00 && u <= 0xDFFF;
bool _isHigh(int u) => u >= 0xD800 && u <= 0xDBFF;
