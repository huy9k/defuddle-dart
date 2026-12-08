// ignore_for_file: constant_identifier_names, non_constant_identifier_names
/// Content-pattern removals. Faithful port of `src/removals/content-patterns.ts`.
library;

import 'package:html/dom.dart';

import '../constants.dart';
import '../content_boundary.dart';
import '../types.dart';
import '../utils.dart';
import '../utils/dom.dart';

final RegExp CONTENT_DATE_PATTERN = RegExp(
    r'(?:(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\s+\d{1,2}|\d{1,2}(?:st|nd|rd|th)?\s+(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*|\d{4}[-/]\d{1,2}[-/]\d{1,2})',
    caseSensitive: false);
final RegExp RELATIVE_TIME_PATTERN = RegExp(
    r'\b\d+\s+(?:second|minute|hour|day|week|month|year)s?\s+ago\b',
    caseSensitive: false);
final RegExp CONTENT_READ_TIME_PATTERN = RegExp(
    r'\d+\s*min(?:ute)?s?\s+read\b|(?:read(?:ing)?\s+time)\s*:?\s*\d+\s*min(?:ute)?s?\b',
    caseSensitive: false);
final RegExp BYLINE_UPPERCASE_PATTERN = RegExp(r'^\p{Lu}', unicode: true);
final RegExp STARTS_WITH_BY_PATTERN =
    RegExp(r'^(?:posted\s+)?by\s+\S', caseSensitive: false);
final RegExp METADATA_LABEL_PATTERN = RegExp(
    r'^(?:date|published|updated|posted|from|to|subject)\s*:',
    caseSensitive: false);
final List<RegExp> BOILERPLATE_PATTERNS = [
  RegExp(
      r'^This (?:article|story|piece) (?:appeared|was published|originally appeared) in\b',
      caseSensitive: false),
  RegExp(
      r'^A version of this (?:article|story) (?:appeared|was published) in\b',
      caseSensitive: false),
  RegExp(r'^Originally (?:published|appeared) (?:in|on|at)\b',
      caseSensitive: false),
  RegExp(r'^Any re-?use permitted\b', caseSensitive: false),
  RegExp(r'^©\s*(?:Copyright\s+)?\d{4}', caseSensitive: false),
  RegExp(r'^Comments$', caseSensitive: false),
  RegExp(r'^Leave a (?:comment|reply)$', caseSensitive: false),
  RegExp(r'^Loading\.{3}$'),
  RegExp(r'^Affiliate links\b.*\b(?:earn|commission)', caseSensitive: false),
  RegExp(r'\bRead our Comment Policy\b', caseSensitive: false),
  RegExp(r'^Thank you for (?:being part of|joining) our community\b',
      caseSensitive: false),
];
final RegExp NEWSLETTER_PATTERN = RegExp(
    r"\bsubscribe\b[\s\S]{0,40}\bnewsletter\b|\bnewsletter\b[\s\S]{0,40}\bsubscribe\b|\bsign[- ]up\b[\s\S]{0,80}\b(?:newsletter|email alert)|\b(?:don[\u2019']?t (?:want to )?miss|never miss)\b[\s\S]{0,80}\b(?:latest|best|exclusive|reports?|updates?|source)",
    caseSensitive: false);
final RegExp SOCIAL_COUNTER_PATTERN = RegExp(
    r'^\d+\s+(?:Likes?|Comments?|Shares?|Retweets?|Reposts?|Restacks?)$',
    caseSensitive: false);
final RegExp TIMEZONE_WIDGET_PATTERN =
    RegExp(r'^current time in$', caseSensitive: false);
final RegExp PINNED_LABEL_PATTERN = RegExp(r'^pinned$', caseSensitive: false);
final RegExp AUTHOR_CONTACT_LABEL_PATTERN = RegExp(
    r'^(?:written by|(?:author|contact|reporter|correspondent)s?)$',
    caseSensitive: false);
final RegExp SHARE_AUTHOR_LABEL =
    RegExp(r'^(?:share|follow|authors?|written\s+by)$', caseSensitive: false);
// CONTENT_ELEMENT_SELECTOR minus img/picture — author avatars are common in metadata widgets
final String CONTENT_ELEMENT_NO_IMG_SELECTOR =
    CONTENT_ELEMENT_SELECTOR.replaceFirst('img, picture, ', '');
final RegExp EMAIL_PATTERN = RegExp(r'[\w.-]+@[\w.-]+\.\w+');
final RegExp PHONE_PATTERN = RegExp(r'\(?\d{3}\)?[\s.‑–-]?\d{3}[\s.‑–-]?\d{4}');
final RegExp HEADING_TAG_PATTERN = RegExp(r'^H[1-6]$');
const String HEADING_SELECTOR = 'h1, h2, h3, h4, h5, h6';

bool _isOrContainsHeading(Element el) =>
    HEADING_TAG_PATTERN.hasMatch(el.tagName) ||
    el.querySelector(HEADING_SELECTOR) != null;

bool _isNewsletterElement(Element el, int maxWords) {
  final text = el.text.trim();
  final words = countWords(text);
  if (words < 2 || words > maxWords) return false;
  if (el.querySelector(CONTENT_ELEMENT_SELECTOR) != null) return false;
  final normalizedText = text
      .replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}')
      .replaceAll(RegExp('[\u2018\u2019]'), "'");
  return NEWSLETTER_PATTERN.hasMatch(normalizedText);
}

final RegExp RELATED_HEADING_PATTERN = RegExp(
    r'^(?:related (?:posts?|articles?|content|stories|reads?|reading)|you (?:might|may|could) (?:also )?(?:like|enjoy|be interested in)|read (?:next|more|also)|further reading|see also|more (?:from .*|from|articles?|posts?|like this)|more to (?:read|explore)|explore more|about (?:the )?author|latest (?:news|events?|posts?|articles?|stories)(?:\s*[&+]\s*(?:news|events?|posts?|articles?|stories))?)$',
    caseSensitive: false);
// CTA headings that are never real content — safe to remove even as direct children
final RegExp CTA_HEADING_PATTERN = RegExp(
    r'^(?:subscribe|sign up|follow us|share this|stay (?:updated|connected)|join (?:us|our)|search (?:the |our )?(?:site|blog|archives?|newsroom|website|catalog|store|shop|database))$',
    caseSensitive: false);
final RegExp RELATED_INTRO_PATTERN =
    RegExp(r'^for more (?:on|about)\b', caseSensitive: false);

