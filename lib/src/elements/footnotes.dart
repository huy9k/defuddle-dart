// ignore_for_file: constant_identifier_names, non_constant_identifier_names
/// Footnote standardization. Faithful port of `src/elements/footnotes.ts`.
library;

import 'dart:collection';

import 'package:html/dom.dart';

import '../constants.dart';
import '../standardize.dart' show removeOrphanedDividers;
import '../utils/dom.dart';

// Matches heading text for loose footnote section delimiters
final RegExp FOOTNOTE_SECTION_RE = RegExp(
    r'^(foot\s*notes?|end\s*notes?|notes?|references?)$',
    caseSensitive: false);

// Return/backref symbols used as backlink text (Unicode arrows + ASCII caret)
final RegExp BACKREF_SYMBOLS_RE =
    RegExp('^[\\^\u21A9\u21A5\u2191\u21B5\u2934\u2935\u23CE]+\$');

// MediaWiki cite_ref backref href pattern
final RegExp CITE_REF_RE = RegExp(r'^#cite_ref-');

// Numeric footnote marker with optional wrapping brackets/parens (e.g. "1", "[1]", "(23)", "([1])").
// Capture group 1 is the digits. Wrappers are matched loosely — this is a filter, not an identifier.
final RegExp FOOTNOTE_MARKER_RE = RegExp(r'^\[?\(?(\d{1,4})\)?\]?$');

/// The document [node] belongs to (the browser `ownerDocument`).
Document? _ownerDocument(Node node) {
  Node current = node;
  while (true) {
    if (current is Document) return current;
    final parent = current.parentNode;
    if (parent == null) return null;
    current = parent;
  }
}

/// True when [node] is a descendant of [ancestor] (browser `contains`).
bool _contains(Node ancestor, Node node) {
  Node? current = node;
  while (current != null) {
    if (current == ancestor) return true;
    current = current.parentNode;
  }
  return false;
}

void _appendFragment(Node parent, DocumentFragment fragment) {
  while (fragment.nodes.isNotEmpty) {
    parent.appendChild(fragment.nodes.first);
  }
}

/// Replace [container] with [nodes] (a DOM fragment is never inserted as a node).
void _replaceWithNodes(Element container, List<Node> nodes) {
  final parent = container.parentNode;
  if (parent == null) return;
  for (final node in nodes) {
    parent.insertBefore(node, container);
  }
  container.remove();
}

// Lowercase fragment id from an anchor's href (part after the last '#').
String getHrefFragment(Element? anchor) {
  final href = anchor?.getAttribute('href') ?? '';
  final parts = href.split('#');
  return parts.isNotEmpty ? parts.last.toLowerCase() : '';
}

class FootnoteData {
  FootnoteData(
      {required this.content, required this.originalId, List<String>? refs})
      : refs = refs ?? [];

  Node content;
  final String originalId;
  final List<String> refs;
}

typedef FootnoteCollection = SplayTreeMap<int, FootnoteData>;

int nextFootnoteNumber([
  List<Map<int, FootnoteData>> collections = const [],
]) {
  var max = 0;
  for (final collection in collections) {
    for (final key in collection.keys) {
      if (key > max) max = key;
    }
  }
  return max + 1;
}

class CollectState {
  final footnotes = FootnoteCollection();
  final processedIds = <String>{};
  int count = 1;
}

class NumEl {
  NumEl(this.num, this.el);
  final int num;
  final Element el;
}

// Per-selector rules for extracting the footnote id from an inline reference element.
// First matching selector wins. Arxiv's multi-citation `cite.ltx_cite` is handled as
// a special case in standardizeFootnotes, not through this table.
final List<({String selector, String Function(Element el) extract})>
    INLINE_REF_EXTRACTORS = [
  (
    selector: 'sup.footnoteref',
    extract: (el) {
      final link = selectOne(el, 'a[id^="footnoteref-"]');
      final match = RegExp(r'^footnoteref-(\d+)$').firstMatch(link?.id ?? '');
      return match?[1] ?? '';
    },
  ),
  // Nature.com
  (selector: 'a[id^="ref-link"]', extract: (el) => el.text.trim()),
  // Science.org
  (
    selector: 'a[role="doc-biblioref"]',
    extract: (el) {
      final xmlRid = el.getAttribute('data-xml-rid');
      if (xmlRid != null && xmlRid.isNotEmpty) return xmlRid;
      final href = el.getAttribute('href') ?? '';
      return href.startsWith('#core-R') ? href.replaceFirst('#core-', '') : '';
    },
  ),
  // Substack
  (
    selector: 'a.footnote-anchor, span.footnote-hovercard-target a',
    extract: (el) => el.id.replaceFirst('footnote-anchor-', '').toLowerCase(),
  ),
  // MediaWiki / Wikipedia: take the id from the last matching child anchor.
  (
    selector: 'sup.reference',
    extract: (el) {
      var id = '';
      for (final link in el.querySelectorAll('a')) {
        final href = link.getAttribute('href') ?? '';
        final parts = href.split('/');
        final match = parts.isEmpty
            ? null
            : RegExp(r'(?:cite_note|cite_ref)-(.+)').firstMatch(parts.last);
        if (match != null) id = match[1]!.toLowerCase();
      }
      return id;
    },
  ),
  (
    selector: 'sup[id^="fnref:"], span[id^="fnref:"]',
    extract: (el) => el.id.replaceFirst('fnref:', '').toLowerCase(),
  ),
  (
    selector: 'sup[id^="fnr"]',
    extract: (el) => el.id.replaceFirst('fnr', '').toLowerCase(),
  ),
  (
    selector: 'sup.footnote-reference',
    extract: (el) => getHrefFragment(selectOne(el, 'a[href^="#"]')),
  ),
  (
    selector: 'span.footnote-reference',
    // LessWrong uses id="fnrefXXX" on the span when data-footnote-id is missing.
    extract: (el) {
      final attrId = el.getAttribute('data-footnote-id') ?? '';
      if (attrId.isNotEmpty) return attrId;
      return el.id.startsWith('fnref')
          ? el.id.replaceFirst('fnref', '').toLowerCase()
          : '';
    },
  ),
  (
    selector: 'span.footnote-link',
    extract: (el) => el.getAttribute('data-footnote-id') ?? '',
  ),
  (selector: 'a.citation', extract: (el) => el.text.trim()),
  (
    selector: 'a[id^="fnref"]',
    extract: (el) => el.id.replaceFirst('fnref', '').toLowerCase(),
  ),
  // O'Reilly/HTMLBook: <a data-type="noteref" href="chNN.html#chMMfnK"> — the id is the
  // href fragment, which may include a same-document filename prefix.
  (selector: 'a[data-type="noteref"]', extract: getHrefFragment),
];

class FootnoteHandler {
  FootnoteHandler(this.doc);

  final Document doc;
  final List<Element> pendingRemovals = [];
  // References already pointing at a collected footnote, so matching must skip them.
  final Set<Element> createdRefs = {};

  String makeRefId(String footnoteNumber, int refsLength) {
    return refsLength > 0
        ? 'fnref:$footnoteNumber-${refsLength + 1}'
        : 'fnref:$footnoteNumber';
  }

  // Each collector numbers from 1, so a footnote whose number is taken moves to the end.
  // One already collected under the same id is a duplicate.
  void mergeFootnotes(FootnoteCollection target, FootnoteCollection source,
      FootnoteCollection reserved) {
    final ids =
        target.values.map((data) => data.originalId.toLowerCase()).toSet();
    for (final entry in source.entries) {
      final id = entry.value.originalId.toLowerCase();
      if (ids.contains(id)) continue;
      var n = entry.key;
      if (target.containsKey(n) || reserved.containsKey(n)) {
        n = nextFootnoteNumber([target, reserved]);
      }
      target[n] = entry.value;
      ids.add(id);
    }
  }

