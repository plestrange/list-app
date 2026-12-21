import '../data/models.dart';

class SearchHit {
  const SearchHit(this.page, this.snippet);

  final Page page;

  /// The text around the first match in the body, cut with "…" where it is
  /// shortened. Empty when only the title matched.
  final String snippet;
}

const _context = 40;

/// The pages (not in Trash) whose title or body contains [query], ignoring
/// case, in the order given. A blank [query] matches nothing.
List<SearchHit> searchPages(List<Page> pages, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return const [];
  final hits = <SearchHit>[];
  for (final p in pages) {
    if (p.inTrash) continue;
    final inTitle = p.title.toLowerCase().contains(q);
    final at = p.body.toLowerCase().indexOf(q);
    if (!inTitle && at < 0) continue;
    hits.add(SearchHit(p, at >= 0 ? _snippet(p.body, at, q.length) : ''));
  }
  return hits;
}

String _snippet(String body, int at, int length) {
  final start = at - _context < 0 ? 0 : at - _context;
  final end = at + length + _context > body.length
      ? body.length
      : at + length + _context;
  final text = body.substring(start, end).replaceAll(RegExp(r'\s+'), ' ');
  return '${start > 0 ? '…' : ''}$text${end < body.length ? '…' : ''}';
}
