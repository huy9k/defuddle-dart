/// Hacker News extractor. Port of `src/extractors/hackernews.ts`.
library;

import 'package:html/dom.dart';

import '../types.dart';
import '../utils/comments.dart';
import '../utils/dom.dart';
import 'base.dart';

class _StoryData {
  _StoryData({
    required this.id,
    required this.title,
    required this.url,
    required this.site,
    required this.score,
    required this.author,
    required this.date,
    required this.comments,
    required this.commentsUrl,
  });

  final String id;
  final String title;
  final String url;
  final String site;
  final String score;
  final String author;
  final String date;
  final String comments;
  final String commentsUrl;
}

class HackerNewsExtractor extends BaseExtractor {
  HackerNewsExtractor(
    Document document,
    String url, {
    Object? schemaOrgData,
    ExtractorOptions? options,
  })  : _mainPost = document.querySelector('.fatitem'),
        super(document, url, schemaOrgData: schemaOrgData, options: options) {
    _isListingPage = _detectListingPage();
    _isCommentPage = _detectCommentPage();
    _mainComment = _isCommentPage ? _findMainComment() : null;
  }

  final Element? _mainPost;
  late final bool _isListingPage;
  late final bool _isCommentPage;
  late final Element? _mainComment;

  bool _detectListingPage() {
    if (_mainPost != null) return false;
    final stories = document.querySelectorAll('tr.athing');
    return stories.length > 1;
  }

  /// Comment pages have an "on: <story title>" link but no story title row.
  bool _detectCommentPage() =>
      _mainPost?.querySelector('.onstory') != null &&
      _mainPost?.querySelector('.titleline') == null;

  /// Use the tr.athing row which contains both the comment metadata (.comhead)
  /// and the comment text (.commtext).
  Element? _findMainComment() => _mainPost?.querySelector('tr.athing');

  @override
  bool canExtract() => _mainPost != null || _isListingPage;

  @override
  ExtractorResult extract() {
    if (_isListingPage) {
      return _extractListing();
    }

    final postContent = _getPostContent();
    final comments = options?.includeReplies != false ? _extractComments() : '';

    final contentHtml = _createContentHtml(postContent, comments);
    final postTitle = _getPostTitle();
    final postAuthor = _getPostAuthor();
    final description = _createDescription();
    final published = _getPostDate();

    return ExtractorResult(
      content: contentHtml,
      contentHtml: contentHtml,
      extractedContent: {
        'postId': _getPostId(),
        'postAuthor': postAuthor,
      },
      variables: {
        'title': postTitle,
        'author': postAuthor,
        'site': 'Hacker News',
        'description': description,
        'published': published,
      },
    );
  }

  ({String url, String text})? _getMoreLink() {
    final moreLink = document.querySelector('.morelink');
    if (moreLink == null) return null;
    final href = moreLink.getAttribute('href') ?? '';
    final text = moreLink.text.trim();
    return (url: href, text: text.isEmpty ? 'More' : text);
  }

  ExtractorResult _extractListing() {
    final stories = _extractStories();
    final moreLink = _getMoreLink();
    final contentHtml = _buildListingHtml(stories, moreLink);
    final pageTitle = document.querySelector('title')?.text ?? '';
    final stripped =
        pageTitle.replaceFirst(RegExp(r'\s*\|\s*Hacker News$'), '').trim();
    final title = stripped.isEmpty ? 'Hacker News' : stripped;

    return ExtractorResult(
      content: contentHtml,
      contentHtml: contentHtml,
      extractedContent: <String, String>{},
      variables: {
        'title': title,
        'site': 'Hacker News',
      },
    );
  }

  List<_StoryData> _extractStories() {
    final storyRows = document.querySelectorAll('tr.athing').toList();
    final stories = <_StoryData>[];

    for (final row in storyRows) {
      final id = row.getAttribute('id') ?? '';
      final titleEl = row.querySelector('.titleline a');
      if (titleEl == null) continue;

      final title = titleEl.text.trim();
      final storyUrl = titleEl.getAttribute('href') ?? '';
      final site = row.querySelector('.sitestr')?.text.trim() ?? '';

      // The subtext row is the next sibling tr.
      final subRow = row.nextElementSibling;
      final score = subRow?.querySelector('.score')?.text.trim() ?? '';
      final author =
          subRow?.querySelector('a[href^="user?id"]')?.text.trim() ?? '';
      final ageEl = subRow?.querySelector('.age');
      final timestamp = ageEl?.getAttribute('title') ?? '';
      final date = timestamp.split('T').first;

      final subLinks = subRow?.querySelectorAll('td.subtext a').toList() ??
          const <Element>[];
      final lastLink = subLinks.isEmpty ? null : subLinks.last;
      final commentsText =
          (lastLink?.text ?? '').replaceAll('\u00a0', ' ').trim();
      final comments =
          RegExp(r'\d+\s*comment').hasMatch(commentsText) ? commentsText : '';
      final commentsUrl =
          id.isNotEmpty ? 'https://news.ycombinator.com/item?id=$id' : '';

      stories.add(_StoryData(
        id: id,
        title: title,
        url: storyUrl,
        site: site,
        score: score,
        author: author,
        date: date,
        comments: comments,
        commentsUrl: commentsUrl,
      ));
    }

    return stories;
  }

