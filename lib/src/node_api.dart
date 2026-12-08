/// Node-style entry point. Port of `src/node.ts`.
///
/// Syntactic difference from upstream: TypeScript exports a function named
/// `Defuddle` that shadows the class of the same name. Dart cannot have two
/// top-level symbols called `Defuddle` in one library, so the function is
/// `defuddle(...)` and the class stays `Defuddle` in `src/defuddle.dart`.
///
/// Divergences: a JSDOM-like `{ window: { document } }` wrapper is not
/// modelled — pass the `Document` directly. `package:html` documents have no
/// mutable `URL`, so the page URL only travels through [DefuddleOptions.url].
library;

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import 'defuddle.dart';
import 'markdown.dart';
import 'types.dart';
import 'utils/dom.dart';

/// Parse HTML content from a [Document] or an HTML string.
///
/// [url] is the page URL used for relative-link resolution and extractor
/// matching. [options] control the parse.
Future<DefuddleResponse> defuddle(
  Object input, [
  String? url,
  DefuddleOptions? options,
]) async {
  final Document doc;
  if (input is String) {
    // @deprecated Pass a Document instead of an HTML string.
    // String input will be removed in the next major version.
    doc = html_parser.parse(stripTemplateElements(input));
  } else if (input is Document) {
    doc = input;
  } else {
    throw ArgumentError.value(
        input, 'input', 'Expected a Document or an HTML string');
  }

  final pageUrl = url ?? 'about:blank';

  final defuddle = Defuddle(doc, _withPageUrl(options, pageUrl));
  final result = await defuddle.parseAsync();

  toMarkdown(result, options ?? DefuddleOptions(), pageUrl);

  return result;
}

/// Copy [options] with [url] set, mirroring upstream's `{ ...options, url }`.
DefuddleOptions _withPageUrl(DefuddleOptions? options, String url) {
  final base = options ?? DefuddleOptions();
  return DefuddleOptions(
    debug: base.debug,
    url: url,
    markdown: base.markdown,
    separateMarkdown: base.separateMarkdown,
    removeExactSelectors: base.removeExactSelectors,
    removePartialSelectors: base.removePartialSelectors,
    removeImages: base.removeImages,
    useAsync: base.useAsync,
    removeHiddenElements: base.removeHiddenElements,
    removeLowScoring: base.removeLowScoring,
    removeSmallImages: base.removeSmallImages,
    standardize: base.standardize,
    removeContentPatterns: base.removeContentPatterns,
    contentSelector: base.contentSelector,
    language: base.language,
    includeReplies: base.includeReplies,
    profile: base.profile,
    fetch: base.fetch,
  );
}
