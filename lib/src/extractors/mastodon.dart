/// Mastodon extractor. Port of `src/extractors/mastodon.ts`.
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

String _isoDate(String input) {
  try {
    return DateTime.parse(input).toUtc().toIso8601String().split('T').first;
  } catch (_) {
    return '';
  }
}

class MastodonExtractor extends BaseExtractor {
  MastodonExtractor(
    super.document,
    super.url, {
    super.schemaOrgData,
    super.options,
  }) {
    _mainPost = document.querySelector('.detailed-status__wrapper');

    final wrappers = selectAll(document, '.status__wrapper');
    _replyStatuses = wrappers
        .where((w) => w.querySelector('.status[data-id]') != null)
        .toList();
  }

  Element? _mainPost;
  List<Element> _replyStatuses = [];

  @override
  bool canExtract() {
    if (_mainPost == null) return false;

    if (document.querySelector('#mastodon') != null) return true;

    final initialState = document.querySelector('script#initial-state');
    if (initialState != null) {
      final text = initialState.tc;
      if (text.contains('mastodon/mastodon') || text.contains('"mastodon"')) {
        return true;
      }
    }

    final links = selectAll(document, 'link[rel="stylesheet"]');
    return links
        .any((link) => (link.getAttribute('href') ?? '').contains('mastodon'));
  }

  @override
  ExtractorResult extract() {
    final mainFullHandle = _getFullHandle(_mainPost!);
    final mainHandle = mainFullHandle.split('@')[0];
    final displayName = _getDisplayName(_mainPost!);

    // Consecutive self-replies at the start form the thread.
    final threadItems = <Element>[];
    final replyItems = <Element>[];
    var threadEnded = false;

    for (final status in _replyStatuses) {
      final handle = _getFullHandle(status).split('@')[0];
      if (!threadEnded && mainHandle.isNotEmpty && handle == mainHandle) {
        threadItems.add(status);
      } else {
        threadEnded = true;
        replyItems.add(status);
      }
    }

    final mainContent = _extractPostContent(_mainPost!);
    final threadParts =
        threadItems.map((item) => _extractPostContent(item)).toList();
    final allParts =
        [mainContent, ...threadParts].where((p) => p.isNotEmpty).toList();
    final postContent = allParts.join('\n<hr>\n');

    final comments =
        options?.includeReplies != false ? _extractComments(replyItems) : '';

    final contentHtml = buildContentHtml('mastodon', postContent, comments);
    final author = displayName.isNotEmpty ? displayName : '@$mainFullHandle';
    final description = _getDescription();
    final published = _getPublishedDate();
    final siteName = document
            .querySelector('meta[property="og:site_name"]')
            ?.getAttribute('content') ??
        '';
    final title =
        postTitle(author, siteName.isNotEmpty ? siteName : 'Mastodon');

    final variables = <String, String>{
      'title': title,
      'author': author,
      'site': siteName.isNotEmpty ? siteName : 'Mastodon',
      'description': description,
    };
    if (published.isNotEmpty) variables['published'] = published;

    return ExtractorResult(
      content: contentHtml,
      contentHtml: contentHtml,
      extractedContent: {'postAuthor': mainFullHandle},
      variables: variables,
    );
  }

  String _getFullHandle(Element container) {
    final account = container.querySelector('.display-name__account');
    final text = account?.tc.trim() ?? '';
    return text.replaceFirst(RegExp(r'^@'), '');
  }

  String _getDisplayName(Element container) {
    final name = container.querySelector('.display-name__html');
    if (name == null) return '';
    final clone = name.cloneNode(true);
    _replaceEmojiImages(clone);
    return clone.tc.trim();
  }

  String _getReplyDate(Element wrapper) {
    final time = wrapper.querySelector('time[datetime]');
    if (time == null) return '';
    return _isoDate(time.getAttribute('datetime') ?? '');
  }

  String _getReplyPermalink(Element wrapper) {
    final link = wrapper.querySelector('a.status__relative-time[href]');
    if (link == null) return '';
    final href = link.getAttribute('href') ?? '';
    if (href.isEmpty) return '';

    try {
      final base = Uri.parse(url);
      return href.startsWith('http') ? href : '${base.origin}$href';
    } catch (_) {
      return href;
    }
  }

  String _getPublishedDate() {
    final meta = document.querySelector('meta[property="og:published_time"]');
    if (meta != null) {
      final content = meta.getAttribute('content') ?? '';
      final date = _isoDate(content);
      if (date.isNotEmpty) return date;
    }

    final mainPost = _mainPost;
    if (mainPost != null) {
      final time = mainPost.querySelector('time[datetime]');
      if (time != null) {
        return _isoDate(time.getAttribute('datetime') ?? '');
      }
    }

    return '';
  }

