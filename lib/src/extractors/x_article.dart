// ignore_for_file: constant_identifier_names
/// X Article extractor. Port of `src/extractors/x-article.ts`.
library;

import 'package:html/dom.dart';

import '../types.dart';
import '../utils/dom.dart';
import 'base.dart';

const Map<String, String> _SELECTORS = {
  'ARTICLE_READ_VIEW': '[data-testid="twitterArticleReadView"]',
  'ARTICLE_CONTAINER': '[data-testid="twitterArticleRichTextView"]',
  'TITLE': '[data-testid="twitter-article-title"]',
  'AUTHOR': '[itemprop="author"]',
  'AUTHOR_NAME': 'meta[itemprop="name"]',
  'AUTHOR_HANDLE': 'meta[itemprop="additionalName"]',
  'IMAGES': '[data-testid="tweetPhoto"] img',
  'DRAFT_PARAGRAPHS': '.longform-unstyled, .public-DraftStyleDefault-block',
  'BOLD_SPANS': 'span[style*="font-weight: bold"]',
  'DRAFT_ATTRIBUTES': '[data-offset-key]',
  'EMBEDDED_TWEET': '[data-testid="simpleTweet"]',
  'TWEET_TEXT': '[data-testid="tweetText"]',
  'USER_NAME': '[data-testid="User-Name"]',
  'CODE_BLOCK': '[data-testid="markdown-code-block"]',
  'HEADER_BLOCK': '[data-testid="longform-header"]',
};

/// True when [node] is [root] or one of its descendants.
bool _containsDescendant(Node root, Node? node) {
  var current = node;
  while (current != null) {
    if (current == root) return true;
    current = current.parentNode;
  }
  return false;
}

class XArticleExtractor extends BaseExtractor {
  XArticleExtractor(
    super.document,
    super.url, {
    super.schemaOrgData,
    super.options,
  }) {
    _articleContainer =
        document.querySelector(_SELECTORS['ARTICLE_CONTAINER']!);
  }

  late Element? _articleContainer;

  @override
  bool canExtract() => _articleContainer != null;

  @override
  ExtractorResult extract() {
    final title = _extractTitle();
    final author = _extractAuthor();
    final contentHtml = _extractContent();
    final description = _createDescription();

    return ExtractorResult(
      content: contentHtml,
      contentHtml: contentHtml,
      extractedContent: {
        'articleId': _getArticleId(),
      },
      variables: {
        'title': title,
        'author': author,
        'site': 'X (Twitter)',
        'description': description,
      },
    );
  }

  String _extractTitle() {
    final titleEl = document.querySelector(_SELECTORS['TITLE']!);
    final text = titleEl?.tc.trim() ?? '';
    return text.isNotEmpty ? text : 'Untitled X Article';
  }

  String _extractAuthor() {
    final authorContainer = document.querySelector(_SELECTORS['AUTHOR']!);
    if (authorContainer == null) return _getAuthorFromUrl();

    final name = authorContainer
        .querySelector(_SELECTORS['AUTHOR_NAME']!)
        ?.getAttribute('content');
    final handle = authorContainer
        .querySelector(_SELECTORS['AUTHOR_HANDLE']!)
        ?.getAttribute('content');

    if (name != null &&
        name.isNotEmpty &&
        handle != null &&
        handle.isNotEmpty) {
      return '$name (@$handle)';
    }
    if (name != null && name.isNotEmpty) return name;
    if (handle != null && handle.isNotEmpty) return handle;
    return _getAuthorFromUrl();
  }

  String _getAuthorFromUrl() {
    // Match username before /article/ or /status/, excluding system paths.
    final match = RegExp(
      r'\/([a-zA-Z0-9_][a-zA-Z0-9_]{0,14})\/(article|status)\/\d+',
    ).firstMatch(url);
    return match != null ? '@${match[1]}' : _getAuthorFromOgTitle();
  }

  String _getAuthorFromOgTitle() {
    final ogTitle = document
            .querySelector('meta[property="og:title"]')
            ?.getAttribute('content') ??
        '';
    // Match patterns like "(4) Heinrich on X: ..." or "Heinrich on X: ...".
    final match =
        RegExp(r'^(?:\(\d+\)\s+)?(.+?)\s+on\s+X\s*:').firstMatch(ogTitle);
    return match != null ? match[1]!.trim() : 'Unknown';
  }

