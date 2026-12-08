/// Grok extractor. Port of `src/extractors/grok.ts`.
library;

import 'package:html/dom.dart';

import '../types.dart';
import '../utils/dom.dart';
import 'base.dart';
import 'conversation.dart';

class GrokExtractor extends ConversationExtractor {
  GrokExtractor(
    Document document,
    String url, {
    Object? schemaOrgData,
    ExtractorOptions? options,
  })  : _messageBubbles = document.querySelectorAll(_messageContainerSelector),
        super(document, url, schemaOrgData: schemaOrgData, options: options);

  // Note: This selector relies heavily on CSS utility classes and may break if
  // Grok's UI changes.
  static const String _messageContainerSelector =
      '.relative.group.flex.flex-col.justify-center.w-full';

  final List<Element> _messageBubbles;
  List<Footnote> _footnotes = [];
  int _footnoteCounter = 0;

  @override
  bool canExtract() => _messageBubbles.isNotEmpty;

  @override
  List<ConversationMessage> extractMessages() {
    final messages = <ConversationMessage>[];
    _footnotes = [];
    _footnoteCounter = 0;

    if (_messageBubbles.isEmpty) return messages;

    for (final container in _messageBubbles) {
      // Note: Relies on layout classes 'items-end' and 'items-start' which might
      // change.
      final isUserMessage = container.classList.contains('items-end');
      final isGrokMessage = container.classList.contains('items-start');

      // Skip elements that aren't clearly user or Grok messages.
      if (!isUserMessage && !isGrokMessage) continue;

      final messageBubble = container.querySelector('.message-bubble');
      // Skip if the core message bubble isn't found.
      if (messageBubble == null) continue;

      var content = '';
      var role = '';
      var author = '';

      if (isUserMessage) {
        // Assume user message bubble's textContent is the desired content.
        content = messageBubble.text;
        role = 'user';
        author = 'You';
      } else if (isGrokMessage) {
        role = 'assistant';
        author = 'Grok';

        // Clone the bubble to modify it without affecting the original page.
        final clonedBubble = messageBubble.cloneNode(true);

        // Remove known non-content elements like the DeepSearch artifact.
        clonedBubble
            .querySelector('.relative.border.border-border-l1.bg-surface-base')
            ?.remove();

        content = serializeHTML(clonedBubble);

        // Process footnotes/links in the cleaned content.
        content = _processFootnotes(content);
      }

      if (content.trim().isNotEmpty) {
        messages.add(ConversationMessage(
          author: author,
          content: content.trim(),
          metadata: {
            'role': role,
          },
        ));
      }
    }

    return messages;
  }

  @override
  List<Footnote> getFootnotes() => _footnotes;

  @override
  ConversationMetadata getMetadata() {
    final title = _getTitle();
    final messageCount = _messageBubbles.length;

    return ConversationMetadata(
      title: title,
      site: 'Grok',
      url: url,
      messageCount: messageCount,
      description: 'Grok conversation with $messageCount messages',
    );
  }

  String _getTitle() {
    // Try to get the page title first (more reliable).
    final pageTitle = (document.querySelector('title')?.text ?? '').trim();
    if (pageTitle.isNotEmpty &&
        pageTitle != 'Grok' &&
        !pageTitle.startsWith('Grok by ')) {
      // Remove ' - Grok' suffix if present.
      return pageTitle.replaceFirst(RegExp(r'\s-\s*Grok$'), '').trim();
    }

    // Fallback: Find the first user message bubble and use its text content.
    final firstUserContainer =
        document.querySelector('$_messageContainerSelector.items-end');
    if (firstUserContainer != null) {
      final messageBubble = firstUserContainer.querySelector('.message-bubble');
      if (messageBubble != null) {
        final text = messageBubble.text.trim();
        // Truncate to first 50 characters if longer.
        return text.length > 50 ? '${text.substring(0, 50)}...' : text;
      }
    }

    return 'Grok Conversation';
  }

  String _processFootnotes(String content) {
    // Regex to find <a> tags, capture href and link text.
    final linkPattern = RegExp(
      r'<a\s+(?:[^>]*?\s+)?href="([^"]*)"[^>]*>(.*?)<\/a>',
      caseSensitive: false,
    );

    return content.replaceAllMapped(linkPattern, (match) {
      final url = match[1] ?? '';
      final linkText = match[2] ?? '';

      // Skip processing for internal anchor links, empty URLs, or non-http(s)
      // protocols.
      if (url.isEmpty ||
          url.startsWith('#') ||
          !RegExp(r'^https?:\/\/', caseSensitive: false).hasMatch(url)) {
        return match[0]!;
      }

      // Check if this URL already exists in our footnotes.
      final existingIndex = _footnotes.indexWhere((fn) => fn.url == url);
      final footnote = existingIndex == -1 ? null : _footnotes[existingIndex];
      int footnoteIndex;

      if (footnote == null) {
        // Create a new footnote if URL doesn't exist.
        _footnoteCounter++;
        footnoteIndex = _footnoteCounter;

        String domainText;
        try {
          final domain =
              Uri.parse(url).host.replaceFirst(RegExp(r'^www\.'), '');
          domainText =
              '<a href="${escapeHtml(url)}" target="_blank" rel="noopener noreferrer">${escapeHtml(domain)}</a>';
        } catch (e) {
          // Keep domainText as the original URL if parsing fails.
          domainText =
              '<a href="${escapeHtml(url)}" target="_blank" rel="noopener noreferrer">${escapeHtml(url)}</a>';
          // ignore: avoid_print
          print('GrokExtractor: Could not parse URL for footnote: $url');
        }

        _footnotes.add(Footnote(
          url: url,
          text: domainText,
        ));
      } else {
        // Find the 1-based index of the existing footnote.
        footnoteIndex = _footnotes.indexWhere((fn) => fn.url == url) + 1;
      }

      // Return the original link text wrapped with a footnote reference.
      return '$linkText<sup id="fnref:$footnoteIndex" class="footnote-ref"><a href="#fn:$footnoteIndex" class="footnote-link">$footnoteIndex</a></sup>';
    });
  }
}
