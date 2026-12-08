/// Selector-based removals. Faithful port of `src/removals/selectors.ts`.
library;

import 'package:html/dom.dart';

import '../constants.dart';
import '../types.dart';
import '../utils.dart';
import '../utils/dom.dart';

/// What kind of selector matched an element queued for removal.
typedef _RemovalInfo = ({String type, String? selector});
typedef _RemovalMap = Map<Element, _RemovalInfo>;

final String _screenReaderLinkTextSelector = [
  'sr-only',
  'visually-hidden',
  'screen-reader-text'
].map((name) => 'a [class*="$name"]').join(', ');
final RegExp _linkAnnotationRegex = RegExp(
    r'^[\s,(–-]*(?:(?:link )?opens in (?:a )?new (?:window|tab)|new (?:window|tab)|external(?: link| site| website)?)[\s).]*$',
    caseSensitive: false);

/// Layout tables (email newsletters, old sites) put clutter in cells too, so only
/// protect cells of tables with header structure
bool _isTableCellOrRow(Element el) {
  final tag = el.tagName;
  if (tag != 'TR' && tag != 'TD' && tag != 'TH') return false;
  final table = closestElementOf(el, 'table');
  return table != null &&
      selectOne(table,
              ':scope > caption, :scope > thead, :scope > tr > th, :scope > tbody > tr > th') !=
          null;
}

bool _isInsideCodeTable(Element el) {
  final table = closestElementOf(el, 'table');
  return table != null && table.querySelector('pre') != null;
}

bool _isLevelSectionHeadingId(Element el, String id) {
  if (el.tagName != 'SECTION' || id.isEmpty) {
    return false;
  }
  if (!RegExp(r'\blevel\d+\b', caseSensitive: false)
      .hasMatch(getClassName(el))) {
    return false;
  }
  if (id.startsWith('sec-')) {
    return true;
  }
  final heading = el.querySelector('h1, h2, h3, h4, h5, h6');
  if (heading == null) {
    return false;
  }
  final slug = heading.text
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  return slug.isNotEmpty && (id == slug || slug.endsWith('-$id'));
}