  // Record a footnote if id is non-empty and unseen. Without explicitNum, assigns
  // the next sequential slot. With explicitNum, uses that key and advances state.count
  // past it so later sequential adds don't collide.
  bool addFootnote(CollectState state, String id, Node content,
      [int? explicitNum]) {
    if (id.isEmpty || state.processedIds.contains(id)) return false;
    final key = explicitNum ?? state.count;
    state.footnotes[key] = FootnoteData(content: content, originalId: id);
    state.processedIds.add(id);
    if (explicitNum == null) {
      state.count++;
    } else if (explicitNum >= state.count) {
      state.count = explicitNum + 1;
    }
    return true;
  }

  Element createFootnoteItem(
      int footnoteNumber, Object content, List<String> refs) {
    final doc = this.doc;
    final newItem = doc.createElement('li');
    newItem.className = 'footnote';
    newItem.id = 'fn:$footnoteNumber';

    if (content is String) {
      final paragraph = doc.createElement('p');
      _appendFragment(paragraph, parseHTML(doc, content));
      newItem.appendChild(paragraph);
    } else {
      final source = content as Element;
      final children = source.children.toList();
      final hasParagraphs = children.any((c) => c.tagName.toLowerCase() == 'p');
      final hasBlockChildren = children
          .any((c) => BLOCK_LEVEL_ELEMENTS.contains(c.tagName.toLowerCase()));
      if (!hasParagraphs && !hasBlockChildren) {
        // Wrap inline content in a paragraph
        final paragraph = doc.createElement('p');
        transferContent(source, paragraph);
        removeBackrefs(paragraph);
        newItem.appendChild(paragraph);
      } else if (!hasParagraphs && hasBlockChildren) {
        // Append block children directly to avoid invalid <p><div> nesting
        for (final child in children) {
          if (isBackrefLink(child)) continue;
          final clone = child.cloneNode(true);
          removeBackrefs(clone);
          newItem.appendChild(clone);
        }
      } else {
        for (final child in children) {
          if (isBackrefLink(child)) continue;
          if (child.tagName.toLowerCase() == 'p') {
            if (child.text.trim().isEmpty &&
                selectOne(child, 'img, br') == null) {
              continue;
            }
            final newP = doc.createElement('p');
            transferContent(child, newP);
            removeBackrefs(newP);
            newItem.appendChild(newP);
          } else {
            final clone = child.cloneNode(true);
            removeBackrefs(clone);
            newItem.appendChild(clone);
          }
        }
      }
    }

    final lastParagraph = selectAll(newItem, 'p').lastOrNull ?? newItem;
    for (var index = 0; index < refs.length; index++) {
      final refId = refs[index];
      final backlink = doc.createElement('a');
      backlink.setAttribute('href', '#$refId');
      backlink.setAttribute('title', 'return to article');
      backlink.className = 'footnote-backref';
      backlink.text = '↩';
      if (index < refs.length - 1) {
        backlink.text = '${backlink.text} ';
      }
      lastParagraph.appendChild(backlink);
    }

    return newItem;
  }

  FootnoteCollection collectFootnotes(Element element) {
    final state = CollectState();
    final footnoteLists = selectAll(element, FOOTNOTE_LIST_SELECTORS);
    for (final list in footnoteLists) {
      // Wikidot uses div.footnotes-footer containing div.footnote-footer children
      if (matchesSafe(list, 'div.footnotes-footer')) {
        final footnoteDivs = selectAll(list, 'div.footnote-footer');
        for (final div in footnoteDivs) {
          final match = RegExp(r'^footnote-(\d+)$').firstMatch(div.id);
          if (match == null) continue;
          final id = match[1]!;
          if (state.processedIds.contains(id)) continue;
          // Clone to avoid modifying the original DOM
          final clone = div.cloneNode(true);
          final backLink = selectOne(clone, 'a');
          if (backLink != null) backLink.remove();
          final text =
              serializeHTML(clone).replaceFirst(RegExp(r'^\s*\.\s*'), '');
          final contentDiv = doc.createElement('div');
          _appendFragment(contentDiv, parseHTML(doc, text.trim()));
          addFootnote(state, id, contentDiv);
        }
        continue;
      }

      // pulldown-cmark / mdBook / zola: standalone div.footnote-definition.
      // Skip if wrapped in div.footnote-definitions (handled by the next branch).
      if (matchesSafe(list, 'div.footnote-definition') &&
          !(list.parentElement != null &&
              matchesSafe(list.parentElement!, 'div.footnote-definitions'))) {
        final id = list.id.toLowerCase();
        final clone = list.cloneNode(true);
        final label = selectOne(clone, 'sup.footnote-definition-label');
        if (label != null) label.remove();
        addFootnote(state, id, clone);
        continue;
      }

      // Hugo/org-mode: div.footnote-definitions containing div.footnote-definition children
      // Each child: <sup id="footnote-N"><a href="#footnote-reference-N">N</a></sup>
      //              <div class="footnote-body"><p>content</p></div>
      if (matchesSafe(list, 'div.footnote-definitions')) {
        final defs = selectAll(list, 'div.footnote-definition');
        for (final def in defs) {
          final supEl = selectOne(def, 'sup[id]');
          final body = selectOne(def, '.footnote-body');
          if (supEl == null || body == null) continue;
          addFootnote(state, supEl.id.toLowerCase(), body.cloneNode(true));
        }
        final parent = list.parentElement;
        if (parent != null &&
            parent != element &&
            parent.classes.contains('footnotes')) {
          pendingRemovals.add(parent);
        }
        continue;
      }

      // Easy Footnotes WP plugin: li items have no id, id is on a child span
      if (matchesSafe(list, 'ol.easy-footnotes-wrapper')) {
        final items = selectAll(list, 'li.easy-footnote-single');
        for (final li in items) {
          final idSpan = selectOne(li, 'span[id^="easy-footnote-bottom-"]');
          if (idSpan == null) continue;
          final clone = li.cloneNode(true);
          selectOne(clone, 'span[id^="easy-footnote-bottom-"]')?.remove();
          selectOne(clone, 'a.easy-footnote-to-top')?.remove();
          addFootnote(state, idSpan.id.toLowerCase(), clone);
        }
        // Track empty anchor spans left in the body by the plugin for later removal
        for (final span
            in selectAll(element, 'span.easy-footnote-margin-adjust')) {
          pendingRemovals.add(span);
        }
        continue;
      }

      // GNU Texinfo / makeinfo: <div class="footnotes-segment"> with a heading per
      // footnote — <h5 class="footnote-body-heading"><a id="FOOTn" href="#DOCFn">(n)</a></h5>
      // followed by the body <p>. Inline markers (<a class="footnote" id="DOCFn"
      // href="#FOOTn">) reference the heading anchor id, so register under that id.
      if (matchesSafe(list, 'div.footnotes-segment')) {
        final headings = selectAll(list, 'h5.footnote-body-heading');
        for (final heading in headings) {
          final id = (selectOne(heading, 'a[id]')?.id ?? '').toLowerCase();
          if (id.isEmpty) continue;
          final contentDiv = doc.createElement('div');
          var sibling = heading.nextElementSibling;
          while (sibling != null &&
              !(sibling.tagName.toLowerCase() == 'h5' &&
                  sibling.classes.contains('footnote-body-heading'))) {
            if (sibling.text.trim().isNotEmpty ||
                selectOne(sibling, 'img, br') != null) {
              contentDiv.appendChild(sibling.cloneNode(true));
            }
            sibling = sibling.nextElementSibling;
          }
          addFootnote(state, id, contentDiv);
        }
        pendingRemovals.add(list);
        continue;
      }

      // Substack has individual footnote divs with no parent
      if (matchesSafe(
          list, 'div.footnote[data-component-name="FootnoteToDOM"]')) {
        final anchor = selectOne(list, 'a.footnote-number');
        final content = selectOne(list, '.footnote-content');
        if (anchor != null && content != null) {
          addFootnote(state,
              anchor.id.replaceFirst('footnote-', '').toLowerCase(), content);
        }
        continue;
      }

      final items = selectAll(list, 'li, div[role="listitem"]');
      for (final li in items) {
        final result = extractListItemIdAndContent(li);
        addFootnote(state, result.id, result.content ?? li);
      }
    }

    final fallbacks = <void Function(Element, CollectState)>[
      tryDataTypeFootnotes,
      tryGenericIdDetection,
      tryWordExport,
      tryGoogleDocs,
      tryLabeledSection,
      tryLooseFootnotes,
      tryClassFootnote,
      tryBrSeparatedFootnotes,
    ];
    for (final fallback in fallbacks) {
      if (state.count > 1) break;
      fallback(element, state);
    }

    return state.footnotes;
  }

