// ignore_for_file: constant_identifier_names, non_constant_identifier_names
/// Content standardization. Faithful port of `src/standardize.ts`.
library;

import 'package:html/dom.dart';

import 'constants.dart';
import 'elements/code.dart';
import 'elements/headings.dart';
import 'elements/images.dart';
import 'elements/math.dart';
import 'elements/math_base.dart';
import 'types.dart';
import 'utils.dart';
import 'utils/comments.dart';
import 'utils/dom.dart';

// Module-level debug flag, set by standardizeContent for child functions
bool _debug = false;

// Element standardization rules
// Maps selectors to their target HTML element name
final List<ElementRule> ELEMENT_STANDARDIZATION_RULES = [
  ...mathRules,
  ...codeBlockRules,
  ...headingRules,
  ...imageRules,

  // Convert divs with paragraph role to actual paragraphs
  (
    selector: 'div[data-testid^="paragraph"], div[role="paragraph"]',
    element: 'p',
    fastCheck: null,
    transform: (el, doc) {
      final p = doc.createElement('p');

      transferContent(el, p);

      // Copy allowed attributes
      for (final entry in el.attributes.entries.toList()) {
        final name = entry.key.toString();
        if (ALLOWED_ATTRIBUTES.contains(name)) {
          p.setAttribute(name, entry.value);
        }
      }

      return p;
    },
  ),
  // Convert divs with list roles to actual lists
  (
    selector: 'div[role="list"]',
    element: 'ul',
    fastCheck: null,
    // Custom handler for list type detection and transformation
    transform: (el, doc) {
      // First determine if this is an ordered list
      final firstItem = selectOne(el, 'div[role="listitem"] .label');
      final label = firstItem?.text.trim() ?? '';
      final isOrdered = RegExp(r'^\d+\)').hasMatch(label);

      // Create the appropriate list type
      final list = doc.createElement(isOrdered ? 'ol' : 'ul');

      // Process each list item
      final items = selectAll(el, 'div[role="listitem"]');
      for (final item in items) {
        final li = doc.createElement('li');
        final content = selectOne(item, '.content');

        if (content != null) {
          // Convert any paragraph divs inside content
          final paragraphDivs = selectAll(content, 'div[role="paragraph"]');
          for (final div in paragraphDivs) {
            final p = doc.createElement('p');
            transferContent(div, p);
            div.replaceWith(p);
          }

          // Convert any nested lists recursively
          final nestedLists = selectAll(content, 'div[role="list"]');
          for (final nestedList in nestedLists) {
            final firstNestedItem =
                selectOne(nestedList, 'div[role="listitem"] .label');
            final nestedLabel = firstNestedItem?.text.trim() ?? '';
            final isNestedOrdered = RegExp(r'^\d+\)').hasMatch(nestedLabel);

            final newNestedList =
                doc.createElement(isNestedOrdered ? 'ol' : 'ul');

            // Process nested items
            final nestedItems = selectAll(nestedList, 'div[role="listitem"]');
            for (final nestedItem in nestedItems) {
              final nestedLi = doc.createElement('li');
              final nestedContent = selectOne(nestedItem, '.content');

              if (nestedContent != null) {
                // Convert paragraph divs in nested items
                final nestedParagraphs =
                    selectAll(nestedContent, 'div[role="paragraph"]');
                for (final div in nestedParagraphs) {
                  final p = doc.createElement('p');
                  transferContent(div, p);
                  div.replaceWith(p);
                }
                transferContent(nestedContent, nestedLi);
              }

              newNestedList.appendChild(nestedLi);
            }

            nestedList.replaceWith(newNestedList);
          }

          transferContent(content, li);
        }

        list.appendChild(li);
      }

      return list;
    },
  ),
  (
    selector: 'div[role="listitem"]',
    element: 'li',
    fastCheck: null,
    // Custom handler for list item content
    transform: (el, doc) {
      final content = selectOne(el, '.content');
      if (content == null) return el;

      // Convert any paragraph divs inside content
      final paragraphDivs = selectAll(content, 'div[role="paragraph"]');
      for (final div in paragraphDivs) {
        final p = doc.createElement('p');
        transferContent(div, p);
        div.replaceWith(p);
      }

      return content;
    },
  ),
];

// --- Shared node helpers -----------------------------------------------------

/// Merge adjacent text nodes, recursively (the browser `normalize()`).
void _normalize(Node root) {
  final children = root.nodes.toList();
  for (var i = children.length - 1; i > 0; i--) {
    final previous = children[i - 1];
    final current = children[i];
    if (previous is Text && current is Text) {
      previous.text = previous.text + current.text;
      current.remove();
    }
  }
  for (final child in root.nodes.toList()) {
    if (child is Element) _normalize(child);
  }
}

/// Cleanup pass for HTML built by a site extractor.
///
/// Extractor output skips standardizeContent entirely (see _sanitizeExtractorHtml),
/// so without this it keeps everything the site put there: every `style`, `class`,
/// and `id` lifted along with the message body, plus the `<div><br></div>` spacers
/// rich-text composers emit for a paragraph break. A Gmail thread arrives as a stack
/// of divs each repeating the sender's font stack, every other one holding nothing
/// but a line break.
///
/// This is the subset of standardizeContent's steps that applies to already-built
/// markup, in the same relative order. It lives here rather than at the call site so
/// that "which steps, and in what order" stays with the module that owns them.
void standardizeExtractorOutput(Element element, [bool debug = false]) {
  _debug = debug;

  stripUnwantedAttributes(element, debug, true);
  // standardizeContent likewise skips this in debug mode, to keep the structure
  // inspectable.
  if (!debug) removeEmptyElements(element);
  stripExtraBrElements(element);
}

void standardizeContent(
  Element element,
  DefuddleMetadata metadata,
  Document doc, [
  bool debug = false,
  Map<String, int>? subProfile,
]) {
  _debug = debug;

  T step<T>(String name, T Function() fn) {
    if (subProfile == null) return fn();
    final stopwatch = Stopwatch()..start();
    final result = fn();
    subProfile[name] = (subProfile[name] ?? 0) + stopwatch.elapsedMilliseconds;
    return result;
  }

  step('standardizeDropCaps', () => standardizeDropCaps(element));
  step('standardizeSpaces', () => standardizeSpaces(element));
  step('removeHtmlComments', () => removeHtmlComments(element));
  step('standardizeHeadings',
      () => standardizeHeadings(element, metadata.title, doc));
  step('wrapPreformattedCode', () => wrapPreformattedCode(element, doc));
  step('standardizeElements',
      () => standardizeElements(element, doc, subProfile));
  step('resolveSvgColors', () => resolveSvgColors(element, doc));

  if (!debug) {
    step('replaceCustomElements', () => replaceCustomElements(element, doc));
    step('convertDataAsSpans', () => convertDataAsSpans(element, doc));
    step('convertBlockSpans', () => convertBlockSpans(element, doc));
    step('unwrapLayoutTables', () => unwrapLayoutTables(element));
    step('flattenWrapperElements[1]',
        () => flattenWrapperElements(element, doc));
    step('removePermalinkAnchors', () => removePermalinkAnchors(element));
    step('stripUnwantedAttributes',
        () => stripUnwantedAttributes(element, debug));
    step('unwrapBareSpans', () => unwrapBareSpans(element));

    step('unwrapSpecialLinks', () {
      // Unwrap links inside inline code — markdown can't render links in backtick code
      for (final a in selectAll(element, 'code a').toList()) {
        unwrapElement(a);
      }
      // Unwrap javascript: links — keep text, remove the link
      for (final a in selectAll(element, 'a[href^="javascript:"]').toList()) {
        unwrapElement(a);
      }
      // Restructure links that wrap block content containing a heading (e.g. article cards).
      // <a href="/x"><h2>Title</h2><p>desc</p></a>
      // → <h2><a href="/x">Title</a></h2><p>desc</p>
      // This produces valid HTML that any markdown converter handles correctly.
      for (final link in selectAll(element, 'a').toList()) {
        final href = link.getAttribute('href');
        if (href == null || href.isEmpty || href.startsWith('#')) continue;
        final heading = link.children
            .where((c) => RegExp(r'^H[1-6]$').hasMatch(c.nodeName))
            .firstOrNull;
        if (heading == null) continue;
        // Move the href into the heading by wrapping its children in a new <a>
        final innerLink = doc.createElement('a');
        innerLink.setAttribute('href', href);
        while (heading.firstChild != null) {
          innerLink.appendChild(heading.firstChild!);
        }
        heading.appendChild(innerLink);
        // Unwrap the outer <a>, leaving the heading and siblings in place
        unwrapElement(link);
      }
      // Unwrap anchor links that wrap headings (e.g. clickable section headers)
      for (final link in selectAll(element, 'a[href^="#"]').toList()) {
        if (selectOne(link, 'h1, h2, h3, h4, h5, h6') != null) {
          unwrapElement(link);
        }
      }
    });

    step('removeObsoleteElements', () {
      for (final el in selectAll(element, 'object, embed, applet').toList()) {
        el.remove();
      }
    });
    step('removeEmptyElements', () => removeEmptyElements(element));
    step('removeTrailingHeadings', () => removeTrailingHeadings(element));
    step('removeOrphanedDividers[1]', () => removeOrphanedDividers(element));
    step('flattenWrapperElements[2]',
        () => flattenWrapperElements(element, doc));
    step('removeOrphanedDividers[2]', () => removeOrphanedDividers(element));
    step('stripExtraBrElements', () => stripExtraBrElements(element));
    step(
        'removeEmptyLines',
        () => removeEmptyLines(
            element, doc, keepsSpaceBeforeHighPunctuation(metadata.language)));
  } else {
    step('stripUnwantedAttributes',
        () => stripUnwantedAttributes(element, debug));
    step('removeTrailingHeadings', () => removeTrailingHeadings(element));
    step('stripExtraBrElements', () => stripExtraBrElements(element));
    logDebug(
        _debug, 'Debug mode: Skipping div flattening to preserve structure');
  }
}

