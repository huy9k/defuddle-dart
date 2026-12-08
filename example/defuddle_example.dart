import 'package:defuddle/node.dart';
import 'package:html/parser.dart' show parse;

Future<void> main() async {
  const html = '''
<!doctype html><html><head><title>Example</title></head><body>
<article><h1>Example</h1>
<p>Defuddle extracts the main content from a page and drops navigation,
sidebars, and other clutter.</p></article>
</body></html>''';

  final result = await defuddle(
    parse(html),
    'https://example.com/article',
    DefuddleOptions(separateMarkdown: true),
  );

  print(result.title);
  print(result.content);
  print(result.contentMarkdown);
}
