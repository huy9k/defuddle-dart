/// Threads extractor. Port of `src/extractors/threads.ts`.
library;

import 'dart:convert' as convert;

import 'package:html/dom.dart';

import '../types.dart';
import '../utils/comments.dart';
import '../utils/dom.dart';
import 'base.dart';

Map<Object?, Object?>? _map(Object? o) => o is Map ? o : null;
Object? _at(Object? o, String key) => o is Map ? o[key] : null;
String _s(Object? o) => o is String ? o : '';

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

class _ThreadsPost {
  _ThreadsPost({
    required this.username,
    required this.date,
    required this.permalink,
    required this.content,
    required this.element,
  });

  final String username;
  final String date;
  final String permalink;
  final String content;
  final Element element;
}

class _JsonPost {
  _JsonPost(this.username, this.text);

  final String username;
  final String text;
}

class ThreadsExtractor extends BaseExtractor {
  ThreadsExtractor(
    super.document,
    super.url, {
    super.schemaOrgData,
    super.options,
  }) {
    final all = selectAll(document, '[data-pagelet^="threads_post_page_"]');
    _pagelets = all
        .where((p) => p.querySelector('a[href^="/@"], time[datetime]') != null)
        .toList();

    // Fallback for server-rendered HTML (no pagelets, but a region with Threads
    // post content — identified by /@username links).
    if (_pagelets.isEmpty) {
      final region = document.querySelector('div[role="region"]');
      if (region != null && region.querySelector('a[href^="/@"]') != null) {
        _regionContainer = region;
      }
    }
  }

  List<Element> _pagelets = [];
  Element? _regionContainer;

  @override
  bool canExtract() => _pagelets.isNotEmpty || _regionContainer != null;

  @override
  ExtractorResult extract() {
    // Fallback: server-rendered HTML without pagelets.
    if (_pagelets.isEmpty && _regionContainer != null) {
      return _extractFromRegion(_regionContainer!);
    }

    final mainAuthor = _getUsername(_pagelets[0]);

    // Classify pagelets into thread posts (by main author) and replies.
    final threadPosts = <_ThreadsPost>[];
    final replyPosts = <List<_ThreadsPost>>[];
    var threadEnded = false;

    for (final pagelet in _pagelets) {
      final posts = _getPostsFromPagelet(pagelet);
      if (posts.isEmpty) continue;

      if (!threadEnded &&
          posts[0].username == mainAuthor &&
          posts.length == 1) {
        threadPosts.add(posts[0]);
      } else {
        threadEnded = true;
        replyPosts.add(posts);
      }
    }

    final postContent = threadPosts.map((p) => p.content).join('\n<hr>\n');

    final comments =
        options?.includeReplies != false ? _extractComments(replyPosts) : '';

    final contentHtml = buildContentHtml('threads', postContent, comments);
    final author = '@$mainAuthor';
    final description = _createDescription(
        threadPosts.isNotEmpty ? threadPosts[0].element : null);
    final title = postTitle(author, 'Threads');
    final published = threadPosts.isNotEmpty ? threadPosts[0].date : '';

    final variables = <String, String>{
      'title': title,
      'author': author,
      'site': 'Threads',
      'description': description,
    };
    if (published.isNotEmpty) variables['published'] = published;

    return ExtractorResult(
      content: contentHtml,
      contentHtml: contentHtml,
      extractedContent: {'postAuthor': mainAuthor},
      variables: variables,
    );
  }

  /// Extract from server-rendered HTML where post content is inside a
  /// `div[role="region"]` without pagelet wrappers.
  ExtractorResult _extractFromRegion(Element region) {
    final mainAuthor = _getUsername(region);
    if (mainAuthor.isEmpty) {
      return ExtractorResult(content: '', contentHtml: '');
    }
    final author = '@$mainAuthor';

    final postContent = _extractPostContent(region);

    final comments = options?.includeReplies != false
        ? _extractCommentsFromJson(mainAuthor)
        : '';

    final contentHtml = buildContentHtml('threads', postContent, comments);
    final description = _createDescription(region);
    final date = _getDate(region);

    final variables = <String, String>{
      'title': postTitle(author, 'Threads'),
      'author': author,
      'site': 'Threads',
      'description': description,
    };
    if (date.isNotEmpty) variables['published'] = date;

    return ExtractorResult(
      content: contentHtml,
      contentHtml: contentHtml,
      extractedContent: {'postAuthor': mainAuthor},
      variables: variables,
    );
  }

