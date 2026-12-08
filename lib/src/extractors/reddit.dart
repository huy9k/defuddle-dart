// ignore_for_file: constant_identifier_names
/// Reddit extractor. Port of `src/extractors/reddit.ts`.
library;

import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

import '../types.dart';
import '../utils/comments.dart';
import '../utils/dom.dart';
import 'base.dart';

/// One entry parsed from Reddit's Atom feed.
class _FeedEntry {
  _FeedEntry({
    required this.id,
    required this.author,
    required this.title,
    required this.date,
    required this.url,
    required this.content,
  });

  final String id;
  final String author;
  final String title;
  final String date;
  final String url;
  final String content;
}

/// A fetched page as the Reddit path needs it.
class _FetchedPage {
  _FetchedPage({
    required this.ok,
    required this.status,
    required this.url,
    required this.text,
  });

  final bool ok;
  final int status;
  final String url;
  final String text;
}

class _RequestCacheEntry {
  _RequestCacheEntry(this.expires, this.page);

  int expires;
  final Future<_FetchedPage> page;
}

const int _REQUEST_CACHE_TTL_MS = 60 * 1000;
const int _REQUEST_ERROR_TTL_MS = 5 * 1000;
// One parse touches two URLs, so this holds a handful of concurrent parses.
const int _MAX_CACHE_ENTRIES = 16;
final Map<String, _RequestCacheEntry> _requestCache = {};

/// Reddit rejects requests with an empty User-Agent outright.
const String _USER_AGENT = 'defuddle (+https://defuddle.md)';

const Map<String, String> _XML_ENTITIES = {
  '&lt;': '<',
  '&gt;': '>',
  '&quot;': '"',
  '&apos;': "'",
  '&amp;': '&',
};

T? _firstOrNull<T>(Iterable<T> items) {
  for (final item in items) {
    return item;
  }
  return null;
}

/// `new Date(x).toISOString().split('T')[0]`, empty on unparseable input.
String _isoDate(String input) {
  if (input.isEmpty) return '';
  try {
    return DateTime.parse(input).toUtc().toIso8601String().split('T').first;
  } catch (_) {
    return '';
  }
}

/// Anonymous requests to old.reddit.com are redirected to `/login/`.
bool _isLoginWall(String finalUrl) {
  try {
    return RegExp(r'^/login/?$').hasMatch(Uri.parse(finalUrl).path);
  } catch (_) {
    return false;
  }
}

/// Decode the XML entities Atom uses to escape markup, single-pass.
String _decodeXmlEntities(String value) {
  return value.replaceAllMapped(
    RegExp(r'&(?:lt|gt|quot|apos|amp|#(\d+)|#x([0-9a-fA-F]+));'),
    (m) {
      final dec = m[1];
      final hex = m[2];
      if (dec != null || hex != null) {
        final code = int.parse(dec ?? hex!, radix: dec != null ? 10 : 16);
        return String.fromCharCode(code);
      }
      final entity = m[0]!;
      return _XML_ENTITIES[entity] ?? entity;
    },
  );
}

class RedditExtractor extends BaseExtractor {
  RedditExtractor(
    super.document,
    super.url, {
    super.schemaOrgData,
    super.options,
  }) {
    _shredditPost = document.querySelector('shreddit-post');
    _isOldReddit = document.querySelector('.thing.link') != null;
  }

  Element? _shredditPost;
  late bool _isOldReddit;

  @override
  bool canExtract() => _shredditPost != null || _isOldReddit;

  @override
  bool canExtractAsync() => _isCommentsPage() && !_isOldReddit;

  @override
  bool prefersAsync() {
    // In server/worker contexts, fetch full content including comments from
    // old.reddit.com, falling back to the Atom feed. In browser, use the
    // rendered DOM directly since both are CORS-blocked from www.reddit.com.
    // Dart stops short of the browser branch: there is no live page here.
    return _isCommentsPage() && !_isOldReddit;
  }

