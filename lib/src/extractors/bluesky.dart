/// Bluesky extractor. Port of `src/extractors/bluesky.ts`.
library;

import 'package:html/dom.dart';

import '../types.dart';
import '../utils/comments.dart';
import '../utils/dom.dart';
import 'base.dart';

/// Replace [el] with all of its child nodes, preserving order.
void _unwrap(Element el) {
  final parent = el.parentNode;
  if (parent == null) return;
  for (final child in el.nodes.toList()) {
    child.remove();
    parent.insertBefore(child, el);
  }
  el.remove();
}

class BlueskyExtractor extends BaseExtractor {
  BlueskyExtractor(
    super.document,
    super.url, {
    super.schemaOrgData,
    super.options,
  }) {
    _threadScreen = document.querySelector('[data-testid="postThreadScreen"]');
    if (_threadScreen != null) {
      _postItems =
          selectAll(_threadScreen!, '[data-testid^="postThreadItem-by-"]');
    }
  }

  Element? _threadScreen;
  List<Element> _postItems = [];

  @override
  bool canExtract() => _postItems.isNotEmpty;

  @override
  ExtractorResult extract() {
    final mainHandle = _getHandle(_postItems[0]);

    // Consecutive posts by the main author form the thread; everything after
    // the first post by a different person is a reply.
    final threadItems = <Element>[];
    final replyItems = <Element>[];
    var threadEnded = false;

    for (final item in _postItems) {
      final handle = _getHandle(item);
      if (!threadEnded && handle == mainHandle) {
        threadItems.add(item);
      } else {
        threadEnded = true;
        replyItems.add(item);
      }
    }

    final postParts =
        threadItems.map((item) => _extractPostContent(item)).toList();
    final postContent = postParts.join('\n<hr>\n');

    final comments =
        options?.includeReplies != false ? _extractComments(replyItems) : '';

    final contentHtml = buildContentHtml('bluesky', postContent, comments);
    final author = '@$mainHandle';
    final displayName = _getDisplayName(_postItems[0]);
    final description = _createDescription(_postItems[0]);
    final published = _getPublishedDate();
    final title =
        postTitle(displayName.isNotEmpty ? displayName : author, 'Bluesky');

    final variables = <String, String>{
      'title': title,
      'author': displayName.isNotEmpty ? displayName : author,
      'site': 'Bluesky',
      'description': description,
    };
    if (published.isNotEmpty) variables['published'] = published;

    return ExtractorResult(
      content: contentHtml,
      contentHtml: contentHtml,
      extractedContent: {'postAuthor': mainHandle},
      variables: variables,
    );
  }

  String _extractComments(List<Element> replyItems) {
    if (replyItems.isEmpty) return '';

    var currentDepth = 0;
    final commentData = <CommentData>[];
    for (final item in replyItems) {
      final handle = _getHandle(item);
      final displayName = _getDisplayName(item);
      final content = _extractPostContent(item);
      final date = _getReplyDate(item);
      final permalink = _getPermalink(item);

      // Thread connector line in the top spacer area indicates this post is a
      // reply to the one above it (increment depth). No connector = top-level.
      if (_hasTopConnector(item)) {
        currentDepth++;
      } else {
        currentDepth = 0;
      }

      commentData.add(CommentData(
        author: displayName.isNotEmpty ? '$displayName @$handle' : '@$handle',
        date: date,
        content: content,
        depth: currentDepth,
        url: permalink.isNotEmpty ? permalink : null,
      ));
    }

    return buildCommentTree(commentData);
  }

  bool _hasTopConnector(Element item) {
    // The first child of a reply is the connector area (height: 12px). A 2px
    // wide div with a background-color means a thread line connects this post
    // to the one above.
    if (item.children.isEmpty) return false;
    final connector = item.children[0];
    for (final div in selectAll(connector, 'div')) {
      final style = div.getAttribute('style') ?? '';
      if (style.contains('width: 2px') && style.contains('background-color')) {
        return true;
      }
    }
    return false;
  }

  String _getHandle(Element item) {
    final testId = item.getAttribute('data-testid') ?? '';
    final match = RegExp(r'^postThreadItem-by-(.+)$').firstMatch(testId);
    return match != null ? match[1]! : '';
  }

  String _getDisplayName(Element item) {
    // Root post: avatar link has aria-label="{name}'s avatar".
    final avatarLink = item.querySelector('a[aria-label*="avatar"]');
    if (avatarLink != null) {
      final label = avatarLink.getAttribute('aria-label') ?? '';
      final match = RegExp(r"^(.+)'s avatar$").firstMatch(label);
      if (match != null) return match[1]!;
    }

    // Reply posts: first link to profile with text content.
    final profileLinks = selectAll(item, 'a[href^="/profile/"]');
    for (final link in profileLinks) {
      final text = link.tc.trim();
      if (text.isNotEmpty &&
          !text.startsWith('@') &&
          !text.contains('avatar') &&
          !text.contains('·')) {
        return text;
      }
    }

    return '';
  }

  String _getPublishedDate() {
    // Try twitter:value1 meta tag first (ISO date for root post).
    final metaTag = document.querySelector('meta[name="twitter:value1"]');
    if (metaTag != null) {
      final datetime = metaTag.getAttribute('content') ?? '';
      try {
        return DateTime.parse(datetime)
            .toUtc()
            .toIso8601String()
            .split('T')
            .first;
      } catch (_) {
        // Fall through.
      }
    }
    return '';
  }

  String _getReplyDate(Element item) {
    final timeLink = item.querySelector('a[href*="/post/"]');
    if (timeLink == null) return '';

    // aria-label format: "March 27, 2026 at 8:35 AM".
    final label = timeLink.getAttribute('aria-label') ?? '';
    if (label.isEmpty) return '';

    try {
      // Remove " at " so the date can parse.
      final parsed = DateTime.tryParse(label.replaceFirst(' at ', ' '));
      if (parsed != null) {
        return parsed.toUtc().toIso8601String().split('T').first;
      }
    } catch (_) {
      // Fall through.
    }

    return '';
  }