  /// Extract reply data from React hydration JSON scripts.
  String _extractCommentsFromJson(String mainAuthor) {
    final scripts = selectAll(document, 'script[type="application/json"]');

    final allPosts = <_JsonPost>[];
    final seen = <String>{};

    for (final script in scripts) {
      final raw = script.tc;
      if (RegExp(r'"text_fragments"').allMatches(raw).length < 2) continue;
      if (!raw.contains('"username"')) continue;

      try {
        final data = convert.jsonDecode(raw);
        for (final post in _findPostsInJson(data, 0)) {
          final key =
              '${post.username}:${post.text.substring(0, post.text.length > 80 ? 80 : post.text.length)}';
          if (seen.contains(key)) continue;
          seen.add(key);
          allPosts.add(post);
        }
      } catch (_) {
        // Skip unparseable scripts.
      }
    }

    if (allPosts.length < 2) return '';

    // First entry by the main author is the post itself — skip it.
    final commentData = <CommentData>[];
    var isFirstByMainAuthor = true;
    for (final post in allPosts) {
      if (isFirstByMainAuthor && post.username == mainAuthor) {
        isFirstByMainAuthor = false;
        continue;
      }
      commentData.add(CommentData(
        author: '@${post.username}',
        date: '',
        content: '<p>${escapeHtml(post.text)}</p>',
        depth: 0,
      ));
    }

    return commentData.isNotEmpty ? buildCommentTree(commentData) : '';
  }

  List<_JsonPost> _findPostsInJson(
    Object? obj,
    int depth, [
    List<_JsonPost>? results,
  ]) {
    results ??= [];
    if (depth > 35 || obj == null) return results;

    if (obj is Map) {
      final user = _map(_at(obj, 'user'));
      final username = _s(_at(user, 'username'));
      if (username.isNotEmpty) {
        final text = _extractTextFromJson(obj, 0);
        if (text != null && text.isNotEmpty) {
          results.add(_JsonPost(username, text));
        }
      }

      for (final entry in obj.entries) {
        if (entry.key == 'quoted_post') continue;
        _findPostsInJson(entry.value, depth + 1, results);
      }
    } else if (obj is List) {
      for (final item in obj) {
        _findPostsInJson(item, depth + 1, results);
      }
    }

    return results;
  }

  String? _extractTextFromJson(Object? obj, int depth) {
    if (depth > 10 || obj == null) return null;

    if (obj is Map) {
      final fragments = _at(_at(obj, 'text_fragments'), 'fragments');
      if (fragments is List) {
        return fragments.map((f) {
          final plaintext = _at(f, 'plaintext');
          if (plaintext is String && plaintext.isNotEmpty) return plaintext;
          final mention = _s(_at(_at(f, 'mention_fragment'), 'username'));
          if (mention.isNotEmpty) return '@$mention';
          final link = _s(_at(f, 'linkified_web_url'));
          if (link.isNotEmpty) return link;
          return '';
        }).join('');
      }
      for (final entry in obj.entries) {
        if (entry.key == 'quoted_post') continue;
        final result = _extractTextFromJson(entry.value, depth + 1);
        if (result != null && result.isNotEmpty) return result;
      }
    } else if (obj is List) {
      for (final item in obj) {
        final result = _extractTextFromJson(item, depth + 1);
        if (result != null && result.isNotEmpty) return result;
      }
    }
    return null;
  }

  List<_ThreadsPost> _getPostsFromPagelet(Element pagelet) {
    final containers = selectAll(pagelet, '[data-pressable-container]');
    final posts = <_ThreadsPost>[];

    for (final container in containers) {
      // Skip nested quoted posts (pressable inside another pressable).
      final parent = container.parentElement;
      if (parent != null &&
          closestElementOf(parent, '[data-pressable-container]') != null) {
        continue;
      }

      final username = _getUsername(container);
      if (username.isEmpty) continue;

      posts.add(_ThreadsPost(
        username: username,
        date: _getDate(container),
        permalink: _getPermalink(container),
        content: _extractPostContent(container),
        element: container,
      ));
    }

    return posts;
  }

  String _extractComments(List<List<_ThreadsPost>> replyPosts) {
    final commentData = <CommentData>[];

    for (final posts in replyPosts) {
      // Single post = top-level reply (depth 0).
      // Multiple posts = linear reply chain (depth 0, 1, 2, ...).
      for (var i = 0; i < posts.length; i++) {
        commentData.add(_toCommentData(
          posts[i],
          posts.length == 1 ? 0 : i,
        ));
      }
    }

    return commentData.isNotEmpty ? buildCommentTree(commentData) : '';
  }

  CommentData _toCommentData(_ThreadsPost post, int depth) {
    return CommentData(
      author: '@${post.username}',
      date: post.date,
      content: post.content,
      depth: depth,
      url: post.permalink.isNotEmpty ? post.permalink : null,
    );
  }