/// Wrap `<code>` elements with preformatted whitespace or explicit line breaks
/// in a `<pre>` element, so they get treated as code blocks.
void wrapPreformattedCode(Element element, Document doc) {
  final codeElements = selectAll(element, 'code');
  for (final code in codeElements) {
    // Skip if already inside a <pre>
    if (closestElementOf(code, 'pre') != null) continue;

    final style = code.getAttribute('style') ?? '';
    if (!RegExp(r'white-space\s*:\s*pre').hasMatch(style) &&
        !isLineBrokenCodeBlock(code)) {
      continue;
    }

    // Wrap in <pre>
    final pre = doc.createElement('pre');
    code.parentNode?.insertBefore(pre, code);
    pre.appendChild(code);
  }
}

// <br> marks code lines only when the code stands alone in its block, not inline in prose or a table cell.
bool isLineBrokenCodeBlock(Element code) {
  if (selectOne(code, 'br') == null ||
      closestElementOf(code, 'td, th') != null) {
    return false;
  }
  final parent = code.parentElement;
  return parent != null && parent.text.trim() == code.text.trim();
}

void standardizeSpaces(Element element) {
  void processNode(Node node) {
    // Skip pre, code, and SVG elements
    if (node is Element) {
      final tag = node.tagName.toLowerCase();
      if (tag == 'pre' || tag == 'code' || isSVGElement(node)) {
        return;
      }
    }

    // Process text nodes
    if (node is Text) {
      final text = node.text;
      // Replace &nbsp; with regular spaces, preserving them between words
      final newText = text.replaceAll(RegExp('\u00A0'), ' ');

      if (newText != text) {
        node.text = newText;
      }
    }

    // Process children recursively
    if (node.hasChildNodes()) {
      for (final child in node.nodes.toList()) {
        processNode(child);
      }
    }
  }

  processNode(element);
}

void removeTrailingHeadings(Element element) {
  var removedCount = 0;

  bool hasContentAfter(Element el) {
    // Check if there's any meaningful content after this element
    var nextContent = '';
    var sibling = el.nextSibling;

    // First check direct siblings
    while (sibling != null) {
      if (sibling is Text) {
        nextContent += sibling.text;
      } else if (sibling is Element) {
        // If we find an element sibling, check its content
        nextContent += sibling.text;
      }
      sibling = sibling.nextSibling;
    }

    // If we found meaningful content at this level, return true
    if (nextContent.trim().isNotEmpty) {
      return true;
    }

    // If no content found at this level and we have a parent,
    // check for content after the parent
    final parent = el.parentElement;
    if (parent != null && parent != element) {
      return hasContentAfter(parent);
    }

    return false;
  }

  // Process all headings from bottom to top
  final headings =
      selectAll(element, 'h1, h2, h3, h4, h5, h6').reversed.toList();

  for (final heading in headings) {
    if (!hasContentAfter(heading)) {
      heading.remove();
      removedCount++;
    } else {
      // Stop processing once we find a heading with content after it
      break;
    }
  }

  if (removedCount > 0) {
    logDebug(_debug, 'Removed trailing headings:', [removedCount]);
  }
}

void removeOrphanedDividers(Element element) {
  // Remove leading <hr> elements (skipping whitespace text nodes)
  while (true) {
    Node? node = element.firstChild;
    while (node is Text && node.text.trim().isEmpty) {
      node = node.nextSibling;
    }
    if (node is Element && node.tagName.toLowerCase() == 'hr') {
      node.remove();
    } else {
      break;
    }
  }

  // Remove trailing <hr> elements (skipping whitespace text nodes)
  while (true) {
    Node? node = element.nodes.isEmpty ? null : element.nodes.last;
    while (node is Text && node.text.trim().isEmpty) {
      node = node.previousSibling;
    }
    if (node is Element && node.tagName.toLowerCase() == 'hr') {
      node.remove();
    } else {
      break;
    }
  }

  // Collapse consecutive <hr> elements (skipping whitespace text nodes between them)
  for (final hr in selectAll(element, 'hr').toList()) {
    if (hr.parentNode == null) continue;
    Node? node = hr.nextSibling;
    while (node != null) {
      if (node is Text && node.text.trim().isEmpty) {
        node = node.nextSibling;
        continue;
      }
      if (node is Element && node.tagName == 'HR') {
        final next = node.nextSibling;
        node.remove();
        node = next;
        continue;
      }
      break;
    }
  }
}

void standardizeHeadings(Element element, String title, Document doc) {
  final h1s = element.getElementsByTagName('h1');

  for (final h1 in h1s.toList()) {
    final h2 = doc.createElement('h2');
    transferContent(h1, h2);
    // Copy allowed attributes
    for (final entry in h1.attributes.entries.toList()) {
      final name = entry.key.toString();
      if (ALLOWED_ATTRIBUTES.contains(name)) {
        h2.setAttribute(name, entry.value);
      }
    }
    if (h1.parentNode != null) h1.replaceWith(h2);
  }

  // Remove first H2 if it matches title
  final h2s = element.getElementsByTagName('h2');
  if (h2s.isNotEmpty) {
    final firstH2 = h2s[0];
    // Subtract permalink anchor text (e.g. ¶, #, §) which hasn't been stripped yet
    var permalinkText = '';
    for (final a in selectAll(firstH2, 'a')) {
      if (isPermalinkAnchor(a)) permalinkText += a.text;
    }
    final firstH2Text =
        normalizeText(firstH2.text.replaceAll(permalinkText, ''));
    final normalizedTitle = normalizeText(title);
    if (normalizedTitle.isNotEmpty && normalizedTitle == firstH2Text) {
      firstH2.remove();
    }
  }
}

void removeHtmlComments(Element element) {
  var removedCount = 0;

  final comments = <Comment>[];
  void walk(Node node) {
    for (final child in node.nodes.toList()) {
      if (child is Comment) {
        comments.add(child);
      } else {
        walk(child);
      }
    }
  }

  walk(element);

  for (final node in comments) {
    node.remove();
    removedCount++;
  }

  logDebug(_debug, 'Removed HTML comments:', [removedCount]);
}

// Keep the extractor's own class tokens and drop the page's. Returns the new
// attribute value, or '' when nothing survives.
String filterExtractorClasses(String value) =>
    value.split(RegExp(r'\s+')).where(isExtractorClass).join(' ');

