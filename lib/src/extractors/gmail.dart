/// Gmail extractor. Port of `src/extractors/gmail.ts`.
library;

import 'package:html/dom.dart';

import '../constants.dart';
import '../types.dart';
import '../utils.dart';
import '../utils/comments.dart';
import '../utils/dom.dart';
import 'base.dart';

const Map<String, int> _monthNumbers = {
  'jan': 1,
  'feb': 2,
  'mar': 3,
  'apr': 4,
  'may': 5,
  'jun': 6,
  'jul': 7,
  'aug': 8,
  'sep': 9,
  'oct': 10,
  'nov': 11,
  'dec': 12,
};

class _EmailMessage {
  _EmailMessage({
    required this.author,
    required this.email,
    required this.date,
    required this.content,
  });

  final String author;
  final String email;

  /// Raw locale datetime from the .g3 title, e.g. "May 13, 2026, 11:02 PM".
  final String date;

  /// Message body HTML with quoted history removed.
  final String content;
}

// Gmail's class names are obfuscated but stable, and identical in every UI
// locale (.adn.ads message row, h2.hP subject, .gD sender, .g3 date, .a3s body).
// Match on them, never on visible text.
class GmailExtractor extends BaseExtractor {
  GmailExtractor(
    Document document,
    String url, {
    Object? schemaOrgData,
    ExtractorOptions? options,
  }) : super(document, url, schemaOrgData: schemaOrgData, options: options);

  static const String _removeSelectors =
      // Quoted history. Every message is rendered separately, so quotes are
      // duplicates. Matched structurally because the attribution line
      // ("On … wrote:") is localized.
      '.gmail_quote, ' // Gmail desktop and mobile
      '.gmail_attr, '
      '.gmail_extra, '
      'blockquote[type="cite"], ' // Apple Mail, Thunderbird, Outlook
      '.moz-cite-prefix, '
      'blockquote[style*="border-left"], ' // Gmail mobile quote without a class
      '.yahoo_quoted, ' // Yahoo Mail
      // Gmail UI widgets, injected inside the body and so surviving the .a3s
      // boundary.
      '.a6S, ' // image hover toolbar (Download / Add to Drive / Save to Photos)
      '.adL, ' // block collapsed behind the "…" button: quoted history, repeated signatures
      '.h5, ' // that collapsed block when not wrapped in .adL
      '.adm, ' // the "…" toggle and its container
      '.ajR, '
      '.ajT, '
      '.h4, '
      '.yj6qo'; // zero-height spacer around collapsed blocks

  static const String _mediaSelector =
      'img, picture, video, audio, iframe, svg, canvas, object, embed';

  // Tags that wrap part of a visual line, so line splitting has to see through
  // them. Extends the shared set with legacy and replaced-element tags that
  // arbitrary sender HTML still uses.
  static final Set<String> _inlineTags = {
    ...INLINE_ELEMENTS,
    'bdi',
    'bdo',
    'big',
    'img',
    'kbd',
    'label',
    's',
    'samp',
    'strike',
    'tt',
    'var',
    'wbr',
  };

  @override
  bool canExtract() => document.querySelector('.adn.ads') != null;

  @override
  ExtractorResult extract() {
    final messages = _extractMessages();
    final rows =
        options?.includeReplies == false ? messages.take(1).toList() : messages;

    // An email thread is linear, so every message is a top-level comment.
    final commentData = rows
        .map((m) => CommentData(
              author: m.author,
              date: m.date,
              content: m.content,
              depth: 0,
            ))
        .toList();
    final commentsHtml = buildCommentTree(commentData);
    // Not buildContentHtml(): a thread is comments-only, so its post block and
    // "Comments" heading would come out empty.
    final contentHtml =
        '<article data-defuddle><div class="gmail comments">$commentsHtml</div></article>';

    final subject = _getSubject();
    final first = messages.isNotEmpty ? messages.first : null;

    final extractedContent = <String, String>{
      'messageCount': messages.length.toString(),
    };
    if (first != null && first.email.isNotEmpty) {
      extractedContent['postAuthor'] = first.email;
    }

    final author = first?.author ?? '';
    final published = _toIsoDate(first?.date);

    return ExtractorResult(
      content: contentHtml,
      contentHtml: contentHtml,
      extractedContent: extractedContent,
      variables: {
        'title': subject,
        'author': author,
        'site': 'Gmail',
        'published': published,
        'description': author.isNotEmpty
            ? 'Gmail thread from $author with ${messages.length} messages'
            : 'Gmail thread with ${messages.length} messages',
      },
    );
  }

  List<_EmailMessage> _extractMessages() {
    final messages = <_EmailMessage>[];

    for (final row in document.querySelectorAll('.adn.ads')) {
      final sender = row.querySelector('.gD');
      final authorName = sender?.getAttribute('name')?.trim();
      final senderText = (sender?.text ?? '').trim();
      final author = (authorName != null && authorName.isNotEmpty)
          ? authorName
          : (senderText.isNotEmpty ? senderText : 'Unknown');
      final email = sender?.getAttribute('email')?.trim() ?? '';

      final content = _getMessageBody(row);
      if (content.isEmpty) continue;

      messages.add(_EmailMessage(
        author: author,
        email: email,
        date: _getDate(row),
        content: content,
      ));
    }

    return messages;
  }

  String _getDate(Element row) {
    final dateEl = row.querySelector('.g3');
    return dateEl?.getAttribute('title')?.trim() ?? dateEl?.text.trim() ?? '';
  }