// Shared date/number patterns for stripping metadata text.
final List<RegExp> METADATA_STRIP_BASE = [
  RegExp(
      r'\b(?:Jan(?:uary)?|Feb(?:ruary)?|Mar(?:ch)?|Apr(?:il)?|May|Jun(?:e)?|Jul(?:y)?|Aug(?:ust)?|Sep(?:t(?:ember)?)?|Oct(?:ober)?|Nov(?:ember)?|Dec(?:ember)?)\b',
      caseSensitive: false),
  RegExp(
      r'\b(?:Mon(?:day)?|Tue(?:s(?:day)?)?|Wed(?:nesday)?|Thu(?:rs(?:day)?)?|Fri(?:day)?|Sat(?:urday)?|Sun(?:day)?)\b',
      caseSensitive: false),
  RegExp(r'\b\d+(?:st|nd|rd|th)?\b'),
  RegExp(r'\d{4}[-/]\d{1,2}[-/]\d{1,2}'),
];
// Read-time: strip everything including whitespace (expect empty residual)
final List<RegExp> READ_TIME_STRIP_PATTERNS = [
  ...METADATA_STRIP_BASE,
  RegExp(r'\bmin(?:ute)?s?\b', caseSensitive: false),
  RegExp(r'\bread(?:ing)?\b', caseSensitive: false),
  RegExp(r'\btime\b', caseSensitive: false),
  RegExp(r'\bestimated\b', caseSensitive: false),
  RegExp(r'[/|·•—–\-,:.\s]+'),
];
// Byline: preserve spaces so name words can be split
final List<RegExp> BYLINE_STRIP_PATTERNS = [
  ...METADATA_STRIP_BASE,
  RegExp(r'\bby\b', caseSensitive: false),
  RegExp(r'[/|·•—–\-,]+'),
];

/// JS-style `substring(start, end)` that clamps like the browser method.
String _substring(String s, int start, int end) {
  final e = end > s.length ? s.length : end;
  if (start >= e) return '';
  return s.substring(start, e);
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

// True when a following sibling of `el` contains a paragraph of article prose,
// meaning `el` is embedded mid-article rather than trailing it.
bool _hasFollowingProse(Element el, [int minWords = 25]) {
  var sibling = el.nextElementSibling;
  while (sibling != null) {
    if (sibling.tagName == 'P' && countWords(sibling.text) >= minWords) {
      return true;
    }
    for (final p in sibling.querySelectorAll('p')) {
      if (countWords(p.text) >= minWords) return true;
    }
    sibling = sibling.nextElementSibling;
  }
  return false;
}

// Words of article prose appearing before `el` in document order. Used when an
// element has no text of its own to locate within the content string.
int _precedingProseWords(Element el, Element mainContent) {
  var words = 0;
  Element? node = el;
  while (node != null && node != mainContent) {
    var sibling = node.previousElementSibling;
    while (sibling != null) {
      if (sibling.tagName == 'P') {
        words += countWords(sibling.text);
      } else {
        for (final p in sibling.querySelectorAll('p')) {
          words += countWords(p.text);
        }
      }
      sibling = sibling.previousElementSibling;
    }
    node = node.parentElement;
  }
  return words;
}

Element _walkUpToWrapper(Element el, String text, Element mainContent) {
  var target = el;
  while (target.parentElement != null && target.parentElement != mainContent) {
    if (target.parentElement!.text.trim() != text) break;
    target = target.parentElement!;
  }
  return target;
}

// A date inside a labeled row belongs to that row, even when only the label's
// sibling span contains the date. Do not strip individual values from it.
bool _isLabeledMetadata(Element el, Element mainContent) {
  Element? current = el;
  while (current != null && current != mainContent) {
    final text = current.text.trim();
    if (countWords(text) > 15) break;
    if (METADATA_LABEL_PATTERN.hasMatch(text)) return true;
    current = current.parentElement;
  }
  return false;
}

void _removeTrailingSiblings(Element element, bool removeSelf, bool debug,
    List<DebugRemoval>? debugRemovals) {
  var sibling = element.nextElementSibling;
  while (sibling != null) {
    final next = sibling.nextElementSibling;
    if (sibling.id == 'footnotes') {
      sibling = next;
      continue;
    }
    if (debug && debugRemovals != null) {
      debugRemovals.add(DebugRemoval(
        step: 'removeByContentPattern',
        reason: 'trailing non-content',
        text: textPreview(sibling),
      ));
    }
    sibling.remove();
    sibling = next;
  }
  if (removeSelf) {
    if (debug && debugRemovals != null) {
      debugRemovals.add(DebugRemoval(
        step: 'removeByContentPattern',
        reason: 'boilerplate text',
        text: textPreview(element),
      ));
    }
    element.remove();
  }
}

// Remove `target` and all following siblings, then cascade upward removing
// trailing siblings at each ancestor level up to `mainContent`.
void _removeTrailingWithCascade(Element target, Element mainContent, bool debug,
    List<DebugRemoval>? debugRemovals) {
  final ancestors = <Element>[];
  var anc = target.parentElement;
  while (anc != null && anc != mainContent) {
    ancestors.add(anc);
    anc = anc.parentElement;
  }
  _removeTrailingSiblings(target, true, debug, debugRemovals);
  for (final ancestor in ancestors) {
    _removeTrailingSiblings(ancestor, false, debug, debugRemovals);
  }
}

// Walk up from `el` toward `mainContent` as long as each level has no preceding
// siblings with meaningful content (≤ 10 words total). Returns the highest such ancestor.
// Used to find the outermost container that is exclusively a trailing/isolated section.
Element _walkUpIsolated(Element el, Element mainContent) {
  var target = el;
  while (target.parentElement != null && target.parentElement != mainContent) {
    var precedingWords = 0;
    var sib = target.previousElementSibling;
    while (sib != null) {
      precedingWords += countWords(sib.text);
      if (precedingWords > 10) break;
      sib = sib.previousElementSibling;
    }
    if (precedingWords > 10) break;
    target = target.parentElement!;
  }
  return target;
}

// If the element immediately preceding `target` is a thin section (< 50 words, no content
// elements), remove it. These are typically CTA or promo blocks before related-posts sections.
void _removeThinPrecedingSection(
    Element target, bool debug, List<DebugRemoval>? debugRemovals) {
  final prevSib = target.previousElementSibling;
  if (prevSib == null) return;
  if (countWords(prevSib.text) >= 50) return;
  if (prevSib.querySelector(CONTENT_ELEMENT_SELECTOR) != null) return;

  // If prevSib is preceded by a heading (or a wrapper containing one), it's
  // the body of a named section, not a CTA block — leave it alone.
  final beforePrev = prevSib.previousElementSibling;
  if (beforePrev != null && _isOrContainsHeading(beforePrev)) {
    return;
  }

  if (debug && debugRemovals != null) {
    debugRemovals.add(DebugRemoval(
      step: 'removeByContentPattern',
      reason: 'thin CTA section',
      text: textPreview(prevSib),
    ));
  }
  prevSib.remove();
}

/// Remove "hero header" blocks — wrappers that group a heading, a `<time>`, and
/// typically a hero image/byline at the top of a blog post. Individual metadata
/// elements are stripped elsewhere; this exists to delete the empty wrapper and
/// its orphaned hero image so they don't surface as bare children of mainContent.
///
/// A `<time>` above the content boundary is the entry point; we walk up toward
/// the largest ancestor that still has little prose (contains h1 + time but
/// < 30 non-metadata words).
void _removeHeroHeader(Element mainContent, Element? contentStart, bool debug,
    List<DebugRemoval>? debugRemovals) {
  final timeElements = mainContent.querySelectorAll('time');
  if (timeElements.isEmpty) return;

  for (final time in timeElements) {
    // Must sit above the content body — i.e. pre-content metadata.
    if (!isAboveContentStart(time, contentStart)) continue;

    // Walk up from the <time> element to find the largest ancestor
    // that contains both a heading and a <time>, but has little prose.
    Element? bestBlock;
    Element? current = time.parentElement;

    while (current != null && current != mainContent) {
      // Must contain both a heading and a time element
      final hasHeadingAndTime = current.querySelector('h1, h2') != null &&
          current.querySelector('time') != null;
      if (hasHeadingAndTime) {
        final blockText = current.text.trim();
        final totalWords = countWords(blockText);

        // Count words in metadata elements (headings, time, tagged lists).
        // Use a Set to avoid double-counting nested elements.
        final metadataEls = <Element>{};
        for (final el
            in current.querySelectorAll('h1, h2, h3, time, [aria-label]')) {
          // Skip if this element is inside another metadata element
          var dominated = false;
          for (final existing in metadataEls) {
            if (_containsNode(existing, el)) {
              dominated = true;
              break;
            }
          }
          if (!dominated) metadataEls.add(el);
        }
        var metadataWords = 0;
        for (final el in metadataEls) {
          metadataWords += countWords(el.text);
        }
        final proseWords = totalWords - metadataWords;

        if (proseWords < 30) {
          bestBlock = current;
        } else {
          // Too much prose — stop walking up
          break;
        }
      }

      current = current.parentElement;
    }

    if (bestBlock != null) {
      if (debug && debugRemovals != null) {
        debugRemovals.add(DebugRemoval(
          step: 'removeByContentPattern',
          reason: 'hero header block',
          text: textPreview(bestBlock),
        ));
      }
      bestBlock.remove();
      return;
    }
  }
}

// Some CMSs inject a breadcrumb (Home › Posts › Title) as the first element
// of the article body with no semantic class — identified by internal-only links where at
// least one targets the site root or a shallow path (/archive, /posts, /blog).
bool _isBreadcrumbList(Element list) {
  final listItems = list.querySelectorAll('li');
  if (listItems.length < 2 || listItems.length > 8) return false;

  final listLinks = list.querySelectorAll('a').toList();
  if (listLinks.isEmpty || listLinks.length >= listItems.length) {
    return false;
  }
  if (list.querySelector('img, p, figure, blockquote') != null) return false;

  // Breadcrumb items are short labels (e.g. "Home", "Blog", "Post Title").
  // Content lists have longer prose items — reject if any item exceeds 8 words.
  for (final item in listItems) {
    if (countWords(item.text) > 8) return false;
  }

  var allInternal = true;
  var hasBreadcrumbLink = false;
  var shortLinkTexts = true;
  for (final a in listLinks) {
    final href = a.getAttribute('href') ?? '';
    if (href.startsWith('http') || href.startsWith('//')) {
      allInternal = false;
      break;
    }
    if (href == '/' || RegExp(r'^\/[a-zA-Z0-9_-]+\/?$').hasMatch(href)) {
      hasBreadcrumbLink = true;
    }
    if (a.text.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).length >
        5) {
      shortLinkTexts = false;
    }
  }
  return allInternal && hasBreadcrumbLink && shortLinkTexts;
}