  String _getArticleId() {
    final match = RegExp(r'article\/(\d+)').firstMatch(url);
    return match != null ? match[1]! : '';
  }

  String _extractContent() {
    final container = _articleContainer;
    if (container == null) return '';

    final clone = container.cloneNode(true);
    _cleanContent(clone);

    final headerImage = _extractHeaderImage();
    return '<article class="x-article">$headerImage${serializeHTML(clone)}</article>';
  }

  String _extractHeaderImage() {
    final readView = document.querySelector(_SELECTORS['ARTICLE_READ_VIEW']!);
    if (readView == null) return '';

    final headerPhoto = readView.querySelector(_SELECTORS['IMAGES']!);
    if (headerPhoto == null) return '';

    if (_containsDescendant(_articleContainer!, headerPhoto)) return '';

    final src = headerPhoto.getAttribute('src');
    if (src == null || src.isEmpty) return '';

    final alt =
        headerPhoto.getAttribute('alt')?.replaceAll(RegExp(r'\s+'), ' ').trim();
    final resolvedAlt = (alt != null && alt.isNotEmpty) ? alt : 'Image';

    return '<img src="${escapeHtml(_upgradeImageSrc(src))}" alt="${escapeHtml(resolvedAlt)}">';
  }

  void _cleanContent(Element container) {
    // Convert complex elements first (before other transformations).
    _convertEmbeddedTweets(container);
    _convertCodeBlocks(container);
    _convertHeaders(container);
    _unwrapLinkedImages(container);
    _upgradeImageQuality(container);
    // Convert bold spans BEFORE paragraphs so formatting is preserved.
    _convertBoldSpans(container);
    _convertDraftParagraphs(container);
    _removeDraftAttributes(container);
    _repairSurrogatePairs(container);
  }

  void _convertEmbeddedTweets(Element container) {
    for (final tweet in selectAll(container, _SELECTORS['EMBEDDED_TWEET']!)) {
      final blockquote = document.createElement('blockquote');
      blockquote.className = 'embedded-tweet';

      // Extract author info.
      final userNameEl = tweet.querySelector(_SELECTORS['USER_NAME']!);
      final authorLinks =
          userNameEl != null ? selectAll(userNameEl, 'a') : <Element>[];
      final fullName = authorLinks.isNotEmpty ? authorLinks[0].tc.trim() : '';
      final handle = authorLinks.length > 1 ? authorLinks[1].tc.trim() : '';

      // Extract tweet text.
      final tweetTextEl = tweet.querySelector(_SELECTORS['TWEET_TEXT']!);
      final tweetText = tweetTextEl?.tc.trim() ?? '';

      // Build clean blockquote content.
      if (fullName.isNotEmpty || handle.isNotEmpty) {
        final cite = document.createElement('cite');
        cite.text = handle.isNotEmpty ? '$fullName $handle' : fullName;
        blockquote.appendChild(cite);
      }

      if (tweetText.isNotEmpty) {
        final p = document.createElement('p');
        p.text = tweetText;
        blockquote.appendChild(p);
      }

      tweet.replaceWith(blockquote);
    }
  }

  void _convertCodeBlocks(Element container) {
    for (final block in selectAll(container, _SELECTORS['CODE_BLOCK']!)) {
      final pre = block.querySelector('pre');
      final code = block.querySelector('code');
      if (pre == null || code == null) continue;

      // Extract language from class (e.g. "language-bash") or from span.
      var language = '';
      final langClass = RegExp(r'language-(\w+)').firstMatch(code.className);
      if (langClass != null) {
        language = langClass[1]!;
      } else {
        // Fallback: look for a language label in the block header.
        final langSpan = block.querySelector('span');
        language = langSpan?.tc.trim() ?? '';
      }

      // Create clean pre/code structure.
      final newPre = document.createElement('pre');
      final newCode = document.createElement('code');
      if (language.isNotEmpty) {
        newCode.setAttribute('data-lang', language);
        newCode.className = 'language-$language';
      }
      newCode.text = code.tc;
      newPre.appendChild(newCode);

      // Replace the entire block container.
      block.replaceWith(newPre);
    }
  }

  void _convertHeaders(Element container) {
    // X articles use h2/h3 but content may be nested in spans/divs.
    for (final header in selectAll(container, 'h1, h2, h3, h4, h5, h6')) {
      final level = header.tagName.toLowerCase();
      final text = header.tc.trim();
      if (text.isEmpty) continue;

      final newHeader = document.createElement(level);
      newHeader.text = text;
      header.replaceWith(newHeader);
    }
  }

