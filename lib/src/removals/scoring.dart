/// Content scoring. Faithful port of `src/removals/scoring.ts`.
library;

import 'package:html/dom.dart';

import '../constants.dart';
import '../types.dart';
import '../utils.dart';
import '../utils/dom.dart';

const List<String> contentIndicators = [
  'admonition',
  'article',
  'content',
  'entry',
  'image',
  'img',
  'font',
  'figure',
  'figcaption',
  'pre',
  'main',
  'post',
  'story',
  'table',
];

// Text content to test against
const List<String> navigationIndicators = [
  'advertisement',
  'all rights reserved',
  'banner',
  'cookie',
  'comments',
  'copyright',
  'follow me',
  'follow us',
  'footer',
  'header',
  'homepage',
  'login',
  'menu',
  'more articles',
  'more like this',
  'most read',
  'nav',
  'navigation',
  'newsletter',
  'popular',
  'privacy',
  'recommended',
  'register',
  'related',
  'responses',
  'share',
  'sidebar',
  'sign in',
  'sign up',
  'signup',
  'social',
  'sponsored',
  'subscribe',
  'terms',
  'trending',
];

// Social media profile URL pattern — used to detect author bios
final RegExp socialProfilePattern = RegExp(
    r'\b(linkedin\.com\/(in|company)\/|twitter\.com\/(?!intent\b)\w|x\.com\/(?!intent\b)\w|facebook\.com\/(?!share\b)\w|instagram\.com\/\w|threads\.net\/\w|mastodon\.\w)',
    caseSensitive: false);

// Date pattern for detecting standalone bylines — no leading \b because
// textContent can concatenate adjacent elements without whitespace
final RegExp datePattern = RegExp(
    r'(?:(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\s+\d{1,2}|\d{1,2}(?:st|nd|rd|th)?\s+(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*)',
    caseSensitive: false);

// Author attribution pattern — case-sensitive "By" + capitalized name
final RegExp bylinePattern = RegExp(r'\bBy\s+[A-Z]');

// Pre-compiled navigation indicator regexes for scoreNonContentBlock
final List<RegExp> navigationIndicatorRegexes = navigationIndicators
    .map((indicator) =>
        RegExp('\\b${indicator.replaceAll(RegExp(r'\s+'), r'\s+')}\\b'))
    .toList();

// Single combined regex for heading text matching in isLikelyContent
final RegExp navigationHeadingPattern = RegExp(
    navigationIndicators
        .map((i) => i.replaceAll(RegExp(r'\s+'), r'\s+'))
        .join('|'),
    caseSensitive: false);

// Table of contents heading labels — excluded from heading wrapper protection
final RegExp tocHeadingPattern = RegExp(
    r'^(?:table of )?contents$|^on this page$|^in this (?:article|guide|post)$',
    caseSensitive: false);

// Date pattern for content scoring (extended with year)
final RegExp contentDatePattern = RegExp(
    r'\b(?:(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\s+\d{1,2},?\s+\d{4}|\d{1,2}(?:st|nd|rd|th)?\s+(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*,?\s+\d{4})\b',
    caseSensitive: false);

// Author attribution pattern for content scoring
final RegExp contentAuthorPattern = RegExp(
    r'\b(?:by|written by|author:)\s+[A-Za-z\s]+\b',
    caseSensitive: false);

// Classes that indicate non-content these are elements are
// not removed, but lower the score
const List<String> nonContentPatterns = [
  'advert',
  'ad-',
  'ads',
  'banner',
  'cookie',
  'copyright',
  'footer',
  'header',
  'homepage',
  'menu',
  'nav',
  'newsletter',
  'popular',
  'privacy',
  'recommended',
  'related',
  'rights',
  'share',
  'sidebar',
  'social',
  'sponsored',
  'subscribe',
  'terms',
  'trending',
  'widget',
];

class ContentScore {
  ContentScore(this.score, this.element);

  double score;
  Element element;
}

