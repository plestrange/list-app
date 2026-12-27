import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/notes/short_links.dart';

const _long =
    'https://www.homedepot.com/p/DEWALT-20V-Drill/305691122?source=search';
const _short = 'homedepot.com/p/DEWALT-20V-Dri…';

void main() {
  group('shortLinkLabel', () {
    const cases = {
      _long: _short,
      'https://www.youtube.com/watch?v=dQw4w9WgXcQ':
          'youtube.com/watch?v=dQw4w9WgXcQ',
      'https://example.com/': 'example.com',
      'HTTPS://example.com/a/': 'example.com/a/',
      'www.example.com/a': 'example.com/a',
      'https://example.com?q=1': 'example.com?q=1',
      // The site that opens, not the user name before it.
      'https://homedepot.com@example.net/x': 'example.net/x',
      // Never cut inside the site.
      'https://a-very-long-shop-name.departments.example.com/x':
          'a-very-long-shop-name.departments.example.com…',
      // `www.` is only dropped in front of a whole site name.
      'https://www.com/': 'www.com',
      // Can't be read, or read two ways: left alone.
      'https://[bad': 'https://[bad',
      'https://': 'https://',
      r'https://example.net\@homedepot.com/':
          r'https://example.net\@homedepot.com/',
    };
    for (final MapEntry(key: url, value: label) in cases.entries) {
      test('$url shows as $label', () => expect(shortLinkLabel(url), label));
    }

    test('cuts only labels over 32 characters', () {
      final fits = 'e.com/${'a' * 26}';
      expect(shortLinkLabel('https://$fits'), fits);
      expect(shortLinkLabel('https://${fits}a'), '${fits.substring(0, 30)}…');
    });

    test('does not cut an emoji in half', () {
      final before = 'e.com/${'a' * 23}';
      expect(shortLinkLabel('https://$before😀aaaa'), '$before…');
    });
  });

  group('shortenLinks', () {
    test('shortens each bare link and nothing around it', () {
      expect(
        shortenLinks('**Buy** $_long, or (www.example.com/a).'),
        '**Buy** $_short, or (example.com/a).',
      );
    });

    test('leaves named links, code and email addresses', () {
      const line = '[drill]($_long) `$_long` me@example.com';
      expect(shortenLinks(line), line);
    });
  });

  group('in the note view', () {
    final opened = <String?>[];
    Future<void> show(WidgetTester tester, String text) {
      opened.clear();
      return tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MarkdownBody(
              data: text,
              inlineSyntaxes: shortLinkSyntaxes(),
              onTapLink: (text, href, title) => opened.add(href),
            ),
          ),
        ),
      );
    }

    testWidgets('a bare link shows short and opens the full address', (
      tester,
    ) async {
      await show(tester, _long);
      await tester.tap(find.text(_short));
      expect(opened, [_long]);
    });

    testWidgets('so does a link in angle brackets', (tester) async {
      await show(tester, '<https://www.example.com/a>');
      await tester.tap(find.text('example.com/a'));
      expect(opened, ['https://www.example.com/a']);
    });

    testWidgets('a named link keeps its name', (tester) async {
      await show(tester, '[drill press](https://www.example.com/a)');
      expect(find.text('drill press'), findsOneWidget);
    });

    testWidgets('a link in code stays whole', (tester) async {
      await show(tester, '`https://www.example.com/a`');
      expect(find.text('https://www.example.com/a'), findsOneWidget);
    });

    testWidgets('an email address stays whole', (tester) async {
      await show(tester, 'me@example.com');
      await tester.tap(find.text('me@example.com'));
      expect(opened, ['mailto:me@example.com']);
    });
  });
}