  // O'Reilly / HTMLBook: footnote definitions are <p data-type="footnote" id="chNNfnK">,
  // each opening with a <sup><a href="#…-marker">K</a></sup> backlink. The body text
  // (including the inline <a data-type="noteref"> markers) is otherwise indistinguishable
  // from definitions to tryGenericIdDetection, which would mis-collect surrounding
  // paragraphs as footnote content (#296), so handle this explicit markup first.
  void tryDataTypeFootnotes(Element element, CollectState state) {
    final defs = selectAll(element, 'p[data-type="footnote"][id]');
    for (final def in defs) {
      final id = def.id.toLowerCase();
      if (id.isEmpty) continue;
      final contentDiv = doc.createElement('div');
      final clone = def.cloneNode(true);
      // Strip the leading backlink marker (<sup><a href="#…-marker">K</a></sup>).
      final marker = clone.firstElementChild;
      if (marker != null &&
          marker.tagName.toLowerCase() == 'sup' &&
          selectOne(marker, 'a[href*="#"]') != null) {
        marker.remove();
        trimLeadingWhitespace(clone);
      }
      contentDiv.appendChild(clone);
      addFootnote(state, id, contentDiv);
      pendingRemovals.add(def);
    }
  }

  // Generic fallback: detect footnotes by numeric anchor text referencing an in-container id.
  void tryGenericIdDetection(Element element, CollectState state) {
    final candidateRefs = <String, List<Element>>{};
    for (final a in element.querySelectorAll('a[href*="#"]')) {
      final fragment = getHrefFragment(a);
      if (fragment.isEmpty) continue;
      final text = a.text.trim();
      if (!FOOTNOTE_MARKER_RE.hasMatch(text)) continue;
      candidateRefs.putIfAbsent(fragment, () => []).add(a);
    }

    if (candidateRefs.length < 2) return;

    final fragmentSet = candidateRefs.keys.toSet();
    final containers =
        selectAll(element, 'div, section, aside, footer, ol, ul');
    Element? bestContainer;
    var bestMatchCount = 0;

    for (final container in containers) {
      if (container == element) continue;
      final matchCount =
          findMatchingFootnoteElements(container, fragmentSet).length;
      if (matchCount >= 2 && matchCount >= bestMatchCount) {
        bestMatchCount = matchCount;
        bestContainer = container;
      }
    }

    if (bestContainer == null) return;

    // Validate: require >=75% of external candidate refs (anchors outside the container,
    // i.e. not back-links) to point to footnote elements in this container.
    // This prevents equation/theorem cross-references in the body from being
    // mis-classified as footnotes when only a subset link to any one container.
    final orderedElements =
        findMatchingFootnoteElements(bestContainer, fragmentSet);
    final footnoteFragments = orderedElements.map((item) => item.id).toSet();
    var externalTotal = 0;
    var externalMatch = 0;
    candidateRefs.forEach((frag, anchors) {
      if (anchors.any((a) => _contains(bestContainer!, a))) return; // back-link
      externalTotal++;
      if (footnoteFragments.contains(frag)) externalMatch++;
    });
    final validationThreshold =
        (externalTotal * 0.75).ceil() > 2 ? (externalTotal * 0.75).ceil() : 2;
    if (externalMatch < validationThreshold) bestContainer = null;

    for (final item in orderedElements) {
      final id = item.id;
      final el = item.el;
      if (state.processedIds.contains(id)) continue;

      final contentDiv = doc.createElement('div');
      final clone = el.cloneNode(true);

      // Remove empty or numeric ID anchors.
      // Compare IDs directly to handle quotes and backslashes.
      final idAnchor = selectAll(clone, 'a[id]')
          .where((a) => a.getAttribute('id') == id)
          .firstOrNull;
      if (idAnchor != null &&
          (idAnchor.text.trim().isEmpty ||
              RegExp(r'^\d+[.)]*\s*$').hasMatch(idAnchor.text.trim()))) {
        idAnchor.remove();
      }

      // Remove named anchor footnote marker (e.g. Gutenberg)
      final namedAnchor = selectOne(clone, 'a[name]');
      if (namedAnchor != null &&
          (namedAnchor.getAttribute('name')?.toLowerCase() == id)) {
        namedAnchor.remove();
      }

      final firstText = clone.nodes.isNotEmpty ? clone.nodes.first : null;
      if (firstText is Text) {
        firstText.text = firstText.text
            .replaceFirst(RegExp(r'^\d+\.\s*'), '')
            .replaceFirst(RegExp(r'^\s+'), '');
      }

      if (matchesSafe(clone, 'li')) {
        transferContent(clone, contentDiv);
      } else {
        contentDiv.appendChild(clone);
      }

      var sibling = el.nextElementSibling;
      while (sibling != null && sibling.id.isEmpty) {
        final sibAnchorId = getChildAnchorId(sibling);
        if (sibAnchorId.isNotEmpty && fragmentSet.contains(sibAnchorId)) break;
        contentDiv.appendChild(sibling.cloneNode(true));
        sibling = sibling.nextElementSibling;
      }

      addFootnote(state, id, contentDiv);
    }

    if (bestContainer != null) pendingRemovals.add(bestContainer);
  }

  // Microsoft Word HTML export: body refs use href="#_ftn[N]",
  // footnote list items contain back-links href="..#_ftnref[N]" (no IDs on elements).
  void tryWordExport(Element element, CollectState state) {
    final wordBackrefs = selectAll(element, 'a[href*="#_ftnref"]');
    if (wordBackrefs.length < 2) return;

    final pairs = <NumEl>[];
    for (final anchor in wordBackrefs) {
      final match =
          RegExp(r'^_ftnref(\d+)$').firstMatch(getHrefFragment(anchor));
      if (match != null) pairs.add(NumEl(int.parse(match[1]!), anchor));
    }
    pairs.sort((a, b) => a.num - b.num);

    for (final pair in pairs) {
      final num = pair.num;
      final anchor = pair.el;
      final originalId = '_ftn$num';
      if (state.processedIds.contains(originalId)) continue;

      Element? container = anchor.parentElement;
      while (container != null && container != element) {
        final tag = container.tagName.toLowerCase();
        if (tag == 'p' || tag == 'div' || tag == 'li') break;
        container = container.parentElement;
      }
      if (container == null || container == element) continue;

      final clone = container.cloneNode(true);
      final backrefAnchor = selectOne(clone, 'a[href*="_ftnref"]');
      if (backrefAnchor != null) {
        final wrapSup = closestElementOf(backrefAnchor, 'sup');
        if (wrapSup != null) {
          wrapSup.remove();
        } else {
          backrefAnchor.remove();
        }
      }

      final contentDiv = doc.createElement('div');
      contentDiv.appendChild(clone);

      addFootnote(state, originalId, contentDiv, num);
      pendingRemovals.add(container);
    }
  }