  bool _isCommentsPage() => RegExp(r'/r/.+/comments/').hasMatch(url);

  @override
  Future<ExtractorResult> extractAsync() async {
    // old.reddit.com carries scores and reply nesting that the public feed
    // does not, so it stays the preferred source.
    final fromOldReddit = await _tryOldReddit();
    if (fromOldReddit != null) return fromOldReddit;

    return _extractFromFeed();
  }

  Future<ExtractorResult?> _tryOldReddit() async {
    Uri oldUrl;
    try {
      oldUrl = Uri.parse(url).replace(host: 'old.reddit.com');
    } catch (_) {
      return null;
    }

    _FetchedPage? response;
    try {
      response = await _request(
        oldUrl.toString(),
        'text/html,application/xhtml+xml',
      );
    } catch (_) {
      response = null;
    }
    if (response == null || !response.ok || _isLoginWall(response.url)) {
      return null;
    }

    final doc = _parseDocument(response.text);
    // A login page reached through a redirect still has no post.
    return selectOne(doc, '.thing.link') != null
        ? _extractOldReddit(doc)
        : null;
  }

  /// Reddit's Atom feed is the only unauthenticated source still serving post
  /// content. It is flat and score-less, but the difference between a post and
  /// an error.
  Future<ExtractorResult> _extractFromFeed() async {
    final feedUrl = Uri.parse(url).replace(
      host: 'www.reddit.com',
      path: '${Uri.parse(url).path.replaceFirst(RegExp(r'/+$'), '')}/.rss',
    );

    final response = await _request(
      feedUrl.toString(),
      'application/atom+xml, application/rss+xml, application/xml',
    );

    if (!response.ok) {
      // 429 is Reddit throttling; 403 is the datacenter IP block.
      throw Exception('Failed to fetch ${feedUrl.host}: ${response.status}');
    }

    return _extractFeed(response.text);
  }

  /// Fetch through a short-lived cache, keyed by URL alone, bypassed when the
  /// caller supplies its own fetch.
  Future<_FetchedPage> _request(String url, String accept) {
    if (options?.fetch != null) return _send(url, accept);

    final now = DateTime.now().millisecondsSinceEpoch;
    final cached = _requestCache[url];
    if (cached != null && cached.expires > now) return cached.page;
    _requestCache.remove(url);

    final page = _send(url, accept);
    final entry = _RequestCacheEntry(now + _REQUEST_CACHE_TTL_MS, page);
    _requestCache[url] = entry;

    // A rejected fetch is cached only long enough to absorb the retry burst.
    page.then((_) {}, onError: (Object _) {
      entry.expires =
          DateTime.now().millisecondsSinceEpoch + _REQUEST_ERROR_TTL_MS;
    });

    while (_requestCache.length > _MAX_CACHE_ENTRIES) {
      _requestCache.remove(_requestCache.keys.first);
    }

    return page;
  }

  Future<_FetchedPage> _send(String url, String accept) async {
    final response = await fetch(
      url,
      FetchInit(headers: {'User-Agent': _USER_AGENT, 'Accept': accept}),
    );

    // The login wall is a full page that no caller reads, so skip buffering it.
    final finalUrl = url;
    final wanted = response.ok && !_isLoginWall(finalUrl);

    return _FetchedPage(
      ok: response.ok,
      status: response.status,
      url: finalUrl,
      text: wanted ? await response.text() : '',
    );
  }

  Document _parseDocument(String html) => parse(html);