void removeBySelector(Document doc, bool debug,
    [bool removeExact = true,
    bool removePartial = true,
    Element? mainContent,
    List<DebugRemoval>? debugRemovals,
    bool skipHiddenExactSelectors = false]) {
  final startTime = DateTime.now().millisecondsSinceEpoch;
  var exactSelectorCount = 0;
  var partialSelectorCount = 0;

  // Track all elements to be removed, with their match type
  final elementsToRemove = <Element, _RemovalInfo>{};

  // First collect elements matching exact selectors
  if (removeExact) {
    final exactElements = selectAll(doc, EXACT_SELECTORS_JOINED);
    for (final el in exactElements) {
      if (el.parentNode == null) continue;
      if (skipHiddenExactSelectors) {
        final hiddenAncestor = closestElementOf(el, HIDDEN_EXACT_SKIP_SELECTOR);
        final role = (el.getAttribute('role') ?? '').toLowerCase();
        if (matchesSafe(el, HIDDEN_EXACT_SELECTOR) ||
            (hiddenAncestor != null && role == 'dialog')) {
          continue;
        }
      }
      // Skip elements inside code blocks (e.g. syntax highlighting spans)
      if (closestElementOf(el, 'pre, code') != null) {
        continue;
      }
      // Preserve table rows and cells unless hidden or inside a code block table (e.g. Hexo td.gutter)
      if (_isTableCellOrRow(el) &&
          !matchesSafe(el, HIDDEN_EXACT_SELECTOR) &&
          !_isInsideCodeTable(el)) {
        continue;
      }
      // Skip elements with responsive show classes (e.g. "hidden sm:flex")
      if (matchesSafe(el, HIDDEN_EXACT_SELECTOR) &&
          hasResponsiveShowClass(getClassName(el))) {
        continue;
      }
      elementsToRemove[el] = (type: 'exact', selector: null);
      exactSelectorCount++;
    }
  }

  if (removePartial) {
    // Pre-compile individual regexes for debug pattern identification only
    final List<({String pattern, RegExp regex, RegExp anchored})>?
        individualRegexes = debug
            ? PARTIAL_SELECTORS
                .map((p) => (
                      pattern: p,
                      regex: RegExp(p, caseSensitive: false),
                      anchored: RegExp('^(?:$p)\$', caseSensitive: false),
                    ))
                .toList()
            : null;

    // Query both doc and mainContent because linkedom's document-level
    // querySelectorAll can miss elements after prior DOM mutations.
    final docElements = selectAll(doc, TEST_ATTRIBUTES_SELECTOR);
    final mainElements = mainContent != null
        ? selectAll(mainContent, TEST_ATTRIBUTES_SELECTOR)
        : <Element>[];
    final allElements = <Element>{...docElements, ...mainElements};

    // Process elements for partial matches
    for (final el in allElements) {
      // Skip if already marked for removal
      if (elementsToRemove.containsKey(el)) {
        continue;
      }

      // Skip elements inside defuddle extractor output (e.g. comment trees)
      if (closestElementOf(el, '[data-defuddle]') != null) {
        continue;
      }

      // Skip code elements and elements containing code blocks
      // where class names indicate language/syntax, not page structure
      final tag = el.tagName;
      if (tag == 'CODE' ||
          tag == 'PRE' ||
          el.querySelector('pre') != null ||
          closestElementOf(el, 'code, pre') != null) {
        continue;
      }
      // Preserve table rows and cells except in tables holding code (e.g. Hexo td.gutter)
      if (_isTableCellOrRow(el) && !_isInsideCodeTable(el)) {
        continue;
      }

      // Get all relevant attributes and combine into a single string
      // (Hardcoded to match TEST_ATTRIBUTES in constants.ts — avoids array allocation per element)
      // For headings, only check class — IDs are auto-slugs and data-testid
      // values (e.g. "article-header") cause false positives.
      final isHeading = RegExp(r'^H[1-6]$').hasMatch(tag);
      // Tailwind arbitrary values/variants contain CSS, not element labels.
      // For example, scroll-mt-[var(--article-breadcrumb-height)] does not
      // make a section heading a breadcrumb. Keep matching ordinary classes.
      final className = getClassName(el).replaceAll(RegExp(r'\[[^\]]*\]'), '');
      final attrs = (isHeading
              ? className
              : '$className '
                  '${el.getAttribute('data-component') ?? ''} '
                  '${el.getAttribute('data-test') ?? ''} '
                  '${el.getAttribute('data-testid') ?? ''} '
                  '${el.getAttribute('data-test-id') ?? ''} '
                  '${el.getAttribute('data-qa') ?? ''} '
                  '${el.getAttribute('data-cy') ?? ''}')
          .toLowerCase();

      // The id is matched separately. A delimited id (e.g. "feedback-form") is
      // substring-matched like the other attributes, but a delimiter-less id is
      // usually a content anchor concatenated from heading words (e.g.
      // "theroleofthings", "loopsandfeedback") — substring matching would wrongly
      // strip it (hitting 'hero'/'feedback'), so it must equal a selector token
      // outright. Headings skip id entirely (they carry auto-generated slugs), as do
      // inline elements inside paragraphs, which may anchor terms like "term-related-claim".
      final skipId = isHeading ||
          (INLINE_ELEMENTS.contains(tag.toLowerCase()) &&
              closestElementOf(el, 'p') != null);
      final rawId = skipId ? '' : el.id.toLowerCase();
      final id = _isLevelSectionHeadingId(el, rawId) ? '' : rawId;

      // Skip if nothing to check
      final hasAttrs = attrs.trim().isNotEmpty;
      if (!hasAttrs && id.isEmpty) {
        continue;
      }

      // Check for partial match using single regex test
      final attrsMatch = hasAttrs && PARTIAL_SELECTORS_REGEX.test(attrs);
      final idHasDelimiter =
          id.isNotEmpty ? RegExp(r'[\s_\-:.]').hasMatch(id) : false;
      final idMatch = id.isNotEmpty
          ? (idHasDelimiter
              ? PARTIAL_SELECTORS_REGEX.test(id)
              : PARTIAL_SELECTORS_ANCHORED_REGEX.test(id))
          : false;
      if (attrsMatch || idMatch) {
        // Substring match when it came from attrs or a delimited id;
        // otherwise the id matched a whole selector token (anchored).
        final useSubstring = attrsMatch || idHasDelimiter;
        final matchString = attrsMatch ? attrs : id;
        String? matchedPattern;
        if (individualRegexes != null) {
          for (final r in individualRegexes) {
            final regex = useSubstring ? r.regex : r.anchored;
            if (regex.hasMatch(matchString)) {
              matchedPattern = r.pattern;
              break;
            }
          }
        }
        elementsToRemove[el] = (type: 'partial', selector: matchedPattern);
        partialSelectorCount++;
      }
    }

    // Screen-reader text is content, except known link annotations such as
    // "opens in a new window" on links that have visible text of their own.
    final annotations = <Element>{
      ...selectAll(doc, _screenReaderLinkTextSelector),
      ...(mainContent != null
          ? selectAll(mainContent, _screenReaderLinkTextSelector)
          : <Element>[]),
    };
    for (final el in annotations) {
      final link = closestElementOf(el, 'a');
      if (link == null ||
          elementsToRemove.containsKey(el) ||
          closestElementOf(el, 'code, pre, [data-defuddle]') != null ||
          !_linkAnnotationRegex.hasMatch(el.text) ||
          !_hasVisibleText(link, annotations, elementsToRemove)) {
        continue;
      }
      elementsToRemove[el] =
          (type: 'partial', selector: 'screen-reader link text');
      partialSelectorCount++;
    }
  }

  // Remove all collected elements in a single pass
  // Skip elements that are ancestors of mainContent to avoid disconnecting it
  // Skip footnote list containers, their parents, and immediate children
  // Skip anchor links inside headings - the heading transform handles these
  for (final entry in elementsToRemove.entries) {
    final el = entry.key;
    final type = entry.value.type;
    final selector = entry.value.selector;
    if (mainContent != null && _containsNode(el, mainContent)) {
      continue;
    }
    if (el.tagName == 'A' &&
        closestElementOf(el, 'h1, h2, h3, h4, h5, h6') != null) {
      continue;
    }
    try {
      if (matchesSafe(el, FOOTNOTE_LIST_SELECTORS) ||
          el.querySelector(FOOTNOTE_LIST_SELECTORS) != null) {
        continue;
      }
      // Protect immediate children of footnote containers (e.g. wikidot div.footnote-footer)
      final parent = el.parentElement;
      if (parent != null && matchesSafe(parent, FOOTNOTE_LIST_SELECTORS)) {
        continue;
      }
      // Protect footnote backref links generated by standardizeFootnotes
      if (el.classes.contains('footnote-backref') &&
          closestElementOf(el, '#footnotes') != null) {
        continue;
      }
    } catch (e) {
      // ignore
    }
    // Buttons that contain media (e.g. Bloomberg image zoom overlays) —
    // extract only the media, discard the button and its non-media children
    // (SVG icons, overlay text) to avoid leaking UI chrome.
    if (el.tagName == 'BUTTON' &&
        el.querySelector('img, picture, video') != null) {
      final parent = el.parentElement;
      if (parent != null) {
        for (final media
            in el.querySelectorAll('img, picture, video').toList()) {
          media.remove();
          parent.insertBefore(media, el);
        }
        el.remove();
      }
      continue;
    }
    // Unwrap buttons in inline context to preserve text (e.g. LeetCode tooltip terms)
    if (el.tagName == 'BUTTON' &&
        closestElementOf(el, 'p, li, td, th, span, h1, h2, h3, h4, h5, h6') !=
            null) {
      final parent = el.parentNode;
      if (parent != null) {
        for (final child in el.nodes.toList()) {
          child.remove();
          parent.insertBefore(child, el);
        }
      }
      el.remove();
      continue;
    }
    if (debug && debugRemovals != null) {
      debugRemovals.add(DebugRemoval(
        step: 'removeBySelector',
        selector: type == 'exact' ? 'exact' : selector,
        reason: type == 'exact'
            ? 'exact selector match'
            : 'partial match: $selector',
        text: textPreview(el),
      ));
    }
    el.remove();
  }

  final endTime = DateTime.now().millisecondsSinceEpoch;
  logDebug(debug, 'Removed clutter elements:', [
    'exactSelectors: $exactSelectorCount',
    'partialSelectors: $partialSelectorCount',
    'total: ${elementsToRemove.length}',
    'processingTime: ${endTime - startTime}ms',
  ]);
}

bool _hasVisibleText(
    Node node, Set<Element> hidden, _RemovalMap elementsToRemove) {
  for (final child in node.nodes) {
    if (child.nodeType == Node.TEXT_NODE) {
      if ((child.text ?? '').trim().isNotEmpty) return true;
    } else if (child.nodeType == Node.ELEMENT_NODE &&
        !hidden.contains(child) &&
        !elementsToRemove.containsKey(child) &&
        _hasVisibleText(child, hidden, elementsToRemove)) {
      return true;
    }
  }
  return false;
}

/// Browser-style `Node.contains` (descendant-or-self), unlike package:html's
/// direct-child-only implementation.
bool _containsNode(Node ancestor, Node descendant) {
  Node? node = descendant;
  while (node != null) {
    if (node == ancestor) return true;
    node = node.parentNode;
  }
  return false;
}
