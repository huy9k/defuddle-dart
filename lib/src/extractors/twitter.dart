/// Twitter/X extractor. Port of `src/extractors/twitter.ts`.
library;

import 'package:html/dom.dart';

import '../types.dart';
import '../utils/comments.dart';
import '../utils/dom.dart';
import 'base.dart';

class _StatusLink {
  _StatusLink(this.href, this.handle, this.id);

  final String href;
  final String handle;
  final String id;
}

class _UserInfo {
  _UserInfo({
    required this.fullName,
    required this.handle,
    required this.date,
    required this.permalink,
  });

  final String fullName;
  final String handle;
  final String date;
  final String permalink;
}

T? _firstOrNull<T>(Iterable<T> items) {
  for (final item in items) {
    return item;
  }
  return null;
}

/// True when [node] is [root] or one of its descendants.
bool _containsDescendant(Node root, Node? node) {
  var current = node;
  while (current != null) {
    if (current == root) return true;
    current = current.parentNode;
  }
  return false;
}

/// Replace [el] with all of its child nodes, preserving order.
void _unwrap(Element el) {
  final parent = el.parentNode;
  if (parent == null) return;
  for (final child in el.nodes.toList()) {
    child.remove();
    parent.insertBefore(child, el);
  }
  el.remove();
}

class TwitterExtractor extends BaseExtractor {
  TwitterExtractor(
    super.document,
    super.url, {
    super.schemaOrgData,
    super.options,
  }) {
    final legacy =
        document.querySelector('article[data-testid="tweet"]') != null;
    _classifyEntries(legacy ? _legacyEntries() : _conversationEntries());

    // A markup change must never yield nothing: a bare post beats falling
    // through to the generic extractor, which produces unusable output.
    if (_mainTweet == null) {
      _mainTweet = legacy
          ? document.querySelector('article[data-testid="tweet"]')
          : _firstOrNull(_topLevelPosts());
    }
  }

  Element? _mainTweet;
  final List<Element> _threadTweets = [];
  final List<Element> _replyTweets = [];
  final List<int> _replyDepths = [];

  /// Tweets in timeline order, with null where a cell holds no tweet.
  List<Element?> _legacyEntries() => _conversationCells()
      .map((cell) => cell.querySelector('article[data-testid="tweet"]'))
      .toList();

  /// Posts that aren't quoted inside another post, in the X redesign.
  List<Element> _topLevelPosts() {
    return selectAll(document, 'article').where((article) {
      final parent = article.parentElement;
      final inArticle =
          parent != null && closestElementOf(parent, 'article') != null;
      return !inArticle && _statusLink(article) != null;
    }).toList();
  }

  /// Posts in the redesigned X, with null between list items.
  List<Element?> _conversationEntries() {
    final posts = _topLevelPosts();
    final list = _firstOrNull(
      posts
          .map((post) => closestElementOf(post, 'li')?.parentElement)
          .whereType<Element>(),
    );
    if (list == null) return posts.take(1).toList();

    final entries = <Element?>[];
    for (final item in list.children) {
      final itemPosts =
          posts.where((post) => _containsDescendant(item, post)).toList();
      if (itemPosts.isEmpty &&
          entries.isNotEmpty &&
          item.querySelector('h2') != null) {
        break;
      }
      entries.addAll(itemPosts);
      entries.add(null);
    }
    return entries;
  }

  /// Conversation cells, in document order, stopping at X's trailing sections.
  List<Element> _conversationCells() {
    final cells = <Element>[];

    for (final el
        in selectAll(document, '[data-testid="cellInnerDiv"], section, h2')) {
      if (el.getAttribute('data-testid') == 'cellInnerDiv') {
        cells.add(el);
      } else if (cells.isNotEmpty &&
          closestElementOf(el, 'article[data-testid="tweet"]') == null) {
        // A heading inside a tweet belongs to that tweet, not to a boundary.
        break;
      }
    }

    return cells;
  }

  /// Walk entries to classify tweets into main, thread and replies.
  void _classifyEntries(List<Element?> entries) {
    var mainHandle = '';
    var threadEnded = false;
    var lastWasTweet = false;
    var currentDepth = 0;

    for (final article in entries) {
      if (article == null) {
        lastWasTweet = false;
        continue;
      }

      if (_mainTweet == null) {
        _mainTweet = article;
        mainHandle = _getHandle(article);
        lastWasTweet = true;
        continue;
      }

      final handle = _getHandle(article);

      // Before the thread has ended, self-replies by the main author are part
      // of the thread (post content).
      if (!threadEnded && handle.isNotEmpty && handle == mainHandle) {
        _threadTweets.add(article);
        lastWasTweet = true;
        continue;
      }

      // First tweet by a different person ends the thread.
      threadEnded = true;

      // Determine reply depth.
      currentDepth = lastWasTweet ? currentDepth + 1 : 0;

      _replyTweets.add(article);
      _replyDepths.add(currentDepth);
      lastWasTweet = true;
    }
  }