/// Strip attributes that carry no meaning once the page's CSS is gone.
///
/// [extractorOutput] is set for HTML built by a site extractor, which keeps
/// only the classes the extractor itself emits (see isExtractorClass).
void stripUnwantedAttributes(Element element, bool debug,
    [bool extractorOutput = false]) {
  var attributeCount = 0;

  void processElement(Element el) {
    // SVG elements: preserve all rendering attributes but strip class
    // (CSS is no longer available, so classes serve no purpose)
    if (isSVGElement(el)) {
      if (!debug && el.hasAttribute('class')) {
        el.removeAttribute('class');
        attributeCount++;
      }
      return;
    }

    final attributes = el.attributes.entries.toList();
    final tag = el.tagName.toLowerCase();

    for (final entry in attributes) {
      final attrName = entry.key.toString().toLowerCase();
      final attrValue = entry.value;

      // Special cases for preserving specific attributes
      if (
          // Preserve footnote IDs
          (attrName == 'id' &&
                  (attrValue.startsWith('fnref:') || // Footnote reference
                      attrValue.startsWith('fn:') || // Footnote content
                      attrValue == 'footnotes')) || // Footnotes container
              // Preserve code block language classes, footnote backref class, and callout classes
              (attrName == 'class' &&
                  ((tag == 'code' && attrValue.startsWith('language-')) ||
                      attrValue == 'footnote-backref' ||
                      RegExp(r'^callout(?:-|$)').hasMatch(attrValue))) ||
              // Marks the extractor output wrapper (emitted by buildContentHtml).
              (extractorOutput && attrName == 'data-defuddle') ||
              // Transcript start times (emitted by buildTranscript).
              (extractorOutput &&
                  attrName == 'data-timestamp' &&
                  el.classes.contains('timestamp'))) {
        continue;
      }

      // Extractor markup classes survive. The page-authored classes sitting
      // next to them in the same attribute do not. Skipped in debug mode,
      // which keeps every class so the structure stays inspectable.
      if (extractorOutput && !debug && attrName == 'class') {
        final kept = filterExtractorClasses(attrValue);
        if (kept.isNotEmpty) {
          if (kept != attrValue) {
            el.setAttribute('class', kept);
            attributeCount++;
          }
          continue;
        }
      }

      // In debug mode, allow debug attributes and data- attributes
      if (debug) {
        if (!ALLOWED_ATTRIBUTES.contains(attrName) &&
            !ALLOWED_ATTRIBUTES_DEBUG.contains(attrName) &&
            !attrName.startsWith('data-')) {
          el.removeAttribute(entry.key.toString());
          attributeCount++;
        }
      } else {
        // In normal mode, only allow standard attributes
        if (!ALLOWED_ATTRIBUTES.contains(attrName)) {
          el.removeAttribute(entry.key.toString());
          attributeCount++;
        }
      }
    }
  }

  processElement(element);
  for (final el in selectAll(element, '*')) {
    processElement(el);
  }

  logDebug(_debug, 'Stripped attributes:', [attributeCount]);
}

void unwrapElement(Element el) {
  final parent = el.parentNode;
  if (parent == null) return;
  while (el.firstChild != null) {
    parent.insertBefore(el.firstChild!, el);
  }
  el.remove();
}

/// Replace layout-only tables with their content. After selector removal,
/// some tables end up with only one non-empty cell (e.g. a TOC cell was
/// emptied). If that cell holds a single block element, the table is just
/// a layout wrapper and should be unwrapped.
void unwrapLayoutTables(Element element) {
  final tables = selectAll(element, 'table');
  var count = 0;

  for (final table in tables) {
    if (table.parentNode == null) continue;

    // Skip data tables with explicit structure hints
    if (selectOne(table, 'thead, tfoot, th, caption') != null) continue;

    // Only check direct cells to avoid matching nested tables
    final cells =
        selectAll(table, ':scope > tbody > tr > td, :scope > tr > td');
    final nonEmptyCells =
        cells.where((td) => td.text.trim().isNotEmpty).toList();

    if (nonEmptyCells.length != 1) continue;

    final cell = nonEmptyCells[0];
    final children =
        cell.children.where((c) => c.text.trim().isNotEmpty).toList();

    if (children.length == 1 &&
        BLOCK_LEVEL_ELEMENTS.contains(children[0].tagName.toLowerCase())) {
      table.replaceWith(children[0]);
      count++;
    }
  }

  logDebug(_debug, 'Unwrapped layout tables:', [count]);
}

final RegExp TW_BLOCK_RE = RegExp(r'(?:^|\s)block(?:\s|$)');
final RegExp DISPLAY_BLOCK_RE =
    RegExp(r'display\s*:\s*block', caseSensitive: false);

/// Replace custom elements (hyphenated tag names) with divs so they
/// participate in block-level flattening instead of being treated as inline.
void replaceCustomElements(Element element, Document doc) {
  final customElements = selectAll(element, '*')
      .where((el) =>
          el.tagName.contains('-') &&
          !INLINE_ELEMENTS.contains(el.tagName.toLowerCase()) &&
          !isSVGElement(el))
      .toList()
      .reversed
      .toList();

  var replacedCount = 0;
  for (final el in customElements) {
    if (el.parentNode == null) continue;
    final div = doc.createElement('div');
    while (el.firstChild != null) {
      div.appendChild(el.firstChild!);
    }
    el.replaceWith(div);
    replacedCount++;
  }
  logDebug(_debug, 'Replaced custom elements with divs:', [replacedCount]);
}

const Set<String> DATA_AS_ALLOWED = {
  'p', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'li', 'blockquote', //
};

/// Merge drop cap elements into their surrounding text.
/// Sites like The Economist use `<span data-caps="initial">T</span><small>HE REST</small>`
/// which produces "T HE REST" as text. This merges them into "THE REST".
void standardizeDropCaps(Element element) {
  final caps = selectAll(element, 'span[data-caps="initial"]');
  var count = 0;

  for (final span in caps) {
    if (span.parentNode == null) continue;
    final next = span.nextElementSibling;

    if (next != null && next.tagName == 'SMALL') {
      final initial = span.text;
      final rest = next.text;
      final merged = Text(initial + rest);
      span.parentNode!.insertBefore(merged, span);
      next.remove();
      span.remove();
    } else {
      unwrapElement(span);
    }
    count++;
  }

  if (count > 0) _normalize(element);
  logDebug(_debug, 'Standardized drop caps:', [count]);
}

/// Convert `<span data-as="<tag>">` to a real element of that tag.
/// Mintlify/MDX emits these when a logical paragraph contains block-level
/// components, to sidestep HTML's content model. Must run before attribute
/// stripping so data-as is still present.
void convertDataAsSpans(Element element, Document doc) {
  var convertedCount = 0;
  final spans = selectAll(element, 'span[data-as]');
  for (final span in spans) {
    if (span.parentNode == null) continue;
    final target = (span.getAttribute('data-as') ?? '').toLowerCase();
    if (!DATA_AS_ALLOWED.contains(target)) continue;

    final replacement = doc.createElement(target);
    transferContent(span, replacement);
    span.replaceWith(replacement);
    convertedCount++;
  }
  logDebug(_debug, 'Converted data-as spans:', [convertedCount]);
}

/// Convert spans styled as block-level paragraphs to `<p>` elements.
/// Some sites (e.g. Grokipedia) use `<span class="block ...">` with Tailwind
/// to render paragraph-like blocks. These lose structure after attribute
/// stripping and bare-span unwrapping.
void convertBlockSpans(Element element, Document doc) {
  var convertedCount = 0;
  final spans =
      selectAll(element, 'span[class*="block"], span[style*="block"]');
  for (final span in spans) {
    if (span.parentNode == null) continue;

    final isBlock = TW_BLOCK_RE.hasMatch(getClassName(span)) ||
        DISPLAY_BLOCK_RE.hasMatch(span.getAttribute('style') ?? '');
    if (!isBlock) continue;
    if (span.text.trim().isEmpty) continue;

    final p = doc.createElement('p');
    transferContent(span, p);
    span.replaceWith(p);
    convertedCount++;
  }
  logDebug(_debug, 'Converted block spans to paragraphs:', [convertedCount]);
}