  ExtractorResult _extractFeed(String xml) {
    final includeReplies = options?.includeReplies != false;
    // Building an entry parses and reserializes its body, so discard the ones
    // this parse does not want before paying for them.
    final entries = xml
        .split('<entry>')
        .skip(1)
        .where((entry) {
          final id = RegExp(r'<id>([\s\S]*?)</id>').firstMatch(entry)?[1] ?? '';
          return id.startsWith('t3_') ||
              (includeReplies && id.startsWith('t1_'));
        })
        .map(_parseFeedEntry)
        .toList();

    final post = _firstOrNull(entries.where((e) => e.id.startsWith('t3_')));
    final postBody = post?.content ?? '';

    final comments = buildCommentTree(
      entries
          .where((entry) => entry.id.startsWith('t1_'))
          .map((entry) => CommentData(
                author: entry.author,
                date: entry.date,
                content: entry.content,
                // The feed carries no parent links, so replies cannot be nested.
                depth: 0,
                url: entry.url.isNotEmpty ? entry.url : null,
              ))
          .toList(),
    );

    return _buildResult(
      postBody,
      comments,
      title: post?.title ?? '',
      author: post?.author ?? '',
      subreddit: _getSubreddit(),
    );
  }

  _FeedEntry _parseFeedEntry(String entry) {
    String field(RegExp pattern) =>
        (pattern.firstMatch(entry)?[1] ?? '').trim();

    return _FeedEntry(
      id: field(RegExp(r'<id>([\s\S]*?)</id>')),
      author: _decodeXmlEntities(
        field(RegExp(r'<author>[\s\S]*?<name>([\s\S]*?)</name>')),
      ).replaceFirst(RegExp(r'^/u/'), ''),
      title: _decodeXmlEntities(field(RegExp(r'<title>([\s\S]*?)</title>'))),
      date: field(RegExp(r'<updated>([\s\S]*?)</updated>')).split('T').first,
      url: _decodeXmlEntities(field(RegExp(r'<link[^>]*href="([^"]*)"'))),
      content: _feedContentHtml(
        field(RegExp(r'<content[^>]*>([\s\S]*?)</content>')),
      ),
    );
  }

  /// Feed entry bodies are HTML escaped into the XML and wrap the real content
  /// in the same `div.md` the old.reddit DOM uses.
  String _feedContentHtml(String escaped) {
    if (escaped.isEmpty) return '';

    final container = document.createElement('div');
    container.appendChild(parseHTML(document, _decodeXmlEntities(escaped)));

    final body = container.querySelector('.md');
    return body != null ? serializeHTML(body) : serializeHTML(container);
  }

  @override
  ExtractorResult extract() {
    if (_isOldReddit) return _extractOldReddit(document);

    final postTitle = document.querySelector('h1')?.tc.trim() ?? '';
    final subreddit = _getSubreddit();
    final postAuthor = _getPostAuthor();
    final postContent = _getPostContent();
    final description = _createDescription(postContent);

    final comments = options?.includeReplies != false ? _extractComments() : '';

    return _buildResult(
      postContent,
      comments,
      title: postTitle,
      author: postAuthor,
      subreddit: subreddit,
      description: description,
    );
  }

  /// Every source differs only in where title, author and body come from, so
  /// they share one result shape.
  ExtractorResult _buildResult(
    String postBody,
    String comments, {
    required String title,
    required String author,
    required String subreddit,
    String? description,
  }) {
    final contentHtml = buildContentHtml('reddit', postBody, comments);

    return ExtractorResult(
      content: contentHtml,
      contentHtml: contentHtml,
      extractedContent: {
        'postId': _getPostId(),
        'subreddit': subreddit,
        'postAuthor': author,
      },
      variables: {
        'title': title,
        'author': author,
        'site': 'r/$subreddit',
        'description': description ?? _createDescription(postBody),
      },
    );
  }

  ExtractorResult _extractOldReddit(Node root) {
    final thingLink = selectOne(root, '.thing.link');
    final postTitle = thingLink?.querySelector('a.title')?.tc.trim() ?? '';
    final postAuthor = thingLink?.getAttribute('data-author') ?? '';
    final subreddit = thingLink?.getAttribute('data-subreddit') ?? '';
    final postBodyEl = thingLink?.querySelector('.usertext-body .md');
    final postBody = postBodyEl != null ? serializeHTML(postBodyEl) : '';

    var comments = '';
    if (options?.includeReplies != false) {
      final commentArea = selectOne(root, '.commentarea .sitetable');
      comments = buildCommentTree(
          commentArea != null ? _collectOldRedditComments(commentArea) : []);
    }

    return _buildResult(
      postBody,
      comments,
      title: postTitle,
      author: postAuthor,
      subreddit: subreddit,
    );
  }