  @override
  bool canExtract() => _mainTweet != null;

  @override
  ExtractorResult extract() {
    // Build post content from main tweet + thread (self-replies).
    final parts = <String>[_extractTweetContent(_mainTweet)];
    for (final tweet in _threadTweets) {
      parts.add(_extractTweetContent(tweet));
    }
    final postContent = parts.join('\n<hr>\n');

    final comments = options?.includeReplies != false ? _extractComments() : '';

    final contentHtml = buildContentHtml('twitter', postContent, comments);

    final tweetId = _getTweetId();
    final tweetAuthor = _getTweetAuthor();
    final description = _createDescription(_mainTweet);
    final title = postTitle(tweetAuthor, 'X');

    return ExtractorResult(
      content: contentHtml,
      contentHtml: contentHtml,
      extractedContent: {
        'tweetId': tweetId,
        'tweetAuthor': tweetAuthor,
      },
      variables: {
        'title': title,
        'author': tweetAuthor,
        'site': 'X (Twitter)',
        'description': description,
      },
    );
  }

  String _extractComments() {
    if (_replyTweets.isEmpty) return '';

    final commentData = <CommentData>[];
    for (var i = 0; i < _replyTweets.length; i++) {
      final tweet = _replyTweets[i];
      final userInfo = _extractUserInfo(tweet);
      final content = _extractTweetContent(tweet);

      commentData.add(CommentData(
        author: userInfo.fullName.isNotEmpty
            ? '${userInfo.fullName} ${userInfo.handle}'
            : userInfo.handle,
        date: userInfo.date,
        content: content,
        depth: _replyDepths[i],
        url: userInfo.permalink,
      ));
    }

    return buildCommentTree(commentData);
  }

  // X routes that are not profiles, so /<name> in these cases is not a handle.
  static const Set<String> _reservedPaths = {
    'i',
    'home',
    'explore',
    'search',
    'notifications',
    'messages',
    'settings',
    'compose',
    'hashtag',
    'intent',
  };

  static final RegExp _statusPath = RegExp(
      r'^(?:https?:\/\/(?:www\.)?(?:x|twitter)\.com)?\/(\w{1,15})\/status\/(\d+)\/?(?:[?#]|$)');
  static const String _embeddedPost = '[data-slot="embedded-tweet-frame"]';

  /// Matches of [selector] in [root] that aren't inside a quoted post.
  List<Element> _own(Element root, String selector) {
    return selectAll(root, selector).where((el) {
      final parent = el.parentElement;
      final scope = parent != null
          ? closestElementOf(parent, 'article, $_embeddedPost')
          : null;
      return scope == null ||
          scope == root ||
          !_containsDescendant(root, scope);
    }).toList();
  }

  /// The post's own permalink, which also gives its author and ID.
  _StatusLink? _statusLink(Element tweet) {
    for (final link in _own(tweet, 'a[href]')) {
      final href = link.getAttribute('href') ?? '';
      final match = _statusPath.firstMatch(href);
      if (match != null) {
        return _StatusLink(href, match[1]!, match[2]!);
      }
    }
    return null;
  }

  Element? _tweetTextElement(Element tweet) {
    final direct = tweet.querySelector('[data-testid="tweetText"]');
    if (direct != null) return direct;
    return _firstOrNull(_own(tweet, 'div[dir="auto"][lang]'));
  }

  /// Post IDs since November 2010 encode the time they were created.
  String _snowflakeDate(String id) {
    if (id.length < 15) return '';
    final parsed = int.tryParse(id);
    if (parsed == null) return '';
    final time = (parsed / 4194304).floor() + 1288834974657;
    return DateTime.fromMillisecondsSinceEpoch(time, isUtc: true)
        .toIso8601String()
        .split('T')
        .first;
  }