  // Google Docs/Sites: p[id^="ftnt"] with back-link a[href*="#ftnt_ref"]
  void tryGoogleDocs(Element element, CollectState state) {
    final gdocPairs = <NumEl>[];
    for (final p in selectAll(element, 'p[id^="ftnt"]')) {
      final match = RegExp(r'^ftnt(\d+)$').firstMatch(p.id);
      if (match != null) gdocPairs.add(NumEl(int.parse(match[1]!), p));
    }

    if (gdocPairs.length < 2) return;

    gdocPairs.sort((a, b) => a.num - b.num);
    for (final pair in gdocPairs) {
      final num = pair.num;
      final el = pair.el;
      final originalId = 'ftnt$num';
      if (state.processedIds.contains(originalId)) continue;

      final clone = el.cloneNode(true);
      selectOne(clone, 'a[href*="#ftnt_ref"]')?.remove();

      final contentDiv = doc.createElement('div');
      contentDiv.appendChild(clone);

      addFootnote(state, originalId, contentDiv, num);

      // Remove the paragraph and its wrapper div
      pendingRemovals.add(el);
      final parent = el.parentElement;
      if (parent != null &&
          parent != element &&
          parent.tagName.toLowerCase() == 'div' &&
          parent.children.length == 1) {
        pendingRemovals.add(parent);
      }
    }

    // Remove "Footnotes" heading preceding the first footnote
    final firstEl = gdocPairs[0].el;
    final firstParent = firstEl.parentElement;
    final scanFrom = (firstParent != null &&
            firstParent != element &&
            firstParent.tagName.toLowerCase() == 'div')
        ? firstParent
        : firstEl;
    final prev = scanFrom.previousElementSibling;
    if (prev != null &&
        RegExp(r'^h[1-6]$').hasMatch(prev.tagName.toLowerCase()) &&
        FOOTNOTE_SECTION_RE.hasMatch(prev.text.trim())) {
      pendingRemovals.add(prev);
    }
  }

  // Loose footnotes: trailing numbered paragraphs cross-referenced with inline <sup>N</sup> refs,
  // or a direct-child container whose child <p>s are all numbered paragraphs.
  void tryLooseFootnotes(Element element, CollectState state) {
    final numbered = findLooseFootnoteParagraphs(element);
    if (numbered == null) return;

    final paragraphs = numbered.paragraphs;
    final toRemove = numbered.toRemove;
    final toRemoveSet = toRemove.toSet();
    for (var i = 0; i < paragraphs.length; i++) {
      final num = paragraphs[i].num;
      final defPara = paragraphs[i].el;
      final nextDef = i + 1 < paragraphs.length ? paragraphs[i + 1].el : null;

      final contentDiv = stripMarkerAndWrap(defPara);
      var sibling = defPara.nextElementSibling;
      while (sibling != null &&
          sibling != nextDef &&
          toRemoveSet.contains(sibling)) {
        contentDiv.appendChild(sibling.cloneNode(true));
        sibling = sibling.nextElementSibling;
      }

      addFootnote(state, '$num', contentDiv);
    }

    pendingRemovals.addAll(toRemove);
  }

  // Class-based footnote paragraphs: <p class="footnote"><sup>N</sup>content...</p>.
  // The "footnote" class is a strong enough signal that we don't require cross-validation
  // or a minimum count, so even a single footnote is detected.
  void tryClassFootnote(Element element, CollectState state) {
    final footnoteParagraphs = <NumEl>[];
    for (final p in selectAll(element, 'p.footnote')) {
      final num = parseFootnoteNum(p);
      if (num != null) footnoteParagraphs.add(NumEl(num, p));
    }

    for (final pair in footnoteParagraphs) {
      addFootnote(state, '${pair.num}', stripMarkerAndWrap(pair.el));
    }
    pendingRemovals.addAll(footnoteParagraphs.map((p) => p.el));
  }

  // Labeled footnote sections: a container whose class/id contains "footnote" and
  // whose first heading matches FOOTNOTE_SECTION_RE (e.g. "Footnotes"). The heading
  // is a strong enough signal that even a single footnote is detected. Handles CSS
  // module hashes like "PostDetail__UQuRMa__footnotes".
  void tryLabeledSection(Element element, CollectState state) {
    final containers = selectAll(element, 'div, section, aside');
    for (final container in containers) {
      final className = getClassName(container);
      final id = container.id;
      if (!RegExp('footnote', caseSensitive: false).hasMatch(className) &&
          !RegExp('footnote', caseSensitive: false).hasMatch(id)) {
        continue;
      }

      final heading = selectOne(container, 'h1, h2, h3, h4, h5, h6');
      if (heading == null ||
          !FOOTNOTE_SECTION_RE.hasMatch(heading.text.trim())) {
        continue;
      }

      // Definitions are either numbered paragraphs or an ordered list.
      if (!collectSectionParagraphs(container, state) &&
          !collectSectionList(container, state)) {
        continue;
      }

      pendingRemovals.add(container);
      break;
    }
  }

  // Several definitions packed into one block and separated by <br>, each segment
  // opening with a named anchor:
  //   <p><a name="one"><sup>1</sup></a> text… ↩<br><br><a name="two">…</p>
  // Anchor names must be targeted by inline numeric links, so ordinary <br>-separated
  // prose is not mistaken for footnotes.
  void tryBrSeparatedFootnotes(Element element, CollectState state) {
    final linkedFragments = <String>{};
    for (final a in element.querySelectorAll('a[href^="#"]')) {
      if (FOOTNOTE_MARKER_RE.hasMatch(a.text.trim())) {
        final fragment = getHrefFragment(a);
        if (fragment.isNotEmpty) linkedFragments.add(fragment);
      }
    }
    if (linkedFragments.length < 2) return;

    for (final block in selectAll(element, 'p, div')) {
      if (selectOne(block, 'br') == null) continue;

      final defs = <({String id, List<Node> nodes})>[];
      for (final nodes in splitOnBreaks(block)) {
        final anchor = leadingAnchor(nodes);
        if (anchor == null) continue;
        final id = (anchor.getAttribute('name') ?? anchor.id).toLowerCase();
        if (id.isEmpty || !linkedFragments.contains(id)) continue;
        defs.add((id: id, nodes: nodes.where((n) => n != anchor).toList()));
      }

      if (defs.length < 2) continue;

      for (final def in defs) {
        final contentDiv = doc.createElement('div');
        for (final node in def.nodes) {
          contentDiv.appendChild(node.clone(true));
        }
        removeBackrefs(contentDiv);
        trimLeadingWhitespace(contentDiv);
        addFootnote(state, def.id, contentDiv);
      }

      pendingRemovals.add(block);
      // Drop the divider that set the block off from the article body
      final prev = block.previousElementSibling;
      if (prev != null && prev.tagName.toLowerCase() == 'hr') {
        pendingRemovals.add(prev);
      }
      return;
    }
  }

