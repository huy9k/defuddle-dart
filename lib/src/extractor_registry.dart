/// Extractor registry. Port of `src/extractor-registry.ts`.
library;

import 'package:html/dom.dart';

import 'extractors/base.dart';
import 'extractors/bbcode_data.dart';
import 'extractors/bilibili.dart';
import 'extractors/bluesky.dart';
import 'extractors/c2_wiki.dart';
import 'extractors/chatgpt.dart';
import 'extractors/claude.dart';
import 'extractors/discourse.dart';
import 'extractors/gemini.dart';
import 'extractors/github.dart';
import 'extractors/gmail.dart';
import 'extractors/grok.dart';
import 'extractors/hackernews.dart';
import 'extractors/leetcode.dart';
import 'extractors/linkedin.dart';
import 'extractors/lwn.dart';
import 'extractors/mastodon.dart';
import 'extractors/medium.dart';
import 'extractors/nytimes.dart';
import 'extractors/reddit.dart';
import 'extractors/substack.dart';
import 'extractors/threads.dart';
import 'extractors/twitter.dart';
import 'extractors/wikipedia.dart';
import 'extractors/x_article.dart';
import 'extractors/x_oembed.dart';
import 'extractors/youtube.dart';

typedef ExtractorConstructor = BaseExtractor Function(
  Document document,
  String url,
  Object? schemaOrgData,
  ExtractorOptions? options,
);

class _ExtractorMapping {
  _ExtractorMapping(this.patterns, this.extractor);

  /// Each entry is either a `String` (matched against the hostname) or a
  /// `RegExp` (matched against the full URL).
  final List<Object> patterns;
  final ExtractorConstructor extractor;
}

class ExtractorRegistry {
  static final List<_ExtractorMapping> _mappings = [];
  static bool _didInitialize = false;

  static void initialize() {
    // Register all extractors with their URL patterns.
    // X Article must be registered BEFORE Twitter to take priority.
    register(
      ['x.com', 'twitter.com'],
      (d, u, s, o) => XArticleExtractor(d, u, schemaOrgData: s, options: o),
    );

    register(
      ['twitter.com', RegExp(r'/x\.com/.*')],
      (d, u, s, o) => TwitterExtractor(d, u, schemaOrgData: s, options: o),
    );

    register(
      ['x.com', 'twitter.com'],
      (d, u, s, o) => XOembedExtractor(d, u, schemaOrgData: s, options: o),
    );

    register(
      ['mail.google.com'],
      (d, u, s, o) => GmailExtractor(d, u, schemaOrgData: s, options: o),
    );

    register(
      [
        'reddit.com',
        'old.reddit.com',
        'new.reddit.com',
        RegExp(r'^https:\/\/[^\/]+\.reddit\.com'),
      ],
      (d, u, s, o) => RedditExtractor(d, u, schemaOrgData: s, options: o),
    );

    register(
      [
        'youtube.com',
        'youtu.be',
        RegExp(r'youtube\.com/watch\?v=.*'),
        RegExp(r'youtu\.be/.*'),
      ],
      (d, u, s, o) => YoutubeExtractor(d, u, schemaOrgData: s, options: o),
    );

    register(
      [
        'bilibili.com',
        RegExp(r'www\.bilibili\.com/video/BV[0-9A-Za-z]+'),
      ],
      (d, u, s, o) => BilibiliExtractor(d, u, schemaOrgData: s, options: o),
    );

    register(
      ['news.ycombinator.com'],
      (d, u, s, o) => HackerNewsExtractor(d, u, schemaOrgData: s, options: o),
    );

    register(
      [RegExp(r'^https?:\/\/chatgpt\.com\/(c|share)\/.*')],
      (d, u, s, o) => ChatGPTExtractor(d, u, schemaOrgData: s, options: o),
    );

    register(
      [
        'claude.ai',
        RegExp(r'^https?:\/\/claude\.ai\/(chat|share)\/.*'),
      ],
      (d, u, s, o) => ClaudeExtractor(d, u, schemaOrgData: s, options: o),
    );

    register(
      [RegExp(r'^https?:\/\/grok\.com\/(chat|share)(\/.*)?$')],
      (d, u, s, o) => GrokExtractor(d, u, schemaOrgData: s, options: o),
    );

    register(
      [RegExp(r'^https?:\/\/gemini\.google\.com\/app\/.*')],
      (d, u, s, o) => GeminiExtractor(d, u, schemaOrgData: s, options: o),
    );

    register(
      [
        'github.com',
        RegExp(r'^https?:\/\/github\.com\/.*'),
      ],
      (d, u, s, o) => GitHubExtractor(d, u, schemaOrgData: s, options: o),
    );

    register(
      ['linkedin.com'],
      (d, u, s, o) => LinkedInExtractor(d, u, schemaOrgData: s, options: o),
    );

    register(
      ['threads.net', 'www.threads.com', 'threads.com'],
      (d, u, s, o) => ThreadsExtractor(d, u, schemaOrgData: s, options: o),
    );

    register(
      ['bsky.app'],
      (d, u, s, o) => BlueskyExtractor(d, u, schemaOrgData: s, options: o),
    );

    register(
      ['medium.com', RegExp(r'\.medium\.com')],
      (d, u, s, o) => MediumExtractor(d, u, schemaOrgData: s, options: o),
    );

    register(
      ['wiki.c2.com'],
      (d, u, s, o) => C2WikiExtractor(d, u, schemaOrgData: s, options: o),
    );

    register(
      [
        RegExp(r'^https?:\/\/substack\.com\/@[^/]+\/note\/.+'),
        RegExp(r'^https?:\/\/substack\.com\/home\/post\/p-\d+'),
        'substack.com',
      ],
      (d, u, s, o) => SubstackExtractor(d, u, schemaOrgData: s, options: o),
    );

    register(
      ['nytimes.com'],
      (d, u, s, o) => NytimesExtractor(d, u, schemaOrgData: s, options: o),
    );

    register(
      ['wikipedia.org'],
      (d, u, s, o) => WikipediaExtractor(d, u, schemaOrgData: s, options: o),
    );

    register(
      [RegExp(r'/@[^/]+\/\d+')],
      (d, u, s, o) => MastodonExtractor(d, u, schemaOrgData: s, options: o),
    );

    register(
      [RegExp(r'/t/[^/]+\/\d+')],
      (d, u, s, o) => DiscourseExtractor(d, u, schemaOrgData: s, options: o),
    );

    register(
      ['leetcode.com'],
      (d, u, s, o) => LeetCodeExtractor(d, u, schemaOrgData: s, options: o),
    );

    register(
      ['lwn.net'],
      (d, u, s, o) => LwnExtractor(d, u, schemaOrgData: s, options: o),
    );

    register(
      [RegExp(r'.*')],
      (d, u, s, o) => BbcodeDataExtractor(d, u, schemaOrgData: s, options: o),
    );
  }