  String _buildListingHtml(
    List<_StoryData> stories,
    ({String url, String text})? moreLink,
  ) {
    if (stories.isEmpty) return '';

    final items = stories.map((story) {
      var html = '<li>';
      html +=
          '<a href="${escapeHtml(story.url)}">${escapeHtml(story.title)}</a>';

      if (story.site.isNotEmpty) {
        html += ' <small>(${escapeHtml(story.site)})</small>';
      }

      final meta = <String>[];
      if (story.score.isNotEmpty) meta.add(escapeHtml(story.score));
      if (story.author.isNotEmpty) meta.add('by ${escapeHtml(story.author)}');
      if (story.comments.isNotEmpty) {
        meta.add(
            '<a href="${escapeHtml(story.commentsUrl)}">${escapeHtml(story.comments)}</a>');
      }

      if (meta.isNotEmpty) {
        html += '<br><small>${meta.join(' · ')}</small>';
      }

      html += '</li>';
      return html;
    });

    var html = '<ol>${items.join('')}</ol>';

    if (moreLink != null) {
      html +=
          '<p><a href="${escapeHtml(moreLink.url)}">${escapeHtml(moreLink.text)}</a></p>';
    }

    return html;
  }

  String _createContentHtml(String postContent, String comments) =>
      buildContentHtml('hackernews', postContent, comments);

  String _getPostContent() {
    if (_mainPost == null) return '';

    // If this is a comment page, use the comment as the main content.
    if (_isCommentPage && _mainComment != null) {
      final author =
          _mainComment.querySelector('a[href^="user?id"]')?.text ?? '[deleted]';
      final commtext = _mainComment.querySelector('.commtext');
      final commentText = commtext != null ? serializeHTML(commtext) : '';
      final timeElement = _mainComment.querySelector('.age');
      final timestamp = timeElement?.getAttribute('title') ?? '';
      final date = timestamp.split('T').first;
      final points = _mainComment.querySelector('.score')?.text.trim() ?? '';

      return buildComment(CommentData(
        author: author,
        date: date,
        content: commentText,
        score: points.isEmpty ? null : points,
      ));
    }

    // Otherwise handle regular post content.
    final titleRow = _mainPost.querySelector('tr.athing');
    final url =
        titleRow?.querySelector('.titleline a')?.getAttribute('href') ?? '';

    var content = '';
    if (url.isNotEmpty) {
      content += '<p><a href="$url" target="_blank">$url</a></p>';
    }

    final text = _mainPost.querySelector('.toptext');
    if (text != null) {
      content += '<div class="post-text">${serializeHTML(text)}</div>';
    }

    return content;
  }

  String _extractComments() {
    final comments = document.querySelectorAll('tr.comtr').toList();
    return _processComments(comments);
  }

  String _processComments(List<Element> comments) {
    final commentData = <CommentData>[];
    final processedIds = <String>{};

    for (final comment in comments) {
      final id = comment.getAttribute('id');
      if (id == null || processedIds.contains(id)) continue;
      processedIds.add(id);

      final indent =
          comment.querySelector('.ind img')?.getAttribute('width') ?? '0';
      final depth = (int.tryParse(indent) ?? 0) ~/ 40;
      final commentText = comment.querySelector('.commtext');
      final author =
          comment.querySelector('a[href^="user?id"]')?.text ?? '[deleted]';
      final timeElement = comment.querySelector('.age');
      final points = comment.querySelector('.score')?.text.trim() ?? '';

      if (commentText == null) continue;

      final commentUrl = 'https://news.ycombinator.com/item?id=$id';
      final timestamp = timeElement?.getAttribute('title') ?? '';
      final date = timestamp.split('T').first;

      commentData.add(CommentData(
        author: author,
        date: date,
        content: serializeHTML(commentText),
        depth: depth,
        score: points.isEmpty ? null : points,
        url: commentUrl,
      ));
    }

    return buildCommentTree(commentData);
  }

  String _getPostId() {
    final match = RegExp(r'id=(\d+)').firstMatch(url);
    return match?[1] ?? '';
  }

  String _getPostTitle() {
    if (_isCommentPage && _mainComment != null) {
      final author =
          _mainComment.querySelector('a[href^="user?id"]')?.text ?? '[deleted]';
      final commentText = _mainComment.querySelector('.commtext')?.text ?? '';
      // Use first 50 characters of comment as title.
      final trimmed = commentText.trim();
      final preview =
          (trimmed.length > 50 ? trimmed.substring(0, 50) : trimmed) +
              (commentText.length > 50 ? '...' : '');
      return 'Comment by $author: $preview';
    }
    return _mainPost?.querySelector('.titleline')?.text.trim() ?? '';
  }

  String _getPostAuthor() =>
      _mainPost?.querySelector('a[href^="user?id"]')?.text.trim() ?? '';

  String _createDescription() {
    final title = _getPostTitle();
    final author = _getPostAuthor();
    if (_isCommentPage) {
      return 'Comment by $author on Hacker News';
    }
    return '$title - by $author on Hacker News';
  }

  String _getPostDate() {
    if (_mainPost == null) return '';

    final timeElement = _mainPost.querySelector('.age');
    final timestamp = timeElement?.getAttribute('title') ?? '';
    return timestamp.split('T').first;
  }
}