  String _getPermalink(Element item) {
    final link = item.querySelector('a[href*="/post/"]');
    if (link == null) return '';
    final href = link.getAttribute('href') ?? '';
    return href.startsWith('http') ? href : 'https://bsky.app$href';
  }

  String _extractPostContent(Element item) {
    final parts = <String>[];

    // Extract text from data-word-wrap div.
    final textDiv = item.querySelector('div[data-word-wrap="1"]');
    if (textDiv != null) {
      final text = _cleanText(textDiv);
      if (text.isNotEmpty) parts.add(text);
    }

    final images = _extractImages(item);
    if (images.isNotEmpty) parts.add(images);

    final card = _extractLinkCard(item);
    if (card.isNotEmpty) parts.add(card);

    final quoted = _extractQuotedPost(item);
    if (quoted.isNotEmpty) parts.add(quoted);

    return parts.join('\n');
  }

  String _cleanText(Element textDiv) {
    final clone = textDiv.cloneNode(true);

    // Clean up mention links: convert DID-based hrefs to readable URLs.
    for (final link in selectAll(clone, 'a[href*="/profile/"]')) {
      final text = link.tc.trim();
      final href = link.getAttribute('href') ?? '';
      if (text.startsWith('@')) {
        final handle = text.substring(1);
        final cleanLink = document.createElement('a');
        cleanLink.setAttribute('href', 'https://bsky.app/profile/$handle');
        cleanLink.text = text;
        link.replaceWith(cleanLink);
      } else if (href.startsWith('/profile/')) {
        link.setAttribute('href', 'https://bsky.app$href');
      }
    }

    // Clean external links: ensure absolute URLs.
    for (final link in selectAll(clone, 'a[href^="http"]')) {
      // Strip obfuscated classes but keep href and text.
      final href = link.getAttribute('href') ?? '';
      final text = link.tc.trim();
      final cleanLink = document.createElement('a');
      cleanLink.setAttribute('href', href);
      cleanLink.text = text;
      link.replaceWith(cleanLink);
    }

    // Unwrap all spans and divs (keep content).
    for (final el in selectAll(clone, 'span, div')) {
      _unwrap(el);
    }

    // Remove Unicode bidi markers that Bluesky adds around handles.
    var html = clone.innerHTML.trim();
    html = html.replaceAll(RegExp(r'[\u200E\u200F\u200B]'), '');
    // Collapse whitespace but preserve newlines for paragraph splitting.
    html = html.replaceAll(RegExp(r'[^\S\n]+'), ' ').trim();

    if (html.isEmpty) return '';

    // Split on newlines for paragraphs.
    final paragraphs = html
        .split(RegExp(r'\n+'))
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();

    return paragraphs.map((p) => '<p>$p</p>').join('\n');
  }

  String _extractImages(Element item) {
    final images = <String>[];

    // Content images use feed_thumbnail/feed_fullsize CDN paths.
    for (final img in selectAll(
        item, 'img[src*="/feed_thumbnail/"], img[src*="/feed_fullsize/"]')) {
      final src = img.getAttribute('src') ?? '';
      if (src.isEmpty) continue;
      final fullSrc = src.replaceFirst('/feed_thumbnail/', '/feed_fullsize/');
      images.add('<img src="${escapeHtml(fullSrc)}" alt="" />');
    }

    return images.join('\n');
  }

  String _extractLinkCard(Element item) {
    // Link cards are <a> elements with an aria-label (the title) containing a
    // bordered container with image + title + domain.
    final links = selectAll(item, 'a[aria-label][href^="http"]');
    for (final link in links) {
      // Skip simple inline links (no bordered container).
      final hasBorder = link.querySelector('div[style*="border"]');
      if (hasBorder == null) continue;

      final href = link.getAttribute('href') ?? '';
      final title = link.getAttribute('aria-label') ?? '';
      final img = link.querySelector('img');

      if (title.isNotEmpty) {
        var html = '';
        if (img != null) {
          final src = img.getAttribute('src') ?? '';
          html +=
              '<a href="${escapeHtml(href)}"><img src="${escapeHtml(src)}" alt="${escapeHtml(title)}" /></a>\n';
        }
        html += '<p><a href="${escapeHtml(href)}">${escapeHtml(title)}</a></p>';
        return html;
      }
    }

    return '';
  }

  String _extractQuotedPost(Element item) {
    // Quoted posts appear as embedded post cards.
    final embeds = selectAll(item, '[data-testid^="postThreadItem-by-"]');
    for (final embed in embeds) {
      if (embed == item) continue;

      final handle = _getHandle(embed);
      final displayName = _getDisplayName(embed);
      final textDiv = embed.querySelector('div[data-word-wrap="1"]');
      final text = textDiv != null ? _cleanText(textDiv) : '';

      return buildQuotedPost(QuotedPostData(
        author: displayName.isNotEmpty ? '$displayName @$handle' : '@$handle',
        content: text,
      ));
    }

    return '';
  }

  String _createDescription(Element item) {
    final textDiv = item.querySelector('div[data-word-wrap="1"]');
    if (textDiv == null) return '';
    var result =
        textDiv.tc.replaceAll(RegExp(r'[\u200E\u200F\u200B]'), '').trim();
    if (result.length > 140) result = result.substring(0, 140);
    return result.replaceAll(RegExp(r'\s+'), ' ');
  }
}

extension _TextExt on Node {
  /// `.textContent()` as a non-null string.
  String get tc => textContent() ?? '';
}