  // Local calendar parts, not toISOString(): the title carries no timezone, so
  // it parses as local time and converting to UTC rolls an evening timestamp
  // into the next day west of Greenwich. Locale-formatted titles that fail to
  // parse yield '' rather than a wrong date.
  String _toIsoDate(String? date) {
    if (date == null || date.isEmpty) return '';
    final parsed = DateTime.tryParse(date) ?? _parseLocaleDate(date);
    if (parsed == null) return '';
    final month = parsed.month.toString().padLeft(2, '0');
    final day = parsed.day.toString().padLeft(2, '0');
    return '${parsed.year}-$month-$day';
  }

  /// Parse locale titles such as "May 13, 2026, 11:02 PM", which Dart's
  /// `DateTime.tryParse` rejects but JS `new Date()` accepts.
  DateTime? _parseLocaleDate(String value) {
    final match =
        RegExp(r'([A-Za-z]{3,})\.?\s+(\d{1,2}),\s*(\d{4})').firstMatch(value);
    if (match == null) return null;
    final month = _monthNumbers[match[1]!.toLowerCase().substring(0, 3)];
    if (month == null) return null;
    final day = int.tryParse(match[2]!);
    final year = int.tryParse(match[3]!);
    if (day == null || year == null) return null;
    return DateTime(year, month, day);
  }

  String _getMessageBody(Element row) {
    final body = row.querySelector('.a3s');
    if (body == null) return '';

    // Clone so we strip quoted history and chrome without mutating the live
    // page.
    final clone = body.cloneNode(true);
    for (final el in clone.querySelectorAll(_removeSelectors)) {
      el.remove();
    }
    _stripPlainTextQuotes(clone);
    _trimTrailingBlanks(clone);

    return serializeHTML(clone).trim();
  }

  static bool _isBlank(Node node) {
    if (!isElement(node)) return (node.text ?? '').trim().isEmpty;
    final el = node as Element;
    if (el.text.trim().isNotEmpty) return false;
    // Textless, but media still counts as content. querySelector only sees
    // descendants, so the element itself has to be tested separately.
    return !(matchesSafe(el, _mediaSelector) ||
        el.querySelector(_mediaSelector) != null);
  }

  // Removing quotes and chrome strands the <br> run that separated them from
  // the message. Only the trailing edge goes. Blank lines between paragraphs
  // are the message's own spacing.
  static void _trimTrailingBlanks(Element el) {
    while (el.nodes.isNotEmpty && _isBlank(el.nodes.last)) {
      el.nodes.last.remove();
    }
    // The survivor holds text or media, but its own trailing edge still needs
    // it.
    final last = el.nodes.isEmpty ? null : el.nodes.last;
    if (last != null && isElement(last)) {
      _trimTrailingBlanks(last as Element);
    }
  }

  // Plain-text messages (Apple Mail, most phone clients) quote with literal
  // "> " lines and no wrapper for REMOVE_SELECTORS to match, and Gmail collapses
  // only the tail of them. Drop every "> " line: it is a plain-text convention,
  // not a localized string.
  static void _stripPlainTextQuotes(Element root) {
    // One line can span several nodes (a quoted line with an autolinked address
    // is text + <a> + text), so collect whole runs and test their combined text.
    // The terminating <br> joins its run so a dropped line takes its break with
    // it.
    final lines = <List<Node>>[];
    var line = <Node>[];
    void endLine() {
      lines.add(line);
      line = [];
    }

    // Which wrappers to descend into, in one upward sweep from each <br>.
    // Asking each wrapper querySelector('br') instead rescans its subtree,
    // twice on a hit.
    final splitsLines = <Node>{};
    for (final br in root.querySelectorAll('br')) {
      var p = br.parentNode;
      while (p != null && !identical(p, root) && !splitsLines.contains(p)) {
        splitsLines.add(p);
        p = p.parentNode;
      }
    }

    void walk(Element parent) {
      for (final node in parent.nodes.toList()) {
        if (!isElement(node)) {
          line.add(node);
          continue;
        }
        final el = node as Element;
        final tag = el.tagName.toLowerCase();
        if (tag == 'br') {
          line.add(node);
          endLine();
        } else if (_inlineTags.contains(tag)) {
          // An inline wrapper with no <br> belongs to the current line whole.
          if (splitsLines.contains(node)) {
            walk(el);
          } else {
            line.add(node);
          }
        } else {
          // A block child both ends the enclosing line and starts fresh.
          endLine();
          walk(el);
          endLine();
        }
      }
    }

    walk(root);
    endLine();

    // Mutate only after the walk so removals cannot disturb the traversal.
    for (final nodes in lines) {
      final text = nodes.map((node) => node.text ?? '').join('');
      if (!RegExp(r'^\s*>').hasMatch(text)) continue;
      for (final node in nodes) {
        node.parentNode?.removeChild(node);
      }
    }
  }

  String _getSubject() {
    final subject = document.querySelector('h2.hP')?.text.trim();
    if (subject != null && subject.isNotEmpty) return subject;

    // Fall back to the document title: "<subject> - <account> - Gmail".
    final pageTitle = (document.querySelector('title')?.text ?? '').trim();
    final stripped =
        pageTitle.replaceFirst(RegExp(r' - [^-]+ - Gmail$'), '').trim();
    return stripped.isNotEmpty ? stripped : 'Gmail thread';
  }
}
