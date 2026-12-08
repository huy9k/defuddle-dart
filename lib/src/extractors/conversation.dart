/// Shared base for conversation-style extractors. Port of
/// `src/extractors/_conversation.ts`.
library;

import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

import '../defuddle.dart';
import '../types.dart';
import '../utils/dom.dart';
import 'base.dart';

/// Base class for extractors that rebuild a message thread.
abstract class ConversationExtractor extends BaseExtractor {
  ConversationExtractor(
    Document document,
    String url, {
    Object? schemaOrgData,
    ExtractorOptions? options,
  }) : super(document, url, schemaOrgData: schemaOrgData, options: options);

  List<ConversationMessage> extractMessages();

  ConversationMetadata getMetadata();

  List<Footnote> getFootnotes() => const [];

  @override
  ExtractorResult extract() {
    final messages = extractMessages();
    final metadata = getMetadata();
    final footnotes = getFootnotes();
    final rawContentHtml = createContentHtml(messages, footnotes);

    // Create a temporary document to run Defuddle on our content.
    final tempDoc = createTemporaryDocument();
    final container = tempDoc.createElement('article');
    final fragment = parseHTML(tempDoc, rawContentHtml);
    for (final node in fragment.nodes.toList()) {
      node.remove();
      container.nodes.add(node);
    }
    tempDoc.body!.appendChild(container);

    // Run Defuddle on our formatted content.
    final defuddled =
        Defuddle(tempDoc, DefuddleOptions(url: 'about:blank')).parse();
    final contentHtml = defuddled.content;

    return ExtractorResult(
      content: contentHtml,
      contentHtml: contentHtml,
      extractedContent: {
        'messageCount': messages.length.toString(),
      },
      variables: {
        'title': metadata.title.isEmpty ? 'Conversation' : metadata.title,
        'site': metadata.site,
        'description': metadata.description ??
            '${metadata.site} conversation with ${messages.length} messages',
        'wordCount': defuddled.wordCount.toString(),
      },
    );
  }

  Document createTemporaryDocument() =>
      parse('<!doctype html><html><body></body></html>');

  String createContentHtml(
    List<ConversationMessage> messages,
    List<Footnote> footnotes,
  ) {
    final buffer = StringBuffer();
    for (var index = 0; index < messages.length; index++) {
      final message = messages[index];
      final timestampHtml = message.timestamp != null
          ? '<div class="message-timestamp">'
              '${escapeHtml(message.timestamp!)}</div>'
          : '';

      // Content may already carry paragraph tags.
      final hasParagraphs =
          RegExp(r'<p[^>]*>[\s\S]*?</p>', caseSensitive: false)
              .hasMatch(message.content);
      // The one deliberately raw value: subclasses build it from page nodes
      // they already serialized. Everything else is escaped.
      final contentHtml =
          hasParagraphs ? message.content : '<p>${message.content}</p>';

      // Metadata keys become part of an attribute name; restrict to safe chars.
      final dataAttributes = message.metadata != null
          ? message.metadata!.entries
              .where((e) => RegExp(r'^[a-z][a-z0-9-]*$', caseSensitive: false)
                  .hasMatch(e.key))
              .map((e) => 'data-${e.key}="${escapeHtml(e.value)}"')
              .join(' ')
          : '';

      buffer.write('''
			<div class="message message-${escapeHtml(message.author.toLowerCase())}" $dataAttributes>
				<div class="message-header">
					<p class="message-author"><strong>${escapeHtml(message.author)}</strong></p>
					$timestampHtml
				</div>
				<div class="message-content">
					$contentHtml
				</div>
			</div>${index < messages.length - 1 ? '\n<hr>' : ''}''');
    }
    final messagesHtml = buffer.toString().trim();

    // `footnote.text` is raw HTML by contract, escaped at construction sites.
    final footnotesHtml = footnotes.isNotEmpty
        ? '''
			<div id="footnotes">
				<ol>
					${_footnotesHtml(footnotes)}
				</ol>
			</div>'''
        : '';

    return '$messagesHtml\n$footnotesHtml'.trim();
  }

  String _footnotesHtml(List<Footnote> footnotes) {
    final buffer = StringBuffer();
    for (var index = 0; index < footnotes.length; index++) {
      final footnote = footnotes[index];
      buffer.write('''
						<li class="footnote" id="fn:${index + 1}">
							<p>
								<a href="${escapeHtml(footnote.url)}" target="_blank">${footnote.text}</a>&nbsp;<a href="#fnref:${index + 1}" class="footnote-backref">↩</a>
							</p>
						</li>
					''');
    }
    return buffer.toString();
  }
}
