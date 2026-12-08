/// Core value types shared across the Defuddle pipeline.
///
/// Faithful port of `src/types.ts` and `src/types/extractors.ts`.
library;

import 'dart:convert';

/// A single meta tag found on the page.
class MetaTagItem {
  MetaTagItem({this.name, this.property, this.content});

  final String? name;
  final String? property;
  final String? content;
}

/// One element removed during the pipeline, recorded in debug mode.
class DebugRemoval {
  DebugRemoval({
    required this.step,
    this.selector,
    this.reason,
    required this.text,
  });

  final String step;
  final String? selector;
  final String? reason;
  final String text;
}

/// Debug information returned when `debug` is enabled.
class DebugInfo {
  DebugInfo({
    required this.contentSelector,
    required this.removals,
    this.errors,
  });

  final String contentSelector;
  final List<DebugRemoval> removals;
  final List<String>? errors;
}

/// Metadata extracted from the page.
class DefuddleMetadata {
  DefuddleMetadata({
    this.title = '',
    this.description = '',
    this.domain = '',
    this.favicon = '',
    this.image = '',
    this.language = '',
    this.parseTime = 0,
    this.published = '',
    this.author = '',
    this.site = '',
    this.schemaOrgData,
    this.wordCount = 0,
  });

  String title;
  String description;
  String domain;
  String favicon;
  String image;
  String language;
  int parseTime;
  String published;
  String author;
  String site;
  Object? schemaOrgData;
  int wordCount;
}

/// The result of parsing a document.
class DefuddleResponse extends DefuddleMetadata {
  DefuddleResponse({
    super.title,
    super.description,
    super.domain,
    super.favicon,
    super.image,
    super.language,
    super.parseTime,
    super.published,
    super.author,
    super.site,
    super.schemaOrgData,
    super.wordCount,
    this.content = '',
    this.contentMarkdown,
    this.extractorType,
    this.metaTags,
    this.debug,
    this.profile,
    this.variables,
  });

  String content;
  String? contentMarkdown;
  String? extractorType;
  List<MetaTagItem>? metaTags;
  DebugInfo? debug;
  Map<String, num>? profile;
  Map<String, String>? variables;
}

/// Signature for a custom fetch override, mirroring `typeof fetch` injection.
typedef DefuddleFetch = Future<FetchResponse> Function(
  String url, [
  FetchInit? init,
]);

/// Subset of the JS `RequestInit` used by async extractors.
class FetchInit {
  FetchInit({this.method, this.headers, this.body});

  final String? method;
  final Map<String, String>? headers;
  final String? body;
}

/// Minimal HTTP response surface used by async extractors.
class FetchResponse {
  FetchResponse(
      {required this.status, required this.body, this.headers = const {}});

  final int status;
  final String body;
  final Map<String, String> headers;

  bool get ok => status >= 200 && status < 300;

  /// Mirrors `response.text()` in JS.
  Future<String> text() async => body;

  /// Mirrors `response.json()` in JS.
  Object? json() => jsonDecode(body);
}

/// Options controlling a parse.
///
/// Defaults mirror `DefuddleOptions` in `src/types.ts`.
class DefuddleOptions {
  DefuddleOptions({
    this.debug = false,
    this.url,
    this.markdown = false,
    this.separateMarkdown = false,
    this.removeExactSelectors = true,
    this.removePartialSelectors = true,
    this.removeImages = false,
    this.useAsync = true,
    this.removeHiddenElements = true,
    this.removeLowScoring = true,
    this.removeSmallImages = true,
    this.standardize = true,
    this.removeContentPatterns = true,
    this.contentSelector,
    this.language,
    this.includeReplies = 'extractors',
    this.profile = false,
    this.fetch,
  });

  bool debug;
  String? url;
  bool markdown;
  bool separateMarkdown;
  bool removeExactSelectors;
  bool removePartialSelectors;
  bool removeImages;
  bool useAsync;
  bool removeHiddenElements;
  bool removeLowScoring;
  bool removeSmallImages;
  bool standardize;
  bool removeContentPatterns;
  String? contentSelector;
  String? language;

  /// `true`, `false`, or the string `'extractors'`.
  Object? includeReplies;
  bool profile;
  DefuddleFetch? fetch;

  /// True when replies should be included at all.
  bool get includeRepliesEnabled => includeReplies != false;

  /// True when `includeReplies == 'extractors'`.
  bool get includeRepliesExtractorsOnly => includeReplies == 'extractors';

  DefuddleOptions copyWith({
    bool? removePartialSelectors,
    bool? removeExactSelectors,
    String? contentSelector,
  }) =>
      DefuddleOptions(
        debug: debug,
        url: url,
        markdown: markdown,
        separateMarkdown: separateMarkdown,
        removeExactSelectors: removeExactSelectors ?? this.removeExactSelectors,
        removePartialSelectors:
            removePartialSelectors ?? this.removePartialSelectors,
        removeImages: removeImages,
        useAsync: useAsync,
        removeHiddenElements: removeHiddenElements,
        removeLowScoring: removeLowScoring,
        removeSmallImages: removeSmallImages,
        standardize: standardize,
        removeContentPatterns: removeContentPatterns,
        contentSelector: contentSelector ?? this.contentSelector,
        language: language,
        includeReplies: includeReplies,
        profile: profile,
        fetch: fetch,
      );
}

// --- Extractor result types (src/types/extractors.ts) ------------------------

class ConversationMessage {
  ConversationMessage({
    required this.author,
    required this.content,
    this.timestamp,
    this.metadata,
  });

  String author;
  String content;
  String? timestamp;
  Map<String, String>? metadata;
}

class ConversationMetadata {
  ConversationMetadata({
    required this.title,
    required this.site,
    required this.url,
    required this.messageCount,
    this.description,
  });

  String title;
  String site;
  String url;
  int messageCount;
  String? description;
}

class Footnote {
  Footnote({required this.url, required this.text});

  String url;
  String text;
}

class ExtractorResult {
  ExtractorResult({
    required this.content,
    required this.contentHtml,
    this.contentSelector,
    this.extractedContent,
    this.variables,
  });

  String content;
  String contentHtml;
  String? contentSelector;
  Map<String, String>? extractedContent;
  Map<String, String>? variables;
}