  void _unwrapLinkedImages(Element container) {
    for (final img in selectAll(container, _SELECTORS['IMAGES']!)) {
      final anchor = closestElementOf(img, 'a');
      if (anchor == null || !_containsDescendant(container, anchor)) continue;

      final src = img.getAttribute('src') ?? '';
      final alt =
          img.getAttribute('alt')?.replaceAll(RegExp(r'\s+'), ' ').trim();
      final resolvedAlt = (alt != null && alt.isNotEmpty) ? alt : 'Image';

      final cleanImg = document.createElement('img');
      cleanImg.setAttribute('src', _upgradeImageSrc(src));
      cleanImg.setAttribute('alt', resolvedAlt);

      anchor.replaceWith(cleanImg);
    }
  }

  void _upgradeImageQuality(Element container) {
    for (final img in selectAll(container, _SELECTORS['IMAGES']!)) {
      final src = img.getAttribute('src');
      if (src == null || src.isEmpty) continue;
      img.setAttribute('src', _upgradeImageSrc(src));
    }
  }

  String _upgradeImageSrc(String src) {
    if (src.contains('&name=')) {
      return src.replaceFirst(RegExp(r'&name=\w+'), '&name=large');
    } else if (src.contains('?')) {
      return '$src&name=large';
    }
    return '$src?name=large';
  }

  void _convertDraftParagraphs(Element container) {
    for (final div in selectAll(container, _SELECTORS['DRAFT_PARAGRAPHS']!)) {
      final p = document.createElement('p');

      // Preserve formatting (strong, links, code) by processing children.
      void processNode(Node node) {
        if (node is Text) {
          p.appendChild(Text(node.tc));
        } else if (node is Element) {
          final tag = node.tagName.toLowerCase();

          if (tag == 'strong') {
            final strong = document.createElement('strong');
            strong.text = node.tc;
            p.appendChild(strong);
          } else if (tag == 'a') {
            final link = document.createElement('a');
            link.setAttribute('href', node.getAttribute('href') ?? '');
            link.text = node.tc;
            p.appendChild(link);
          } else if (tag == 'code') {
            final code = document.createElement('code');
            code.text = node.tc;
            p.appendChild(code);
          } else {
            // Recurse into other elements (spans, divs, etc.).
            for (final child in node.nodes.toList()) {
              processNode(child);
            }
          }
        }
      }

      for (final child in div.nodes.toList()) {
        processNode(child);
      }
      div.replaceWith(p);
    }
  }

  void _convertBoldSpans(Element container) {
    for (final span in selectAll(container, _SELECTORS['BOLD_SPANS']!)) {
      final strong = document.createElement('strong');
      strong.text = span.tc;
      span.replaceWith(strong);
    }
  }

  void _removeDraftAttributes(Element container) {
    for (final el in selectAll(container, _SELECTORS['DRAFT_ATTRIBUTES']!)) {
      el.removeAttribute('data-offset-key');
    }
  }

  void _repairSurrogatePairs(Element container) {
    final texts = <Text>[];
    void walk(Node node) {
      for (final child in node.nodes) {
        if (child is Text) {
          texts.add(child);
        } else {
          walk(child);
        }
      }
    }

    walk(container);

    Text? prev;
    for (final curr in texts) {
      if (prev != null) {
        final prevText = prev.data;
        final currText = curr.data;
        if (prevText.isNotEmpty && currText.isNotEmpty) {
          final lastCode = prevText.codeUnitAt(prevText.length - 1);
          final firstCode = currText.codeUnitAt(0);
          // High surrogate followed by low surrogate across a node boundary.
          if (lastCode >= 0xD800 &&
              lastCode <= 0xDBFF &&
              firstCode >= 0xDC00 &&
              firstCode <= 0xDFFF) {
            prev.data = prevText.substring(0, prevText.length - 1);
            curr.data = prevText.substring(prevText.length - 1) + currText;
          }
        }
      }
      prev = curr;
    }
  }

  String _createDescription() {
    final text = _articleContainer?.tc.trim() ?? '';
    return text.substring(0, text.length > 140 ? 140 : text.length) +
        (text.length > 140 ? '...' : '');
  }
}

extension _TextExt on Node {
  /// `.textContent()` as a non-null string.
  String get tc => textContent() ?? '';
}
