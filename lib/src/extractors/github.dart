/// GitHub extractor. Port of `src/extractors/github.ts`.
library;

import 'package:html/dom.dart';

import '../types.dart';
import '../utils/comments.dart';
import '../utils/dom.dart';
import 'base.dart';

class _RepoInfo {
  _RepoInfo(this.owner, this.repo);
  final String owner;
  final String repo;
}

class _Content {
  _Content(this.content, this.author, this.published);
  final String content;
  final String author;
  final String published;
}

class GitHubExtractor extends BaseExtractor {
  GitHubExtractor(
    super.document,
    super.url, {
    super.schemaOrgData,
    super.options,
  }) {
    _isIssue = RegExp(r'/issues/\d+').hasMatch(url);
    _isPR = RegExp(r'/pull/\d+').hasMatch(url);
  }

  late bool _isIssue;
  late bool _isPR;

  @override
  bool canExtract() {
    const githubIndicators = [
      'meta[name="expected-hostname"][content="github.com"]',
      'meta[name="octolytics-url"]',
      'meta[name="github-keyboard-shortcuts"]',
      '.js-header-wrapper',
      '#js-repo-pjax-container',
    ];

    if (!githubIndicators
        .any((selector) => document.querySelector(selector) != null)) {
      return false;
    }

    if (_isIssue) {
      return [
        '[data-testid="issue-metadata-sticky"]',
        '[data-testid="issue-title"]',
      ].any((selector) => document.querySelector(selector) != null);
    }

    if (_isPR) {
      return [
        '.pull-discussion-timeline',
        '.discussion-timeline',
        '.gh-header-title',
        '.js-issue-title',
      ].any((selector) => document.querySelector(selector) != null);
    }

    return false;
  }

  @override
  ExtractorResult extract() {
    final repoInfo = _extractRepoInfo();
    final number = _extractNumber();
    final type = _isPR ? 'pull' : 'issue';

    final prBody = _isPR ? _getPRBody() : null;
    final content = _isPR ? _getPRContent(prBody) : _getIssueContent();
    final comments = options?.includeReplies != false
        ? (_isPR ? _extractPRComments(prBody) : _extractComments())
        : '';
    final contentHtml = buildContentHtml('github', content.content, comments);

    return ExtractorResult(
      content: contentHtml,
      contentHtml: contentHtml,
      extractedContent: {
        'type': type,
        'number': number,
        'repository': repoInfo.repo,
        'owner': repoInfo.owner,
      },
      variables: {
        'title': _documentTitle(),
        'author': content.author,
        'published': content.published,
        'site': 'GitHub - ${repoInfo.owner}/${repoInfo.repo}',
        'description': _createDescription(contentHtml),
      },
    );
  }

  String _documentTitle() => document.querySelector('title')?.tc ?? '';

  _Content _getIssueContent() {
    final issueContainer =
        document.querySelector('[data-testid="issue-viewer-issue-container"]');
    if (issueContainer == null) return _Content('', '', '');

    final author = _extractAuthor(issueContainer, [
      'a[data-testid="issue-body-header-author"]',
      '.IssueBodyHeaderAuthor-module__authorLoginLink--_S7aT',
      '.ActivityHeader-module__AuthorLink--iofTU',
      'a[href*="/users/"][data-hovercard-url*="/users/"]',
      'a[aria-label*="profile"]',
    ]);

    final issueTimeElement = issueContainer.querySelector('relative-time');
    final published = issueTimeElement?.getAttribute('datetime') ?? '';

    final issueBodyElement = issueContainer
        .querySelector('[data-testid="issue-body-viewer"] .markdown-body');
    if (issueBodyElement == null) return _Content('', author, published);

    final content = _cleanBodyContent(issueBodyElement);

    return _Content(content, author, published);
  }

  String _extractComments() {
    final commentElements = selectAll(document, '[data-wrapper-timeline-id]');
    final processedComments = <String>{};
    final commentData = <CommentData>[];

    for (final commentElement in commentElements) {
      final commentContainer =
          commentElement.querySelector('.react-issue-comment');
      if (commentContainer == null) continue;

      final commentId = commentElement.getAttribute('data-wrapper-timeline-id');
      if (commentId == null || processedComments.contains(commentId)) continue;
      processedComments.add(commentId);

      final author = _extractAuthor(commentContainer, [
        '.ActivityHeader-module__AuthorLink--iofTU',
        'a[data-testid="avatar-link"]',
        'a[href^="/"][data-hovercard-url*="/users/"]',
      ]);

      final timeElement = commentContainer.querySelector('relative-time');
      final timestamp = timeElement?.getAttribute('datetime') ?? '';
      final date = timestamp.isNotEmpty ? _isoDate(timestamp) : '';

      final bodyElement = commentContainer.querySelector('.markdown-body');
      if (bodyElement == null) continue;

      final bodyContent = _cleanBodyContent(bodyElement);
      if (bodyContent.isEmpty) continue;

      commentData.add(CommentData(
        author: author,
        date: date,
        content: bodyContent,
      ));
    }

    return buildCommentTree(commentData);
  }

  Element? _getPRBody() {
    // PR body is in [id^="pullrequest-"] or the first .timeline-comment.
    return document.querySelector('[id^="pullrequest-"]') ??
        document.querySelector('.timeline-comment');
  }