void unwrapBareSpans(Element element) {
  // Process deepest spans first so nested bare spans collapse in one pass
  final spans = selectAll(element, 'span').reversed.toList();
  var unwrappedCount = 0;

  for (final span in spans) {
    if (span.parentNode == null) continue;
    if (span.attributes.isNotEmpty) continue;

    final parent = span.parentNode;
    if (parent == null) continue;

    // Replace span with its children
    while (span.firstChild != null) {
      parent.insertBefore(span.firstChild!, span);
    }
    span.remove();
    unwrappedCount++;
  }

  // Merge adjacent text nodes left behind in one pass
  if (unwrappedCount > 0) {
    _normalize(element);
  }

  logDebug(_debug, 'Unwrapped bare spans:', [unwrappedCount]);
}

final RegExp LIGHT_DARK_RE = RegExp(r'light-dark\(\s*([^,]+?)\s*,\s*[^)]+?\)');
final RegExp CSS_VAR_RE = RegExp(r'var\(--([^,)]+)(?:,\s*([^)]+))?\)');
const List<String> SVG_COLOR_ATTRS = [
  'fill', 'stroke', 'color', 'stop-color', 'flood-color', 'lighting-color', //
];

/// Resolve CSS variables in SVG attributes to concrete color values.
///
/// The browser `getComputedStyle` path of the original is unavailable in Dart
/// (no CSSOM), so only the variable-name inference below runs.
void resolveSvgColors(Element element, Document doc) {
  final svgs = selectAll(element, 'svg');
  if (svgs.isEmpty) return;

  String resolveVar(String value) {
    // Unwrap light-dark(): use the light-mode value
    value = value.replaceAllMapped(LIGHT_DARK_RE, (match) => match[1]!.trim());

    if (!value.contains('var(')) return value;

    // Parse var() — use CSS fallback value if provided
    final varMatch = CSS_VAR_RE.firstMatch(value);
    if (varMatch != null) {
      final fallback = varMatch[2]?.trim();
      if (fallback != null &&
          fallback.isNotEmpty &&
          !fallback.contains('var(')) {
        return fallback;
      }

      final name = varMatch[1]!.toLowerCase();

      // Try to resolve from Tailwind palette (e.g. --color-amber-600)
      final twMatch = RegExp(r'(?:^|-)([a-z]+)-(\d{2,3})$').firstMatch(name);
      if (twMatch != null) {
        final hex = TAILWIND_COLORS[twMatch[1]]?[twMatch[2]];
        if (hex != null && hex.isNotEmpty) return hex;
      }
      if (name.endsWith('-black')) return '#000';
      if (name.endsWith('-white')) return '#fff';

      // Semantic fallbacks
      if (name.contains('background') ||
          name.contains('card') ||
          name.contains('surface') ||
          name.contains('bg')) {
        return 'Canvas';
      }
      if (name.contains('border') ||
          name.contains('divider') ||
          name.contains('separator')) {
        return '#ccc';
      }
      if (name.contains('muted') ||
          name.contains('subtle') ||
          name.contains('secondary') ||
          name.contains('placeholder')) {
        return '#888';
      }
    }
    return 'currentColor';
  }

  for (final svg in svgs) {
    final allEls = [svg, ...selectAll(svg, '*')];
    for (final el in allEls) {
      for (final attrName in SVG_COLOR_ATTRS) {
        final val = el.getAttribute(attrName);
        if (val == null ||
            (!val.contains('var(') && !val.contains('light-dark('))) {
          continue;
        }
        el.setAttribute(attrName, resolveVar(val));
      }
      final style = el.getAttribute('style');
      if (style != null &&
          (style.contains('var(') || style.contains('light-dark('))) {
        var resolved =
            style.replaceAllMapped(LIGHT_DARK_RE, (match) => match[1]!.trim());
        resolved = resolved.replaceAllMapped(
            RegExp(r'var\(--[^,)]+(?:,\s*[^)]+)?\)'),
            (match) => resolveVar(match[0]!));
        el.setAttribute('style', resolved);
      }
      resolveTailwindClasses(el);
    }

    applySvgFallbackStyles(svg);
  }
}

const Set<String> SVG_FILLED_TAGS = {
  'path', 'rect', 'circle', 'ellipse', 'polygon', //
};
const Set<String> SVG_STROKE_TAGS = {'line', 'polyline'};
const Set<String> SVG_TEXT_TAGS = {'text', 'tspan'};
const String SVG_NON_RENDERED_ANCESTOR =
    'defs, clipPath, mask, pattern, marker';
const String GRIDLINE_STROKE_OPACITY = '0.2';

/// Check if an inline style attribute sets a specific CSS property.
bool hasStyleProp(Element el, String prop) {
  final style = el.getAttribute('style');
  if (style == null) return false;
  // Match "fill:" but not "fill-opacity:" or "fill-rule:"
  return RegExp('(?:^|;)\\s*$prop\\s*:').hasMatch(style);
}

/// Apply fallback fill/stroke to SVG elements that have class attributes
/// but lost their CSS-based styling. Only triggers when at least one
/// filled shape element has a class but no fill — indicating CSS was lost.
/// Elements inside `<defs>`, `<clipPath>`, etc. are skipped.
void applySvgFallbackStyles(Element svg) {
  if (selectOne(svg, 'style') != null) return;

  final allEls = selectAll(svg, '*');

  // Only apply fallbacks if at least one filled shape has a class but no
  // fill — indicating CSS-based styling was lost.
  var hasUnstyled = false;
  for (final el in allEls) {
    final tag = el.tagName.toLowerCase();
    if (!SVG_FILLED_TAGS.contains(tag)) continue;
    if ((el.getAttribute('class') ?? '').isEmpty) continue;
    if (closestElementOf(el, SVG_NON_RENDERED_ANCESTOR) != null) continue;
    if (el.hasAttribute('fill') || hasStyleProp(el, 'fill')) continue;
    hasUnstyled = true;
    break;
  }
  if (!hasUnstyled) return;

  for (final el in allEls) {
    final tag = el.tagName.toLowerCase();
    final isFilled = SVG_FILLED_TAGS.contains(tag);
    final isStroke = SVG_STROKE_TAGS.contains(tag);
    final isText = SVG_TEXT_TAGS.contains(tag);
    if (!isFilled && !isStroke && !isText) continue;
    if ((el.getAttribute('class') ?? '').isEmpty) continue;
    if (closestElementOf(el, SVG_NON_RENDERED_ANCESTOR) != null) continue;

    if (isText) {
      if (!el.hasAttribute('fill') && !hasStyleProp(el, 'fill')) {
        el.setAttribute('fill', 'currentColor');
      }
      continue;
    }

    final hasFill =
        el.hasAttribute('fill') && el.getAttribute('fill') != 'none';
    final hasStrokeAttr =
        el.hasAttribute('stroke') || hasStyleProp(el, 'stroke');

    if (isFilled && !el.hasAttribute('fill') && !hasStyleProp(el, 'fill')) {
      el.setAttribute('fill', 'none');
    }

    if (!hasStrokeAttr) {
      if (isStroke) {
        el.setAttribute('stroke', 'currentColor');
        if (!el.hasAttribute('stroke-opacity')) {
          el.setAttribute('stroke-opacity', GRIDLINE_STROKE_OPACITY);
        }
      } else if (isFilled && !hasFill) {
        final d = el.getAttribute('d') ?? '';
        final isClosed =
            RegExp(r'Z\s*$', caseSensitive: false).hasMatch(d.trim());
        if (!isClosed) {
          el.setAttribute('stroke', 'currentColor');
        }
      }
    }
  }
}

