import 'package:defuddle/node.dart';
import 'package:html/parser.dart' show parse;
import 'package:test/test.dart';

void main() {
  test('extracts article content and metadata', () async {
    final doc = parse('''<!doctype html><html><head>
      <title>My Test Article</title>
      <meta name="author" content="Jane Doe">
      </head><body>
      <nav><a href="/">Home</a></nav>
      <article><h1>My Test Article</h1>
      <p>This is the first paragraph of a reasonably long article body that has
      enough words to be considered content by the scorer and not removed as
      clutter.</p>
      <p>This is the second paragraph, adding more text so the extraction
      pipeline treats this article element as the main content block.</p>
      </article>
      <footer>Copyright</footer></body></html>''');

    final result = await defuddle(
      doc,
      'https://example.com/post',
      DefuddleOptions(separateMarkdown: true),
    );

    expect(result.title, 'My Test Article');
    expect(result.author, 'Jane Doe');
    expect(result.content, contains('first paragraph'));
    expect(result.contentMarkdown, contains('first paragraph'));
    expect(result.wordCount, greaterThan(30));
  });
}
