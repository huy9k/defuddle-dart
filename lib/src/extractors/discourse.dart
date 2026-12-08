/// Discourse extractor. Port of `src/extractors/discourse.ts`.
library;

import 'package:html/dom.dart';

import '../types.dart';
import '../utils/comments.dart';
import '../utils/dom.dart';
import 'base.dart';

class DiscourseExtractor extends BaseExtractor {
  DiscourseExtractor(
    Document document,
    String url, {
    Object? schemaOrgData,
    ExtractorOptions? options,
  }) : super(document, url, schemaOrgData: schemaOrgData, options: options) {
    final generator = document
            .querySelector('meta[name="generator"]')
            ?.getAttribute('content') ??
        '';
    _isDiscourse = generator.startsWith('Discourse');
  }

  late final bool _isDiscourse;

  @override
  bool canExtract() =>
      _isDiscourse && document.querySelector('.topic-post') != null;

  @override
  ExtractorResult extract() {
    final title = _getTopicTitle();
    final siteName = document
            .querySelector('meta[property="og:site_name"]')
            ?.getAttribute('content') ??
        '';
    final category =
        document.querySelector('.badge-category__name')?.text.trim() ?? '';
    final tags = _getTags();
    final published = _getPublishedDate();

    final posts = document.querySelectorAll('.topic-post').toList();
    Element? op;
    for (final p in posts) {
      if (p.classList.contains('topic-owner')) {
        op = p;
        break;
      }
    }

    // OP content — may be absent on later pages.
    final postContent = op != null ? _extractPostContent(op) : '';
    final opAuthor = op != null ? _getAuthor(op) : '';

    // Remaining posts are replies.
    final replyPosts = posts.where((p) => !identical(p, op)).toList();
    final comments =
        options?.includeReplies != false ? _extractComments(replyPosts) : '';

    final contentHtml = buildContentHtml('discourse', postContent, comments);
    final author = opAuthor.isNotEmpty
        ? opAuthor
        : (posts.isNotEmpty ? _getAuthor(posts.first) : '');
    final description = op != null
        ? _truncate(_getPostText(op), 140).replaceAll(RegExp(r'\s+'), ' ')
        : '';

    final variables = <String, String>{
      'title': title,
      'author': author,
      'site': siteName.isNotEmpty ? siteName : 'Discourse',
      'description': description,
    };
    if (published.isNotEmpty) variables['published'] = published;

    return ExtractorResult(
      content: contentHtml,
      contentHtml: contentHtml,
      extractedContent: {
        'topicId': document
                .querySelector('h1[data-topic-id]')
                ?.getAttribute('data-topic-id') ??
            '',
        'category': category,
        'tags': tags.join(', '),
      },
      variables: variables,
    );
  }

  String _truncate(String text, int max) =>
      text.length > max ? text.substring(0, max) : text;

  String _getTopicTitle() {
    final fancy = document.querySelector('.fancy-title');
    if (fancy != null) return fancy.text.trim();

    final h1 = document.querySelector('h1[data-topic-id]');
    if (h1 != null) {
      final clone = h1.cloneNode(true);
      for (final e in clone.querySelectorAll('svg, .topic-statuses')) {
        e.remove();
      }
      return clone.text.trim();
    }

    return '';
  }

  List<String> _getTags() => document
      .querySelectorAll('a.discourse-tag')
      .map((el) => el.getAttribute('data-tag-name') ?? el.text.trim())
      .where((t) => t.isNotEmpty)
      .toList();

  String _getPublishedDate() {
    final meta =
        document.querySelector('meta[property="article:published_time"]');
    if (meta != null) {
      final content = meta.getAttribute('content') ?? '';
      final date = DateTime.tryParse(content);
      if (date != null) {
        return date.toUtc().toIso8601String().split('T').first;
      }
    }
    return '';
  }

  String _getAuthor(Element post) {
    final nameLink = post.querySelector('.names a[data-user-card]');
    return nameLink?.getAttribute('data-user-card') ??
        nameLink?.text.trim() ??
        '';
  }

  String _getPostDate(Element post) {
    final dateEl = post.querySelector('.relative-date[data-time]');
    if (dateEl == null) return '';
    final time = int.tryParse(dateEl.getAttribute('data-time') ?? '0') ?? 0;
    if (time == 0) return '';
    return DateTime.fromMillisecondsSinceEpoch(time, isUtc: true)
        .toIso8601String()
        .split('T')
        .first;
  }

  String _getPostPermalink(Element post) {
    final link = post.querySelector('a.post-date[href]');
    if (link == null) return '';
    final href = link.getAttribute('href') ?? '';
    if (href.isEmpty) return '';

    try {
      final base = Uri.parse(url);
      return '${base.scheme}://${base.authority}$href';
    } catch (_) {
      return href;
    }
  }

  String _getLikeCount(Element post) {
    final btn = post.querySelector('button.like-count');
    final count = btn?.text.trim() ?? '';
    return count.isNotEmpty ? '$count likes' : '';
  }

  String _getPostText(Element post) {
    final cooked = post.querySelector('.cooked');
    if (cooked == null) return '';
    return cooked.text.trim();
  }

  String _extractPostContent(Element post) {
    final cooked = post.querySelector('.cooked');
    if (cooked == null) return '';

    final clone = cooked.cloneNode(true);

    // Remove selection barriers.
    for (final e in clone.querySelectorAll('.cooked-selection-barrier')) {
      e.remove();
    }

    // Remove heading anchor links (visual noise).
    for (final a in clone.querySelectorAll('a.anchor')) {
      a.remove();
    }

    return serializeHTML(clone);
  }

  String _extractComments(List<Element> replyPosts) {
    if (replyPosts.isEmpty) return '';

    final commentData = replyPosts.map((post) {
      final author = _getAuthor(post);
      final content = _extractPostContent(post);
      final date = _getPostDate(post);
      final permalink = _getPostPermalink(post);
      final likes = _getLikeCount(post);

      return CommentData(
        author: author,
        date: date,
        content: content,
        depth: 0,
        score: likes.isEmpty ? null : likes,
        url: permalink.isEmpty ? null : permalink,
      );
    }).toList();

    return buildCommentTree(commentData);
  }
}