void resolveTailwindClasses(Element el) {
  final className = el.getAttribute('class');
  if (className == null || className.isEmpty) return;

  final tokens = className.split(RegExp(r'\s+'));
  final keep = <String>[];
  final styles = <String>[];

  for (final token in tokens) {
    var match = TW_COLOR_CLASS_RE.firstMatch(token);
    if (match != null) {
      final prop = match[1];
      final color = match[2];
      final shade = match[3];
      final opacity = match[4];
      final hex = TAILWIND_COLORS[color]?[shade];
      if (hex != null) {
        if (opacity != null) {
          final a = int.parse(opacity) / 100;
          final r = int.parse(hex.substring(1, 3), radix: 16);
          final g = int.parse(hex.substring(3, 5), radix: 16);
          final b = int.parse(hex.substring(5, 7), radix: 16);
          el.setAttribute(prop!, 'rgba($r,$g,$b,$a)');
        } else {
          el.setAttribute(prop!, hex);
        }
        continue;
      }
    }

    match = TW_SPECIAL_CLASS_RE.firstMatch(token);
    if (match != null) {
      final value = TAILWIND_SPECIAL[match[2]];
      if (value != null) el.setAttribute(match[1]!, value);
      continue;
    }

    match = TW_ARBITRARY_RE.firstMatch(token);
    if (match != null &&
        !match[1]!.startsWith('#') &&
        !match[1]!.startsWith('rgb') &&
        !match[1]!.startsWith('hsl')) {
      styles.add('font-size:${match[1]}');
      continue;
    }

    if (token == 'font-semibold') {
      styles.add('font-weight:600');
      continue;
    }
    if (token == 'font-bold') {
      styles.add('font-weight:700');
      continue;
    }
    if (token == 'font-medium') {
      styles.add('font-weight:500');
      continue;
    }
    if (token == 'font-mono') {
      styles.add('font-family:monospace');
      continue;
    }

    keep.add(token);
  }

  if (keep.length == tokens.length) return; // nothing changed

  if (keep.isNotEmpty) {
    el.setAttribute('class', keep.join(' '));
  } else {
    el.removeAttribute('class');
  }

  if (styles.isNotEmpty) {
    final existing = el.getAttribute('style') ?? '';
    final sep = existing.isNotEmpty && !existing.endsWith(';') ? ';' : '';
    el.setAttribute('style', existing + sep + styles.join(';'));
  }
}

void removeEmptyElements(Element element) {
  var removedCount = 0;

  bool isEmptyElement(Element el) {
    if (ALLOWED_EMPTY_ELEMENTS.contains(el.tagName.toLowerCase())) return false;
    // Empty MathML nodes can be argument slots, spacing or matrix cells
    final parent = el.parentElement;
    if (parent != null && closestElementOf(parent, 'math') != null) {
      return false;
    }
    if (el.tagName.toLowerCase() == 'math' &&
        (el.getAttribute('data-latex')?.trim().isNotEmpty ?? false)) {
      return false;
    }

    // Special case: divs that only contain spans with commas
    if (el.tagName == 'DIV') {
      final children = el.children;
      if (children.isNotEmpty) {
        var allCommaSpans = true;
        for (final child in children) {
          if (child.tagName != 'SPAN') {
            allCommaSpans = false;
            break;
          }
          final content = child.text.trim();
          if (content != ',' && content != '' && content != ' ') {
            allCommaSpans = false;
            break;
          }
        }
        if (allCommaSpans) return true;
      }
    }

    final textContent = el.text;
    if (textContent.trim().isNotEmpty || textContent.contains('\u00A0')) {
      return false;
    }

    // Check if element has no meaningful children (no element children, only whitespace text)
    if (!el.hasChildNodes()) return true;
    for (final node in el.nodes.toList()) {
      // <br> elements are non-content spacers — treat them as empty
      if (node is Element && node.tagName.toLowerCase() == 'br') continue;
      if (node is! Text) return false;
      final nodeText = node.text;
      if (nodeText.trim().isNotEmpty || nodeText.contains('\u00A0')) {
        return false;
      }
    }
    return true;
  }

  // Process deepest-first in a single pass by reversing the element list
  // (querySelectorAll returns document order, reverse gives deepest last → first)
  final allElements = selectAll(element, '*').reversed.toList();
  for (final el in allElements) {
    if (el.parentNode != null && isEmptyElement(el)) {
      el.remove();
      removedCount++;
    }
  }

  logDebug(_debug, 'Removed empty elements:', [removedCount]);
}

void stripExtraBrElements(Element element) {
  var processedCount = 0;
  final startTime = Stopwatch()..start();

  // Get all br elements directly
  final brElements = element.getElementsByTagName('br');

  // Keep track of consecutive br elements
  var consecutiveBrs = <Element>[];

  // Helper to process collected br elements
  void processBrs() {
    if (consecutiveBrs.length > 2) {
      // Keep only two br elements
      for (var i = 2; i < consecutiveBrs.length; i++) {
        consecutiveBrs[i].remove();
        processedCount++;
      }
    }
    consecutiveBrs = [];
  }

  for (final currentNode in brElements.toList()) {
    var isConsecutive = false;
    if (consecutiveBrs.isNotEmpty) {
      final lastBr = consecutiveBrs.last;
      if (_skipWhitespace(currentNode, false) == lastBr) {
        isConsecutive = true;
      }
    }

    if (isConsecutive) {
      consecutiveBrs.add(currentNode);
    } else {
      processBrs();
      consecutiveBrs = [currentNode];
    }
  }

  processBrs();

  // Remove <br> elements (or groups of <br>) between block-level elements,
  // and trailing <br> inside blocks. CMS editors often insert standalone <br>
  // as spacers between paragraphs, figures, and headings. These are redundant
  // because block elements already produce spacing.
  final remainingBrs = element.getElementsByTagName('br').toList();

  for (final br in remainingBrs) {
    final parent = br.parentElement;
    if (parent == null) continue;
    if (closestElementOf(br, 'pre, code') != null) continue;

    final parentTag = parent.tagName.toLowerCase();

    // Case 1: <br> (or consecutive group) between block-level siblings
    // e.g. </p><br><p>, </figure><br><br><p>, </h2><br><p>
    if (BLOCK_LEVEL_ELEMENTS.contains(parentTag) || parentTag == 'body') {
      final group = <Element>[br];
      var scan = _skipWhitespace(br, true);
      while (scan is Element && scan.tagName.toLowerCase() == 'br') {
        group.add(scan);
        scan = _skipWhitespace(scan, true);
      }

      final prev = _skipWhitespace(group[0], false);
      final next = _skipWhitespace(group[group.length - 1], true);
      final prevIsBlock = prev is Element &&
          BLOCK_LEVEL_ELEMENTS.contains(prev.tagName.toLowerCase());
      final nextIsBlock = next is Element &&
          BLOCK_LEVEL_ELEMENTS.contains(next.tagName.toLowerCase());

      if ((prevIsBlock && nextIsBlock) ||
          (prevIsBlock && next == null) ||
          prev == null) {
        for (final b in group) {
          b.remove();
          processedCount++;
        }
        continue;
      }
    }

    // Case 2: trailing <br> inside a block element
    // e.g. <p>Some text. <br></p>
    if (BLOCK_LEVEL_ELEMENTS.contains(parentTag)) {
      if (_skipWhitespace(br, true) == null) {
        br.remove();
        processedCount++;
      }
    }
  }

  logDebug(_debug, 'Standardized br elements:', [
    'removed: $processedCount',
    'processingTime: ${startTime.elapsedMilliseconds}ms',
  ]);
}

/// Walk siblings in one direction, skipping whitespace-only text nodes.
Node? _skipWhitespace(Node node, bool forward) {
  var sibling = forward ? node.nextSibling : node.previousSibling;
  while (sibling is Text && sibling.text.trim().isEmpty) {
    sibling = forward ? sibling.nextSibling : sibling.previousSibling;
  }
  return sibling;
}

int moveWhitespaceOutside(Element node, Document doc, bool leading) {
  final child =
      leading ? node.firstChild : (node.nodes.isEmpty ? null : node.nodes.last);
  if (child is! Text) return 0;

  final text = child.text;
  final trimmed = leading
      ? text.replaceFirst(RegExp(r'^\s+'), '')
      : text.replaceFirst(RegExp(r'\s+$'), '');
  if (trimmed == text || node.parentNode == null) return 0;

  child.text = trimmed;

  // Ensure a space exists on the outside
  final neighbor = leading ? node.previousSibling : node.nextSibling;
  final neighborHasSpace = neighbor is Text &&
      (leading ? neighbor.text.endsWith(' ') : neighbor.text.startsWith(' '));

  if (!neighborHasSpace) {
    final insertBefore = leading ? node : node.nextSibling;
    node.parentNode!.insertBefore(Text(' '), insertBefore);
  }

  return 1;
}

// Standardized footnote reference (<sup id="fnref:N">) produced by standardizeFootnotes,
// which runs earlier in the pipeline. These markers attach to the preceding word.
bool isFootnoteRef(Node node) =>
    node is Element &&
    node.tagName.toLowerCase() == 'sup' &&
    (node.getAttribute('id') ?? '').startsWith('fnref:');