  static void register(
    List<Object> patterns,
    ExtractorConstructor extractor,
  ) {
    _mappings.add(_ExtractorMapping(patterns, extractor));
  }

  static BaseExtractor? findExtractor(
    Document document,
    String url,
    Object? schemaOrgData,
    ExtractorOptions? options,
  ) {
    _ensureInitialized();
    return _findByPredicate(
        document, url, schemaOrgData, (e) => e.canExtract(), options);
  }

  static BaseExtractor? findAsyncExtractor(
    Document document,
    String url,
    Object? schemaOrgData,
    ExtractorOptions? options,
  ) {
    _ensureInitialized();
    return _findByPredicate(
        document, url, schemaOrgData, (e) => e.canExtractAsync(), options);
  }

  static BaseExtractor? findPreferredAsyncExtractor(
    Document document,
    String url,
    Object? schemaOrgData,
    ExtractorOptions? options,
  ) {
    _ensureInitialized();
    return _findByPredicate(
      document,
      url,
      schemaOrgData,
      (e) => e.canExtractAsync() && e.prefersAsync(),
      options,
    );
  }

  /// Backwards-compatible alias for [findExtractor].
  static BaseExtractor? getExtractor(
    Document document,
    String url,
    Object? schemaOrgData,
    ExtractorOptions? options,
  ) =>
      findExtractor(document, url, schemaOrgData, options);

  static void _ensureInitialized() {
    if (_didInitialize) return;
    _didInitialize = true;
    initialize();
  }

  static BaseExtractor? _findByPredicate(
    Document document,
    String url,
    Object? schemaOrgData,
    bool Function(BaseExtractor) predicate,
    ExtractorOptions? options,
  ) {
    try {
      final domain = Uri.parse(url).host;

      for (final mapping in _mappings) {
        final matches = mapping.patterns.any((pattern) {
          if (pattern is RegExp) return pattern.hasMatch(url);
          return domain.contains(pattern as String);
        });

        if (matches) {
          final instance =
              mapping.extractor(document, url, schemaOrgData, options);
          if (predicate(instance)) return instance;
        }
      }

      return null;
    } catch (error) {
      // ignore: avoid_print
      print('Error finding extractor: $error');
      return null;
    }
  }
}
