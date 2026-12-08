/// Gemini extractor. Port of `src/extractors/gemini.ts`.
library;

import 'package:html/dom.dart';

import '../types.dart';
import '../utils/dom.dart';
import 'base.dart';
import 'conversation.dart';

class GeminiExtractor extends ConversationExtractor {
  GeminiExtractor(
    Document document,
    String url, {
    Object? schemaOrgData,
    ExtractorOptions? options,
  })  : _conversationContainers =
            document.querySelectorAll('div.conversation-container'),
        super(document, url, schemaOrgData: schemaOrgData, options: options);

  final List<Element> _conversationContainers;
  List<Footnote> _footnotes = [];
  int? _messageCount;

  @override
  bool canExtract() => _conversationContainers.isNotEmpty;

  @override
  List<ConversationMessage> extractMessages() {
    _messageCount = 0;
    final messages = <ConversationMessage>[];

    _extractSources();

    for (final container in _conversationContainers) {
      final userQuery = container.querySelector('user-query');
      if (userQuery != null) {
        final queryText = userQuery.querySelector('.query-text');
        if (queryText != null) {
          final content = serializeHTML(queryText);
          messages.add(ConversationMessage(
            author: 'You',
            content: content.trim(),
            metadata: const {'role': 'user'},
          ));
        }
      }

      final modelResponse = container.querySelector('model-response');
      if (modelResponse != null) {
        final regularContent =
            modelResponse.querySelector('.model-response-text .markdown');
        final extendedContent =
            modelResponse.querySelector('#extended-response-markdown-content');
        final contentElement = extendedContent ?? regularContent;

        if (contentElement != null) {
          var content = serializeHTML(contentElement);

          final tempDiv = document.createElement('div');
          tempDiv.appendChild(parseHTML(document, content));

          for (final el in tempDiv.querySelectorAll('.table-content')) {
            // `table-content` is a PARTIAL selector in defuddle (table of
            // contents, will be removed), but a real table in Gemini (should be
            // kept).
            el.classList.remove('table-content');
          }

          content = serializeHTML(tempDiv);

          messages.add(ConversationMessage(
            author: 'Gemini',
            content: content.trim(),
            metadata: const {'role': 'assistant'},
          ));
        }
      }
    }
    _messageCount = messages.length;
    return messages;
  }

  void _extractSources() {
    final browseItems = document.querySelectorAll('browse-item');

    for (final item in browseItems) {
      final link = item.querySelector('a');
      if (link != null) {
        final rawHref = link.getAttribute('href') ?? '';
        var resolved = rawHref;
        if (rawHref.isNotEmpty) {
          try {
            resolved = Uri.parse(url).resolve(rawHref).toString();
          } catch (_) {
            resolved = rawHref;
          }
        }
        final linkUrl = resolved;
        final domain = link.querySelector('.domain')?.text.trim() ?? '';
        final title = link.querySelector('.title')?.text.trim() ?? '';

        if (linkUrl.isNotEmpty && (domain.isNotEmpty || title.isNotEmpty)) {
          _footnotes.add(Footnote(
            url: linkUrl,
            text: escapeHtml(title.isNotEmpty ? '$domain: $title' : domain),
          ));
        }
      }
    }
  }

  @override
  List<Footnote> getFootnotes() => _footnotes;

  @override
  ConversationMetadata getMetadata() {
    final title = _getTitle();
    final messageCount = _messageCount ?? extractMessages().length;
    return ConversationMetadata(
      title: title,
      site: 'Gemini',
      url: url,
      messageCount: messageCount,
      description: 'Gemini conversation with $messageCount messages',
    );
  }

  String _getTitle() {
    final pageTitle = (document.querySelector('title')?.text ?? '').trim();
    if (pageTitle.isNotEmpty &&
        pageTitle != 'Gemini' &&
        !pageTitle.contains('Gemini')) {
      return pageTitle;
    }

    final researchTitle = document.querySelector('.title-text')?.text.trim();
    if (researchTitle != null && researchTitle.isNotEmpty) {
      return researchTitle;
    }

    final firstContainer = _conversationContainers.isNotEmpty
        ? _conversationContainers.first
        : null;
    final firstUserQuery = firstContainer?.querySelector('.query-text');
    if (firstUserQuery != null) {
      final text = firstUserQuery.text;
      return text.length > 50 ? '${text.substring(0, 50)}...' : text;
    }

    return 'Gemini Conversation';
  }
}
