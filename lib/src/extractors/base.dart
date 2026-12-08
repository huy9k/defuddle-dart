/// Base class for site-specific extractors. Port of `src/extractors/_base.ts`.
library;

import 'package:html/dom.dart';

import '../fetch.dart';
import '../types.dart';
import '../utils/dom.dart';

/// Options passed to extractors.
class ExtractorOptions {
  ExtractorOptions({this.includeReplies, this.language, this.fetch});

  Object? includeReplies;
  String? language;
  DefuddleFetch? fetch;
}

/// Base class for every extractor.
abstract class BaseExtractor {
  BaseExtractor(
    this.document,
    this.url, {
    this.schemaOrgData,
    this.options,
  });

  final Document document;
  final String url;
  final Object? schemaOrgData;
  final ExtractorOptions? options;

  /// The fetch function, falling back to the package default.
  DefuddleFetch get fetch => options?.fetch ?? defaultFetch;

  bool canExtract();

  ExtractorResult extract();

  /// Mutate Defuddle's copy of the page before the pipeline reads a
  /// `contentSelector`. Never mutate [document] (the live page).
  void prepareDocument(Document doc) {}

  /// Append rendered HTML to the copy inside a wrapper a selector can find.
  void appendWrapper(Document doc, String attr, String html) {
    if (html.isEmpty || doc.body == null) return;
    final wrapper = doc.createElement('div');
    wrapper.setAttribute(attr, '');
    wrapper.appendChild(parseHTML(doc, html));
    doc.body!.appendChild(wrapper);
  }

  /// Generate a title from the post description text.
  String postTitle(String author, String site) => 'Post by $author on $site';

  bool canExtractAsync() => false;

  /// When true, `parseAsync()` prefers [extractAsync] over [extract].
  bool prefersAsync() => false;

  Future<ExtractorResult> extractAsync() async => extract();
}