  String _getDescription() {
    final mainPost = _mainPost;
    if (mainPost == null) return '';
    final textEl = mainPost.querySelector('.status__content__text');
    if (textEl == null) return '';
    var result = textEl.tc.trim();
    if (result.length > 140) result = result.substring(0, 140);
    return result.replaceAll(RegExp(r'\s+'), ' ');
  }

  String _extractPostContent(Element container) {
    final parts = <String>[];

    final text =
        _extractTextContent(container.querySelector('.status__content'));
    if (text.isNotEmpty) parts.add(text);

    final images = _extractImages(container);
    if (images.isNotEmpty) parts.add(images);

    final card = _extractLinkCard(container);
    if (card.isNotEmpty) parts.add(card);

    return parts.join('\n');
  }

  String _extractTextContent(Element? contentEl) {
    if (contentEl == null) return '';

    final textEl = contentEl.querySelector('.status__content__text');
    if (textEl == null) return '';

    final clone = textEl.cloneNode(true);

    _replaceEmojiImages(clone);

    // Mastodon uses invisible spans to hide parts of displayed URLs.
    for (final el in selectAll(clone, 'span.invisible')) {
      el.remove();
    }

    // Unwrap remaining spans (ellipsis, mention wrappers, etc.).
    for (final el in selectAll(clone, 'span')) {
      _unwrap(el);
    }

    return clone.innerHTML.trim();
  }

  /// Replace emoji `<img>` tags with their alt text (emoji or :shortcode:).
  void _replaceEmojiImages(Element container) {
    for (final img in selectAll(container, 'img.emojione')) {
      final alt = img.getAttribute('alt') ?? '';
      if (alt.isNotEmpty) {
        img.replaceWith(Text(alt));
      } else {
        img.remove();
      }
    }
  }

  String _extractImages(Element container) {
    final gallery = container.querySelector('.media-gallery');
    if (gallery == null) return '';

    final images = <String>[];
    for (final link in selectAll(gallery, '.media-gallery__item-thumbnail')) {
      final href = link.getAttribute('href') ?? '';
      final img = link.querySelector('img');
      final alt = img?.getAttribute('alt') ?? '';

      if (href.isNotEmpty) {
        images
            .add('<img src="${escapeHtml(href)}" alt="${escapeHtml(alt)}" />');
      }
    }

    return images.join('\n');
  }

  String _extractLinkCard(Element container) {
    final card = container.querySelector('a.status-card[href]');
    if (card == null) return '';

    final href = card.getAttribute('href') ?? '';
    final title = card.querySelector('.status-card__title')?.tc.trim() ?? '';
    final description =
        card.querySelector('.status-card__description')?.tc.trim() ?? '';
    final img = card.querySelector('.status-card__image-image');

    if (title.isEmpty && href.isEmpty) return '';

    var html = '';
    if (img != null) {
      final src = img.getAttribute('src') ?? '';
      if (src.isNotEmpty) {
        html +=
            '<a href="${escapeHtml(href)}"><img src="${escapeHtml(src)}" alt="${escapeHtml(title)}" /></a>\n';
      }
    }
    html +=
        '<p><a href="${escapeHtml(href)}">${escapeHtml(title.isNotEmpty ? title : href)}</a></p>';
    if (description.isNotEmpty) {
      html += '\n<p>${escapeHtml(description)}</p>';
    }

    return html;
  }

  String _extractComments(List<Element> replyItems) {
    if (replyItems.isEmpty) return '';

    var currentDepth = 0;

    final commentData = <CommentData>[];
    for (var index = 0; index < replyItems.length; index++) {
      final wrapper = replyItems[index];
      final handle = _getFullHandle(wrapper);
      final displayName = _getDisplayName(wrapper);
      final content = _extractPostContent(wrapper);
      final date = _getReplyDate(wrapper);
      final permalink = _getReplyPermalink(wrapper);

      // status--first-in-thread = new top-level reply (depth 0);
      // otherwise = sub-reply (increment depth).
      final statusEl = wrapper.querySelector('.status--first-in-thread');
      if (statusEl != null || index == 0) {
        currentDepth = 0;
      } else {
        currentDepth++;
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
}

extension _TextExt on Node {
  /// `.textContent()` as a non-null string.
  String get tc => textContent() ?? '';
}