// sub/sup/code sit tight against neighbours (H<sub>2</sub>O, 10<sup>n</sup>, inline code).
// The space-insertion pass below recovers gaps lost when spans are stripped; these tags
// never wanted that separator. Footnote <sup id="fnref:N"> is not tight: those hug the
// preceding word via isFootnoteRef, but following prose still needs a separator.
const Set<String> TIGHT_INLINE = {'sub', 'sup', 'code'};

bool isTightInline(Node node) =>
    node is Element &&
    TIGHT_INLINE.contains(node.tagName.toLowerCase()) &&
    !isFootnoteRef(node);

// French typography puts a space before ? ! : ; so the
// space must not be collapsed into the punctuation for French documents.
bool keepsSpaceBeforeHighPunctuation(String? language) =>
    RegExp(r'^fr(?:-|_|$)', caseSensitive: false)
        .hasMatch((language ?? '').trim());

void removeEmptyLines(Element element, Document doc,
    [bool keepSpaceBeforeHighPunctuation = false]) {
  final spaceBeforePunctuation = keepSpaceBeforeHighPunctuation
      ? RegExp(r'\s+([,.])')
      : RegExp(r'\s+([,.!?:;])');
  var removedCount = 0;
  final startTime = Stopwatch()..start();

  // First pass: remove empty text nodes
  void removeEmptyTextNodes(Node node) {
    // Skip if inside pre or code
    if (node is Element) {
      final tag = node.tagName.toLowerCase();
      if (tag == 'pre' || tag == 'code') {
        return;
      }
    }

    // Process children first (depth-first)
    for (final child in node.nodes.toList()) {
      removeEmptyTextNodes(child);
    }

    // Then handle this node
    if (node is Text) {
      final text = node.text;
      // If it's completely empty or just zero-width/invisible characters, remove it
      // Preserve nodes with regular spaces or &nbsp; as they may separate words
      if (text.isEmpty ||
          RegExp('^[\u200C\u200B\u200D\u200E\u200F\uFEFF]*\$').hasMatch(text)) {
        node.remove();
        removedCount++;
      } else {
        // Clean up the text content while preserving important spaces
        // Collapse newlines to spaces (CSS white-space: normal behavior)
        final newText = text
            .replaceAll(RegExp(r'[\n\r]+'), ' ') // Newlines -> spaces
            .replaceAll(RegExp(r'\t+'), ' ') // Tabs -> spaces
            .replaceAll(RegExp(r' {2,}'), ' ') // 2+ spaces -> 1 space
            .replaceFirst(RegExp(r'^[ ]+$'),
                ' ') // Multiple spaces between elements -> single space
            .replaceAllMapped(spaceBeforePunctuation,
                (match) => match[1]!) // Remove spaces before punctuation
            // Clean up zero-width characters (except ZWNJ \u200C used in Farsi) and multiple non-breaking spaces
            .replaceAll(RegExp('[\u200B\u200D\u200E\u200F\uFEFF]+'), '')
            .replaceAll(RegExp('(?:\u00A0){2,}'),
                '\u00A0'); // Multiple &nbsp; -> single &nbsp;

        if (newText != text) {
          node.text = newText;
          removedCount += text.length - newText.length;
        }
      }
    }
  }

  // Second pass: clean up empty elements and normalize spacing
  void cleanupEmptyElements(Node node) {
    if (node is! Element) return;

    // Skip pre and code elements
    final tag = node.tagName.toLowerCase();
    if (tag == 'pre' || tag == 'code') {
      return;
    }

    // Process children first (depth-first)
    for (final child in node.nodes.toList()) {
      if (child is Element) cleanupEmptyElements(child);
    }

    // Then normalize this element's whitespace
    _normalize(node); // Combine adjacent text nodes

    // Special handling for block elements
    final isBlockElement = getComputedStyle(node)?.display == 'block';

    // Remove whitespace-only text nodes at start/end
    final whitespacePattern = isBlockElement
        ? RegExp('^[\n\r\t \u200C\u200B\u200D\u200E\u200F\uFEFF\u00A0]*\$')
        : RegExp('^[\n\r\t\u200C\u200B\u200D\u200E\u200F\uFEFF]*\$');

    while (node.firstChild is Text &&
        whitespacePattern.hasMatch((node.firstChild as Text).text)) {
      node.removeChild(node.firstChild!);
      removedCount++;
    }

    while (node.nodes.isNotEmpty &&
        node.nodes.last is Text &&
        whitespacePattern.hasMatch((node.nodes.last as Text).text)) {
      node.removeChild(node.nodes.last);
      removedCount++;
    }

    // For inline elements, move leading/trailing spaces outside the element
    if (!isBlockElement &&
        INLINE_ELEMENTS.contains(tag) &&
        node.parentNode != null) {
      removedCount += moveWhitespaceOutside(node, doc, true);
      removedCount += moveWhitespaceOutside(node, doc, false);
    }

    // Ensure there's a space between inline elements if needed
    if (!isBlockElement) {
      final children = node.nodes.toList();
      for (var i = 0; i < children.length - 1; i++) {
        final current = children[i];
        final next = children[i + 1];

        // Only add space between elements or between element and text
        if (current is Element || next is Element) {
          // sub/sup/code never take an inserted separator
          if (isTightInline(current) || isTightInline(next)) {
            continue;
          }

          // Get the text content
          final nextContent = next.text ?? '';
          final currentContent = current.text ?? '';

          // Don't add space if:
          // 1. Next is a footnote reference — markers hug the preceding word
          // 2. Next content starts with punctuation, a closing quote or bracket, or a dash
          // 3. Current content ends with punctuation, an opening quote or bracket, or a dash
          // 4. There's already a space
          final nextIsFootnoteRef = isFootnoteRef(next);
          final nextStartsWithPunctuation =
              RegExp(r"^[,.!?:;)\]”’'—–]").hasMatch(nextContent);
          final currentEndsWithPunctuation =
              RegExp(r"[,.!?:;(\[“‘'—–]\s*$").hasMatch(currentContent);

          final hasSpace = (current is Text && current.text.endsWith(' ')) ||
              (next is Text && next.text.startsWith(' '));

          // Only add space if none of the above conditions are true
          if (!nextIsFootnoteRef &&
              !nextStartsWithPunctuation &&
              !currentEndsWithPunctuation &&
              !hasSpace) {
            final space = Text(' ');
            node.insertBefore(space, next);
          }
        }
      }
    }
  }

  // Run both passes
  removeEmptyTextNodes(element);
  cleanupEmptyElements(element);

  logDebug(_debug, 'Removed empty lines:', [
    'charactersRemoved: $removedCount',
    'processingTime: ${startTime.elapsedMilliseconds}ms',
  ]);
}