/// JS `parseInt` for leading integer digits.
int _parseIntValue(String? value) {
  if (value == null) return 0;
  final match = RegExp(r'^\s*([+-]?\d+)').firstMatch(value);
  return match == null ? 0 : int.parse(match.group(1)!);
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

class ContentScorer {
  static double scoreElement(Element element) {
    var score = 0.0;

    // Text density
    final text = element.text;
    final words = countWords(text);
    score += words;

    // Paragraph ratio
    final paragraphs = element.getElementsByTagName('p').length;
    score += paragraphs * 10;

    // Comma counting — prose text has commas, navigation doesn't
    final commas = text.split(',').length - 1;
    score += commas;

    // Image ratio (penalize high image density)
    final images = element.getElementsByTagName('img').length;
    final imageDensity = images / (words == 0 ? 1 : words);
    score -= imageDensity * 3;

    // Position bonus (center/right elements)
    try {
      final style = element.getAttribute('style') ?? '';
      final align = element.getAttribute('align') ?? '';
      final isRightSide = style.contains('float: right') ||
          style.contains('text-align: right') ||
          align == 'right';
      if (isRightSide) score += 5;
    } catch (e) {
      // Ignore position if we can't get style
    }

    // Content indicators
    final hasDate = contentDatePattern.hasMatch(text);
    if (hasDate) score += 10;

    final hasAuthor = contentAuthorPattern.hasMatch(text);
    if (hasAuthor) score += 10;

    // Check for common content classes/attributes
    final className = getClassName(element).toLowerCase();
    if (className.contains('content') ||
        className.contains('article') ||
        className.contains('post')) {
      score += 15;
    }

    // Check for footnotes/references
    final hasFootnotes = element.querySelector(FOOTNOTE_INLINE_REFERENCES);
    if (hasFootnotes != null) score += 10;

    final hasFootnotesList = element.querySelector(FOOTNOTE_LIST_SELECTORS);
    if (hasFootnotesList != null) score += 10;

    // Check for nested tables (penalize)
    final nestedTables = element.getElementsByTagName('table').length;
    score -= nestedTables * 5;

    // Additional scoring for table cells
    if (element.tagName.toLowerCase() == 'td') {
      // Table cells get a bonus for being in the main content area
      final parentTable = closestElementOf(element, 'table');
      if (parentTable != null) {
        // Only favor cells in tables that look like old-style content layouts
        final tableWidth = _parseIntValue(parentTable.getAttribute('width'));
        final tableAlign = parentTable.getAttribute('align') ?? '';
        final tableClass = getClassName(parentTable).toLowerCase();
        final isTableLayout =
            tableWidth > 400 || // Common width for main content tables
                tableAlign == 'center' ||
                tableClass.contains('content') ||
                tableClass.contains('article');

        if (isTableLayout) {
          // Additional checks to ensure this is likely the main content cell
          final allCells = parentTable.getElementsByTagName('td').toList();
          final cellIndex = allCells.indexOf(element);
          final isCenterCell = cellIndex > 0 && cellIndex < allCells.length - 1;

          if (isCenterCell) {
            score += 10;
          }
        }
      }
    }

    // Link density as a multiplier — scales the score down proportionally
    // rather than applying a fixed penalty. Capped at 0.5 reduction to
    // avoid over-penalizing link-heavy content like blog index pages.
    final linkElements = element.getElementsByTagName('a');
    var linkTextLength = 0;
    for (var i = 0; i < linkElements.length; i++) {
      linkTextLength += linkElements[i].text.length;
    }
    final textLength = text.isEmpty ? 1 : text.length;
    final rawLinkDensity = linkTextLength / textLength;
    final linkDensity = rawLinkDensity < 0.5 ? rawLinkDensity : 0.5;
    score *= (1 - linkDensity);

    return score;
  }

  static Element? findBestElement(List<Element> elements, [int minScore = 50]) {
    Element? bestElement;
    var bestScore = 0.0;

    for (final element in elements) {
      final score = scoreElement(element);
      if (score > bestScore) {
        bestScore = score;
        bestElement = element;
      }
    }

    return bestScore > minScore ? bestElement : null;
  }

  /// Scores blocks based on their content and structure
  /// and removes those that are likely not content.
  static void scoreAndRemove(Document doc,
      [bool debug = false,
      List<DebugRemoval>? debugRemovals,
      Element? mainContent]) {
    final startTime = DateTime.now().millisecondsSinceEpoch;

    // Track all elements to be removed
    final elementsToRemove = <Element, double>{};

    // Get all block elements
    final blockElements =
        doc.querySelectorAll(BLOCK_ELEMENTS_SELECTOR).toList();

    // Process each block element
    for (final element in blockElements) {
      // Skip elements that are already marked for removal
      if (elementsToRemove.containsKey(element)) {
        continue;
      }

      // Skip ancestors of mainContent to avoid disconnecting it
      if (mainContent != null && _containsNode(element, mainContent)) {
        continue;
      }

      // Skip elements inside code blocks — they are code structure, not page navigation
      if (closestElementOf(element, 'pre') != null) {
        continue;
      }

      // Skip elements inside defuddle extractor output
      if (closestElementOf(element, '[data-defuddle]') != null) {
        continue;
      }

      // Skip elements inside table cells — a cell's content is structural, not a
      // standalone navigation block, and removing individual cells leaves the table
      // malformed. The table element itself is still scored as a whole, so genuine
      // navigation tables are still removed. Common-word navigation indicators such
      // as "header" otherwise strip legitimate cells (e.g. cppreference's
      // "Defined in header <cstddef>" declaration rows, #284).
      if (closestElementOf(element, 'td, th') != null) {
        continue;
      }

      // Skip elements that are likely to be content
      if (isLikelyContent(element)) {
        continue;
      }

      // Score the element based on various criteria
      final score = scoreNonContentBlock(element);

      // If the score is below the threshold, mark for removal
      if (score < 0) {
        elementsToRemove[element] = score;
      }
    }

    // Remove all collected elements in a single pass
    elementsToRemove.forEach((el, score) {
      if (debug && debugRemovals != null) {
        debugRemovals.add(DebugRemoval(
          step: 'scoreAndRemove',
          reason: 'score: $score',
          text: textPreview(el),
        ));
      }
      el.remove();
    });

    final endTime = DateTime.now().millisecondsSinceEpoch;
    logDebug(debug, 'Removed non-content blocks:', [
      'count: ${elementsToRemove.length}',
      'processingTime: ${(endTime - startTime)}ms',
    ]);
  }

  /// Determines if an element is likely to be content based on its structure and attributes.
  static bool isLikelyContent(Element element) {
    // Check if the element has a role that indicates content
    final role = element.getAttribute('role');
    if (role != null && ['article', 'main', 'contentinfo'].contains(role)) {
      return true;
    }

    // Check if the element has a class or id that indicates content
    final className = getClassName(element).toLowerCase();
    final id = element.id.toLowerCase();

    for (final indicator in contentIndicators) {
      if (className.contains(indicator) || id.contains(indicator)) {
        return true;
      }
    }

    // Elements containing code blocks, tables, or figures are likely content
    if (element.querySelector('pre, table, figure, picture') != null) {
      return true;
    }

    final text = element.text;
    final words = countWords(text);

    // Heading wrappers — elements whose only content is a heading tag
    // (common in page builders like Elementor). These are section headings,
    // not widgets, even if the wrapper class contains "widget".
    // Exclude navigation headings (e.g. "Related articles") and ToC labels.
    final headingChild = element.querySelector('h1, h2, h3, h4, h5, h6');
    if (headingChild != null) {
      final headingText = headingChild.text.trim();
      if (headingText.isNotEmpty && headingText == text.trim()) {
        final headingLower = headingText.toLowerCase();
        if (!navigationHeadingPattern.hasMatch(headingLower) &&
            !tocHeadingPattern.hasMatch(headingLower)) {
          return true;
        }
      }
    }

    // Check for headings that signal non-content sections (e.g. "Related articles")
    // even if the element has enough text/paragraphs to otherwise look like content.
    // Skip very large elements (1000+ words) as they are likely page-level wrappers.
    // Also skip elements that contain a non-navigation <h1>: the page title
    // marks an article wrapper, and a "Comments" or "Related" subsection inside
    // it is scored as its own block. Otherwise a short article body is removed
    // together with its trailing comments section (#460).
    if (words < 1000) {
      final headings = element.querySelectorAll('h1, h2, h3, h4, h5, h6');
      var hasNavigationHeading = false;
      var hasTitleHeading = false;
      for (var i = 0; i < headings.length; i++) {
        final headingText = headings[i].text.toLowerCase().trim();
        if (navigationHeadingPattern.hasMatch(headingText)) {
          hasNavigationHeading = true;
        } else if (headingText.isNotEmpty &&
            headings[i].tagName.toLowerCase() == 'h1') {
          hasTitleHeading = true;
        }
      }
      if (hasTitleHeading) {
        hasNavigationHeading = false;
      }

      if (hasNavigationHeading) {
        if (words < 200) {
          return false;
        }
        // Larger sections (e.g. card grids) are also non-content
        // if they have high link density
        final linkCount = element.getElementsByTagName('a').length;
        final linkDensity = linkCount / (words == 0 ? 1 : words);
        if (linkDensity > 0.2) {
          return false;
        }
      }
    }

    // Article card listing detection: blocks with many headings and images
    // but very little prose per heading are likely article card grids
    // (e.g. "related articles", "more stories"), not single-article content.
    // Also checked in scoreNonContentBlock as a score penalty for elements
    // that pass the content checks above but still look like card grids.
    if (isCardGrid(element, words)) {
      return false;
    }

    // Small elements containing social media profile links are likely
    // author bios or social widgets, not article content.
    if (words < 80) {
      final links = element.getElementsByTagName('a');
      for (var i = 0; i < links.length; i++) {
        final href = (links[i].getAttribute('href') ?? '').toLowerCase();
        if (socialProfilePattern.hasMatch(href)) {
          return false;
        }
      }
    }

    final paragraphs = element.getElementsByTagName('p').length;
    final listItems = element.getElementsByTagName('li').length;
    final contentBlocks = paragraphs + listItems;

    // If the element has a significant amount of text and paragraphs/list items, it's likely content
    if (words > 50 && contentBlocks > 1) {
      return true;
    }

    // Check for elements with significant text content, even if they don't have many paragraphs
    if (words > 100) {
      return true;
    }

    // Check for elements with text content and some paragraphs/list items
    if (words > 30 && contentBlocks > 0) {
      return true;
    }

    // Prose text with sentence-ending punctuation and low link density is
    // likely content even without <p> tags (e.g. transcript segments using divs/spans)
    if (words >= 10 && RegExp(r'[.?!]').hasMatch(text)) {
      final linkCount = element.getElementsByTagName('a').length;
      final linkDensity = linkCount / words;
      if (linkDensity < 0.1) {
        return true;
      }
    }

    return false;
  }

  /// Scores a block element based on various criteria to determine if it's likely not content.
  /// Returns a negative score if the element is likely not content, a positive score if it is.
  static double scoreNonContentBlock(Element element) {
    // Skip footnote list elements and their descendants
    try {
      if (matchesSafe(element, FOOTNOTE_LIST_SELECTORS) ||
          element.querySelector(FOOTNOTE_LIST_SELECTORS) != null ||
          closestElementOf(element, FOOTNOTE_LIST_SELECTORS) != null) {
        return 0;
      }
    } catch (e) {
      // ignore
    }

    var score = 0.0;

    // Get text content
    final text = element.text;
    final words = countWords(text);

    // Skip very small elements
    if (words < 3) {
      return 0;
    }

    // Comma counting — prose has commas, navigation/boilerplate doesn't.
    // This counterbalances negative signals from navigation indicators.
    final commas = text.split(',').length - 1;
    score += commas;

    final textLower = text.toLowerCase();
    var indicatorMatches = 0;
    for (final regex in navigationIndicatorRegexes) {
      if (regex.hasMatch(textLower)) {
        indicatorMatches++;
      }
    }
    score -= indicatorMatches * 10;

    // Check for high link density (navigation)
    final linkElements = element.getElementsByTagName('a');
    final links = linkElements.length;
    final linkDensity = links / (words == 0 ? 1 : words);
    if (linkDensity > 0.5) {
      score -= 15;
    }

    // Check for high link text ratio (e.g. card groups, nav sections)
    // Requires multiple links to avoid penalizing content paragraphs
    // that happen to be wrapped in a single link
    if (links > 1 && words < 80) {
      var linkTextLength = 0;
      for (var i = 0; i < linkElements.length; i++) {
        linkTextLength += linkElements[i].text.length;
      }
      final totalTextLength = text.length;
      if (totalTextLength > 0 && linkTextLength / totalTextLength > 0.8) {
        score -= 15;
      }
    }

    // Check for list structure (navigation)
    final lists = element.getElementsByTagName('ul').length +
        element.getElementsByTagName('ol').length;
    if (lists > 0 && links > lists * 3) {
      score -= 10;
    }

    // Check for social media profile links (author bios, social widgets)
    if (words < 80) {
      final elLinks = element.getElementsByTagName('a');
      for (var i = 0; i < elLinks.length; i++) {
        final href = (elLinks[i].getAttribute('href') ?? '').toLowerCase();
        if (socialProfilePattern.hasMatch(href)) {
          score -= 15;
          break;
        }
      }
    }

    // Penalize very small blocks that look like standalone author bylines with dates
    // e.g. "By Author Name · March 4, 2026". Requires both an author attribution
    // and a date to avoid false positives.
    if (words < 15) {
      if (bylinePattern.hasMatch(text) && datePattern.hasMatch(text)) {
        score -= 10;
      }
    }

    // Penalize blocks that look like article card grids
    if (isCardGrid(element, words)) {
      score -= 15;
    }

    // Check for specific class patterns that indicate non-content
    final className = getClassName(element).toLowerCase();
    final id = element.id.toLowerCase();

    for (final pattern in nonContentPatterns) {
      if (className.contains(pattern) || id.contains(pattern)) {
        score -= 8;
      }
    }

    return score;
  }

  /// Detects article card grids: blocks with 3+ headings and 2+ images
  /// but very little prose per heading.
  static bool isCardGrid(Element element, int words) {
    if (words < 3 || words >= 500) return false;
    final headings = element.querySelectorAll('h2, h3, h4');
    if (headings.length < 3) return false;
    final images = element.querySelectorAll('img');
    if (images.length < 2) return false;
    var headingWordCount = 0;
    for (var i = 0; i < headings.length; i++) {
      headingWordCount += countWords(headings[i].text);
    }
    final prosePerHeading = (words - headingWordCount) / headings.length;
    return prosePerHeading < 20;
  }
}
