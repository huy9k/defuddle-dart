// ignore_for_file: constant_identifier_names
/// Heading standardization. Faithful port of `src/elements/headings.ts`.
library;

import 'package:html/dom.dart';

import '../constants.dart';
import '../utils/dom.dart';
import 'math_base.dart' show ElementRule;

// Footnote references produced by standardizeFootnotes
const String FOOTNOTE_REF_MARKER = 'sup[id^="fnref:"]';
const String FOOTNOTE_REF = '$FOOTNOTE_REF_MARKER > a[href^="#fn:"]';

final RegExp _symbolRe = RegExp('^[#¶§🔗\uFEFF]\$');

/// Remove permalink anchors from headings and definition terms.
/// Handles symbols (#, ¶, §, 🔗), empty links, and class-based anchors.
void removePermalinkAnchors(Element element) {
  for (final link in selectAll(element,
          'h1 a, h2 a, h3 a, h4 a, h5 a, h6 a, a.permalink, a.anchor-link, a.heading-anchor')
      .toList()) {
    if (isPermalinkAnchor(link)) {
      link.remove();
    }
  }
}

bool isPermalinkAnchor(Element node) {
  if (node.tagName != 'A') return false;
  if (matchesSafe(node, FOOTNOTE_REF)) return false;
  final href = node.getAttribute('href') ?? '';
  final title = (node.getAttribute('title') ?? '').toLowerCase();
  final className = (node.getAttribute('class') ?? '').toLowerCase();
  final text = node.text.trim();

  if (href.startsWith('#')) return true;
  if (title.contains('permalink')) return true;
  final isPermalinkClass = className.contains('permalink') ||
      className.contains('heading-anchor') ||
      className.contains('anchor-link');
  if (isPermalinkClass) return true;
  if (_symbolRe.hasMatch(text)) return true;

  return false;
}

// Headings are flattened to text, except for math and footnote references
void appendHeadingContent(Node source, Element target) {
  for (final node in source.nodes.toList()) {
    if (node is Text) {
      target.appendChild(node);
    } else if (node is Element) {
      if (matchesSafe(node, 'math') || matchesSafe(node, FOOTNOTE_REF_MARKER)) {
        target.appendChild(node);
      } else {
        appendHeadingContent(node, target);
      }
    }
  }
}

bool isHeadingNavElement(Element node) {
  final tag = node.tagName.toLowerCase();
  if (tag == 'button') return true;
  if (tag == 'a' && isPermalinkAnchor(node)) return true;
  if (node.classes.contains('anchor') ||
      node.classes.contains('permalink-widget')) {
    return true;
  }
  if ((tag == 'span' || tag == 'div') &&
      node.querySelectorAll('a').any(isPermalinkAnchor)) {
    return true;
  }
  return false;
}

final List<ElementRule> headingRules = [
  // Simplify headings by removing internal navigation elements
  (
    selector: 'h1, h2, h3, h4, h5, h6',
    element: 'keep',
    fastCheck: null,
    transform: (el, doc) {
      // DOM tagName is uppercase; linkedom preserves createElement's casing.
      final newHeading = doc.createElement(el.tagName.toLowerCase());

      // Copy allowed attributes from original heading
      for (final entry in el.attributes.entries.toList()) {
        final name = entry.key.toString();
        if (ALLOWED_ATTRIBUTES.contains(name)) {
          newHeading.setAttribute(name, entry.value);
        }
      }

      // Fast path: no child elements means no nav elements to remove
      if (el.children.isEmpty) {
        newHeading.text = el.text.trim();
        return newHeading;
      }

      // Clone the element so we can modify it without affecting the original
      final clone = el.cloneNode(true);

      final toRemove =
          selectAll(clone, '*').where(isHeadingNavElement).toList();
      // Keep the first navigation element in case it holds the whole title
      final fallback = toRemove.isNotEmpty ? toRemove[0].cloneNode(true) : null;
      // A wrapper holding the whole title can also hold its permalink
      if (fallback != null) {
        final stripped = fallback.cloneNode(true);
        for (final a in selectAll(stripped, 'a').toList()) {
          if (isPermalinkAnchor(a)) a.remove();
        }
        if (stripped.text.trim().isNotEmpty) {
          fallback.nodes.clear();
          for (final node in stripped.nodes.toList()) {
            fallback.appendChild(node);
          }
        }
      }
      for (final element in toRemove) {
        element.remove();
      }

      final source =
          clone.text.trim().isEmpty && fallback != null ? fallback : clone;
      appendHeadingContent(source, newHeading);
      final firstChild = newHeading.firstChild;
      final lastChild = newHeading.nodes.isEmpty ? null : newHeading.nodes.last;
      if (firstChild is Text) firstChild.text = firstChild.text.trimLeft();
      if (lastChild is Text) lastChild.text = lastChild.text.trimRight();

      return newHeading;
    },
  ),
];