void standardizeElements(Element element, Document doc,
    [Map<String, int>? subProfile]) {
  var processedCount = 0;

  T stepSE<T>(String name, T Function() fn) {
    if (subProfile == null) return fn();
    final stopwatch = Stopwatch()..start();
    final result = fn();
    subProfile['se:$name'] =
        (subProfile['se:$name'] ?? 0) + stopwatch.elapsedMilliseconds;
    return result;
  }

  // Wrap raw $...$ and $$...$$ LaTeX delimiters in <math> elements so the
  // math rules below can process them. Only fires when MathJax/KaTeX scripts
  // are present but haven't rendered (no JS execution).
  stepSE('wrapRawLatexDelimiters', () => wrapRawLatexDelimiters(element, doc));

  // Convert images from LaTeX rendering services into <math> elements.
  // Uses URL-based heuristics (not domain allowlists) to detect encoded LaTeX,
  // then falls back to alt text containing LaTeX commands.
  stepSE('convertLatexImages', () {
    for (final img in selectAll(element, 'img[src]')) {
      final src = img.getAttribute('src');
      if (src == null) continue;

      var latex = extractLatexFromImageSrc(src);

      // Fall back to alt text if it contains LaTeX commands
      if (latex == null) {
        final alt = img.getAttribute('alt') ?? '';
        if (LOOKS_LIKE_LATEX_RE.hasMatch(alt)) {
          latex = alt;
        }
      }

      if (latex == null) continue;

      final isBlock = RegExp(r'\\begin\{').hasMatch(latex) ||
          (img.parentElement?.tagName.toLowerCase() == 'p' &&
              img.parentElement!.nodes.length == 1);

      final mathEl = createCleanMathEl(null, latex, isBlock, doc);
      img.replaceWith(mathEl);
      processedCount++;
    }
  });

  // Convert elements based on standardization rules
  for (final rule in ELEMENT_STANDARDIZATION_RULES) {
    final selectorKey = rule.selector
        .substring(0, rule.selector.length < 30 ? rule.selector.length : 30);
    stepSE(selectorKey, () {
      if (rule.fastCheck != null &&
          element.querySelector(rule.fastCheck!) == null) {
        return;
      }
      final elements = selectAll(element, rule.selector);
      for (final el in elements) {
        // If there's a transform function, use it to create the new element
        final transformed = rule.transform(el, doc);
        if (el.parentNode != null) el.replaceWith(transformed);
        processedCount++;
      }
    });
  }

  // Fix invalid <code><pre> nesting left by sites that wrap <pre> in an outer <code>
  // as a highlight container. After codeBlockRules transforms the inner <pre>, the outer
  // <code> still wraps it, producing <code><pre><code>...</code></pre></code> instead of
  // the standard <pre><code>...</code></pre>.
  for (final pre in selectAll(element, 'code > pre').toList()) {
    final outerCode = pre.parentElement;
    if (outerCode == null || outerCode.tagName != 'CODE') continue;
    outerCode.replaceWith(pre);
  }

  // arXiv LaTeXML: Convert equation tables to <math> elements before attribute stripping
  final equationTables = selectAll(element,
      'table.ltx_equation, table.ltx_eqn_table, table.ltx_equationgroup');
  bool hasPresentationalMathContent(Element mathEl) {
    bool isPresentationalNode(Node node) {
      if (node is Text) return node.text.trim().isNotEmpty;
      if (node is! Element) return false;

      final tag = node.tagName.toLowerCase();
      if (tag == 'annotation' || tag == 'annotation-xml') return false;
      if (tag == 'semantics') {
        return node.nodes.any(isPresentationalNode);
      }

      return true;
    }

    return mathEl.nodes.any(isPresentationalNode);
  }

  for (final table in equationTables) {
    final mathElements = selectAll(table, 'math');
    if (mathElements.isEmpty) continue;

    final fragmentNodes = <Node>[];
    for (final mathEl in mathElements) {
      // Extract LaTeX from alttext or annotation
      final alttext = mathEl.getAttribute('alttext');
      final annotation =
          selectOne(mathEl, 'annotation[encoding="application/x-tex"]');
      final latex = alttext ?? annotation?.text.trim() ?? '';
      if (latex.isEmpty) continue;

      final isBlock = mathEl.getAttribute('display') == 'block' ||
          table.classes.contains('ltx_equation') ||
          table.classes.contains('ltx_equationgroup');

      final cleanMath = mathEl.cloneNode(true);
      cleanMath.setAttribute('xmlns', 'http://www.w3.org/1998/Math/MathML');
      cleanMath.setAttribute('display', isBlock ? 'block' : 'inline');
      cleanMath.setAttribute('data-latex', latex);
      if (!hasPresentationalMathContent(cleanMath)) {
        cleanMath.text = latex;
      }
      fragmentNodes.add(cleanMath);
    }

    if (fragmentNodes.isNotEmpty) {
      final parent = table.parentNode;
      if (parent != null) {
        for (final node in fragmentNodes) {
          parent.insertBefore(node, table);
        }
        table.remove();
        processedCount++;
      }
    }
  }

  // arXiv LaTeXML: Remove hidden ltx_note_outer spans (CSS display:none on arxiv.org)
  // These contain duplicated footnote marks and "footnotemark:" text
  for (final outer in selectAll(element, 'span.ltx_note_outer').toList()) {
    outer.remove();
    processedCount++;
  }

  // arXiv LaTeXML: Unwrap ltx_ref_tag spans so cross-reference numbers are preserved
  // These spans (e.g. <span class="ltx_text ltx_ref_tag">1</span>) get stripped to bare
  // spans during attribute stripping, then unwrapped — but their parent <a> links get
  // removed by the exact selector `a[href^="#"][class*="ref" i]`. Fix by unwrapping the
  // link and keeping the text inline.
  for (final link in selectAll(element, 'a.ltx_ref').toList()) {
    final refTag =
        selectOne(link, 'span.ltx_ref_tag, span.ltx_text.ltx_ref_tag');
    if (refTag != null) {
      // Replace the link with just the text content
      final text = Text(link.text);
      if (link.parentNode != null) link.replaceWith(text);
      processedCount++;
    }
  }

  // Remove tables with no text and no media in any cell
  for (final table in selectAll(element, 'table')) {
    if (table.parentNode == null) continue;
    final cells = selectAll(table, 'td, th');
    if (cells.isNotEmpty &&
        cells.every((cell) => cell.text.trim().isEmpty) &&
        selectOne(table, 'img, picture, video, audio, iframe, svg, math') ==
            null) {
      table.remove();
      processedCount++;
    }
  }

  // Unwrap single-column layout tables (used for styling/positioning, not data)
  final tables = selectAll(element, 'table');
  for (final table in tables) {
    if (table.parentNode == null) continue;

    final directCells = selectAll(table, 'td, th')
        .where((cell) => isDirectTableChild(cell, table))
        .toList();

    // Skip data tables that have direct header cells
    if (directCells.any((cell) => cell.tagName == 'TH')) continue;

    final directRows = selectAll(table, 'tr')
        .where((row) => isDirectTableChild(row, table))
        .toList();
    if (directRows.isEmpty) continue;

    // Check that every row has at most one direct cell
    final isSingleColumn = directRows.every(
        (tr) => directCells.where((cell) => cell.parentNode == tr).length <= 1);
    if (!isSingleColumn) continue;

    final parent = table.parentNode!;
    for (final cell in directCells) {
      while (cell.firstChild != null) {
        parent.insertBefore(cell.firstChild!, table);
      }
    }
    table.remove();
    processedCount++;
  }

  // Add controls to video elements that don't have them
  for (final el in selectAll(element, 'video:not([controls])')) {
    el.setAttribute('controls', '');
  }

  // Convert lite-youtube elements
  final liteYoutubeElements = selectAll(element, 'lite-youtube');
  for (final el in liteYoutubeElements) {
    final videoId = el.getAttribute('videoid');
    if (videoId == null || videoId.isEmpty) continue;

    final iframe = doc.createElement('iframe');
    iframe.setAttribute('width', '560');
    iframe.setAttribute('height', '315');
    iframe.setAttribute('src', 'https://www.youtube.com/embed/$videoId');
    iframe.setAttribute(
        'title', el.getAttribute('videotitle') ?? 'YouTube video player');
    iframe.setAttribute('frameborder', '0');
    iframe.setAttribute('allow',
        'accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture; web-share');
    iframe.setAttribute('allowfullscreen', '');

    el.replaceWith(iframe);
    processedCount++;
  }

  logDebug(_debug, 'Converted embedded elements:', [processedCount]);

  // Verso (Lean docs) emits many adjacent command/output blocks.
  // Merge contiguous transformed blocks back into one readable block.
  mergeAdjacentVersoCodeBlocks(element);
}