  String _getUsername(Element container) {
    final links = selectAll(container, 'a[href^="/@"][role="link"]');
    for (final link in links) {
      final text = link.tc.trim();
      if (text.isNotEmpty && !text.contains('profile picture')) return text;
    }

    // Fallback: extract from href.
    final firstLink = container.querySelector('a[href^="/@"]');
    if (firstLink != null) {
      final match =
          RegExp(r'/@([^/]+)').firstMatch(firstLink.getAttribute('href') ?? '');
      return match != null ? match[1]! : '';
    }

    return '';
  }

  String _getDate(Element container) {
    final timeEl = container.querySelector('time[datetime]');
    if (timeEl == null) return '';
    final datetime = timeEl.getAttribute('datetime') ?? '';
    try {
      return DateTime.parse(datetime)
          .toUtc()
          .toIso8601String()
          .split('T')
          .first;
    } catch (_) {
      return '';
    }
  }

  String _getPermalink(Element container) {
    final timeLink = container.querySelector('a[href*="/post/"]');
    if (timeLink == null) return '';
    final href = timeLink.getAttribute('href') ?? '';
    return href.startsWith('http') ? href : 'https://www.threads.com$href';
  }

  String _extractPostContent(Element container) {
    final parts = <String>[];

    final allSpans = selectAll(container, 'span[dir="auto"]');

    for (final span in allSpans) {
      if (closestElementOf(span,
              'a[href^="/@"], a[href*="/post/"], a[href*="l.threads.com"], time') !=
          null) {
        continue;
      }
      if (closestElementOf(span, '[role="button"]') != null) continue;

      final text = span.tc.trim();
      if (text.isEmpty ||
          text == 'Author' ||
          text == '·' ||
          text == 'Top' ||
          text == 'View activity') {
        continue;
      }
      if (RegExp(r'^\d{2}/\d{2}/\d{2}$').hasMatch(text) ||
          RegExp(r'^@?\w+/post/\w+$').hasMatch(text)) {
        continue;
      }

      final cleaned = _stripThreadNumber(text);
      if (cleaned.isEmpty) continue;

      final cleanedHtml = _cleanText(span);
      if (cleanedHtml.isNotEmpty) parts.add('<p>$cleanedHtml</p>');
    }

    final images = _extractImages(container);
    if (images.isNotEmpty) parts.add(images);

    final card = _extractLinkCard(container);
    if (card.isNotEmpty) parts.add(card);

    final quoted = _extractQuotedPost(container);
    if (quoted.isNotEmpty) parts.add(quoted);

    return parts.join('\n');
  }

  String _cleanText(Element span) {
    final clone = span.cloneNode(true);

    _removeThreadNumbers(clone);

    for (final link in selectAll(clone, 'a')) {
      final href = link.getAttribute('href') ?? '';
      final text = link.tc.trim();

      // Remove post permalink links entirely.
      if (RegExp(r'/@[\w.]+/post/').hasMatch(href)) {
        link.remove();
        continue;
      }

      final cleanLink = document.createElement('a');

      if (href.contains('l.threads.com')) {
        cleanLink.setAttribute('href', _unwrapRedirectUrl(href));
      } else if (href.startsWith('/@')) {
        final username = href.replaceFirst(RegExp(r'^/@'), '');
        cleanLink.setAttribute('href', 'https://www.threads.com/@$username');
        cleanLink.text = '@$username';
        link.replaceWith(cleanLink);
        continue;
      } else {
        cleanLink.setAttribute(
          'href',
          href.startsWith('http') ? href : 'https://www.threads.com$href',
        );
      }

      cleanLink.text = text;
      link.replaceWith(cleanLink);
    }

    for (final el in selectAll(clone, 'span, div')) {
      _unwrap(el);
    }

    var html = clone.innerHTML.trim();
    html = html.replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');
    html = html.replaceAll(RegExp(r'\s+'), ' ').trim();

    return html;
  }

  String _stripThreadNumber(String text) =>
      text.replaceFirst(RegExp(r'\s*\d+\s*/\s*\d+\s*$'), '').trim();

  void _removeThreadNumbers(Element container) {
    // Thread numbers are structured as separate spans in a div (e.g. "1" "/" "2").
    final divs = selectAll(container, 'div');
    for (final div in divs) {
      final text = div.tc.trim();
      if (RegExp(r'^\d+/\d+$').hasMatch(text) &&
          selectAll(div, 'span').length >= 2) {
        div.remove();
      }
    }
  }

  String _unwrapRedirectUrl(String href) {
    try {
      final actual = Uri.parse(href).queryParameters['u'];
      return actual != null && actual.isNotEmpty
          ? Uri.decodeComponent(actual)
          : href;
    } catch (_) {
      return href;
    }
  }

