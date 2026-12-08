/// Claude extractor. Port of `src/extractors/claude.ts`.
library;

import 'package:html/dom.dart';

import '../types.dart';
import '../utils/dom.dart';
import 'base.dart';
import 'conversation.dart';

class ClaudeExtractor extends ConversationExtractor {
  ClaudeExtractor(
    Document document,
    String url, {
    Object? schemaOrgData,
    ExtractorOptions? options,
  })  : _articles = document.querySelectorAll(
            'div[data-testid="user-message"], div[data-testid="assistant-message"], div.font-claude-response'),
        super(document, url, schemaOrgData: schemaOrgData, options: options);

  final List<Element> _articles;

  @override
  bool canExtract() => _articles.isNotEmpty;

  @override
  List<ConversationMessage> extractMessages() {
    final messages = <ConversationMessage>[];

    for (final article in _articles) {
      String role;
      String content;

      if (article.hasAttribute('data-testid')) {
        // Handle user messages.
        if (article.getAttribute('data-testid') == 'user-message') {
          role = 'you';
          content = serializeHTML(article);
        } else {
          // Skip non-message elements.
          continue;
        }
      } else if (article.classList.contains('font-claude-response')) {
        // Handle Claude messages.
        role = 'assistant';
        final assistantBody =
            article.querySelector('.standard-markdown') ?? article;
        content = serializeHTML(assistantBody);
      } else {
        // Skip unknown elements.
        continue;
      }

      if (content.isNotEmpty) {
        // Normalize content similar to ChatGPT extractor.
        content = content
            .replaceAll('\u200B', '')
            .replaceAll(RegExp(r'<p[^>]*>\s*<\/p>'), '');
        messages.add(ConversationMessage(
          author: role == 'you' ? 'You' : 'Claude',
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
  ConversationMetadata getMetadata() {
    final title = _getTitle();
    final messages = extractMessages();

    return ConversationMetadata(
      title: title,
      site: 'Claude',
      url: url,
      messageCount: messages.length,
      description: 'Claude conversation with ${messages.length} messages',
    );
  }

  String _getTitle() {
    // Try to get the page title first.
    final pageTitle = (document.querySelector('title')?.text ?? '').trim();
    if (pageTitle.isNotEmpty && pageTitle != 'Claude') {
      // Remove ' - Claude' suffix if present.
      return pageTitle.replaceFirst(RegExp(r' - Claude$'), '');
    }

    // Try to get title from header.
    final headerTitle =
        document.querySelector('header .font-tiempos')?.text.trim();
    if (headerTitle != null && headerTitle.isNotEmpty) {
      return headerTitle;
    }

    // Fall back to first user message.
    final first = _articles.isNotEmpty ? _articles.first : null;
    final firstUserMessage =
        first?.querySelector('[data-testid="user-message"]');
    if (firstUserMessage != null) {
      final text = firstUserMessage.text;
      // Truncate to first 50 characters if longer.
      return text.length > 50 ? '${text.substring(0, 50)}...' : text;
    }

    return 'Claude Conversation';
  }
}
