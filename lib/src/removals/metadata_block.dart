// ignore_for_file: non_constant_identifier_names
/// Removes a date-containing metadata block beside the h1.
/// Faithful port of `src/removals/metadata-block.ts`.
library;

import 'package:html/dom.dart';

/// Matches dates: "March 24, 2026", "24 March 2026", or "2026-04-07"
final RegExp DATE_RE = RegExp(
    r'\b(?:(?:Jan(?:uary)?|Feb(?:ruary)?|Mar(?:ch)?|Apr(?:il)?|May|Jun(?:e)?|Jul(?:y)?|Aug(?:ust)?|Sep(?:t(?:ember)?)?|Oct(?:ober)?|Nov(?:ember)?|Dec(?:ember)?)\s+\d{1,2}[\s,]+\d{4}|\d{1,2}(?:st|nd|rd|th)?\s+(?:Jan(?:uary)?|Feb(?:ruary)?|Mar(?:ch)?|Apr(?:il)?|May|Jun(?:e)?|Jul(?:y)?|Aug(?:ust)?|Sep(?:t(?:ember)?)?|Oct(?:ober)?|Nov(?:ember)?|Dec(?:ember)?)\s+\d{4}|\d{4}[-/]\d{1,2}[-/]\d{1,2})\b',
    caseSensitive: false);

/// Removes a date-containing block that is a direct sibling of the h1.
/// Complements removeHeroHeader (which targets containers wrapping h1+time together)
/// and the inline metadata-div removal in removeByContentPattern (position-based).
/// Only called when metadata extraction already confirmed the sibling is a byline
/// (metadata.published || metadata.author), to avoid removing legitimate content.
void removeMetadataBlock(Element mainContent) {
  final contentH1 = mainContent.querySelector('h1');
  if (contentH1 == null) return;

  var sibling = contentH1.nextElementSibling;
  for (var i = 0; i < 3 && sibling != null; i++) {
    final next = sibling.nextElementSibling;
    final text = sibling.text.trim();
    // Short element adjacent to h1 containing a date — it's a metadata block
    if (text.isNotEmpty && text.length < 300) {
      var hasDate = DATE_RE.hasMatch(text);
      if (!hasDate) {
        for (final el in sibling.querySelectorAll('p, time')) {
          if (DATE_RE.hasMatch(el.text.trim())) {
            hasDate = true;
            break;
          }
        }
      }
      if (hasDate) {
        sibling.remove();
        break;
      }
    }
    sibling = next;
  }
}