// Remove "eyebrow" elements — short category/taxonomy labels immediately preceding
// the first <h1> (e.g. "Blog post", "Off-nominal", "Announcements"). These are
// presentational and don't belong in extracted content. Runs before selector removal
// so the h1 anchor is still present on pages that strip title classes (e.g. Substack).
void removeEyebrowLabel(Element mainContent, bool debug,
    [List<DebugRemoval>? debugRemovals]) {
  final firstHeading =
      mainContent.querySelector('h1') ?? mainContent.querySelector('h2');
  if (firstHeading == null) return;

  // Walk up through wrappers where the heading (or its ancestor) is the
  // first child, so we can match eyebrows that appear as siblings of an
  // h1 ancestor rather than of the h1 directly.
  var current = firstHeading;
  while (current.parentElement != null &&
      current.parentElement != mainContent &&
      current.previousElementSibling == null) {
    current = current.parentElement!;
  }
  final prev = current.previousElementSibling;
  if (prev == null) return;

  final text = prev.text.trim();
  final words = countWords(text);
  if (words < 1 || words > 6) return;
  if (text.length > 40) return;
  if (RegExp(r'[.!?]').hasMatch(text)) return;
  if (CONTENT_DATE_PATTERN.hasMatch(text)) return;
  if (prev.querySelector(
          'img, picture, video, iframe, figure, table, pre, code, time, [datetime], '
          'h1, h2, h3, h4, h5, h6, ul, ol, blockquote') !=
      null) {
    return;
  }

  if (debug && debugRemovals != null) {
    debugRemovals.add(DebugRemoval(
      step: 'removeEyebrowLabel',
      reason: 'eyebrow label',
      text: textPreview(prev),
    ));
  }
  prev.remove();
}

