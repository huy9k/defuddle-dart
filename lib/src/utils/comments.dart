// ignore_for_file: constant_identifier_names
/// Standardized comment HTML construction.
///
/// Port of `src/utils/comments.ts`. Used by Reddit, Hacker News, GitHub, and
/// other extractors to produce consistent comment markup.
///
/// Metadata format (in markdown): **author** · date · score
/// - date is linked if a url is provided
/// - score is omitted if not provided
library;

import 'dom.dart';
import 'transcript.dart';

/// A single comment's data.
class CommentData {
  CommentData({
    required this.author,
    required this.date,
    required this.content,
    this.depth,
    this.score,
    this.url,
  });

  /// Comment author name.
  final String author;

  /// Display date (e.g. "2025-01-15").
  final String date;

  /// Comment body HTML.
  final String content;

  /// Nesting depth (0 = top-level). Omit for flat lists.
  final int? depth;

  /// Score text (e.g. "42 points", "25 points").
  final String? score;

  /// Permalink URL for the comment.
  final String? url;
}

/// A quoted/reposted post's data.
class QuotedPostData {
  QuotedPostData({
    this.author,
    this.date,
    required this.content,
    this.url,
  });

  /// Author name.
  final String? author;

  /// Display date.
  final String? date;

  /// Post body HTML.
  final String content;

  /// Permalink URL.
  final String? url;
}

/// Site identifiers used as the wrapper class alongside `post` / `comments`.
///
/// Kept as a list rather than bare strings so adding an extractor is an obvious
/// change here; [isExtractorClass] is what keeps these classes alive through
/// the attribute strip.
const List<String> SITE_TOKENS = [
  'bluesky',
  'discourse',
  'github',
  'gmail',
  'hackernews',
  'linkedin',
  'lwn',
  'mastodon',
  'reddit',
  'threads',
  'twitter',
];

/// A site identifier used as a wrapper class.
typedef SiteToken = String;

final Set<String> _siteTokenSet = SITE_TOKENS.toSet();

// The rest of the class vocabulary the extractors emit: the comment tree above,
// the post wrappers in buildContentHtml, plus `post-text` (hackernews.ts),
// `quoted-post` (buildQuotedPost) and `x-article` (x-article.ts, x-oembed.ts).
// Transcript classes live with buildTranscript (see isTranscriptClass).
//
// Conversation extractors' `message-*` classes are deliberately absent: those
// run their own nested Defuddle pass, so the main pipeline has already stripped
// them before any of this applies.
final RegExp _extractorClassToken =
    RegExp(r'^(?:comments?|posts?|quoted-post|x-article)(?:-[\w-]+)?$');

/// Is this class token extractor-authored markup rather than something copied
/// off the page? Used by the attribute strip to decide what survives.
bool isExtractorClass(String token) =>
    _siteTokenSet.contains(token) ||
    _extractorClassToken.hasMatch(token) ||
    isTranscriptClass(token);

/// Build the full content HTML for a post with an optional comments section.
///
/// [site] is the site identifier for the wrapper class (e.g. "reddit").
/// [postContent] is the main post body HTML.
/// [comments] is the pre-built comments HTML string from [buildCommentTree].
String buildContentHtml(String site, String postContent, String comments) {
  final commentsBlock = comments.isEmpty
      ? ''
      : '\n\t\t\t\t<hr>\n'
          '\t\t\t\t<div class="$site comments">\n'
          '\t\t\t\t\t<h2>Comments</h2>\n'
          '\t\t\t\t\t$comments\n'
          '\t\t\t\t</div>\n\t\t\t';
  return '<article data-defuddle>\n'
      '\t\t\t<div class="$site post">\n'
      '\t\t\t\t<div class="post-content">\n'
      '\t\t\t\t\t$postContent\n'
      '\t\t\t\t</div>\n'
      '\t\t\t</div>\n'
      '\t\t\t$commentsBlock\n'
      '\t\t</article>';
}

/// Build a nested comment tree from a flat list of comments with depth.
/// Uses `<blockquote>` elements to represent reply hierarchy.
String buildCommentTree(List<CommentData> comments) {
  final parts = <String>[];
  final blockquoteStack = <int>[];

  for (final comment in comments) {
    final depth = comment.depth ?? 0;

    if (depth == 0) {
      while (blockquoteStack.isNotEmpty) {
        parts.add('</blockquote>');
        blockquoteStack.removeLast();
      }
      parts.add('<blockquote>');
      blockquoteStack.add(0);
    } else {
      final currentDepth =
          blockquoteStack.isNotEmpty ? blockquoteStack.last : -1;
      if (depth < currentDepth) {
        while (blockquoteStack.isNotEmpty && blockquoteStack.last >= depth) {
          parts.add('</blockquote>');
          blockquoteStack.removeLast();
        }
      }
      // Open a new level if needed (handles both deeper nesting and reopening
      // after closing, e.g. depth 2 → 1 → 1)
      final newCurrentDepth =
          blockquoteStack.isNotEmpty ? blockquoteStack.last : -1;
      if (depth > newCurrentDepth) {
        parts.add('<blockquote>');
        blockquoteStack.add(depth);
      }
    }

    parts.add(buildComment(comment));
  }

  while (blockquoteStack.isNotEmpty) {
    parts.add('</blockquote>');
    blockquoteStack.removeLast();
  }

  return parts.join('');
}

/// Build a single comment div with metadata and content.
///
/// Metadata order: author · date · score
/// - date is wrapped in a link if url is provided
/// - score is omitted if not provided
String buildComment(CommentData comment) {
  final author =
      '<span class="comment-author"><strong>${escapeHtml(comment.author)}</strong></span>';

  final url = comment.url;
  final safeUrl = url != null && !isDangerousUrl(url) ? url : '';
  final dateHtml = safeUrl.isNotEmpty
      ? '<a href="${escapeHtml(safeUrl)}" class="comment-link">${escapeHtml(comment.date)}</a>'
      : '<span class="comment-date">${escapeHtml(comment.date)}</span>';

  final score = comment.score;
  final scoreHtml = score != null && score.isNotEmpty
      ? ' · <span class="comment-points">${escapeHtml(score)}</span>'
      : '';

  return '<div class="comment">\n'
      '\t<div class="comment-metadata">\n'
      '\t\t$author · $dateHtml$scoreHtml\n'
      '\t</div>\n'
      '\t<div class="comment-content">${comment.content}</div>\n'
      '</div>';
}

/// Build a quoted/reposted post blockquote.
/// Used by Twitter (quote tweets) and LinkedIn (reposts with commentary).
String buildQuotedPost(QuotedPostData post) {
  var header = '';
  final author = post.author;
  if (author != null && author.isNotEmpty) {
    header += '<p><strong>${escapeHtml(author)}</strong>';
    final date = post.date;
    if (date != null && date.isNotEmpty) header += ' · ${escapeHtml(date)}';
    header += '</p>';
  }

  var footer = '';
  final url = post.url;
  if (url != null && url.isNotEmpty) {
    final safeUrl = isDangerousUrl(url) ? '' : url;
    if (safeUrl.isNotEmpty) {
      footer =
          '\n<p><a href="${escapeHtml(safeUrl)}">${escapeHtml(safeUrl)}</a></p>';
    }
  }

  return '<blockquote class="quoted-post">$header${post.content}$footer</blockquote>';
}