  // Child nodes grouped into runs delimited by <br>. Consecutive breaks yield no
  // empty runs, so <br><br> reads as a single separator.
  List<List<Node>> splitOnBreaks(Element block) {
    final segments = <List<Node>>[];
    var current = <Node>[];
    for (final node in block.nodes.toList()) {
      if (node is Element && node.tagName.toLowerCase() == 'br') {
        if (current.isNotEmpty) segments.add(current);
        current = [];
      } else {
        current.add(node);
      }
    }
    if (current.isNotEmpty) segments.add(current);
    return segments;
  }

  // The anchor a segment opens with, ignoring leading whitespace. Returns null if
  // the segment starts with text or any other element.
  Element? leadingAnchor(List<Node> nodes) {
    for (final node in nodes) {
      if (node is Text) {
        if (node.text.trim().isNotEmpty) return null;
        continue;
      }
      if (node is! Element) continue;
      if (node.tagName.toLowerCase() != 'a') return null;
      return node.hasAttribute('name') || node.id.isNotEmpty ? node : null;
    }
    return null;
  }

  // Section definitions as numbered paragraphs: <p><sup>N</sup> content…</p>,
  // with any following unnumbered siblings folded into the same footnote.
  bool collectSectionParagraphs(Element container, CollectState state) {
    final paragraphs = <NumEl>[];
    for (final p in selectAll(container, 'p')) {
      final num = parseFootnoteNum(p);
      if (num != null) paragraphs.add(NumEl(num, p));
    }

    if (paragraphs.isEmpty) return false;

    final numberedSet = paragraphs.map((p) => p.el).toSet();
    for (final pair in paragraphs) {
      final defPara = pair.el;
      final contentDiv = stripMarkerAndWrap(defPara);

      // Collect subsequent siblings until the next numbered paragraph
      var sibling = defPara.nextElementSibling;
      while (sibling != null && !numberedSet.contains(sibling)) {
        if (sibling.text.trim().isNotEmpty) {
          contentDiv.appendChild(sibling.cloneNode(true));
        }
        pendingRemovals.add(sibling);
        sibling = sibling.nextElementSibling;
      }

      addFootnote(state, '${pair.num}', contentDiv);
      pendingRemovals.add(defPara);
    }

    return true;
  }

  // Section definitions as an ordered list, e.g. <h4>Footnotes</h4><ol><li id="footnote-1">…</li></ol>.
  // Items are numbered by position; the item id is kept so href-based inline refs still match.
  bool collectSectionList(Element container, CollectState state) {
    final list = selectOne(container, 'ol');
    if (list == null) return false;

    final items =
        list.children.where((el) => el.tagName.toLowerCase() == 'li').toList();
    if (items.isEmpty) return false;

    for (var index = 0; index < items.length; index++) {
      final li = items[index];
      addFootnote(
          state,
          li.id.toLowerCase().isNotEmpty ? li.id.toLowerCase() : '${index + 1}',
          li.cloneNode(true));
    }

    return true;
  }

  void trimLeadingWhitespace(Node parent) {
    final first = parent.firstChild;
    if (first is Text) {
      first.text = first.text.replaceFirst(RegExp(r'^\s+'), '');
    }
  }

  bool isBoldWrappedSup(Element el) {
    final tag = el.tagName.toLowerCase();
    return (tag == 'b' || tag == 'strong') &&
        el.firstChild == el.firstElementChild &&
        el.firstElementChild?.tagName.toLowerCase() == 'sup';
  }

  Element stripMarkerAndWrap(Element el) {
    final contentDiv = doc.createElement('div');
    final clone = el.cloneNode(true);
    final marker = clone.firstElementChild;
    if (marker != null) {
      if (isBoldWrappedSup(marker)) {
        marker.firstElementChild!.remove();
        trimLeadingWhitespace(marker);
      } else {
        marker.remove();
        trimLeadingWhitespace(clone);
      }
    }
    contentDiv.appendChild(clone);
    return contentDiv;
  }

  int? parseFootnoteNum(Element el) {
    // Marker must be the very first child (no preceding text node)
    final firstChild = el.firstChild;
    if (firstChild == null) return null;
    var first = el.firstElementChild;
    if (first == null || first != firstChild) return null;
    var tag = first.tagName.toLowerCase();
    if (isBoldWrappedSup(first)) {
      first = first.firstElementChild!;
      tag = 'sup';
    }
    if (tag != 'sup' && tag != 'strong') return null;
    final numText = first.text.trim();
    final num = int.tryParse(numText);
    return num != null && num >= 1 && '$num' == numText ? num : null;
  }

  bool crossValidate(Element element, List<NumEl> paragraphs) {
    final numberedNums = paragraphs.map((p) => p.num).toSet();
    final matchedNums = <int>{};
    for (final sup in element.querySelectorAll('sup')) {
      if (paragraphs.any((fn) => _contains(fn.el, sup))) continue;
      if (selectOne(sup, 'a') != null) {
        continue; // already standardized or linked
      }
      final text = sup.text.trim();
      final n = int.tryParse(text);
      if (n != null && n >= 1 && '$n' == text && numberedNums.contains(n)) {
        matchedNums.add(n);
      }
    }
    return matchedNums.length >= 2;
  }

  ({List<NumEl> paragraphs, List<Element> toRemove})?
      findLooseFootnoteParagraphs(Element element) {
    // Use parent of last <p> as scan container for nested layouts (e.g. Next.js)
    final allPs = selectAll(element, 'p');
    final container =
        allPs.isNotEmpty ? (allPs.last.parentElement ?? element) : element;
    final children = container.children.toList();

    // Strategy 1: forward-scan after the last <hr>
    for (var i = children.length - 1; i >= 0; i--) {
      if (children[i].tagName.toLowerCase() != 'hr') continue;

      final paragraphs = <NumEl>[];
      for (var j = i + 1; j < children.length; j++) {
        final num = parseFootnoteNum(children[j]);
        if (num != null) paragraphs.add(NumEl(num, children[j]));
      }

      if (paragraphs.length >= 2 && crossValidate(element, paragraphs)) {
        return (
          paragraphs: paragraphs,
          toRemove: children.sublist(i),
        );
      }
      break; // only check the last <hr>
    }

    // Strategy 2: backward-scan for trailing numbered paragraphs
    final trailingNumbered = <NumEl>[];
    var firstFootnoteIdx = -1;
    for (var i = children.length - 1; i >= 0; i--) {
      final child = children[i];
      final tag = child.tagName.toLowerCase();

      if (tag == 'p') {
        final num = parseFootnoteNum(child);
        if (num != null) {
          trailingNumbered.insert(0, NumEl(num, child));
          firstFootnoteIdx = i;
          continue;
        }
        break; // non-numbered paragraph — stop
      }

      if (tag == 'ul' || tag == 'ol' || tag == 'blockquote') continue;
      break; // any other element (heading, div, ...) — stop
    }

    if (trailingNumbered.length >= 2 &&
        crossValidate(element, trailingNumbered)) {
      final toRemove = children.sublist(firstFootnoteIdx);

      final prev = trailingNumbered[0].el.previousElementSibling;
      if (prev != null) {
        final prevTag = prev.tagName.toLowerCase();
        if (RegExp(r'^h[1-6]$').hasMatch(prevTag) &&
            FOOTNOTE_SECTION_RE.hasMatch(prev.text.trim())) {
          toRemove.insert(0, prev);
        }
      }

      return (paragraphs: trailingNumbered, toRemove: toRemove);
    }

    // Strategy 3: catches footnotes followed by non-footnote trailing content,
    // or footnotes in a different container than the last <p>
    final halfParaIdx = (allPs.length / 2).floor();
    final scattered = <NumEl>[];
    for (var i = halfParaIdx; i < allPs.length; i++) {
      final num = parseFootnoteNum(allPs[i]);
      if (num != null) scattered.add(NumEl(num, allPs[i]));
    }

    if (scattered.length >= 2 && crossValidate(element, scattered)) {
      return (
        paragraphs: scattered,
        toRemove: scattered.map((p) => p.el).toList(),
      );
    }

    return null;
  }

