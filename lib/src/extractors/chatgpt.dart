/// ChatGPT extractor. Port of `src/extractors/chatgpt.ts`.
library;

import 'package:html/dom.dart';

import '../types.dart';
import '../utils/dom.dart';
import 'base.dart';
import 'conversation.dart';

/// True if [child] is a descendant of (or equal to) [parent].
bool _isDescendant(Node parent, Node child) {
  Node? current = child;
  while (current != null) {
    if (identical(current, parent)) return true;
    current = current.parentNode;
  }
  return false;
}

class ChatGPTExtractor extends ConversationExtractor {
  ChatGPTExtractor(
    Document document,
    String url, {
    Object? schemaOrgData,
    ExtractorOptions? options,
  })  : _turns =
            document.querySelectorAll('[data-testid^="conversation-turn-"]'),
        super(document, url, schemaOrgData: schemaOrgData, options: options);

  final List<Element> _turns;
  List<Footnote> _footnotes = [];
  int _footnoteCounter = 0;
  List<ConversationMessage>? _cachedMessages;

  @override
  bool canExtract() => _turns.isNotEmpty;

  @override
  List<ConversationMessage> extractMessages() {
    if (_cachedMessages != null) return _cachedMessages!;

    final messages = <ConversationMessage>[];
    _footnotes = [];
    _footnoteCounter = 0;

    for (final turn in _turns) {
      // Get the localized author text from the sr-only heading and clean it.
      final authorElement =
          turn.querySelector('h4.sr-only, h5.sr-only, h6.sr-only');
      final authorText = (authorElement?.text.trim() ?? '').replaceFirst(
        RegExp(r':\s*$'),
        '',
      );

      // ChatGPT can split one assistant turn into multiple message elements.
      final messageEls = turn
          .querySelectorAll('[data-message-author-role]')
          .toList()
          .where((el) =>
              closestElementOf(el, '[data-testid^="conversation-turn-"]') ==
              turn)
          .toList();
      final messageEl = messageEls.isEmpty ? null : messageEls.first;

      final currentAuthorRole =
          messageEl?.getAttribute('data-message-author-role') ?? '';

      // Assistant turns may have content before and after the Thought section,
      // so merge all message content fragments for the turn.
      final contentHtmlParts = <String>[];
      for (final el in messageEls) {
        final contentElements = _getMessageContentElements(el);
        if (contentElements.isNotEmpty) {
          contentHtmlParts.addAll(contentElements.map(serializeHTML));
        } else {
          contentHtmlParts.add(serializeHTML(el));
        }
      }

      var messageContent = (contentHtmlParts.isNotEmpty
              ? contentHtmlParts
              : [serializeHTML(turn)])
          .join('\n');
      messageContent = messageContent.replaceAll('\u200B', '');

      // Remove specific elements from the message content.
      final tempDiv = document.createElement('div');
      tempDiv.appendChild(parseHTML(document, messageContent));
      for (final el
          in tempDiv.querySelectorAll('h4.sr-only, h5.sr-only, h6.sr-only')) {
        el.remove();
      }
      messageContent = serializeHTML(tempDiv);

      // Process inline references using regex to find the containers.
      // Look for spans containing citation links (a[target=_blank][rel=noopener]),
      // replacing the entire structure. Also capture optional preceding
      // ZeroWidthSpace.
      final citationPattern = RegExp(
        r'(&ZeroWidthSpace;)?(<span[^>]*?>\s*(?:<span[^>]*?>\s*)*<a(?=[^>]*?href="([^"]+)")(?=[^>]*?target="_blank")(?=[^>]*?rel="noopener")[^>]*?>[\s\S]*?<\/a>\s*(?:<\/span>\s*)+)',
        caseSensitive: false,
      );

      messageContent =
          messageContent.replaceAllMapped(citationPattern, (match) {
        final url = match[3] ?? '';
        var domain = '';
        var fragmentText = '';

        try {
          // Extract domain without www.
          domain = Uri.parse(url).host.replaceFirst(RegExp(r'^www\.'), '');

          // Extract and decode the fragment text if it exists.
          final hashParts = url.split('#:~:text=');
          if (hashParts.length > 1) {
            fragmentText = Uri.decodeComponent(hashParts[1]);
            fragmentText = fragmentText.replaceAll('%2C', ',');

            final parts = fragmentText.split(',');
            if (parts.length > 1 && parts[0].trim().isNotEmpty) {
              fragmentText = ' — ${parts[0].trim()}...';
            } else if (parts[0].trim().isNotEmpty) {
              fragmentText = ' — ${fragmentText.trim()}';
            } else {
              fragmentText = '';
            }
          }
        } catch (e) {
          // ignore: avoid_print
          print('Failed to parse URL: $url $e');
          domain = url;
        }

        // Check if this URL already exists in our footnotes.
        final footnoteIndex = _footnotes.indexWhere((fn) => fn.url == url);
        int footnoteNumber;

        if (footnoteIndex == -1) {
          _footnoteCounter++;
          footnoteNumber = _footnoteCounter;
          _footnotes.add(Footnote(
            url: url,
            text:
                '<a href="${escapeHtml(url)}">${escapeHtml(domain)}</a>${escapeHtml(fragmentText)}',
          ));
        } else {
          footnoteNumber = footnoteIndex + 1;
        }

        // Return just the footnote reference, replacing the ZWS (if captured)
        // and the entire span structure.
        return '<sup id="fnref:$footnoteNumber"><a href="#fn:$footnoteNumber">$footnoteNumber</a></sup>';
      });

      final cleanupDiv = document.createElement('div');
      cleanupDiv.appendChild(parseHTML(document, messageContent));
      for (final el
          in cleanupDiv.querySelectorAll('span[data-state="closed"]')) {
        el.remove();
      }
      messageContent = serializeHTML(cleanupDiv);

      // Clean up any stray empty paragraph tags.
      messageContent =
          messageContent.replaceAll(RegExp(r'<p[^>]*>\s*<\/p>'), '');

      messages.add(ConversationMessage(
        author: authorText,
        content: messageContent.trim(),
        metadata: {
          'role': currentAuthorRole.isEmpty ? 'unknown' : currentAuthorRole,
        },
      ));
    }

    _cachedMessages = messages;
    return messages;
  }

