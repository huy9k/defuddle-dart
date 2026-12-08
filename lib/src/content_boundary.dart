// ignore_for_file: constant_identifier_names, non_constant_identifier_names
/// Content boundary detection. Faithful port of `src/content-boundary.ts`.
library;

import 'package:html/dom.dart';

import 'utils.dart';
import 'utils/dom.dart';

final RegExp DATE_PATTERN = RegExp(
  r'(?:(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\s+\d{1,2}'
  r'|\d{1,2}(?:st|nd|rd|th)?\s+(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*'
  r'|\d{4}[-/]\d{1,2}[-/]\d{1,2})',
  caseSensitive: false,
);
final RegExp BYLINE_PATTERN = RegExp(r'^by\s+\S', caseSensitive: false);
final RegExp SENTENCE_PUNCT = RegExp(r'[.!?]');
final RegExp HIDDEN_CLASS_RE =
    RegExp(r'\b(?:isHidden(?:-[A-Za-z0-9_]+)?|is-hidden)\b');

const Set<String> CANDIDATE_TAGS = {
  'P', 'DIV', 'SECTION', 'ARTICLE', 'BLOCKQUOTE', 'FONT', //
};
// Leaf-like candidates are preferred over container candidates so a top-level
// wrapper whose textContent happens to qualify doesn't outvote the real paragraph.
const Set<String> LEAF_CANDIDATE_TAGS = {'P', 'BLOCKQUOTE', 'FONT'};

const String DIALOG_SELECTOR = '[role="dialog"], [role="alertdialog"]';
const String SKIP_ANCESTOR_SELECTOR =
    'aside, nav, header, footer, form, $DIALOG_SELECTOR';
const int PROSE_MIN_WORDS = 7;

Element? findTitleElement(Element mainContent, String title) {
  final normalizedTitle = normalizeText(title);
  if (normalizedTitle.isEmpty) return null;
  for (final h in mainContent.querySelectorAll('h1, h2')) {
    if (normalizeText(h.text) == normalizedTitle) return h;
  }
  return null;
}

int linkTextLength(Element el) {
  var len = 0;
  for (final a in el.querySelectorAll('a')) {
    len += a.text.length;
  }
  return len;
}

bool isProseBlock(Element el) {
  if (el.tagName.isEmpty) return false;
  if (!CANDIDATE_TAGS.contains(el.tagName)) return false;
  if (closestElementOf(el, SKIP_ANCESTOR_SELECTOR) != null) return false;
  final className = el.className;
  if (HIDDEN_CLASS_RE.hasMatch(className)) return false;
  // A dialog inside the subtree pollutes the element's textContent with modal
  // copy; a script/style descendant pollutes it with source code.
  if (selectOne(el, DIALOG_SELECTOR) != null) return false;
  if (selectOne(el, 'script, style') != null) return false;

  final text = el.text.trim();
  if (text.isEmpty) return false;
  final words = countWords(text);
  if (words < PROSE_MIN_WORDS) return false;
  if (!SENTENCE_PUNCT.hasMatch(text)) return false;
  // "By Jane Smith, reporter" — a short text starting with "By" is a byline.
  // Real prose that happens to start with "By" (e.g. "By the residue theorem…")
  // tends to be longer.
  if (BYLINE_PATTERN.hasMatch(text) && words < 15) return false;
  if (DATE_PATTERN.hasMatch(text) && words < 20) return false;
  if (linkTextLength(el) > text.length * 0.7) return false;
  // A DIV whose text comes from spans/labels (cookie banners, button groups)
  // can pass the word-count bar without actually containing article prose.
  if (el.tagName == 'DIV' && selectOne(el, 'p') == null) return false;

  return true;
}

/// All descendant elements of [root] in document order.
List<Element> _descendantElements(Node root) {
  final out = <Element>[];
  void walk(Node node) {
    for (final child in node.nodes) {
      if (child is Element) {
        out.add(child);
        walk(child);
      }
    }
  }

  walk(root);
  return out;
}

/// Score-based candidate for "this element is the start of the prose body."
///
/// Anchor on the title (h1/h2 matching the normalized page title) if present,
/// then walk forward in document order for the first prose-length block — a
/// DOM-shape proxy for "here is where the article actually begins," replacing
/// ad-hoc byte-offset checks like `contentText.indexOf(text) < 300`.
///
/// Returns `null` when no candidate qualifies; callers should treat that as
/// "no signal" rather than a removal opportunity.
Element? findContentStart(Element mainContent, String title) {
  final titleEl = findTitleElement(mainContent, title);
  final start = titleEl;

  // Single tree walk that records the first leaf-candidate hit and, separately,
  // the first container-candidate hit. Prefer the leaf — a top-level wrapper
  // would otherwise outvote a real paragraph inside it.
  final elements = _descendantElements(mainContent);
  var index = 0;
  if (start != null) {
    final startIndex = elements.indexOf(start);
    if (startIndex >= 0) index = startIndex + 1;
  }

  Element? leafHit;
  Element? containerHit;
  for (var i = index; i < elements.length; i++) {
    final el = elements[i];
    if (isProseBlock(el)) {
      if (LEAF_CANDIDATE_TAGS.contains(el.tagName)) {
        leafHit = el;
        break;
      }
      containerHit ??= el;
    }
  }

  if (leafHit != null) return leafHit;
  if (containerHit != null) {
    // Drill down through wrapper containers to find the most specific
    // qualifying block. At each level, if exactly one child qualifies,
    // descend into it. Stop when multiple children qualify (the content
    // area has been reached) or none do.
    var result = containerHit;
    while (true) {
      Element? qualifyingChild;
      var multiple = false;
      for (final child in result.children) {
        if (isProseBlock(child)) {
          if (qualifyingChild != null) {
            multiple = true;
            break;
          }
          qualifyingChild = child;
        }
      }
      if (qualifyingChild != null && !multiple) {
        result = qualifyingChild;
      } else {
        break;
      }
    }
    return result;
  }

  // If we anchored on the title and found nothing after it, retry from the top.
  if (start != null) return findContentStart(mainContent, '');
  return null;
}

/// True when [el] is positioned strictly before [boundary] in document order.
/// Safe when [boundary] is null (returns false — treat as "don't know").
bool isAboveContentStart(Element el, Element? boundary) {
  if (boundary == null) return false;
  return isNodeBefore(el, boundary);
}
