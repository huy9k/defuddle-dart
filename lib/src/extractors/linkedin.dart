/// LinkedIn extractor. Port of `src/extractors/linkedin.ts`.
library;

import 'package:html/dom.dart';

import '../types.dart';
import '../utils/comments.dart';
import '../utils/dom.dart';
import 'base.dart';

/// True if [child] is a descendant of (or equal to) [parent].
bool _isDescendant(Node parent, Node child) {
  Node? current = child;
  while (current != null) {
    if (identical(current, parent)) return true;
    current = current.parentNode;
  }
  return false;
}

/// Replace [el] with all of its child nodes.
void _unwrap(Element el) {
  final parent = el.parentNode;
  if (parent == null) return;
  final index = parent.nodes.indexOf(el);
  final children = el.nodes.toList();
  el.remove();
  for (var i = 0; i < children.length; i++) {
    final child = children[i];
    child.remove();
    parent.nodes.insert(index + i, child);
  }
}

class LinkedInExtractor extends BaseExtractor {
  LinkedInExtractor(
    Document document,
    String url, {
    Object? schemaOrgData,
    ExtractorOptions? options,
  })  : _postArticle =
            document.querySelector('[role="article"].feed-shared-update-v2'),
        super(document, url, schemaOrgData: schemaOrgData, options: options);

  final Element? _postArticle;

  @override
  bool canExtract() => _postArticle != null;

  @override
  ExtractorResult extract() {
    final postContent = _getPostContent();
    final comments = options?.includeReplies != false ? _extractComments() : '';
    final contentHtml = buildContentHtml('linkedin', postContent, comments);

    final author = _getAuthorName();
    final description = _createDescription();

    return ExtractorResult(
      content: contentHtml,
      contentHtml: contentHtml,
      extractedContent: {
        'postUrn': _postArticle?.getAttribute('data-urn') ?? '',
      },
      variables: {
        'title': postTitle(author, 'LinkedIn'),
        'author': author,
        'site': 'LinkedIn',
        'description': description,
      },
    );
  }

  String _getPostContent() {
    if (_postArticle == null) return '';

    // Get the main post text — only from the top-level commentary, not from a
    // quoted/reposted post nested inside.
    final quotedWrapper = _postArticle
        .querySelector('.feed-shared-update-v2__update-content-wrapper');
    final textEl = _postArticle.querySelector(
        '.update-components-text.update-components-update-v2__commentary');
    final text = (textEl != null &&
            (quotedWrapper == null || !_isDescendant(quotedWrapper, textEl)))
        ? _cleanTextContent(textEl)
        : '';

    final images = _extractImages();
    final video = _extractVideo();
    final quotedPost = _extractQuotedPost(quotedWrapper);

    var html = '';
    if (text.isNotEmpty) html += text;
    if (images.isNotEmpty) html += '\n$images';
    if (video.isNotEmpty) html += '\n$video';
    if (quotedPost.isNotEmpty) html += '\n$quotedPost';

    return html;
  }

  /// Get visible text from an element, stripping screen-reader duplicates and
  /// optionally additional selectors (e.g. badges).
  String _getVisibleText(Element el, [String? alsoRemove]) {
    final clone = el.cloneNode(true);
    final selector = alsoRemove != null
        ? '.visually-hidden, $alsoRemove'
        : '.visually-hidden';
    for (final e in clone.querySelectorAll(selector)) {
      e.remove();
    }
    return clone.text.trim();
  }

  String _cleanTextContent(Element el) {
    final clone = el.cloneNode(true);

    // Remove screen-reader-only duplicates and UI elements.
    for (final e in clone.querySelectorAll(
        '.visually-hidden, .feed-shared-inline-show-more-text__see-more-less-toggle')) {
      e.remove();
    }

    // Clean up links: keep href and text, strip LinkedIn's internal attributes.
    for (final link in clone.querySelectorAll('a').toList()) {
      final href = link.getAttribute('href') ?? '';
      final text = link.text.trim();
      if (href.isNotEmpty && text.isNotEmpty) {
        final cleanLink = document.createElement('a');
        cleanLink.setAttribute('href', href);
        cleanLink.appendChild(Text(text));
        link.replaceWith(cleanLink);
      } else {
        link.replaceWith(Text(link.text));
      }
    }

    // Unwrap all spans and divs (keep their content).
    for (final el in clone.querySelectorAll('span, div').toList()) {
      _unwrap(el);
    }

    var html = serializeHTML(clone).trim();

    // Strip HTML comments.
    html = html.replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '');

