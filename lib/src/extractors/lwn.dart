/// LWN.net extractor. Port of `src/extractors/lwn.ts`.
library;

import 'package:html/dom.dart';

import '../types.dart';
import '../utils/comments.dart';
import '../utils/dom.dart';
import 'base.dart';

class LwnExtractor extends BaseExtractor {
  LwnExtractor(
    Document document,
    String url, {
    Object? schemaOrgData,
    ExtractorOptions? options,
  }) : super(document, url, schemaOrgData: schemaOrgData, options: options);

  @override
  bool canExtract() =>
      document.querySelector('.PageHeadline') != null &&
      document.querySelector('.ArticleText') != null;

  @override
  ExtractorResult extract() {
    final main = document.querySelector('.ArticleText main');
    final articleContent = main != null ? _getArticleContent(main) : '';
    final comments = options?.includeReplies != false && main != null
        ? _extractComments(main)
        : '';
    final contentHtml = buildContentHtml('lwn', articleContent, comments);

    final byline = document.querySelector('.Byline')?.text.trim() ?? '';

    final authorMatch =
        RegExp(r'by\s+(\w+)', caseSensitive: false).firstMatch(byline);

    return ExtractorResult(
      content: contentHtml,
      contentHtml: contentHtml,
      extractedContent: <String, String>{},
      variables: {
        'title': document.querySelector('.PageHeadline h1')?.text.trim() ?? '',
        'author': authorMatch?[1] ?? '',
        'site': 'LWN.net',
        'published': _parseDate(byline),
        'description': document
                .querySelector('meta[property="og:description"]')
                ?.getAttribute('content') ??
            '',
      },
    );
  }

  String _parseDate(String text) {
    final match = RegExp(r'Posted\s+(\w+\s+\d+,\s+\d{4})').firstMatch(text);
    if (match == null) return '';
    final date = DateTime.tryParse(match[1]!);
    if (date == null) return '';
    return date.toUtc().toIso8601String().split('T').first;
  }

  String _getArticleContent(Element main) {
    final clone = main.cloneNode(true);
    for (final el in clone
        .querySelectorAll('details.CommentBox, form, a[name^="Comm"]')
        .toList()) {
      el.remove();
    }

    // Remove trailing <hr> and <br clear="all"> separating article from
    // comments.
    var lastEl = clone.children.isEmpty ? null : clone.children.last;
    while (lastEl != null &&
        (lastEl.tagName == 'HR' ||
            (lastEl.tagName == 'BR' && lastEl.getAttribute('clear') != null))) {
      final prev = lastEl.previousElementSibling;
      lastEl.remove();
      lastEl = prev;
    }

    return serializeHTML(clone);
  }

  String _extractComments(Element main) {
    final allBoxes = main.querySelectorAll('details.CommentBox').toList();
    final commentData = <CommentData>[];

    for (final box in allBoxes) {
      final depth = _getCommentDepth(box, main);
      final data = _extractCommentData(box, depth);
      if (data != null) commentData.add(data);
    }

    return commentData.isNotEmpty ? buildCommentTree(commentData) : '';
  }

  int _getCommentDepth(Element el, Element root) {
    var depth = 0;
    var parent = el.parentElement;
    while (parent != null && !identical(parent, root)) {
      if (parent.tagName == 'DETAILS' &&
          parent.classList.contains('CommentBox')) {
        depth++;
      }
      parent = parent.parentElement;
    }
    return depth;
  }

  CommentData? _extractCommentData(Element box, int depth) {
    final poster = selectOne(box, ':scope > summary .CommentPoster');
    if (poster == null) return null;

    final author = poster.querySelector('b')?.text.trim() ?? '';
    final linkEl = poster.querySelector('a[href^="/Articles/"]');
    final articlePath = linkEl?.getAttribute('href') ?? '';
    final commentUrl =
        articlePath.isNotEmpty ? 'https://lwn.net$articlePath' : '';
    final date = _parseDate(poster.text);

    final title =
        selectOne(box, ':scope > summary h3.CommentTitle')?.text.trim() ?? '';

    // Only include title if it differs from the parent comment's title.
    final parentBox = closestElementOf(box.parentElement, 'details.CommentBox');
    final parentTitle = parentBox != null
        ? selectOne(parentBox, ':scope > summary h3.CommentTitle')
                ?.text
                .trim() ??
            ''
        : '';
    final uniqueTitle = title.isNotEmpty && title != parentTitle ? title : '';

    final content = _getCommentContent(box, uniqueTitle);

    return CommentData(
      author: author,
      date: date,
      content: content,
      depth: depth,
      url: commentUrl.isNotEmpty ? commentUrl : null,
    );
  }

  String _getCommentContent(Element box, String title) {
    var content = '';

    if (title.isNotEmpty) {
      content += '<p><strong>${escapeHtml(title)}</strong></p>';
    }

    final formatted = selectOne(box, ':scope > .FormattedComment');
    if (formatted != null) {
      content += serializeHTML(formatted);
    } else {
      // Collect direct content nodes, skipping structural elements.
      final tempContainer = document.createElement('div');
      for (final child in box.nodes.toList()) {
        if (child is Element) {
          final tag = child.tagName;
          if (tag == 'SUMMARY' || tag == 'DETAILS') continue;
          if (child.classList.contains('CommentReplyButton')) continue;
          if (tag == 'FORM') continue;
          if (tag == 'A' &&
              (child.getAttribute('name') ?? '').startsWith('CommAnchor')) {
            continue;
          }
          if (tag == 'P' && child.text.trim().isEmpty) continue;
        }
        tempContainer.appendChild(child.clone(true));
      }
      final text = serializeHTML(tempContainer).trim();
      if (text.isNotEmpty) content += text;
    }

    return content;
  }
}