  bool isBackrefLink(Element el) {
    if (el.tagName.toLowerCase() != 'a') return false;
    final text = el.text.trim().replaceAll(RegExp('[\uFE0E\uFE0F]'), '');
    if (BACKREF_SYMBOLS_RE.hasMatch(text) ||
        el.classes.contains('footnote-backref')) {
      return true;
    }
    // MediaWiki multi-ref backrefs: <a href="#cite_ref-...">3.0</a>
    final href = el.getAttribute('href') ?? '';
    return CITE_REF_RE.hasMatch(href);
  }

  void removeBackrefs(Element el) {
    for (final a in selectAll(el, 'a').toList()) {
      if (isBackrefLink(a)) {
        // Remove the wrapping <sup> if it only contained this link
        final parent = a.parentElement;
        if (parent != null &&
            parent.tagName.toLowerCase() == 'sup' &&
            parent.children.length == 1) {
          parent.remove();
        } else {
          a.remove();
        }
      }
    }
    // Trim leading backref text nodes (e.g. bare "^" before numbered multi-ref links)
    while (el.firstChild is Text) {
      final first = el.firstChild as Text;
      final text = first.text;
      if (RegExp(r'^[\s\^,.;]*$').hasMatch(text) && text.contains('^')) {
        first.remove();
      } else {
        break;
      }
    }
    // Trim whitespace left where the backref was. Punctuation is kept — a lone "."
    // before the backref ends the footnote's last sentence, it isn't residue.
    while (el.nodes.isNotEmpty && el.nodes.last is Text) {
      final last = el.nodes.last as Text;
      if (RegExp(r'^\s*$').hasMatch(last.text)) {
        last.remove();
      } else {
        break;
      }
    }
  }

  String getChildAnchorId(Element el) {
    final anchor = selectOne(el, 'a[id], a[name]');
    if (anchor == null) return '';
    return (anchor.id.isNotEmpty
            ? anchor.id
            : (anchor.getAttribute('name') ?? ''))
        .toLowerCase();
  }

  // Extract the footnote id and content element from a generic <li>/<div role=listitem>.
  // Handles Science .citations, Arxiv bib.bib*, fn:*, fn*, Nature data-counter, MediaWiki cite_note.
  ({String id, Element? content}) extractListItemIdAndContent(Element li) {
    final citationsDiv = selectOne(li, '.citations');
    if (citationsDiv != null && citationsDiv.id.toLowerCase().startsWith('r')) {
      return (
        id: citationsDiv.id.toLowerCase(),
        content: selectOne(citationsDiv, '.citation-content'),
      );
    }

    final rawId = li.id.toLowerCase();
    // Order matters: `fn:` must precede `fn`, else `fn:3` would strip to `:3`.
    for (final prefix in ['bib.bib', 'fn:', 'fn']) {
      if (rawId.startsWith(prefix)) {
        return (id: rawId.substring(prefix.length), content: li);
      }
    }
    if (li.hasAttribute('data-counter')) {
      final id = (li.getAttribute('data-counter') ?? '')
          .replaceFirst(RegExp(r'\.$'), '')
          .toLowerCase();
      return (id: id, content: li);
    }
    final parts = rawId.split('/');
    final match = RegExp(r'cite_note-(.+)')
        .firstMatch(parts.isNotEmpty ? parts.last : '');
    return (id: match != null ? match[1]! : rawId, content: li);
  }

  List<({Element el, String id})> findMatchingFootnoteElements(
      Element container, Set<String> fragmentSet) {
    final results = <({Element el, String id})>[];
    final seen = <String>{};
    for (final el in selectAll(container, 'li, p, div')) {
      var id = '';
      if (el.id.isNotEmpty && fragmentSet.contains(el.id.toLowerCase())) {
        id = el.id.toLowerCase();
      } else if (el.id.isEmpty) {
        final anchorId = getChildAnchorId(el);
        if (anchorId.isNotEmpty && fragmentSet.contains(anchorId)) {
          id = anchorId;
        }
      }
      if (id.isNotEmpty && !seen.contains(id)) {
        results.add((el: el, id: id));
        seen.add(id);
      }
    }
    return results;
  }

  void replaceContainerPreservingText(Element container, Element footnoteRef) {
    var directText = '';
    var hasChildElements = false;
    for (final node in container.nodes.toList()) {
      if (node is Text) {
        directText += node.text;
      } else if (node is Element) {
        hasChildElements = true;
      }
    }
    directText = directText.trim();

    final parent = container.parentNode;
    if (parent == null) return;

    if (directText.isNotEmpty && hasChildElements) {
      parent.insertBefore(Text(directText), container);
      parent.insertBefore(footnoteRef, container);
      container.remove();
    } else {
      parent.insertBefore(footnoteRef, container);
      container.remove();
    }
  }

  Element findOuterFootnoteContainer(Element el) {
    var current = el;
    var parent = el.parentElement;

    while (parent != null) {
      final tag = parent.tagName.toLowerCase();
      if (tag != 'span' && tag != 'sup') break;

      // Don't walk into spans that contain substantial non-footnote content
      if (tag == 'span') {
        var hasNonFootnoteContent = false;
        for (final child in parent.nodes.toList()) {
          if (child == current) continue;
          if (child is Text && child.text.trim().isNotEmpty) {
            hasNonFootnoteContent = true;
            break;
          }
          if (child is Element && child.tagName.toLowerCase() != 'sup') {
            hasNonFootnoteContent = true;
            break;
          }
        }
        if (hasNonFootnoteContent) break;
      }
      current = parent;
      parent = parent.parentElement;
    }

    return current;
  }

  Element createFootnoteReference(String footnoteNumber, String refId) {
    final sup = doc.createElement('sup');
    createdRefs.add(sup);
    sup.id = refId;
    final link = doc.createElement('a');
    link.setAttribute('href', '#fn:$footnoteNumber');
    link.text = footnoteNumber;
    sup.appendChild(link);
    return sup;
  }