void removeByContentPattern(Element mainContent, bool debug, String url,
    String title, String description,
    [List<DebugRemoval>? debugRemovals]) {
  void mark(String reason, Element el) {
    if (debug && debugRemovals != null) {
      debugRemovals.add(DebugRemoval(
        step: 'removeByContentPattern',
        reason: reason,
        text: textPreview(el),
      ));
    }
  }

  // Structural anchor for "where the prose body starts." Heuristics targeting
  // pre-content use this as the authoritative above/below check — replacing
  // ad-hoc `contentText.indexOf(text) < N` byte-offset thresholds.
  final contentStart = findContentStart(mainContent, title);
  bool isPreContent(Element el) => isAboveContentStart(el, contentStart);
  final normalizedTitle = normalizeText(title);
  final normalizedDesc = normalizeText(description);
  final firstList = mainContent.querySelector('ul, ol');
  if (firstList != null && _isBreadcrumbList(firstList)) {
    var target = firstList;
    while (target.parentElement != null &&
        target.parentElement != mainContent &&
        target.parentElement!.children.length == 1) {
      target = target.parentElement!;
    }
    mark('breadcrumb navigation list', target);
    target.remove();
  }

  // Remove promotional block <a> elements appearing before the first heading.
  // These are announcement banners (e.g. "You're Invited: ...") injected above the article.
  // Identified by: appears before the first <h1>, has block children (a <div>), short text.
  final firstH1 = mainContent.querySelector('h1');
  if (firstH1 != null) {
    for (final link in mainContent.querySelectorAll('a[href]')) {
      if (link.parentNode == null) continue;
      if (!isNodeBefore(link, firstH1)) continue;
      if (link.querySelector('div') == null) continue;
      if (link.querySelector('img, picture, video') != null) continue;
      final text = link.text.trim();
      if (countWords(text) > 25) continue;
      if (RegExp(r'[.!?]\s').hasMatch(text)) continue;
      mark('promotional banner link', link);
      link.remove();
    }
  }

  // Remove hero header blocks — containers near the top of content that
  // wrap date, title heading, author, tags, and a hero image together.
  // After individual metadata elements are stripped, these leave behind
  // orphaned images and empty wrappers. Detect and remove the whole block.
  _removeHeroHeader(mainContent, contentStart, debug, debugRemovals);

  // Remove "Listen to this article" audio player widgets.
  // TTS services inject audio/video players with "Listen to this article/story" text.
  // Also remove pre-content audio/video in short containers (player UI without prose).
  for (final media in mainContent.querySelectorAll('audio, video')) {
    if (media.parentNode == null) continue;
    if ((media.getAttribute('src') ?? '').isEmpty &&
        media.querySelector('source') == null) {
      continue;
    }

    var container = media;
    while (container.parentElement != null &&
        container.parentElement != mainContent) {
      if (countWords(container.parentElement!.text.trim()) > 25) break;
      container = container.parentElement!;
    }

    final containerText = container.text.trim();
    final isListenWidget = RegExp(
            r'\blisten\s+to\s+(?:this\s+)?(?:article|story|post|episode|podcast)\b',
            caseSensitive: false)
        .hasMatch(containerText);
    // Pre-content audio/video in a short container is almost always a TTS
    // widget — real podcast/media embeds appear within the article body.
    final isPreContentPlayer = !isListenWidget &&
        isPreContent(container) &&
        countWords(containerText) <= 25;

    if (isListenWidget || isPreContentPlayer) {
      mark('audio player widget', container);
      container.remove();
    }
  }

  final contentText = mainContent.text;

  Uri? parsedPageUrl;
  try {
    parsedPageUrl = Uri.parse(url);
  } catch (_) {}

  // Remove table of contents — lists of same-page anchor links near the top of content.
  // These are navigation aids that duplicate heading text and add noise to extracted content.
  for (final list in mainContent.querySelectorAll('ul, ol')) {
    if (list.parentNode == null) continue;
    if (closestElementOf(list, '#footnotes') != null) continue;

    // Must be near the top of content — check before enumerating links
    final listText = list.text.trim();
    final listPos = contentText.indexOf(_substring(listText, 0, 60));
    if (listPos < 0 || listPos > contentText.length * 0.3) continue;

    final links = list.querySelectorAll('a[href]').toList();
    if (links.length < 3) continue;

    if (list.querySelector(CONTENT_ELEMENT_SELECTOR) != null) continue;

    // Count same-page anchor links (fragment-only or same-page URL with fragment)
    var anchorCount = 0;
    for (final link in links) {
      final href = link.getAttribute('href') ?? '';
      if (href.startsWith('#')) {
        anchorCount++;
      } else if (parsedPageUrl != null && href.contains('#')) {
        try {
          final resolved = Uri.parse(url).resolve(href);
          if (resolved.path == parsedPageUrl.path &&
              resolved.host == parsedPageUrl.host) {
            anchorCount++;
          }
        } catch (_) {}
      }
    }

    if (anchorCount < 3 || anchorCount / links.length < 0.8) continue;

    var target = list;
    while (target.parentElement != null &&
        target.parentElement != mainContent &&
        target.parentElement!.children.length == 1) {
      target = target.parentElement!;
    }

    // Remove an adjacent preceding heading if it's a ToC label
    final prevEl = target.previousElementSibling;
    if (prevEl != null && HEADING_TAG_PATTERN.hasMatch(prevEl.tagName)) {
      final hText = prevEl.text.trim();
      if (RegExp(
              r'^(?:table of )?contents$|^on this page$|^in this (?:article|guide|post)$',
              caseSensitive: false)
          .hasMatch(hText)) {
        mark('table of contents heading', prevEl);
        prevEl.remove();
      }
    }

    // Remove surrounding HR separators that framed the ToC
    final prevSib = target.previousElementSibling;
    final nextSib = target.nextElementSibling;

    mark('table of contents', target);
    target.remove();

    if (prevSib != null && prevSib.tagName == 'HR') prevSib.remove();
    if (nextSib != null && nextSib.tagName == 'HR') nextSib.remove();
    break;
  }

  final candidates =
      mainContent.querySelectorAll('p, span, div, time').toList();

  // Single pass over candidates for all metadata-removal checks.
  // Shared work (text extraction, word count, closest check, indexOf) is computed
  // once per element instead of once per loop per element.
  var bylineFound = false;
  var authorDateFound = false;

  for (final el in candidates) {
    if (el.parentNode == null) continue;

    final text = el.text.trim();
    final words = countWords(text);

    // All checks target short metadata elements; skip anything clearly too long.
    if (words > 15 || words == 0) continue;

    if (closestElementOf(el, 'pre, code') != null) continue;

    final tag = el.tagName;
    final hasDate = CONTENT_DATE_PATTERN.hasMatch(text);
    if (hasDate && _isLabeledMetadata(el, mainContent)) continue;
    // Defer indexOf — only compute when a check needs it
    var pos = -2; // sentinel: not yet computed
    int getPos() {
      if (pos == -2) pos = contentText.indexOf(text);
      return pos;
    }

    // Remove "Current time in" timezone widgets (e.g. NYT live blogs).
    // The label is a child of a container that also holds timezone entries.
    if (TIMEZONE_WIDGET_PATTERN.hasMatch(text) && getPos() <= 300) {
      var target = el;
      if (target.parentElement != null && target.parentElement != mainContent) {
        target = target.parentElement!;
      }
      mark('timezone widget', target);
      target.remove();
      continue;
    }

    // Remove standalone "Pinned" labels (e.g. live blog pinned post markers).
    if (words == 1 && PINNED_LABEL_PATTERN.hasMatch(text)) {
      mark('pinned label', el);
      el.remove();
      continue;
    }

    // Remove pre-content elements duplicating the page title or description.
    // Targets non-heading title elements (div, span) on sites with non-semantic
    // markup — the title/description are already extracted as metadata fields.
    for (final pair in [
      (normalized: normalizedTitle, reason: 'duplicate title'),
      (normalized: normalizedDesc, reason: 'duplicate description'),
    ]) {
      final normalized = pair.normalized;
      if (normalized.isNotEmpty &&
          words >= 3 &&
          isPreContent(el) &&
          normalizeText(text) == normalized) {
        mark(pair.reason, el);
        el.remove();
        break;
      }
    }
    if (el.parentNode == null) continue;

    // Remove article metadata header blocks (DIV/P) near the top of content.
    // Catches Tailwind-based blog layouts with non-semantic date+category divs,
    // and news site eyebrows with relative timestamps (e.g. "21 hours ago - Politics & Policy").
    if ((tag == 'DIV' || tag == 'P') &&
        words >= 1 &&
        words <= 10 &&
        (hasDate || RELATIVE_TIME_PATTERN.hasMatch(text)) &&
        !METADATA_LABEL_PATTERN.hasMatch(text) &&
        !RegExp(r'[.!?]').hasMatch(text) &&
        isPreContent(el)) {
      if (!el
          .querySelectorAll('p, h1, h2, h3, h4, h5, h6')
          .any((b) => countWords(b.text) > 8)) {
        mark('article metadata header block', el);
        el.remove();
        continue;
      }
    }

    // Remove category/topic badge blocks near the start of content.
    // These are small containers holding only an image link and a category name link.
    if (tag == 'DIV' &&
        words >= 1 &&
        words <= 5 &&
        !RegExp(r'[.!?]').hasMatch(text) &&
        isPreContent(el) &&
        el.querySelector('img') != null) {
      final links = el.querySelectorAll('a[href]');
      if (links.isNotEmpty) {
        var linkTextLen = 0;
        for (final link in links) {
          linkTextLen += link.text.trim().length;
        }
        if (linkTextLen / (text.isEmpty ? 1 : text.length) >= 0.8) {
          mark('category badge', el);
          el.remove();
          continue;
        }
      }
    }

    // Remove standalone "By [Name]" author bylines near the start of content.
    if (!bylineFound &&
        STARTS_WITH_BY_PATTERN.hasMatch(text) &&
        words >= 2 &&
        !RegExp(r'[.!?]$').hasMatch(text) &&
        isPreContent(el)) {
      final target = _walkUpToWrapper(el, text, mainContent);
      mark('author byline', target);
      target.remove();
      bylineFound = true;
      continue;
    }

    // Remove read time metadata (e.g. "8 min read", "Mar 4th 2026 | 3 min read").
    // With a date: any position, no block children. Without: short text near the start.
    if (CONTENT_READ_TIME_PATTERN.hasMatch(text) &&
        (hasDate
            ? el.querySelectorAll('p, div, section, article').isEmpty
            : words <= 5 && isPreContent(el))) {
      var cleaned = text;
      for (final pattern in READ_TIME_STRIP_PATTERNS) {
        cleaned = cleaned.replaceAll(pattern, '');
      }
      if (cleaned.trim().isEmpty) {
        final target = hasDate ? el : _walkUpToWrapper(el, text, mainContent);
        mark('read time metadata', target);
        target.remove();
        continue;
      }
    }

    // Remove author + date bylines (name + date, any order) near the start.
    if (!authorDateFound &&
        words >= 2 &&
        words <= 10 &&
        hasDate &&
        !METADATA_LABEL_PATTERN.hasMatch(text) &&
        isPreContent(el)) {
      var residual = text;
      for (final pattern in BYLINE_STRIP_PATTERNS) {
        residual = residual.replaceAll(pattern, '');
      }
      residual = residual.trim();
      if (residual.isNotEmpty) {
        final nameWords =
            residual.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
        if (nameWords.isNotEmpty &&
            nameWords.length <= 4 &&
            nameWords.every(BYLINE_UPPERCASE_PATTERN.hasMatch)) {
          final target = _walkUpToWrapper(el, text, mainContent);
          mark('author date metadata', target);
          target.remove();
          authorDateFound = true;
          continue;
        }
      }
    }

    // Remove standalone date elements near the start of content.
    if (hasDate && words <= 5 && isPreContent(el)) {
      var residual = text;
      for (final pattern in METADATA_STRIP_BASE) {
        residual = residual.replaceAll(pattern, '');
      }
      residual = residual.replaceAll(RegExp(r'[,\s/\-]+'), '').trim();
      if (residual.isEmpty) {
        final target = _walkUpToWrapper(el, text, mainContent);
        mark('standalone date metadata', target);
        target.remove();
        continue;
      }
    }
  }

  // Remove standalone time/date elements near the start or end of content.
  // A <time> in its own paragraph at the boundary is metadata (publish date),
  // but <time> inline within prose should be preserved (see issue #136).
  final timeElements = mainContent.querySelectorAll('time').toList();
  for (final time in timeElements) {
    if (time.parentNode == null) continue;
    // Walk up through inline/formatting wrappers only (i, em, span, b, strong)
    // Stop at block elements to avoid removing containers with other content.
    var target = time;
    var targetText = target.text.trim();
    while (
        target.parentElement != null && target.parentElement != mainContent) {
      final parentTag = target.parentElement!.tagName.toLowerCase();
      final parentText = target.parentElement!.text.trim();
      // If parent is a <p> that only wraps this time, include it
      if (parentTag == 'p' && parentText == targetText) {
        target = target.parentElement!;
        break;
      }
      // Only walk through inline formatting wrappers
      if (['i', 'em', 'span', 'b', 'strong', 'small'].contains(parentTag) &&
          parentText == targetText) {
        target = target.parentElement!;
        targetText = parentText;
        continue;
      }
      break;
    }
    final text = target.text.trim();
    final words = countWords(text);
    if (words > 10) continue;
    // Check if this element is near the start or end of mainContent
    final pos = contentText.indexOf(text);
    final distFromEnd = contentText.length - (pos + text.length);
    if (pos > 200 && distFromEnd > 200) continue;
    mark('boundary date element', target);
    target.remove();
  }

  // Remove blog post metadata lists near content boundaries.
  // These are short <ul>/<ol>/<dl> elements where every item is a brief
  // label + value pair (date, reading time, author, share, etc.) with no
  // prose sentences. Detected structurally: all items are very short,
  // none contain sentence-ending punctuation, and the total text is minimal.
  // <dl> elements are also checked: they often appear as author metadata
  // blocks in Next.js/Tailwind blog templates (avatar + name + social handle).
  final metadataLists = mainContent.querySelectorAll('ul, ol, dl');
  for (final list in metadataLists) {
    if (list.parentNode == null) continue;
    // Skip the standardized footnotes list
    if (closestElementOf(list, '#footnotes') != null) continue;
    // Skip sub-lists — they belong to the parent list item, and are
    // typically introduced by its text (e.g. "for scrolling:")
    final listParent = list.parentElement;
    if (listParent != null && closestElementOf(listParent, 'li') != null) {
      continue;
    }
    // A list in a table cell is the cell's content
    if (closestElementOf(list, 'td, th') != null) continue;
    final isDl = list.tagName == 'DL';
    final items = list.children
        .where((el) => isDl ? el.tagName == 'DD' : el.tagName == 'LI')
        .toList();
    // For description lists, allow single-item (e.g. one author block);
    // for ul/ol require at least 2 items to avoid removing single-item content lists.
    final minItems = isDl ? 1 : 2;
    if (items.length < minItems || items.length > 8) continue;

    // Must be near the start or end of content
    final listText = list.text.trim();
    final listPos = contentText.indexOf(listText);
    final distFromEnd = contentText.length - (listPos + listText.length);
    if (listPos > 500 && distFromEnd > 500) continue;

    // Skip lists introduced by a preceding heading or paragraph ending with ":"
    // — those are content lists, not standalone metadata
    final prevSibling = list.previousElementSibling;
    if (prevSibling != null) {
      // Direct heading or a wrapper div containing a heading (e.g. GitHub's div.markdown-heading)
      if (_isOrContainsHeading(prevSibling)) continue;
      final prevText = prevSibling.text.trim();
      if (prevText.endsWith(':')) continue;
    }

    // Every item must be very short (label + value) with no prose
    var isMetadata = true;
    for (final item in items) {
      final text = item.text.trim();
      final words = countWords(text);
      if (words > 8) {
        isMetadata = false;
        break;
      }
      // Prose has sentence-ending punctuation; metadata doesn't
      if (RegExp(r'[.!?]$').hasMatch(text)) {
        isMetadata = false;
        break;
      }
    }
    if (!isMetadata) continue;

    // Total text should be very short — this is metadata, not content
    if (countWords(listText) > 30) continue;

    final target = _walkUpToWrapper(list, listText, mainContent);

    mark('blog metadata list', target);
    target.remove();
  }

  // Remove section breadcrumbs and back-navigation links.
  // Matches short elements (div, span, p) containing a link to a parent path,
  // and bare <a> elements used as standalone back links (e.g. "← back", "↑ index").
  // The link must be on the same host — breadcrumbs never point off-site.
  // Two parent-link patterns are recognized:
  //   1. Direct prefix: linkPath is a whole-segment path prefix of the current URL
  //      e.g. current=/blog/2024/post, link=/blog/ or /blog
  //   2. Parent index file: link points to index.html/index.php in a parent directory
  //      e.g. current=/articles/hensels, link=../index.html → /index.html
  // Bare <a> elements are only matched when not embedded in flowing prose
  // (the parent element's text must equal the link's text).
  final urlPath = _urlPath(parsedPageUrl);
  final pageHost =
      parsedPageUrl?.host.replaceFirst(RegExp(r'^www\.'), '') ?? '';
  if (urlPath.isNotEmpty) {
    final shortElements = mainContent.querySelectorAll('div, span, p, a[href]');
    final firstHeading = mainContent.querySelector('h1, h2, h3');
    for (final el in shortElements) {
      if (el.parentNode == null) continue;
      final text = el.text.trim();
      final words = countWords(text);
      if (words > 10) continue;
      // Must be a leaf-ish element (no block children)
      if (el.querySelectorAll('p, div, section, article').isNotEmpty) {
        continue;
      }
      // For bare <a> elements, skip if embedded in flowing prose (parent has other text).
      // Exception: allow embedded <a> elements that appear before the first heading —
      // these are back-navigation links in page headers, not inline prose links.
      if (matchesSafe(el, 'a[href]') &&
          el.parentElement != null &&
          el.parentElement != mainContent) {
        final parentText = el.parentElement!.text.trim();
        if (parentText != text) {
          // Skip links inside paragraphs — these are inline prose links, not breadcrumbs
          if (closestElementOf(el, 'p') != null) continue;
          if (firstHeading == null) continue;
          if (!isNodeBefore(el, firstHeading)) continue;
        }
      }
      final link =
          matchesSafe(el, 'a[href]') ? el : el.querySelector('a[href]');
      if (link == null) continue;
      try {
        final linkUrl = Uri.parse(url).resolve(link.getAttribute('href') ?? '');
        // Breadcrumbs point within the same site — an off-site path prefix match is content
        if (linkUrl.host.replaceFirst(RegExp(r'^www\.'), '') != pageHost) {
          continue;
        }
        final linkPath = _urlPath(linkUrl);
        // Also catch index.html links to a parent directory (e.g. ../index.html)
        final linkDir = linkPath.replaceFirst(RegExp(r'\/[^/]*$'), '/');
        final isParentIndex =
            RegExp(r'^index\.(html?|php)$', caseSensitive: false)
                    .hasMatch(linkPath.split('/').last) &&
                urlPath.startsWith(linkDir);
        // Whole segments only — /blog is a parent of /blog/2024/post but not of /blogosphere/post
        final parentPrefix = linkPath.endsWith('/') ? linkPath : '$linkPath/';
        if (linkPath != '/' &&
            linkPath != urlPath &&
            (urlPath.startsWith(parentPrefix) || isParentIndex)) {
          mark('section breadcrumb', el);
          el.remove();
        }
      } catch (_) {}
    }
  }

  // Remove trailing external link lists — a heading + list of purely
  // off-site links as the last content block (affiliate picks, product
  // roundups, etc.). Only removed when nothing meaningful follows.
  if (pageHost.isNotEmpty) {
    final headings = mainContent.querySelectorAll('h2, h3, h4, h5, h6');
    for (final heading in headings) {
      if (heading.parentNode == null) continue;
      final list = heading.nextElementSibling;
      if (list == null || (list.tagName != 'UL' && list.tagName != 'OL')) {
        continue;
      }
      final items = list.children.where((el) => el.tagName == 'LI').toList();
      if (items.length < 2) continue;

      // The list must be the last meaningful block — nothing after it
      // except whitespace or empty elements. Walk up through ancestors
      // to check siblings at each level up to mainContent.
      var trailingContent = false;
      Element? checkEl = list;
      while (checkEl != null && checkEl != mainContent) {
        var sibling = checkEl.nextElementSibling;
        while (sibling != null) {
          if (sibling.text.trim().isNotEmpty) {
            trailingContent = true;
            break;
          }
          sibling = sibling.nextElementSibling;
        }
        if (trailingContent) break;
        checkEl = checkEl.parentElement;
      }
      if (trailingContent) continue;

      // Every list item must be primarily a link pointing off-site
      var allExternalLinks = true;
      for (final item in items) {
        final links = item.querySelectorAll('a[href]');
        if (links.isEmpty) {
          allExternalLinks = false;
          break;
        }
        final itemText = item.text.trim();
        var linkTextLen = 0;
        for (final link in links) {
          linkTextLen += link.text.trim().length;
          try {
            final linkHost = Uri.parse(url)
                .resolve(link.getAttribute('href') ?? '')
                .host
                .replaceFirst(RegExp(r'^www\.'), '');
            if (linkHost == pageHost) {
              allExternalLinks = false;
              break;
            }
          } catch (_) {}
        }
        if (!allExternalLinks) break;
        if (linkTextLen < itemText.length * 0.6) {
          allExternalLinks = false;
          break;
        }
      }
      if (!allExternalLinks) continue;

      mark('trailing external link list', heading);
      mark('trailing external link list', list);
      list.remove();
      heading.remove();
    }
  }

  // Remove trailing "related posts" blocks — a container at the end of content
  // whose children are all short, link-dense paragraphs with no prose sentences.
  // Pattern: <section>/<div>/<aside> containing only <p> elements where each
  // paragraph is mostly links (article title + category tags, no prose).
  var lastChild =
      mainContent.children.isEmpty ? null : mainContent.children.last;
  while (lastChild != null && ['HR', 'BR'].contains(lastChild.tagName)) {
    lastChild = lastChild.previousElementSibling;
  }
  if (lastChild != null &&
      ['SECTION', 'DIV', 'ASIDE'].contains(lastChild.tagName)) {
    final container = lastChild;
    final paras = <Element>[];
    var hasNonPara = false;
    for (final child in container.children) {
      final text = child.text.trim();
      if (text.isEmpty) continue;
      if (child.tagName == 'P') {
        paras.add(child);
      } else if (child.tagName != 'BR') {
        hasNonPara = true;
        break;
      }
    }
    if (paras.length >= 2 && !hasNonPara) {
      final allLinkDense = paras.every((p) {
        final text = p.text.trim().replaceAll(RegExp(r'\s+'), ' ');
        final links = p.querySelectorAll('a[href]');
        if (links.isEmpty) return false;
        var linkTextLen = 0;
        for (final link in links) {
          linkTextLen += link.text.trim().length;
        }
        if (linkTextLen / (text.isEmpty ? 1 : text.length) <= 0.6) return false;
        var nonLinkText = text;
        for (final link in links) {
          nonLinkText = nonLinkText.split(link.text.trim()).join('');
        }
        return !RegExp(r'[.!?]').hasMatch(nonLinkText);
      });
      if (allLinkDense) {
        mark('trailing related posts block', container);
        container.remove();
      }
    }
  }

  // Remove trailing thin sections — the last few direct children of
  // mainContent that contain a heading but very little prose. These are
  // typically CTAs, newsletter prompts, or promotional sections that
  // have been partially stripped by prior removal steps.
  final totalWords = countWords(mainContent.text);
  if (totalWords > 300) {
    // Walk backwards from the last direct child of mainContent,
    // collecting trailing elements that are thin (empty or very short prose).
    // Exclude SVG text (path data) from word counts — it's not prose.
    final trailingEls = <Element>[];
    var trailingWords = 0;
    Element? child =
        mainContent.children.isEmpty ? null : mainContent.children.last;
    while (child != null) {
      // Skip the standardized footnotes container (appended at the end by standardizeFootnotes)
      if (child.id == 'footnotes') {
        child = child.previousElementSibling;
        continue;
      }
      // An <hr> is a content boundary — include it and stop walking
      if (child.tagName == 'HR') {
        trailingEls.add(child);
        break;
      }
      // Count prose words, excluding SVG path data which inflates word counts
      var svgWords = 0;
      for (final svg in child.querySelectorAll('svg')) {
        svgWords += countWords(svg.text);
      }
      final words = countWords(child.text.trim()) - svgWords;
      if (words > 25) break;
      trailingWords += words;
      trailingEls.add(child);
      child = child.previousElementSibling;
    }
    // Must have a heading in the trailing elements and total < 15% of content.
    // Skip if trailing elements contain content indicators (math, code, tables, images)
    // or multiple prose paragraphs (which indicate a real content section like a conclusion).
    if (trailingEls.isNotEmpty && trailingWords < totalWords * 0.15) {
      final hasHeading = trailingEls.any(_isOrContainsHeading);
      final hasContent = trailingEls
          .any((el) => el.querySelector(CONTENT_ELEMENT_SELECTOR) != null);
      // Multiple prose paragraphs indicate a conclusion, not a CTA/promo block.
      var proseParagraphs = 0;
      for (final el in trailingEls) {
        if (el.tagName == 'P' && countWords(el.text) > 5) {
          proseParagraphs++;
        }
      }
      if (hasHeading && !hasContent && proseParagraphs < 2) {
        for (final el in trailingEls) {
          mark('trailing thin section', el);
          el.remove();
        }
      }
    }
  }

  // Remove boilerplate sentences and trailing non-content.
  // Search elements for end-of-article boilerplate, then truncate
  // from the best ancestor that has siblings to remove.
  final fullText = mainContent.text;
  final boilerplateElements =
      mainContent.querySelectorAll('p, div, span, section');
  for (final el in boilerplateElements) {
    if (el.parentNode == null) continue;
    if (closestElementOf(el, 'pre, code') != null) continue;
    final text = el.text.trim();
    final words = countWords(text);
    if (words > 50 || words < 1) continue;

    for (final pattern in BOILERPLATE_PATTERNS) {
      if (pattern.hasMatch(text)) {
        // Walk up to find an ancestor that has next siblings to truncate.
        // Don't walk all the way to mainContent's direct child — if there's
        // a single wrapper div, that would remove everything.
        var target = el;
        while (target.parentElement != null &&
            target.parentElement != mainContent) {
          if (target.nextElementSibling != null) break;
          target = target.parentElement!;
        }

        // Only truncate if there's substantial content before the boilerplate
        final targetText = target.text;
        final targetPos = fullText.indexOf(targetText);
        if (targetPos < 200) {
          // Walk-up reached a high-level wrapper (targetPos ≈ 0). Can't
          // safely truncate from there. But if the original element is a
          // trailing orphan with no following siblings, remove it directly.
          if (target != el && el.nextElementSibling == null) {
            mark('boilerplate text', el);
            el.remove();
          }
          continue;
        }

        _removeTrailingWithCascade(target, mainContent, debug, debugRemovals);
        break;
      }
    }
  }

  // Remove "Related posts" / "Read next" / "About the Author" sections identified by their heading text.
  for (final heading in mainContent.querySelectorAll('h2, h3, h4, h5, h6')) {
    if (heading.parentNode == null) continue;
    final headingText = heading.text.trim();
    final isCta = CTA_HEADING_PATTERN.hasMatch(headingText);
    if (!isCta && !RELATED_HEADING_PATTERN.hasMatch(headingText)) continue;

    // Must appear after substantial content
    if (contentText.indexOf(headingText) < 500) continue;

    final target = _walkUpIsolated(heading, mainContent);

    // Mid-article injection (e.g. a "Related Stories" card block dropped
    // between paragraphs). Remove just that block — truncating from here
    // would discard the rest of the article. The headingless card-grid rule
    // below reads the same signal but declines to remove anything, because a
    // matched heading is far stronger evidence of clutter than structure alone.
    if (_hasFollowingProse(target)) {
      if (target == heading) continue;
      mark('inline related content section', target);
      target.remove();
      continue;
    }

    if (target == heading) {
      // Heading is a direct child — only remove CTA headings (never real content)
      if (!isCta) continue;
      _removeTrailingSiblings(heading, true, debug, debugRemovals);
    } else {
      _removeThinPrecedingSection(target, debug, debugRemovals);
      mark('related content section', target);
      _removeTrailingWithCascade(target, mainContent, debug, debugRemovals);
    }
    break;
  }

  // Remove orphaned "For more on/about ..." intro paragraphs left behind
  // after related content embeds are stripped by selector removal.
  for (final el in mainContent.querySelectorAll('p')) {
    if (el.parentNode == null) continue;
    final text = el.text.trim();
    if (!RELATED_INTRO_PATTERN.hasMatch(text)) continue;
    if (countWords(text) > 20) continue;
    if (el.querySelector(CONTENT_ELEMENT_SELECTOR) != null) continue;

    mark('related content intro', el);
    el.remove();
  }

  // Remove related post card grids that lack a detectable heading
  // (e.g. the heading was removed by removeLowScoring before this step runs).
  // Matches a container whose children are predominantly image-bearing cards (img + heading).
  final contentWordCount = countWords(contentText);
  for (final el in mainContent.querySelectorAll('div, ul, ol')) {
    if (el.parentNode == null) continue;
    if (el.children.length < 2) continue;
    // Two cards need two images, so one subtree scan rejects nav and footer
    // lists before paying for the per-child scans below.
    if (el.querySelectorAll('img, picture').length < 2) continue;
    final children = el.children.toList();

    // Each qualifying card must contain an image and either a heading or a link
    // (headings may have been stripped by earlier selector removal steps)
    final cardCount = children
        .where((c) =>
            c.querySelector('img, picture') != null &&
            (c.querySelector('h2, h3, h4') != null ||
                c.querySelector('a[href]') != null))
        .length;
    if (cardCount < 2 || cardCount < children.length * 0.7) continue;

    // Must appear after substantial content (not a top-of-page listing).
    // Cards whose titles were stripped by earlier steps have no text to locate,
    // so those fall back to document order, and must every one link elsewhere —
    // which separates related-post grids from caption-less article galleries.
    final firstTextFull = children[0].text.trim();
    final firstText = _substring(firstTextFull, 0, 30);
    final followsContent = firstText.length >= 5
        ? contentText.indexOf(firstText) >= 500
        : children.every((c) => c.querySelector('a[href]') != null) &&
            _precedingProseWords(el, mainContent) >= 100;
    if (!followsContent) continue;

    // Skip grids whose text is a large share of total content (e.g. numbered takeaways).
    final gridWords = countWords(el.text);
    if (contentWordCount > 0 && gridWords / contentWordCount > 0.3) continue;

    final target = _walkUpIsolated(el, mainContent);
    if (target == el) continue;

    // The removal target must be essentially the grid itself (plus a heading).
    // If it wraps substantial prose, the grid is an illustrative image row inside
    // a real article section (e.g. Wikipedia multi-image thumbnails), not a
    // related-posts block — removing it would take the section and everything after.
    final targetWords = countWords(target.text);
    if (targetWords > gridWords * 2 + 15) continue;

    // Related cards trail the article. If prose follows the grid, it is an
    // illustrative image row mid-article and removing its trailing siblings
    // would drop real content.
    if (_hasFollowingProse(target)) continue;

    _removeThinPrecedingSection(target, debug, debugRemovals);

    mark('related post cards', target);
    _removeTrailingSiblings(target, true, debug, debugRemovals);
    break;
  }

  // Remove newsletter signup sections identified by their text content.
  // Catches signup forms whose class names are hashed (e.g. Chakra UI apps)
  // after the <form> element itself has been removed by selector removal.
  // Note: textContent in some DOM implementations (e.g. linkedom) concatenates adjacent
  // element text without whitespace, so we normalize camelCase boundaries before matching.
  for (final el in mainContent.querySelectorAll('div, section, aside')) {
    if (el.parentNode == null) continue;
    if (closestElementOf(el, 'pre, code') != null) continue;
    if (!_isNewsletterElement(el, 60)) continue;

    // Walk up while the parent doesn't have significantly more content
    // (i.e. the newsletter is the only or near-only child).
    final elWords = countWords(el.text.trim());
    var target = el;
    while (
        target.parentElement != null && target.parentElement != mainContent) {
      final parentWords = countWords(target.parentElement!.text.trim());
      if (parentWords > elWords * 2 + 15) break;
      target = target.parentElement!;
    }

    mark('newsletter signup', target);
    target.remove();
    break;
  }

  // Remove newsletter signup lists — <ul> elements whose only content is
  // newsletter signup links (e.g. Guardian standfirst).
  for (final el in mainContent.querySelectorAll('ul')) {
    if (el.parentNode == null) continue;
    if (!_isNewsletterElement(el, 30)) continue;

    mark('newsletter signup list', el);
    el.remove();
    break;
  }

  // Remove author/contact info blocks near the end of content.
  // These contain labels like "Written by" or "Contact" alongside names,
  // email addresses, and phone numbers — common in news/university sites.
  for (final el in mainContent.querySelectorAll('div, section')) {
    if (el.parentNode == null) continue;
    final text = el.text.trim();
    final words = countWords(text);
    if (words < 2 || words > 40) continue;

    // Must be near the end of content
    final pos = contentText.indexOf(_substring(text, 0, 60));
    if (pos < 0) continue;
    final distFromEnd = contentText.length - (pos + text.length);
    if (distFromEnd > 300) continue;

    // Must contain an author/contact label
    final children = el.querySelectorAll('div, span, p, dt, dd, li');
    var hasLabel = false;
    for (final child in children) {
      final childText = child.text.trim();
      if (AUTHOR_CONTACT_LABEL_PATTERN.hasMatch(childText)) {
        hasLabel = true;
        break;
      }
    }
    if (!hasLabel) continue;

    // Must also contain contact info (email or phone) or a mailto link
    final hasContactInfo = EMAIL_PATTERN.hasMatch(text) ||
        PHONE_PATTERN.hasMatch(text) ||
        el.querySelector('a[href^="mailto:"]') != null;
    if (!hasContactInfo) continue;

    final target = _walkUpIsolated(el, mainContent);
    mark('author contact block', target);
    target.remove();
    break;
  }

  // Remove author/share metadata widgets — short containers with labels like
  // "Author", "Share", "Written by" common in Tailwind/Next.js blog templates.
  // Images excluded from content check since author avatars are common.
  for (final el in mainContent.querySelectorAll('p, span, div')) {
    if (el.parentNode == null) continue;
    final elText = el.text.trim();
    if (!SHARE_AUTHOR_LABEL.hasMatch(elText)) continue;
    if (closestElementOf(el, 'pre, code') != null ||
        el.querySelector('pre, code') != null) {
      continue;
    }

    var container = el;
    while (container.parentElement != null &&
        container.parentElement != mainContent) {
      final parent = container.parentElement!;
      if (countWords(parent.text.trim()) > 15) break;
      container = parent;
    }

    if (container.querySelector(CONTENT_ELEMENT_NO_IMG_SELECTOR) != null) {
      continue;
    }

    mark('author/share widget', container);
    container.remove();
  }

  // Remove social engagement counters ("9 Likes", "3 Comments", etc.)
  // Check block elements near the end of content, and bare <a> elements (no href) anywhere
  for (final el in mainContent.querySelectorAll('a, p, div, span')) {
    if (el.parentNode == null) continue;
    final text = el.text.trim();
    if (!SOCIAL_COUNTER_PATTERN.hasMatch(text)) continue;
    if (closestElementOf(el, 'pre, code') != null ||
        el.querySelector('pre, code') != null) {
      continue;
    }
    if (el.tagName == 'A' && (el.getAttribute('href') ?? '').isNotEmpty) {
      continue;
    }
    if (el.tagName != 'A') {
      final pos = contentText.indexOf(text);
      final distFromEnd = contentText.length - (pos + text.length);
      if (distFromEnd > 200) continue;
    }
    final target = _walkUpToWrapper(el, text, mainContent);
    mark('social engagement counter', target);
    target.remove();
  }

  // Remove trailing tag/category link blocks — short blocks near the end of
  // content containing only links (e.g. "Features", "Amazon", "Amazon Kindle").
  // These are tag clouds or category link sections appended after the article body.
  for (final el in mainContent.querySelectorAll('div')) {
    if (el.parentNode == null) continue;
    final text = el.text.trim();
    final words = countWords(text);
    if (words < 1 || words > 10) continue;
    if (RegExp(r'[.!?]').hasMatch(text)) continue;
    if (el.querySelector(CONTENT_ELEMENT_SELECTOR) != null) continue;

    final pos = contentText.indexOf(text);
    if (pos < 0) continue;
    final distFromEnd = contentText.length - (pos + text.length);
    if (distFromEnd > 300) continue;

    final links = el.querySelectorAll('a[href]');
    if (links.isEmpty) continue;
    var linkTextLen = 0;
    for (final link in links) {
      linkTextLen += link.text.trim().length;
    }
    if (linkTextLen / (text.isEmpty ? 1 : text.length) < 0.8) continue;

    mark('trailing tag link block', el);
    el.remove();
  }
}

/// JS `URL.pathname` returns `/` for an authority-only URL; Dart's `Uri.path`
/// returns `''`. Breadcrumb comparisons depend on that slash.
String _urlPath(Uri? uri) {
  if (uri == null) return '';
  final path = uri.path;
  if (path.isEmpty && uri.hasAuthority) return '/';
  return path;
}