  String _extractImages(Element container) {
    final images = <String>[];

    for (final img in selectAll(container, 'img')) {
      final alt = img.getAttribute('alt') ?? '';
      final src = img.getAttribute('src') ?? '';
      if (alt.contains('profile picture') || src.isEmpty) continue;
      if (closestElementOf(img, 'a[href*="l.threads.com"]') != null) continue;
      final width = int.tryParse(img.getAttribute('width') ?? '0') ?? 0;
      if (width > 0 && width <= 48) continue;

      images.add('<img src="${escapeHtml(src)}" alt="${escapeHtml(alt)}" />');
    }

    return images.join('\n');
  }

  String _extractLinkCard(Element container) {
    final cardLinks = selectAll(container, 'a[href*="l.threads.com"]');
    for (final cardLink in cardLinks) {
      final img = cardLink.querySelector('img');
      if (img == null) continue;

      final href = cardLink.getAttribute('href') ?? '';
      final actualUrl = _unwrapRedirectUrl(href);
      final imgSrc = img.getAttribute('src') ?? '';
      final imgAlt = img.getAttribute('alt') ?? '';

      if (imgSrc.isNotEmpty) {
        return '<a href="${escapeHtml(actualUrl)}"><img src="${escapeHtml(imgSrc)}" alt="${escapeHtml(imgAlt)}" /></a>';
      }
    }
    return '';
  }

  String _extractQuotedPost(Element container) {
    // Browser DOM: quoted posts are nested [data-pressable-container] elements.
    final nestedPressable =
        container.querySelector('[data-pressable-container]');
    if (nestedPressable != null) {
      return _extractQuotedPostFrom(nestedPressable);
    }

    // Server HTML fallback: a second /@user/post/ link with text content.
    final postLinks = selectAll(container, 'a[href*="/post/"]');
    for (final link in postLinks) {
      final text = link.tc.trim();
      // Skip timestamp-only links (just a date like "04/04/26").
      if (RegExp(r'^\d{2}/\d{2}/\d{2}$').hasMatch(text)) continue;
      final href = link.getAttribute('href') ?? '';
      final match = RegExp(r'/@([^/]+)/post/').firstMatch(href);
      if (match == null) continue;

      final username = match[1]!;
      final content = '<p>${escapeHtml(text)}</p>';
      final permalink =
          href.startsWith('http') ? href : 'https://www.threads.com$href';

      return buildQuotedPost(QuotedPostData(
        author: '@$username',
        content: content,
        url: permalink,
      ));
    }

    return '';
  }

  String _extractQuotedPostFrom(Element quotedContainer) {
    final username = _getUsername(quotedContainer);
    final date = _getDate(quotedContainer);

    final textSpans = selectAll(quotedContainer, 'span[dir="auto"]');
    var content = '';
    for (final span in textSpans) {
      if (closestElementOf(span, '[role="button"], time') != null) continue;
      final link = closestElementOf(span, 'a[href^="/@"]');
      if (link != null &&
          !(link.getAttribute('href') ?? '').contains('/post/')) {
        continue;
      }

      final text = span.tc.trim();
      if (text.isEmpty || text == '·' || text == 'Author') continue;
      if (RegExp(r'^\d{2}/\d{2}/\d{2}$').hasMatch(text)) continue;
      final cleaned = _stripThreadNumber(text);
      if (cleaned.isNotEmpty) {
        content += '<p>${escapeHtml(cleaned)}</p>\n';
      }
    }

    return buildQuotedPost(QuotedPostData(
      author: username.isNotEmpty ? '@$username' : null,
      date: date.isNotEmpty ? date : null,
      content: content.trim(),
    ));
  }

  String _createDescription(Element? container) {
    if (container == null) return '';

    final spans = selectAll(container, 'span[dir="auto"]');
    for (final span in spans) {
      if (closestElementOf(span,
              'a[href^="/@"], [role="button"], a[href*="/post/"], time') !=
          null) {
        continue;
      }
      final text = span.tc.trim();
      if (text.isEmpty ||
          text == 'Author' ||
          text == '·' ||
          text == 'Top' ||
          text == 'View activity') {
        continue;
      }
      if (RegExp(r'^\d{2}/\d{2}/\d{2}$').hasMatch(text)) continue;
      final cleaned = _stripThreadNumber(text);
      if (cleaned.isNotEmpty) {
        var result = cleaned;
        if (result.length > 140) result = result.substring(0, 140);
        return result.replaceAll(RegExp(r'\s+'), ' ');
      }
    }
    return '';
  }
}

extension _TextExt on Node {
  /// `.textContent()` as a non-null string.
  String get tc => textContent() ?? '';
}