  _Content _getPRContent(Element? prBody) {
    final bodyEl = prBody?.querySelector('.comment-body.markdown-body') ??
        document.querySelector('.comment-body.markdown-body');
    final content = bodyEl != null ? _cleanBodyContent(bodyEl) : '';

    final authorEl = prBody?.querySelector('.author') ??
        document.querySelector('.gh-header-meta .author');
    final author = authorEl?.tc.trim() ?? '';

    final timeEl = prBody?.querySelector('relative-time');
    final published = timeEl?.getAttribute('datetime') ?? '';

    return _Content(content, author, published);
  }

  String _extractPRComments(Element? prBody) {
    // Regular comments (.timeline-comment) and code review comments.
    final allComments =
        selectAll(document, '.timeline-comment, .review-comment');
    final commentData = <CommentData>[];

    for (final comment in allComments) {
      // Skip the PR description.
      if (prBody != null &&
          (comment == prBody || _containsDescendant(prBody, comment))) {
        continue;
      }

      final authorEl = comment.querySelector('.author');
      final author = authorEl?.tc.trim() ?? '';

      final timeEl = comment.querySelector('relative-time');
      final timestamp = timeEl?.getAttribute('datetime') ?? '';
      final date = timestamp.isNotEmpty ? _isoDate(timestamp) : '';

      final bodyEl = comment.querySelector('.comment-body.markdown-body');
      if (bodyEl == null) continue;

      final bodyContent = _cleanBodyContent(bodyEl);
      if (bodyContent.isEmpty) continue;

      commentData.add(CommentData(
        author: author,
        date: date,
        content: bodyContent,
      ));
    }

    return buildCommentTree(commentData);
  }

  String _extractAuthor(Element container, List<String> selectors) {
    for (final selector in selectors) {
      final authorLink = container.querySelector(selector);
      if (authorLink != null) {
        final href = authorLink.getAttribute('href');
        if (href != null) {
          if (href.startsWith('/')) {
            return href.substring(1);
          } else if (href.contains('github.com/')) {
            final match = RegExp(r'github\.com/([^/?#]+)').firstMatch(href);
            if (match != null) return match[1]!;
          }
        }
      }
    }
    return 'Unknown';
  }

  String _cleanBodyContent(Element bodyElement) {
    final cleanBody = bodyElement.cloneNode(true);
    for (final el in selectAll(
        cleanBody, 'button, [data-testid*="button"], [data-testid*="menu"]')) {
      el.remove();
    }
    for (final el in selectAll(
        cleanBody, '.js-clipboard-copy, .zeroclipboard-container')) {
      el.remove();
    }

    // Convert GitHub's highlighted code blocks to standard <pre><code>.
    for (final pre in selectAll(cleanBody,
        'div.highlight[class*="highlight-source-"] pre, div.highlight pre')) {
      final wrapper = pre.parentElement;
      if (wrapper == null) continue;

      // Extract language from wrapper class (e.g. "highlight-source-ts").
      final langMatch =
          RegExp(r'highlight-source-(\w+)').firstMatch(wrapper.className);
      final lang = langMatch?[1] ?? '';

      // Use data-snippet-clipboard-copy-content if available (clean text),
      // otherwise fall back to textContent.
      final content =
          wrapper.getAttribute('data-snippet-clipboard-copy-content') ?? pre.tc;

      final code = document.createElement('code');
      if (lang.isNotEmpty) {
        code.setAttribute('class', 'language-$lang');
        code.setAttribute('data-lang', lang);
      }
      code.text = content;

      final newPre = document.createElement('pre');
      newPre.appendChild(code);
      wrapper.replaceWith(newPre);
    }

    return serializeHTML(cleanBody).trim();
  }

  String _extractNumber() {
    // Try URL first (most reliable).
    final urlMatch = RegExp(r'/(issues|pull)/(\d+)').firstMatch(url);
    if (urlMatch != null) return urlMatch[2]!;

    // Fallback to HTML extraction.
    final titleElement = document.querySelector('h1');
    final titleMatch = RegExp(r'#(\d+)').firstMatch(titleElement?.tc ?? '');
    return titleMatch != null ? titleMatch[1]! : '';
  }

  _RepoInfo _extractRepoInfo() {
    // Try URL first (most reliable).
    final urlMatch = RegExp(r'github\.com/([^/]+)/([^/]+)').firstMatch(url);
    if (urlMatch != null) return _RepoInfo(urlMatch[1]!, urlMatch[2]!);

    // Fallback to HTML extraction.
    final titleMatch =
        RegExp(r'([^/\s]+)/([^/\s]+)').firstMatch(_documentTitle());
    return titleMatch != null
        ? _RepoInfo(titleMatch[1]!, titleMatch[2]!)
        : _RepoInfo('', '');
  }

  String _createDescription(String content) {
    if (content.isEmpty) return '';

    final tempDiv = document.createElement('div');
    tempDiv.appendChild(parseHTML(document, content));
    var text = tempDiv.tc.trim();
    if (text.length > 140) text = text.substring(0, 140);
    return text.replaceAll(RegExp(r'\s+'), ' ');
  }
}

String _isoDate(String input) {
  try {
    return DateTime.parse(input).toUtc().toIso8601String().split('T').first;
  } catch (_) {
    return '';
  }
}

/// True when [node] is [root] or one of its descendants.
bool _containsDescendant(Node root, Node? node) {
  var current = node;
  while (current != null) {
    if (current == root) return true;
    current = current.parentNode;
  }
  return false;
}

extension _TextExt on Node {
  /// `.textContent()` as a non-null string.
  String get tc => textContent() ?? '';
}
