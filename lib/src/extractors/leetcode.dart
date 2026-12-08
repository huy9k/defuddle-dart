/// LeetCode extractor. Port of `src/extractors/leetcode.ts`.
library;

import '../types.dart';
import '../utils/dom.dart';
import 'base.dart';

class LeetCodeExtractor extends BaseExtractor {
  LeetCodeExtractor(
    super.document,
    super.url, {
    super.schemaOrgData,
    super.options,
  });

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
