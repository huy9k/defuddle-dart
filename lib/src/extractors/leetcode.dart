/// LeetCode extractor. Port of `src/extractors/leetcode.ts`.
library;

import 'package:html/dom.dart';

import '../types.dart';
import '../utils/dom.dart';
import 'base.dart';

class LeetCodeExtractor extends BaseExtractor {
  LeetCodeExtractor(
    Document document,
    String url, {
    Object? schemaOrgData,
    ExtractorOptions? options,
  }) : super(document, url, schemaOrgData: schemaOrgData, options: options);

  @override
  bool canExtract() =>
      document.querySelector('[data-track-load="description_content"]') != null;

  @override
  ExtractorResult extract() {
    final ogTitle = document
            .querySelector('meta[property="og:title"]')
            ?.getAttribute('content') ??
        '';
    final stripped =
        ogTitle.replaceFirst(RegExp(r'\s*[-–—]\s*LeetCode\s*$'), '');
    final title = stripped.isNotEmpty ? stripped : ogTitle;

    return ExtractorResult(
      content: '',
      contentHtml: '',
      contentSelector: '[data-track-load="description_content"]',
      variables: {
        'title': title,
        'site': 'LeetCode',
      },
    );
  }
}