  // Tufte-style and inline sidenotes embedded in text
  FootnoteCollection collectInlineSidenotes(Element element) {
    final footnotes = FootnoteCollection();
    final containers = selectAll(element,
        'span.footnote-container, span.sidenote-container, span.inline-footnote');

    if (containers.isEmpty) {
      // Org Mode CSS sidenotes: label.footref + input.footref-toggle + span.sidenote
      final footrefs = selectAll(element, 'label.footref');
      if (footrefs.isNotEmpty) {
        var footnoteCount = 1;
        for (final label in footrefs) {
          // Find the sidenote that follows this label (possibly with input in between)
          var sibling = label.nextElementSibling;
          if (sibling != null &&
              sibling.tagName == 'INPUT' &&
              sibling.classes.contains('footref-toggle')) {
            sibling = sibling.nextElementSibling;
          }
          if (sibling == null ||
              sibling.tagName != 'SPAN' ||
              !sibling.classes.contains('sidenote')) {
            continue;
          }

          final content = sibling.cloneNode(true);
          // Remove the leading sup number from the sidenote content
          final leadingSup = selectOne(content, 'sup');
          if (leadingSup != null && content.firstChild == leadingSup) {
            leadingSup.remove();
          }

          footnotes[footnoteCount] = FootnoteData(
            content: content,
            originalId: '$footnoteCount',
            refs: ['fnref:$footnoteCount'],
          );

          // Replace label + input + sidenote with a footnote reference
          final ref =
              createFootnoteReference('$footnoteCount', 'fnref:$footnoteCount');
          final inputEl = label.nextElementSibling;
          if (inputEl != null &&
              inputEl.tagName == 'INPUT' &&
              inputEl.classes.contains('footref-toggle')) {
            inputEl.remove();
          }
          sibling.remove();
          if (label.parentNode != null) label.replaceWith(ref);

          footnoteCount++;
        }

        // Remove the footer that duplicates these sidenotes (Org Mode footdef list)
        for (final footer in selectAll(element, 'footer').toList()) {
          if (selectOne(footer, '.footdef') != null) {
            footer.remove();
          }
        }

        return footnotes;
      }

      // Remove standalone sidenotes that duplicate the formal footnote list
      for (final sidenote in selectAll(element, 'span.sidenote').toList()) {
        sidenote.remove();
      }
      return footnotes;
    }

    var footnoteCount = 1;
    for (final container in containers) {
      final content = selectOne(
          container, 'span.footnote, span.sidenote, span.footnoteContent');
      if (content == null) continue;

      footnotes[footnoteCount] = FootnoteData(
        content: content.cloneNode(true),
        originalId: '$footnoteCount',
        refs: ['fnref:$footnoteCount'],
      );

      final ref =
          createFootnoteReference('$footnoteCount', 'fnref:$footnoteCount');
      if (container.parentNode != null) container.replaceWith(ref);

      footnoteCount++;
    }

    return footnotes;
  }

  // Sidenotes rendered in a separate column/container
  FootnoteCollection collectSidenotesColumn(Element element) {
    final footnotes = FootnoteCollection();

    var columns = selectAll(element, '.sidenotes-column');

    // Sidenote columns are often siblings of an ancestor
    // (e.g. <div class="wrapper"><article>…</article><aside class="sidenotes-column">)
    if (columns.isEmpty) {
      var ancestor = element.parentElement;
      for (var i = 0; i < 3 && ancestor != null && columns.isEmpty; i++) {
        columns = selectAll(ancestor, ':scope > .sidenotes-column');
        ancestor = ancestor.parentElement;
      }
    }
    if (columns.isEmpty) return footnotes;

    var footnoteCount = 1;
    for (final column in columns) {
      final sidenotes = selectAll(column, '.sidenote[id]');
      for (final sidenote in sidenotes) {
        final id = sidenote.id;
        if (id.isEmpty) continue;

        final idSpan = selectOne(sidenote, '.sidenote__id');
        final num = idSpan?.text.replaceAll(RegExp(r'\D'), '');
        final footnoteNumber =
            num != null && num.isNotEmpty ? int.parse(num) : footnoteCount;

        final contentDiv = doc.createElement('div');
        for (final node in sidenote.nodes.toList()) {
          if (node is Element) {
            if (node.classes.contains('sidenote__id')) continue;
            if (node.classes.contains('sidenote__label')) continue;
            if (node.classes.contains('sn-backref')) continue;
          }
          contentDiv.appendChild(node.clone(true));
        }

        removeBackrefs(contentDiv);

        footnotes[footnoteNumber] = FootnoteData(
          content: contentDiv,
          originalId: id.toLowerCase(),
        );
        footnoteCount++;
      }

      column.remove();
    }

    return footnotes;
  }

  // Footnotes in asides with numbered ordered lists
  FootnoteCollection collectAsideFootnotes(Element element) {
    final footnotes = FootnoteCollection();

    final ols = selectAll(element, 'aside > ol[start]');
    if (ols.isEmpty) return footnotes;

    for (final ol in ols) {
      final aside = ol.parentElement;
      final footnoteNumber = int.tryParse(ol.getAttribute('start') ?? '');
      if (footnoteNumber == null || footnoteNumber < 1) continue;

      final items = selectAll(ol, 'li');
      if (items.isEmpty) continue;

      final contentDiv = doc.createElement('div');
      if (items.length == 1) {
        transferContent(items[0].cloneNode(true), contentDiv);
      } else {
        for (final li in items) {
          final p = doc.createElement('p');
          transferContent(li.cloneNode(true), p);
          contentDiv.appendChild(p);
        }
      }

      footnotes[footnoteNumber] = FootnoteData(
        content: contentDiv,
        originalId: '$footnoteNumber',
      );

      aside?.remove();
    }

    return footnotes;
  }

  // Hidden aside footnotes linked by data-definition attribute
  // Pattern: <span data-definition="id"><a href="#">*</a></span>
  //          <aside style="display:none" id="id">content</aside>
  FootnoteCollection collectHiddenAsideFootnotes(
      Element element, int firstNumber) {
    final footnotes = FootnoteCollection();

    final refs = selectAll(element, 'span[data-definition]');
    if (refs.isEmpty) return footnotes;

    final asideMap = <String, Element>{};
    for (final aside in selectAll(element, 'aside[id]')) {
      asideMap[aside.id] = aside;
    }

    var footnoteCount = firstNumber;

    for (final ref in refs) {
      final defId = ref.getAttribute('data-definition');
      if (defId == null || defId.isEmpty) continue;

      final aside = asideMap[defId];
      if (aside == null) continue;

      final contentDiv = doc.createElement('div');
      transferContent(aside, contentDiv);
      aside.remove();

      final footnoteNumber = '$footnoteCount';
      final refId = 'fnref:$footnoteNumber';
      footnotes[footnoteCount] = FootnoteData(
        content: contentDiv,
        originalId: defId.toLowerCase(),
        refs: [refId],
      );

      if (ref.parentNode != null) {
        ref.replaceWith(createFootnoteReference(footnoteNumber, refId));
      }
      footnoteCount++;
    }

    return footnotes;
  }

  // LaTeXML (arXiv) keeps each footnote body in a hidden span.ltx_note_outer
  // next to its marker. Replace each note with a reference to its body.
  void collectLatexmlFootnotes(Element element, FootnoteCollection footnotes) {
    var footnoteCount = nextFootnoteNumber([footnotes]);
    // LaTeXML gives each repeated \footnotemark its own id, so match repeats by mark and text
    final seen = <String, int>{};
    for (final note in selectAll(element, 'span.ltx_note.ltx_role_footnote')) {
      final content = selectOne(note, '.ltx_note_content')?.cloneNode(true);
      if (content == null) continue;
      for (final label
          in selectAll(content, '.ltx_note_mark, .ltx_tag_note').toList()) {
        label.remove();
      }
      trimLeadingWhitespace(content);

      final mark = selectOne(note, '.ltx_note_mark')?.text.trim() ?? '';
      final key = '$mark\n${content.text.trim()}';
      final existing = seen[key];
      if (existing != null) {
        final refId = makeRefId('$existing', footnotes[existing]!.refs.length);
        footnotes[existing]!.refs.add(refId);
        if (note.parentNode != null) {
          note.replaceWith(createFootnoteReference('$existing', refId));
        }
        continue;
      }
      seen[key] = footnoteCount;

      footnotes[footnoteCount] = FootnoteData(
        content: content,
        originalId: note.id,
        refs: ['fnref:$footnoteCount'],
      );

      if (note.parentNode != null) {
        note.replaceWith(
            createFootnoteReference('$footnoteCount', 'fnref:$footnoteCount'));
      }
      footnoteCount++;
    }
  }

