/// Wikipedia extractor. Port of `src/extractors/wikipedia.ts`.
library;

import '../types.dart';
import '../utils/dom.dart';
import 'base.dart';

class WikipediaExtractor extends BaseExtractor {
  WikipediaExtractor(
    super.document,
    super.url, {
    super.schemaOrgData,
    super.options,
  });

  @override
  bool canExtract() => document.querySelector('#mw-content-text') != null;

  @override
  ExtractorResult extract() {
    final ogTitle = document
            .querySelector('meta[property="og:title"]')
            ?.getAttribute('content') ??
        '';
    final stripped =
        ogTitle.replaceFirst(RegExp(r'\s*[-–—]\s*Wikipedia\s*$'), '');
    final title = stripped.isNotEmpty ? stripped : ogTitle;

    return ExtractorResult(
      content: '',
      contentHtml: '',
      contentSelector: '#mw-content-text',
      variables: {
        'title': title,
        'author': 'Wikipedia',
        'site': 'Wikipedia',
      },
    );
  }
}