  /// The @handle for a tweet, tried in order of reliability.
  String _getHandle(Element tweet) {
    final nameElement = tweet.querySelector('[data-testid="User-Name"]');
    if (nameElement == null) {
      final status = _statusLink(tweet);
      return status != null ? '@${status.handle}' : '';
    }

    final links = selectAll(nameElement, 'a');

    for (final link in links) {
      final text = link.tc.trim();
      if (RegExp(r'^@\w{1,15}$').hasMatch(text)) return text;
    }

    for (final link in links) {
      final href = link.getAttribute('href') ?? '';
      final match = RegExp(r'^(?:https?:\/\/[^/]+)?\/(\w{1,15})(?:\/|$)')
          .firstMatch(href);
      if (match != null && !_reservedPaths.contains(match[1]!.toLowerCase())) {
        return '@${match[1]}';
      }
    }

    final match = RegExp(r'@(\w{1,15})').firstMatch(nameElement.tc);
    return match != null ? '@${match[1]}' : '';
  }

  String _formatTweetText(String text) {
    if (text.isEmpty) return '';

    // Create a temporary div to parse and clean the HTML.
    final tempDiv = document.createElement('div');
    tempDiv.appendChild(parseHTML(document, text));

    // Convert links to plain text with @ handles.
    for (final link in selectAll(tempDiv, 'a')) {
      final handle = link.tc.trim();
      link.replaceWith(Text(handle));
    }

    // Remove unnecessary spans and divs but keep their content.
    for (final element in selectAll(tempDiv, 'span, div')) {
      _unwrap(element);
    }

    // Get cleaned text and split into paragraphs.
    final cleanText = serializeHTML(tempDiv);
    final paragraphs = cleanText
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();

    // Wrap each paragraph in <p> tags.
    return paragraphs.map((p) => '<p>$p</p>').join('\n');
  }

  void _replaceEmojiImages(Element container) {
    for (final img in selectAll(container, 'img[src*="/emoji/"]')) {
      final altText = img.getAttribute('alt');
      if (altText != null && altText.isNotEmpty) {
        img.replaceWith(Text(altText));
      }
    }
  }

  Element? _findQuotedTweet(Element tweet) {
    final embedded = _firstOrNull(_own(tweet, _embeddedPost));
    if (embedded != null) return embedded;

    final found = tweet
        .querySelector('[aria-labelledby*="id__"]')
        ?.querySelector('[data-testid="User-Name"]');
    return found != null
        ? closestElementOf(found, '[aria-labelledby*="id__"]')
        : null;
  }

  String _extractTweetContent(Element? tweet) {
    if (tweet == null) return '';

    final tweetClone = tweet.cloneNode(true);
    _replaceEmojiImages(tweetClone);

    final tweetTextEl = _tweetTextElement(tweetClone);
    final tweetText = tweetTextEl != null ? serializeHTML(tweetTextEl) : '';
    final formattedText = _formatTweetText(tweetText);

    final quotedTweet = _findQuotedTweet(tweet);
    final images = _extractImages(tweet, quotedTweet);
    final quotedHtml =
        quotedTweet != null ? _extractQuotedTweet(quotedTweet) : '';
    final cardLink = _extractCard(tweet);

    var html = '';
    if (formattedText.isNotEmpty) html += formattedText;
    if (images.isNotEmpty) html += '\n${images.join('\n')}';
    if (cardLink.isNotEmpty) html += '\n$cardLink';
    if (quotedHtml.isNotEmpty) html += '\n$quotedHtml';

    return html;
  }

  String _extractQuotedTweet(Element quotedTweet) {
    quotedTweet = matchesSafe(quotedTweet, _embeddedPost)
        ? (quotedTweet.querySelector('article') ?? quotedTweet)
        : quotedTweet;

    final tweetClone = quotedTweet.cloneNode(true);
    _replaceEmojiImages(tweetClone);

    final tweetTextEl = _tweetTextElement(tweetClone);
    final tweetText = tweetTextEl != null ? serializeHTML(tweetTextEl) : '';
    final formattedText = _formatTweetText(tweetText);
    final userInfo = _extractUserInfo(quotedTweet);
    final images = _extractImages(quotedTweet, null);

    var content = '';
    if (formattedText.isNotEmpty) content += formattedText;
    if (images.isNotEmpty) content += '\n${images.join('\n')}';

    final author = userInfo.fullName.isNotEmpty
        ? '${userInfo.fullName} ${userInfo.handle}'
        : userInfo.handle;

    return buildQuotedPost(QuotedPostData(
      author: author.isNotEmpty ? author : null,
      date: userInfo.date.isNotEmpty ? userInfo.date : null,
      content: content,
    ));
  }