  void standardizeFootnotes(Element element) {
    final sidenotes = collectInlineSidenotes(element);
    final footnotes =
        collectHiddenAsideFootnotes(element, nextFootnoteNumber([sidenotes]));
    mergeFootnotes(footnotes, collectFootnotes(element), sidenotes);
    mergeFootnotes(footnotes, collectSidenotesColumn(element), sidenotes);
    mergeFootnotes(footnotes, collectAsideFootnotes(element), sidenotes);

    final footnoteInlineReferences =
        selectAll(element, FOOTNOTE_INLINE_REFERENCES);
    final supGroups =
        <Element, List<({String footnoteNumber, String refId})>>{};

    final footnotesByOriginalId = <String, (int, FootnoteData)>{};
    for (final entry in footnotes.entries) {
      footnotesByOriginalId[entry.value.originalId.toLowerCase()] =
          (entry.key, entry.value);
    }

    for (final el in footnoteInlineReferences) {
      if (el.parentNode == null) continue;
      final closestSup = closestElementOf(el, 'sup');
      if (closestSup != null && createdRefs.contains(closestSup)) continue;

      if (el.text.trim().isEmpty) continue;

      // Arxiv — multi-citation groups (e.g. [35, 2, 5]) are handled specially because
      // one element can expand into several refs.
      if (matchesSafe(el, 'cite.ltx_cite')) {
        final refs = <Element>[];
        for (final link in el.querySelectorAll('a')) {
          final href = link.getAttribute('href');
          if (href == null) continue;
          final parts = href.split('/');
          final match = RegExp(r'bib\.bib(\d+)')
              .firstMatch(parts.isNotEmpty ? parts.last : '');
          if (match == null) continue;
          final entry = footnotesByOriginalId[match[1]!.toLowerCase()];
          if (entry == null) continue;
          final fnNum = entry.$1;
          final fnData = entry.$2;
          final refId = makeRefId('$fnNum', fnData.refs.length);
          fnData.refs.add(refId);
          refs.add(createFootnoteReference('$fnNum', refId));
        }
        if (refs.isNotEmpty) {
          final container = findOuterFootnoteContainer(el);
          final nodes = <Node>[];
          for (var i = 0; i < refs.length; i++) {
            if (i > 0) nodes.add(Text(' '));
            nodes.add(refs[i]);
          }
          _replaceWithNodes(container, nodes);
        }
        continue;
      }

      var footnoteId = '';
      for (final extractor in INLINE_REF_EXTRACTORS) {
        if (matchesSafe(el, extractor.selector)) {
          footnoteId = extractor.extract(el);
          break;
        }
      }
      if (footnoteId.isEmpty) {
        // Fallback: use the href fragment when no selector matched.
        final href = el.getAttribute('href');
        if (href != null) {
          footnoteId = href.replaceFirst(RegExp(r'^[#]'), '').toLowerCase();
        }
      }

      if (footnoteId.isNotEmpty) {
        final footnoteEntry = footnotesByOriginalId[footnoteId.toLowerCase()];

        if (footnoteEntry != null) {
          final footnoteNumber = footnoteEntry.$1;
          final footnoteData = footnoteEntry.$2;
          final container = findOuterFootnoteContainer(el);
          final isSup = container.tagName.toLowerCase() == 'sup';

          // Dedupe: when an outer sup and its inner anchor both match the same footnote,
          // keep only the first reference.
          if (isSup &&
              (supGroups[container]
                      ?.any((r) => r.footnoteNumber == '$footnoteNumber') ??
                  false)) {
            continue;
          }

          final refId = makeRefId('$footnoteNumber', footnoteData.refs.length);
          footnoteData.refs.add(refId);

          if (isSup) {
            supGroups
                .putIfAbsent(container, () => [])
                .add((footnoteNumber: '$footnoteNumber', refId: refId));
          } else {
            replaceContainerPreservingText(
                container, createFootnoteReference('$footnoteNumber', refId));
          }
        }
      }
    }

    // Fallback: match remaining unmatched footnotes
    final unmatchedFootnotes =
        footnotes.entries.where((e) => e.value.refs.isEmpty).toList();

    if (unmatchedFootnotes.isNotEmpty) {
      final footnoteIdMap = <String, (int, FootnoteData)>{};
      final footnoteNumMap = <String, (int, FootnoteData)>{};
      for (final entry in unmatchedFootnotes) {
        footnoteIdMap[entry.value.originalId] = (entry.key, entry.value);
        footnoteNumMap['${entry.key}'] = (entry.key, entry.value);
      }

      bool isInsideFootnotes(Element el) =>
          closestElementOf(el, '[id^="fnref:"]') != null ||
          closestElementOf(el, '#footnotes') != null ||
          pendingRemovals.any((g) => _contains(g, el));

      void assignRef(Element el, (int, FootnoteData) entry) {
        final footnoteNumber = entry.$1;
        final footnoteData = entry.$2;
        final refId = makeRefId('$footnoteNumber', footnoteData.refs.length);
        footnoteData.refs.add(refId);
        final container = findOuterFootnoteContainer(el);
        replaceContainerPreservingText(
            container, createFootnoteReference('$footnoteNumber', refId));
      }

      // Pass 1: Match by fragment link
      for (final link in element.querySelectorAll('a[href*="#"]')) {
        if (link.parentNode == null || isInsideFootnotes(link)) continue;
        final fragment = getHrefFragment(link);
        if (fragment.isEmpty) continue;
        final entry = footnoteIdMap[fragment];
        if (entry == null) continue;
        final text = link.text.trim();
        if (!FOOTNOTE_MARKER_RE.hasMatch(text)) continue;
        assignRef(link, entry);
      }

      // Pass 2: Match sup/span elements with numeric text
      final hasUnmatched = footnotes.values.any((d) => d.refs.isEmpty);
      if (hasUnmatched) {
        for (final el in selectAll(element, 'sup, span.footnote-ref')) {
          if (el.parentNode == null ||
              el.id.startsWith('fnref:') ||
              closestElementOf(el, '#footnotes') != null) {
            continue;
          }
          final match = FOOTNOTE_MARKER_RE.firstMatch(el.text.trim());
          if (match == null) continue;
          final entry = footnoteNumMap[match[1]] ?? footnoteIdMap[match[1]];
          if (entry == null || entry.$2.refs.isNotEmpty) continue;
          assignRef(el, entry);
        }
      }
    }

    supGroups.forEach((container, refs) {
      final nodes = <Node>[];
      for (final entry in refs) {
        nodes.add(createFootnoteReference(entry.footnoteNumber, entry.refId));
      }
      _replaceWithNodes(container, nodes);
    });

    final newList = doc.createElement('div');
    newList.id = 'footnotes';
    final orderedList = doc.createElement('ol');
    final allFootnotes = FootnoteCollection()..addAll(sidenotes);
    allFootnotes.addAll(footnotes);
    collectLatexmlFootnotes(element, allFootnotes);

    for (final entry in allFootnotes.entries) {
      orderedList.appendChild(
          createFootnoteItem(entry.key, entry.value.content, entry.value.refs));
    }

    for (final list in selectAll(element, FOOTNOTE_LIST_SELECTORS).toList()) {
      list.remove();
    }
    for (final el in pendingRemovals) {
      if (el.parentNode != null) el.remove();
    }

    removeOrphanedDividers(element);

    if (orderedList.children.isNotEmpty) {
      newList.appendChild(orderedList);
      element.appendChild(newList);
    }
  }
}

void standardizeFootnotes(Element element) {
  // A detached element has no `ownerDocument` in package:html; creating nodes
  // does not require an attached document, so fall back to a fresh one.
  final doc = _ownerDocument(element) ?? Document();

  final handler = FootnoteHandler(doc);
  handler.standardizeFootnotes(element);
}
