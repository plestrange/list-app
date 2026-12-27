import 'package:markdown/markdown.dart' as md;

final _scheme = RegExp('^https?://', caseSensitive: false);
final _www = RegExp(r'^www\.(?=[^.]+\.)', caseSensitive: false);

/// How a bare [url] is shown: its site and a bit of what follows. Longer than
/// 32 characters, it's cut after 30, but never inside the site, so one site
/// can't pass for another. An address that can't be read is left as it is.
String shortLinkLabel(String url) {
  final scheme = _scheme.firstMatch(url)?.end ?? 0;
  final uri = Uri.tryParse(scheme == 0 ? 'http://$url' : url);
  if (uri == null || uri.host.isEmpty) return url;

  // Taken from the text: Uri would escape characters again.
  final address = url.substring(scheme);
  final siteEnd = address.indexOf(RegExp('[/?#]'));
  final authority = siteEnd < 0 ? address : address.substring(0, siteEnd);
  final host = authority.substring(authority.lastIndexOf('@') + 1);
  if (host.replaceFirst(RegExp(r':\d*$'), '').toLowerCase() !=
      uri.host.toLowerCase()) {
    return url;
  }

  final site = host.replaceFirst(_www, '');
  final rest = siteEnd < 0 ? '' : address.substring(siteEnd);
  final label = rest == '/' ? site : '$site$rest';
  if (label.length <= 32) return label;
  var cut = site.length > 30 ? site.length : 30;
  if (cut >= label.length) return label;
  // Not between the two halves of an emoji.
  if (label.codeUnitAt(cut) & 0xFC00 == 0xDC00) cut--;
  return '${label.substring(0, cut)}…';
}

final _maybeLink = RegExp(r'://|www\.', caseSensitive: false);

/// [line] of Markdown, still as raw text, with its bare links shortened,
/// as the note view shows them. Links in angle brackets stay as written.
String shortenLinks(String line) {
  // Home rebuilds its cards often, and few lines have a link.
  if (!_maybeLink.hasMatch(line)) return line;
  final links = ShortLinkSyntax();
  md.Document(
    inlineSyntaxes: [links],
    extensionSet: md.ExtensionSet.gitHubFlavored,
    encodeHtml: false,
  ).parseInline(line);
  var short = line;
  for (final (:start, :end, :url) in links.found.reversed) {
    short = short.replaceRange(start, end, shortLinkLabel(url));
  }
  return short;
}

/// Shows bare links by their [shortLinkLabel]; they still open the full
/// address. For the `inlineSyntaxes` of a Markdown widget.
List<md.InlineSyntax> shortLinkSyntaxes() => [
  ShortLinkSyntax(),
  _ShortAngleLinkSyntax(),
];

/// A URL on its own, `https://…` or `www.…`, as the package finds them.
class ShortLinkSyntax extends md.AutolinkExtensionSyntax {
  /// The links met so far, by their place in the parsed text.
  final found = <({int start, int end, String url})>[];

  @override
  bool onMatch(md.InlineParser parser, Match match) => super.onMatch(
    _ShorteningParser(parser, (url) {
      found.add((start: parser.pos, end: parser.pos + url.length, url: url));
    }),
    match,
  );
}

/// `<https://…>`
class _ShortAngleLinkSyntax extends md.AutolinkSyntax {
  @override
  bool onMatch(md.InlineParser parser, Match match) =>
      super.onMatch(_ShorteningParser(parser, (_) {}), match);
}

/// Stands in for [_parser] while the package adds a link to it, and shortens
/// the link's text on the way.
class _ShorteningParser extends md.InlineParser {
  _ShorteningParser(this._parser, this._onLink)
    : super(_parser.source, _parser.document);

  final md.InlineParser _parser;
  final void Function(String url) _onLink;

  static final _web = RegExp(r'^(https?://|www\.)', caseSensitive: false);

  @override
  void addNode(md.Node node) {
    final url = node.textContent;
    if (node is! md.Element || !_web.hasMatch(url)) {
      _parser.addNode(node);
      return;
    }
    _onLink(url);
    _parser.addNode(
      md.Element.text('a', shortLinkLabel(url))
        ..attributes.addAll(node.attributes),
    );
  }

  @override
  void consume(int length) => _parser.consume(length);
}