  _UserInfo _extractUserInfo(Element tweet) {
    final nameElement = tweet.querySelector('[data-testid="User-Name"]');
    if (nameElement == null) return _extractRedesignUserInfo(tweet);

    final handle = _getHandle(tweet);

    // Display name: the first link that is neither the handle nor the timestamp.
    var fullName = _firstOrNull(
          selectAll(nameElement, 'a')
              .map((link) =>
                  link.querySelector('time') != null ? '' : link.tc.trim())
              .where((text) =>
                  text.isNotEmpty && text != handle && !text.startsWith('@')),
        ) ??
        '';

    if (fullName.isEmpty) {
      final first = nameElement.children.isNotEmpty
          ? nameElement.children[0].tc.trim()
          : '';
      if (first.isNotEmpty && !first.startsWith('@')) fullName = first;
    }

    final timestamp = tweet.querySelector('time');
    final datetime = timestamp?.getAttribute('datetime') ?? '';
    final date = datetime.isNotEmpty ? _isoDate(datetime) : '';
    final permalink = timestamp != null
        ? closestElementOf(timestamp, 'a')?.getAttribute('href') ?? ''
        : '';

    return _UserInfo(
      fullName: fullName,
      handle: handle,
      date: date,
      permalink: permalink,
    );
  }

  /// The display name is the profile link that isn't the avatar or @handle.
  _UserInfo _extractRedesignUserInfo(Element tweet) {
    final status = _statusLink(tweet);
    if (status == null) {
      return _UserInfo(fullName: '', handle: '', date: '', permalink: '');
    }

    final profilePath = '/${status.handle}'.toLowerCase();
    final fullName = _firstOrNull(
          _own(tweet, 'a[href]')
              .where((link) =>
                  (link.getAttribute('href') ?? '').toLowerCase() ==
                  profilePath)
              .map((link) => link.tc.trim())
              .where((text) => text.isNotEmpty && !text.startsWith('@')),
        ) ??
        '';

    String permalink;
    try {
      permalink = Uri.parse(url).resolve(status.href).toString();
    } catch (_) {
      permalink = status.href;
    }

    return _UserInfo(
      fullName: fullName,
      handle: '@${status.handle}',
      date: _snowflakeDate(status.id),
      permalink: permalink,
    );
  }

  List<String> _extractImages(Element tweet, Element? quotedTweet) {
    const imageContainers = [
      '[data-testid="tweetPhoto"]',
      '[data-testid="tweet-image"]',
      'img[src*="media"]',
    ];

    final images = <String>[];

    for (final selector in imageContainers) {
      for (final img in selectAll(tweet, selector)) {
        if (quotedTweet != null && _containsDescendant(quotedTweet, img)) {
          continue;
        }

        final alt = img.getAttribute('alt');
        if (img.tagName.toLowerCase() == 'img' && alt != null) {
          final highQualitySrc = (img.getAttribute('src') ?? '')
              .replaceFirst(RegExp(r'&name=\w+$'), '&name=large');
          final cleanAlt = alt.replaceAll(RegExp(r'\s+'), ' ').trim();
          images.add(
              '<img src="${escapeHtml(highQualitySrc)}" alt="${escapeHtml(cleanAlt)}" />');
        }
      }
    }

    return images;
  }

  String _extractCard(Element tweet) {
    final card = tweet.querySelector('[data-testid="card.wrapper"]');
    if (card == null) return '';

    final cardLink = card.querySelector('a[href]');
    if (cardLink == null) return '';

    final href = cardLink.getAttribute('href') ?? '';
    final label = cardLink.getAttribute('aria-label') ?? '';
    final title = label.split(RegExp(r'\n')).first.trim();
    final resolvedTitle = title.isNotEmpty ? title : href;

    return '<p><a href="${escapeHtml(href)}">${escapeHtml(resolvedTitle)}</a></p>';
  }

  String _getTweetId() {
    final match = RegExp(r'status/(\d+)').firstMatch(url);
    return match?[1] ?? '';
  }

  String _getTweetAuthor() {
    final handle = _getHandle(_mainTweet!);
    return handle.startsWith('@') ? handle : '@$handle';
  }

  String _createDescription(Element? tweet) {
    if (tweet == null) return '';

    final tweetText = _tweetTextElement(tweet)?.tc ?? '';
    var result = tweetText.trim();
    if (result.length > 140) result = result.substring(0, 140);
    return result.replaceAll(RegExp(r'\s+'), ' ');
  }
}

/// `new Date(x).toISOString().split('T')[0]`, empty on unparseable input.
String _isoDate(String input) {
  try {
    return DateTime.parse(input).toUtc().toIso8601String().split('T').first;
  } catch (_) {
    return '';
  }
}

extension _TextExt on Node {
  /// `.textContent()` as a non-null string.
  String get tc => textContent() ?? '';
}