  String _getPostContent() {
    final textBodyEl = _shredditPost?.querySelector('[slot="text-body"]');
    final textBody = textBodyEl != null ? serializeHTML(textBodyEl) : '';
    final mediaBody =
        _shredditPost?.querySelector('#post-image')?.outerHTML ?? '';

    return textBody + mediaBody;
  }

  String _extractComments() {
    final comments = selectAll(document, 'shreddit-comment');
    return _processComments(comments);
  }

  String _getPostId() {
    final match = RegExp(r'comments/([a-zA-Z0-9]+)').firstMatch(url);
    return match?[1] ?? '';
  }

  String _getSubreddit() {
    final match = RegExp(r'/r/([^/]+)').firstMatch(url);
    return match?[1] ?? '';
  }

  String _getPostAuthor() => _shredditPost?.getAttribute('author') ?? '';

  String _createDescription(String postContent) {
    if (postContent.isEmpty) return '';

    final tempDiv = document.createElement('div');
    tempDiv.appendChild(parseHTML(document, postContent));
    var text = tempDiv.tc.trim();
    if (text.length > 140) text = text.substring(0, 140);
    return text.replaceAll(RegExp(r'\s+'), ' ');
  }

  List<CommentData> _collectOldRedditComments(
    Element container, [
    int depth = 0,
  ]) {
    final result = <CommentData>[];
    final comments = selectAll(container, ':scope > .thing.comment');

    for (final comment in comments) {
      final author = comment.getAttribute('data-author') ?? '';
      final permalink = comment.getAttribute('data-permalink') ?? '';
      final score =
          comment.querySelector('.entry .tagline .score.unvoted')?.tc.trim() ??
              '';
      final timeEl = comment.querySelector('.entry .tagline time[datetime]');
      final datetime = timeEl?.getAttribute('datetime') ?? '';
      final date = _isoDate(datetime);
      final bodyEl = comment.querySelector('.entry .usertext-body .md');
      final body = bodyEl != null ? serializeHTML(bodyEl) : '';

      result.add(CommentData(
        author: author,
        date: date,
        content: body,
        depth: depth,
        score: score.isNotEmpty ? score : null,
        url: permalink.isNotEmpty ? 'https://reddit.com$permalink' : null,
      ));

      final childContainer = comment.querySelector('.child > .sitetable');
      if (childContainer != null) {
        result.addAll(_collectOldRedditComments(childContainer, depth + 1));
      }
    }

    return result;
  }

  String _processComments(List<Element> comments) {
    final commentData = <CommentData>[];

    for (final comment in comments) {
      final depth = int.tryParse(comment.getAttribute('depth') ?? '0') ?? 0;
      final author = comment.getAttribute('author') ?? '';
      final score = comment.getAttribute('score') ?? '0';
      final permalink = comment.getAttribute('permalink') ?? '';
      final commentEl = comment.querySelector('[slot="comment"]');
      final content = commentEl != null ? serializeHTML(commentEl) : '';

      final created = comment.getAttribute('created');
      final timestamp = created ??
          comment.querySelector('time')?.getAttribute('datetime') ??
          '';
      final date = _isoDate(timestamp);

      commentData.add(CommentData(
        author: author,
        date: date,
        content: content,
        depth: depth,
        score: '$score points',
        url: permalink.isNotEmpty ? 'https://reddit.com$permalink' : null,
      ));
    }

    return buildCommentTree(commentData);
  }
}

extension _TextExt on Node {
  /// `.textContent()` as a non-null string.
  String get tc => textContent() ?? '';
}