  List<Element> _getMessageContentElements(Element messageEl) {
    const contentSelector = '.markdown, .whitespace-pre-wrap';
    final candidates = <Element>[
      if (matchesSafe(messageEl, contentSelector)) messageEl,
      ...messageEl.querySelectorAll(contentSelector).toList(),
    ];

    return candidates
        .where((candidate) => !candidates.any((other) =>
            !identical(other, candidate) && _isDescendant(other, candidate)))
        .toList();
  }

  @override
  List<Footnote> getFootnotes() => _footnotes;

  @override
  ConversationMetadata getMetadata() {
    final title = _getTitle();
    final messages = extractMessages();

    return ConversationMetadata(
      title: title,
      site: 'ChatGPT',
      url: url,
      messageCount: messages.length,
      description: 'ChatGPT conversation with ${messages.length} messages',
    );
  }

  String _getTitle() {
    // Try to get the page title first.
    final pageTitle = (document.querySelector('title')?.text ?? '').trim();
    if (pageTitle.isNotEmpty && pageTitle != 'ChatGPT') {
      return pageTitle;
    }

    // Fall back to first user message.
    final firstTurn = _turns.isNotEmpty ? _turns.first : null;
    final firstUserTurn = firstTurn?.querySelector('.text-message');
    if (firstUserTurn != null) {
      final text = firstUserTurn.text;
      // Truncate to first 50 characters if longer.
      return text.length > 50 ? '${text.substring(0, 50)}...' : text;
    }

    return 'ChatGPT Conversation';
  }
}