void mergeAdjacentVersoCodeBlocks(Element root) {
  Element? getCodeNode(Element pre) {
    Element? code;
    for (final child in pre.children) {
      if (child.tagName.toLowerCase() != 'code') return null;
      if (code != null) return null;
      code = child;
    }
    return code;
  }

  String getLanguage(Element code) {
    final dataLang = (code.getAttribute('data-lang') ?? '').toLowerCase();
    if (dataLang.isNotEmpty) return dataLang;
    final className = code.getAttribute('class') ?? '';
    final match =
        RegExp(r'(?:^|\s)language-([a-z0-9_+-]+)(?:\s|$)', caseSensitive: false)
            .firstMatch(className);
    return match?[1]?.toLowerCase() ?? '';
  }

  // Only visit parents of verso code blocks, not every element in the tree
  final candidates = selectAll(root, 'pre[data-verso-code="true"]');
  final parents = <Element>{};
  for (final candidate in candidates) {
    final parent = candidate.parentElement;
    if (parent != null) parents.add(parent);
  }

  for (final container in parents) {
    final children = container.nodes.toList();
    for (var i = 0; i < children.length; i++) {
      final startNode = children[i];
      if (startNode is! Element || startNode.tagName.toLowerCase() != 'pre') {
        continue;
      }
      if (startNode.getAttribute('data-verso-code') != 'true') continue;

      final startCode = getCodeNode(startNode);
      if (startCode == null) continue;
      final language = getLanguage(startCode);
      if (language != 'lean' && language != 'lean4') continue;

      final run = <({Element pre, Element code})>[
        (pre: startNode, code: startCode)
      ];
      final betweenWhitespace = <Node>[];
      var j = i + 1;

      while (j < children.length) {
        final node = children[j];
        if (node is Text && node.text.trim().isEmpty) {
          betweenWhitespace.add(node);
          j++;
          continue;
        }

        if (node is! Element || node.tagName.toLowerCase() != 'pre') break;
        final pre = node;
        if (pre.getAttribute('data-verso-code') != 'true') break;
        final code = getCodeNode(pre);
        if (code == null || getLanguage(code) != language) break;

        run.add((pre: pre, code: code));
        j++;
      }

      if (run.length <= 1) continue;

      final merged = run
          .map((item) => item.code.text.replaceFirst(RegExp(r'\r?\n$'), ''))
          .join('\n')
          .replaceAll(RegExp(r'\n{3,}'), '\n\n')
          .replaceAll(RegExp(r'^\n+|\n+$'), '');

      startCode.text = merged;

      for (var k = 1; k < run.length; k++) {
        run[k].pre.remove();
      }
      for (final node in betweenWhitespace) {
        node.remove();
      }

      // Continue scanning after the merged run.
      i = j - 1;
    }
  }
}

void flattenWrapperElements(Element element, Document doc) {
  var processedCount = 0;
  final startTime = Stopwatch()..start();

  // Process in batches to maintain performance
  var keepProcessing = true;

  // Helper function to check if an element directly contains inline content
  // This helps prevent unwrapping divs that visually act as paragraphs.
  bool hasDirectInlineContent(Element el) {
    for (final child in el.nodes.toList()) {
      // Check for non-empty text nodes
      if (child is Text && child.text.trim().isNotEmpty) {
        return true;
      }
      // Check for element nodes that are considered inline
      if (child is Element &&
          INLINE_ELEMENTS.contains(child.nodeName.toLowerCase())) {
        return true;
      }
    }
    return false;
  }

  bool shouldPreserveElement(Element el) {
    final tagName = el.tagName.toLowerCase();

    // Preserve SVG elements and all their children
    if (isSVGElement(el)) return true;

    // Check if element should be preserved
    if (PRESERVE_ELEMENTS.contains(tagName)) return true;

    // Preserve callout structure (div.callout[data-callout] and children)
    if (el.getAttribute('data-callout') != null ||
        closestElementOf(el, '[data-callout]') != null) {
      return true;
    }

    // Check for semantic roles
    final role = el.getAttribute('role');
    if (role != null &&
        const ['article', 'main', 'navigation', 'banner', 'contentinfo']
            .contains(role)) {
      return true;
    }

    // Check for semantic classes
    final className = getClassName(el);
    if (className.isNotEmpty &&
        RegExp('(?:article|main|content|footnote|reference|bibliography)')
            .hasMatch(className.toLowerCase())) {
      return true;
    }

    // Check if element contains mixed content types that should be preserved
    final children = el.children;
    final hasPreservedElements = children.any((child) =>
        PRESERVE_ELEMENTS.contains(child.tagName.toLowerCase()) ||
        child.getAttribute('role') == 'article' ||
        (getClassName(child).isNotEmpty &&
            RegExp('(?:article|main|content|footnote|reference|bibliography)')
                .hasMatch(getClassName(child).toLowerCase())));
    if (hasPreservedElements) return true;

    return false;
  }

  // Function to process a single element
  bool processElement(Element el) {
    // Skip processing if element has been removed or should be preserved
    if (el.parentNode == null || shouldPreserveElement(el)) return false;
    final tagName = el.tagName.toLowerCase();

    // Case 1: Element is truly empty (no text content, no child elements) and not self-closing
    if (!ALLOWED_EMPTY_ELEMENTS.contains(tagName) &&
        el.children.isEmpty &&
        el.text.trim().isEmpty) {
      el.remove();
      processedCount++;
      return true;
    }

    // Case 2: Top-level element - be more aggressive
    if (el.parentElement == element) {
      final children = el.children;
      final hasOnlyBlockElements = children.isNotEmpty &&
          !children.any((child) {
            final tag = child.tagName.toLowerCase();
            return INLINE_ELEMENTS.contains(tag);
          });

      if (hasOnlyBlockElements) {
        unwrapElement(el);
        processedCount++;
        return true;
      }
    }

    // Case 3: Wrapper element - merge up aggressively
    if (!hasDirectInlineContent(el)) {
      unwrapElement(el);
      processedCount++;
      return true;
    }

    // Case 4: Element only contains text and/or inline elements - convert to paragraph
    final childNodes = el.nodes.toList();
    final hasOnlyInlineOrText = childNodes.isNotEmpty &&
        childNodes.every((child) =>
            child is Text ||
            (child is Element &&
                INLINE_ELEMENTS.contains(child.nodeName.toLowerCase())));

    if (hasOnlyInlineOrText && el.text.trim().isNotEmpty) {
      // Ensure there's actual content
      final p = doc.createElement('p');
      // Move all children (including inline tags like <font>) to the new <p>
      while (el.firstChild != null) {
        p.appendChild(el.firstChild!);
      }
      el.replaceWith(p);
      processedCount++;
      return true;
    }

    // Case 5: Element has single child - unwrap only if child is block-level
    if (el.children.length == 1) {
      final child = el.firstElementChild!;
      final childTag = child.tagName.toLowerCase();

      // Only unwrap if the single child is a block element and not preserved
      if (BLOCK_ELEMENTS_SET.contains(childTag) &&
          !shouldPreserveElement(child)) {
        el.replaceWith(child);
        processedCount++;
        return true;
      }
    }

    return false;
  }

  // First pass: Process top-level wrapper elements
  bool processTopLevelElements() {
    final topElements = element.children
        .where((el) => BLOCK_ELEMENTS_SET.contains(el.tagName.toLowerCase()))
        .toList();

    var modified = false;
    for (final el in topElements) {
      if (processElement(el)) {
        modified = true;
      }
    }
    return modified;
  }

  // Second pass: Process remaining wrapper elements from deepest to shallowest
  bool processRemainingElements() {
    // Get all wrapper elements
    final allElements = selectAll(element, BLOCK_ELEMENTS_SELECTOR).toList()
      ..sort((a, b) {
        // Count nesting depth
        int getDepth(Element el) {
          var depth = 0;
          var parent = el.parentElement;
          while (parent != null) {
            final parentTag = parent.tagName.toLowerCase();
            if (BLOCK_ELEMENTS_SET.contains(parentTag)) depth++;
            parent = parent.parentElement;
          }
          return depth;
        }

        return getDepth(b) - getDepth(a); // Process deepest first
      });

    var modified = false;
    for (final el in allElements) {
      if (processElement(el)) {
        modified = true;
      }
    }
    return modified;
  }

  // Final cleanup pass - aggressively flatten remaining wrapper elements
  bool finalCleanup() {
    final remainingElements = selectAll(element, BLOCK_ELEMENTS_SELECTOR);
    var modified = false;

    for (final el in remainingElements) {
      // Check if element only contains paragraphs
      final children = el.children;
      final onlyParagraphs = children.isNotEmpty &&
          children.every((child) => child.tagName.toLowerCase() == 'p');

      // Unwrap if it only contains paragraphs OR is a non-preserved wrapper element
      if (onlyParagraphs ||
          (!shouldPreserveElement(el) && !hasDirectInlineContent(el))) {
        unwrapElement(el);
        processedCount++;
        modified = true;
      }
    }
    return modified;
  }

  // Execute all passes until no more changes
  do {
    keepProcessing = false;
    if (processTopLevelElements()) keepProcessing = true;
    if (processRemainingElements()) keepProcessing = true;
    if (finalCleanup()) keepProcessing = true;
  } while (keepProcessing);

  logDebug(_debug, 'Flattened wrapper elements:', [
    'count: $processedCount',
    'processingTime: ${startTime.elapsedMilliseconds}ms',
  ]);
}