    // Split on double <br> or double newline for paragraphs.
    final paragraphs = html
        .split(RegExp(r'(?:<br\s*\/?>\s*){2,}|\n{2,}'))
        .map((p) => p
            .replaceAll(RegExp(r'<br\s*\/?>'), ' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim())
        .where((p) => p.isNotEmpty)
        .toList();

    return paragraphs.map((p) => '<p>$p</p>').join('\n');
  }

  String _extractQuotedPost(Element? wrapper) {
    if (wrapper == null) return '';

    final actorTitle = wrapper.querySelector('.update-components-actor__title');
    final authorName = actorTitle != null
        ? _getVisibleText(actorTitle,
            '.update-components-actor__supplementary-actor-info, .text-view-model__verified-icon')
        : '';

    // Get date from sub-description (e.g. "1w • 🌐").
    final subDesc =
        wrapper.querySelector('.update-components-actor__sub-description');
    var date = '';
    if (subDesc != null) {
      final visible = subDesc.querySelector('[aria-hidden="true"]');
      final raw = ((visible ?? subDesc).text).trim();
      final match = RegExp(r'^(\d+\w+)').firstMatch(raw);
      date = match != null ? match[1]! : '';
    }

    final textEl = wrapper.querySelector(
        '.update-components-text.update-components-update-v2__commentary');
    final content = textEl != null ? _cleanTextContent(textEl) : '';

    final linkEl = wrapper.querySelector(
        'a.update-components-mini-update-v2__link-to-details-page');
    final postUrl = linkEl?.getAttribute('href') ?? '';
    final url = postUrl.isNotEmpty
        ? (postUrl.startsWith('http')
                ? postUrl
                : 'https://www.linkedin.com$postUrl')
            .split('?')
            .first
        : '';

    return buildQuotedPost(QuotedPostData(
      author: authorName.isEmpty ? null : authorName,
      date: date.isEmpty ? null : date,
      content: content,
      url: url.isEmpty ? null : url,
    ));
  }

  String _extractImages() {
    if (_postArticle == null) return '';

    final images = <String>[];
    for (final img in _postArticle.querySelectorAll(
        '.update-components-image img, .feed-shared-image img')) {
      final src = img.getAttribute('src') ?? '';
      final alt = img.getAttribute('alt') ?? '';
      if (src.isNotEmpty &&
          !src.contains('profile-displayphoto') &&
          !src.contains('avm-avatar')) {
        images.add('<img src="${escapeHtml(src)}" alt="${escapeHtml(alt)}" />');
      }
    }

    return images.join('\n');
  }

  String _extractVideo() {
    if (_postArticle == null) return '';

    final video = _postArticle
        .querySelector('.update-components-linkedin-video video[poster]');
    if (video == null) return '';

    final poster = video.getAttribute('poster') ?? '';
    return '<img src="${escapeHtml(poster)}" alt="Video thumbnail" />';
  }

  String _extractComments() {
    if (_postArticle == null) return '';

    final commentData = <CommentData>[];

    final topLevelComments = _postArticle.querySelectorAll(
        'article.comments-comment-entity:not(.comments-comment-entity--reply)');

    for (final comment in topLevelComments) {
      final data = _extractCommentData(comment, 0);
      if (data != null) commentData.add(data);

      final replies = comment.querySelectorAll(
          '.comments-replies-list article.comments-comment-entity--reply');
      for (final reply in replies) {
        final replyData = _extractCommentData(reply, 1);
        if (replyData != null) commentData.add(replyData);
      }
    }

    return commentData.isNotEmpty ? buildCommentTree(commentData) : '';
  }

  CommentData? _extractCommentData(Element comment, int depth) {
    final author = comment
            .querySelector('.comments-comment-meta__description-title')
            ?.text
            .trim() ??
        '';
    if (author.isEmpty) return null;

    final textEl = comment.querySelector(
        '.comments-comment-entity__content .update-components-text');
    final content = textEl != null ? _cleanTextContent(textEl) : '';

    final timeEl = comment.querySelector('time.comments-comment-meta__data');
    final date = timeEl?.text.trim() ?? '';

    final profileLink =
        comment.querySelector('a.comments-comment-meta__description-container');
    final profileHref =
        profileLink?.getAttribute('href')?.split('?').first ?? '';
    var url = '';
    if (profileHref.isNotEmpty) {
      url = profileHref.startsWith('http')
          ? profileHref
          : 'https://www.linkedin.com$profileHref';
    }

    final reactionsEl = comment.querySelector(
        '.comments-comment-social-bar__reactions-count--cr span.v-align-middle');
    final reactions = reactionsEl?.text.trim() ?? '';

    return CommentData(
      author: author,
      date: date,
      content: content,
      depth: depth,
      score: reactions.isEmpty ? null : '$reactions reactions',
      url: url.isEmpty ? null : url,
    );
  }

  String _getAuthorName() {
    if (_postArticle == null) return '';
    final nameEl =
        _postArticle.querySelector('.update-components-actor__title');
    if (nameEl == null) return '';
    return _getVisibleText(
      nameEl,
      '.text-view-model__verified-icon, .update-components-actor__supplementary-actor-info',
    );
  }

  String _createDescription() {
    if (_postArticle == null) return '';

    // Skip text inside quoted posts, same as getPostContent.
    final quotedWrapper = _postArticle
        .querySelector('.feed-shared-update-v2__update-content-wrapper');
    final textEl = _postArticle.querySelector(
        '.update-components-text.update-components-update-v2__commentary');
    if (textEl == null ||
        (quotedWrapper != null && _isDescendant(quotedWrapper, textEl))) {
      return '';
    }

    final text = _getVisibleText(textEl);
    final limited = text.length > 140 ? text.substring(0, 140) : text;
    return limited.replaceAll(RegExp(r'\s+'), ' ');
  }
}
