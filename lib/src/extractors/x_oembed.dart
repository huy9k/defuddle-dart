// ignore_for_file: constant_identifier_names
/// X oEmbed / FxTwitter extractor. Port of `src/extractors/x-oembed.ts`.
library;

import 'package:html/dom.dart';

import '../types.dart';
import '../utils/comments.dart';
import '../utils/dom.dart';
import 'base.dart';

// --- JSON access helpers -----------------------------------------------------

Map<Object?, Object?>? _map(Object? o) => o is Map ? o : null;
Object? _at(Object? o, String key) => o is Map ? o[key] : null;
String _s(Object? o) => o is String ? o : '';
double? _num(Object? o) => o is num ? o.toDouble() : null;
List<Object?> _arr(Object? o) =>
    o is List ? o.cast<Object?>() : const <Object?>[];

// --- Parsed FxTwitter model ---------------------------------------------------

class _Facet {
  _Facet({
    required this.type,
    required this.start,
    required this.end,
    this.text,
    this.original,
  });

  final String type;
  int start;
  int end;
  final String? text;
  final String? original;

  factory _Facet.fromJson(Object? json) {
    final indices = _arr(_at(json, 'indices'));
    final start = indices.isNotEmpty ? (_num(indices[0]) ?? 0).toInt() : 0;
    final end = indices.length > 1 ? (_num(indices[1]) ?? 0).toInt() : 0;
    final text = _at(json, 'text');
    final original = _at(json, 'original');
    return _Facet(
      type: _s(_at(json, 'type')),
      start: start,
      end: end,
      text: text is String ? text : null,
      original: original is String ? original : null,
    );
  }
}

class _Tweet {
  _Tweet({
    required this.text,
    required this.rawText,
    required this.facets,
    required this.screenName,
    required this.createdAt,
    required this.photoUrls,
    required this.article,
  });

  final String text;
  final String rawText;
  final List<_Facet> facets;
  final String screenName;
  final String? createdAt;
  final List<String> photoUrls;
  final _Article? article;
}

class _Article {
  _Article({
    required this.title,
    required this.previewText,
    required this.createdAt,
    required this.coverImageUrl,
    required this.blocks,
    required this.entityMap,
    required this.mediaEntities,
  });

  final String title;
  final String previewText;
  final String? createdAt;
  final String? coverImageUrl;
  final List<_DraftBlock> blocks;
  final List<_EntityEntry> entityMap;
  final List<_ArticleMediaEntity> mediaEntities;
}

class _InlineRange {
  _InlineRange(this.offset, this.length, this.style);
  final int offset;
  final int length;
  final String style;
}

class _EntityRange {
  _EntityRange(this.key, this.offset, this.length);
  final int key;
  final int offset;
  final int length;
}

class _Mention {
  _Mention(this.fromIndex, this.toIndex, this.text);
  final int fromIndex;
  final int toIndex;
  final String text;
}

class _UrlData {
  _UrlData(this.fromIndex, this.toIndex, this.text);
  final int fromIndex;
  final int toIndex;
  final String text;
}

class _DraftBlock {
  _DraftBlock({
    required this.text,
    required this.type,
    required this.inlineStyleRanges,
    required this.entityRanges,
    required this.mentions,
    required this.urls,
  });

  final String text;
  final String type;
  final List<_InlineRange> inlineStyleRanges;
  final List<_EntityRange> entityRanges;
  final List<_Mention> mentions;
  final List<_UrlData> urls;
}

class _EntityData {
  _EntityData({
    required this.url,
    required this.caption,
    required this.markdown,
    required this.mediaItems,
  });

  final String? url;
  final String? caption;
  final String? markdown;
  final List<String> mediaItems;

  static _EntityData? fromJson(Object? json) {
    if (json is! Map) return null;
    return _EntityData(
      url: _at(json, 'url') is String ? _at(json, 'url') as String : null,
      caption: _at(json, 'caption') is String
          ? _at(json, 'caption') as String
          : null,
      markdown: _at(json, 'markdown') is String
          ? _at(json, 'markdown') as String
          : null,
      mediaItems: _arr(_at(json, 'mediaItems'))
          .map((m) => _s(_at(m, 'mediaId')))
          .toList(),
    );
  }
}

class _EntityEntry {
  _EntityEntry({required this.key, required this.type, required this.data});

  final String key;
  final String type;
  final _EntityData? data;
}

class _Variant {
  _Variant(this.bitRate, this.contentType, this.url);
  final double? bitRate;
  final String contentType;
  final String url;
}

class _ArticleMediaEntity {
  _ArticleMediaEntity({
    required this.mediaId,
    required this.typename,
    required this.originalImgUrl,
    required this.previewImageUrl,
    required this.variants,
  });

  final String mediaId;
  final String typename;
  final String? originalImgUrl;
  final String? previewImageUrl;
  final List<_Variant> variants;
}

class _Marker {
  _Marker(this.offset, this.type, this.tag);
  final int offset;
  final String type;
  final String tag;
}

// --- Response parsing --------------------------------------------------------

_Article? _parseArticle(Object? json) {
  if (json is! Map) return null;
  final coverMedia = _map(_at(json, 'cover_media'));
  final coverInfo = _map(_at(coverMedia, 'media_info'));
  final coverUrl = _at(coverInfo, 'original_img_url');
  final content = _map(_at(json, 'content'));

  final entityMap = <_EntityEntry>[];
  for (final entry in _arr(_at(content, 'entityMap'))) {
    final value = _map(_at(entry, 'value'));
    entityMap.add(_EntityEntry(
      key: _s(_at(entry, 'key')),
      type: _s(_at(value, 'type')),
      data: _EntityData.fromJson(_at(value, 'data')),
    ));
  }

  final mediaEntities = <_ArticleMediaEntity>[];
  for (final media in _arr(_at(json, 'media_entities'))) {
    final info = _map(_at(media, 'media_info'));
    final preview = _map(_at(info, 'preview_image'));
    mediaEntities.add(_ArticleMediaEntity(
      mediaId: _s(_at(media, 'media_id')),
      typename: _s(_at(info, '__typename')),
      originalImgUrl: _at(info, 'original_img_url') is String
          ? _at(info, 'original_img_url') as String
          : null,
      previewImageUrl: _at(preview, 'original_img_url') is String
          ? _at(preview, 'original_img_url') as String
          : null,
      variants: _arr(_at(info, 'variants'))
          .map((v) => _Variant(
                _num(_at(v, 'bit_rate')),
                _s(_at(v, 'content_type')),
                _s(_at(v, 'url')),
              ))
          .toList(),
    ));
  }

  final createdAt = _at(json, 'created_at');

  return _Article(
    title: _s(_at(json, 'title')),
    previewText: _s(_at(json, 'preview_text')),
    createdAt: createdAt is String ? createdAt : null,
    coverImageUrl: coverUrl is String ? coverUrl : null,
    blocks: _arr(_at(content, 'blocks')).map(_parseBlock).toList(),
    entityMap: entityMap,
    mediaEntities: mediaEntities,
  );
}

_DraftBlock _parseBlock(Object? json) {
  final data = _map(_at(json, 'data'));
  return _DraftBlock(
    text: _s(_at(json, 'text')),
    type: _s(_at(json, 'type')),
    inlineStyleRanges: _arr(_at(json, 'inlineStyleRanges'))
        .map((r) => _InlineRange(
              (_num(_at(r, 'offset')) ?? 0).toInt(),
              (_num(_at(r, 'length')) ?? 0).toInt(),
              _s(_at(r, 'style')),
            ))
        .toList(),
    entityRanges: _arr(_at(json, 'entityRanges'))
        .map((r) => _EntityRange(
              (_num(_at(r, 'key')) ?? 0).toInt(),
              (_num(_at(r, 'offset')) ?? 0).toInt(),
              (_num(_at(r, 'length')) ?? 0).toInt(),
            ))
        .toList(),
    mentions: _arr(_at(data, 'mentions'))
        .map((m) => _Mention(
              (_num(_at(m, 'fromIndex')) ?? 0).toInt(),
              (_num(_at(m, 'toIndex')) ?? 0).toInt(),
              _s(_at(m, 'text')),
            ))
        .toList(),
    urls: _arr(_at(data, 'urls'))
        .map((u) => _UrlData(
              (_num(_at(u, 'fromIndex')) ?? 0).toInt(),
              (_num(_at(u, 'toIndex')) ?? 0).toInt(),
              _s(_at(u, 'text')),
            ))
        .toList(),
  );
}

_Tweet? _parseTweet(Object? json) {
  final tweet = _map(_at(json, 'tweet'));
  if (tweet == null) return null;

  final rawText = _map(_at(tweet, 'raw_text'));
  final author = _map(_at(tweet, 'author'));
  final media = _map(_at(tweet, 'media'));
  final createdAt = _at(tweet, 'created_at');

  return _Tweet(
    text: _s(_at(tweet, 'text')),
    rawText: _s(_at(rawText, 'text')),
    facets: _arr(_at(rawText, 'facets')).map(_Facet.fromJson).toList(),
    screenName: _s(_at(author, 'screen_name')),
    createdAt: createdAt is String ? createdAt : null,
    photoUrls:
        _arr(_at(media, 'photos')).map((p) => _s(_at(p, 'url'))).toList(),
    article: _parseArticle(_at(tweet, 'article')),
  );
}

class XOembedExtractor extends BaseExtractor {
  XOembedExtractor(
    super.document,
    super.url, {
    super.schemaOrgData,
    super.options,
  });

  @override
  bool canExtract() => false;

  @override
  ExtractorResult extract() => ExtractorResult(content: '', contentHtml: '');

  @override
  bool canExtractAsync() => RegExp(r'\/(status|article)\/\d+').hasMatch(url);

  @override
  bool prefersAsync() {
    // If the page DOM already contains rendered tweets, the sync DOM-based
    // TwitterExtractor produces strictly richer output than oEmbed/FxTwitter.
    if (document.querySelector('article[data-testid="tweet"]') != null) {
      return false;
    }

    // Dart has no live browser window; prefer the async network path.
    return true;
  }

  @override
  Future<ExtractorResult> extractAsync() async {
    // Try FxTwitter first — it has full tweet text and media.
    final fxResult = await _tryExtractFxTwitter();
    if (fxResult != null) return fxResult;

    // Fall back to oEmbed (truncates long tweets but always available).
    return _extractOembed();
  }

  Future<ExtractorResult> _extractOembed() async {
    final oembedUrl =
        'https://publish.twitter.com/oembed?url=${Uri.encodeComponent(url)}&omit_script=true';
    final response = await fetch(oembedUrl);

    if (!response.ok) {
      throw Exception('oEmbed request failed: ${response.status}');
    }

    final data = _map(response.json());
    final html = _s(_at(data, 'html'));

    // Parse the oEmbed HTML to extract tweet text.
    final div = document.createElement('div');
    div.appendChild(parseHTML(document, html));

    // The oEmbed HTML contains a <blockquote> with <p> tags and a date <a>.
    final blockquote = div.querySelector('blockquote');
    final paragraphs =
        blockquote != null ? selectAll(blockquote, 'p') : <Element>[];
    final tweetText =
        paragraphs.map((p) => '<p>${serializeHTML(p)}</p>').join('\n');

    final authorUrl = _s(_at(data, 'author_url'));
    final handle = authorUrl.isNotEmpty ? '@${authorUrl.split('/').last}' : '';

    final contentHtml = buildContentHtml('twitter', tweetText, '');

    final author = handle.isNotEmpty ? handle : _s(_at(data, 'author_name'));
    var description = tweetText.replaceAll(RegExp(r'<[^>]*>'), '').trim();
    if (description.length > 140) description = description.substring(0, 140);
    description = description.replaceAll(RegExp(r'\s+'), ' ');

    return ExtractorResult(
      content: contentHtml,
      contentHtml: contentHtml,
      variables: {
        'title': postTitle(author, 'X'),
        'author': author,
        'site': 'X (Twitter)',
        'description': description,
      },
    );
  }

  Future<ExtractorResult?> _tryExtractFxTwitter() async {
    final match = RegExp(
      r'\/([a-zA-Z0-9_][a-zA-Z0-9_]{0,14})\/(status|article)\/(\d+)',
    ).firstMatch(url);
    if (match == null) return null;

    try {
      final tweet = await _fetchFxTwitter(match[1]!, match[3]!);
      if (tweet == null) return null;
      // If it's an article, use the rich article renderer.
      if (tweet.article != null) return _buildArticleResult(tweet);
      // Otherwise use the full tweet text from FxTwitter.
      if (tweet.text.isNotEmpty) return _buildTweetResult(tweet);
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<_Tweet?> _fetchFxTwitter(String username, String id) async {
    final apiUrl = 'https://api.fxtwitter.com/$username/status/$id';
    final response = await fetch(
      apiUrl,
      FetchInit(headers: {
        'User-Agent':
            'Mozilla/5.0 (compatible; Defuddle/1.0; +https://defuddle.md)',
      }),
    );

    if (!response.ok) {
      throw Exception('FxTwitter API request failed: ${response.status}');
    }

    return _parseTweet(response.json());
  }

  String? _toDateString(String? dateStr) {
    if (dateStr == null || dateStr.isEmpty) return null;
    try {
      return DateTime.parse(dateStr).toUtc().toIso8601String().split('T').first;
    } catch (_) {
      return null;
    }
  }

  ExtractorResult _buildArticleResult(_Tweet tweet) {
    final article = tweet.article!;
    final contentHtml = _renderArticle(
      article.blocks,
      article.entityMap,
      article.coverImageUrl,
      article.mediaEntities,
    );
    final handle = '@${tweet.screenName}';
    final published =
        _toDateString(article.createdAt) ?? _toDateString(tweet.createdAt);

    final variables = <String, String>{
      'title': article.title,
      'author': handle,
      'site': 'X (Twitter)',
      'description': article.previewText,
    };
    if (published != null) variables['published'] = published;

    return ExtractorResult(
      content: contentHtml,
      contentHtml: contentHtml,
      variables: variables,
    );
  }

  ExtractorResult _buildTweetResult(_Tweet tweet) {
    final handle = '@${tweet.screenName}';
    final postContent = _renderTweet(tweet);
    final contentHtml = buildContentHtml('twitter', postContent, '');
    final published = _toDateString(tweet.createdAt);
    var description = tweet.text.trim();
    if (description.length > 140) description = description.substring(0, 140);
    description = description.replaceAll(RegExp(r'\s+'), ' ');

    final variables = <String, String>{
      'title': postTitle(handle, 'X'),
      'author': handle,
      'site': 'X (Twitter)',
      'description': description,
    };
    if (published != null) variables['published'] = published;

    return ExtractorResult(
      content: contentHtml,
      contentHtml: contentHtml,
      variables: variables,
    );
  }

  /// Convert a Unicode code-point index to a UTF-16 code-unit offset.
  int _codePointToUtf16Index(String text, int codePointIndex) {
    var utf16Index = 0;
    var cpCount = 0;
    for (final rune in text.runes) {
      if (cpCount >= codePointIndex) break;
      utf16Index += rune > 0xFFFF ? 2 : 1;
      cpCount += 1;
    }
    return utf16Index;
  }

  /// Adjust FxTwitter facet indices from code-point space to UTF-16 space.
  List<_Facet> _adjustFacetIndicesToUtf16(String text, List<_Facet> facets) {
    if (facets.isEmpty) return facets;

    // Fast path: no surrogate pairs means code points == UTF-16 code units.
    if (!RegExp(r'[\uD800-\uDBFF]').hasMatch(text)) return facets;

    for (final facet in facets) {
      facet.start = _codePointToUtf16Index(text, facet.start);
      facet.end = _codePointToUtf16Index(text, facet.end);
    }
    return facets;
  }

  String _renderTweet(_Tweet tweet) {
    final text = tweet.rawText.isNotEmpty ? tweet.rawText : tweet.text;
    // Filter out media facets — FxTwitter already strips pic.twitter.com links.
    final rawFacets = tweet.facets.where((f) => f.type != 'media').toList();

    // Adjust facet indices from code-point to UTF-16 space.
    final facets = _adjustFacetIndicesToUtf16(text, rawFacets);

    // Split text into paragraphs on double newlines.
    final paragraphs = text.split(RegExp(r'\n\n+'));
    var offset = 0;
    final htmlParts = <String>[];

    for (final para in paragraphs) {
      final paraStart = text.indexOf(para, offset);
      final paraEnd = paraStart + para.length;
      offset = paraEnd;

      // Check if this paragraph is a blockquote (starts with >).
      final isBlockquote = para.trimLeft().startsWith('>');
      final paraText =
          isBlockquote ? para.trimLeft().substring(1).trimLeft() : para;
      final trimmedLeft = para.trimLeft();
      final paraTextStart = isBlockquote
          ? paraStart +
              (para.length - trimmedLeft.length) +
              1 +
              (trimmedLeft.substring(1).length -
                  trimmedLeft.substring(1).trimLeft().length)
          : paraStart;

      // Apply facets within this paragraph.
      final rendered = _applyFacets(paraText, paraTextStart, paraEnd, facets);

      // Handle line breaks within paragraph.
      final withBreaks = rendered.replaceAll('\n', '<br>');

      if (isBlockquote) {
        htmlParts.add('<blockquote><p>$withBreaks</p></blockquote>');
      } else if (withBreaks.trim().isNotEmpty) {
        htmlParts.add('<p>$withBreaks</p>');
      }
    }

    // Append media images.
    for (final url in tweet.photoUrls) {
      htmlParts.add('<img src="${escapeHtml(url)}" alt="">');
    }

    return htmlParts.join('\n');
  }

  String _applyMarkers(String text, List<_Marker> markers) {
    if (markers.isEmpty) return escapeHtml(text);

    markers.sort((a, b) {
      if (a.offset != b.offset) return a.offset - b.offset;
      if (a.type == 'close' && b.type == 'open') return -1;
      if (a.type == 'open' && b.type == 'close') return 1;
      return 0;
    });

    var result = '';
    var pos = 0;
    for (final marker in markers) {
      if (marker.offset > pos) {
        result += escapeHtml(text.substring(pos, marker.offset));
      }
      result += marker.tag;
      pos = marker.offset;
    }
    if (pos < text.length) {
      result += escapeHtml(text.substring(pos));
    }
    return result;
  }

  String _applyFacets(
    String text,
    int textStart,
    int textEnd,
    List<_Facet> facets,
  ) {
    final markers = <_Marker>[];

    for (final facet in facets) {
      final fStart = facet.start;
      final fEnd = facet.end;
      if (fEnd <= textStart || fStart >= textEnd) continue;

      final relStart = _maxInt(0, fStart - textStart);
      final relEnd = _minInt(text.length, fEnd - textStart);

      if (facet.type == 'italic') {
        markers.add(_Marker(relStart, 'open', '<em>'));
        markers.add(_Marker(relEnd, 'close', '</em>'));
      } else if (facet.type == 'mention' &&
          facet.text != null &&
          facet.text!.isNotEmpty) {
        final url = 'https://x.com/${escapeHtml(facet.text!)}';
        markers.add(_Marker(relStart, 'open', '<a href="$url">'));
        markers.add(_Marker(relEnd, 'close', '</a>'));
      } else if (facet.type == 'url' &&
          facet.original != null &&
          facet.original!.isNotEmpty) {
        final url = escapeHtml(facet.original!);
        markers.add(_Marker(relStart, 'open', '<a href="$url">'));
        markers.add(_Marker(relEnd, 'close', '</a>'));
      }
    }

    return _applyMarkers(text, markers);
  }

  String _renderArticle(
    List<_DraftBlock> blocks,
    List<_EntityEntry> entityMap,
    String? coverImageUrl,
    List<_ArticleMediaEntity> mediaEntities,
  ) {
    final parts = <String>[];

    // Add cover image if available.
    if (coverImageUrl != null && coverImageUrl.isNotEmpty) {
      parts.add('<img src="${escapeHtml(coverImageUrl)}" alt="Cover image">');
    }

    var i = 0;
    while (i < blocks.length) {
      final block = blocks[i];

      if (block.type == 'unordered-list-item') {
        // Group consecutive list items into a <ul>.
        final items = <String>[];
        while (i < blocks.length && blocks[i].type == 'unordered-list-item') {
          items.add('<li>${_renderInlineContent(blocks[i], entityMap)}</li>');
          i++;
        }
        parts.add('<ul>${items.join('')}</ul>');
        continue;
      }

      final html = _renderBlock(block, entityMap, mediaEntities);
      if (html.isNotEmpty) parts.add(html);
      i++;
    }

    return '<article class="x-article">${parts.join('\n')}</article>';
  }

  String _renderBlock(
    _DraftBlock block,
    List<_EntityEntry> entityMap,
    List<_ArticleMediaEntity> mediaEntities,
  ) {
    switch (block.type) {
      case 'unstyled':
        if (block.text.trim().isEmpty) return '';
        return '<p>${_renderInlineContent(block, entityMap)}</p>';
      case 'header-two':
        return '<h2>${_renderInlineContent(block, entityMap)}</h2>';
      case 'header-three':
        return '<h3>${_renderInlineContent(block, entityMap)}</h3>';
      case 'atomic':
        return _renderAtomicBlock(block, entityMap, mediaEntities);
      default:
        if (block.text.trim().isEmpty) return '';
        return '<p>${_renderInlineContent(block, entityMap)}</p>';
    }
  }

  String _renderAtomicBlock(
    _DraftBlock block,
    List<_EntityEntry> entityMap,
    List<_ArticleMediaEntity> mediaEntities,
  ) {
    if (block.entityRanges.isEmpty) return '';

    final firstKey = '${block.entityRanges[0].key}';
    _EntityEntry? entityEntry;
    for (final entry in entityMap) {
      if (entry.key == firstKey) {
        entityEntry = entry;
        break;
      }
    }
    if (entityEntry == null) return '';

    final data = entityEntry.data;
    final type = entityEntry.type;

    if (type == 'MEDIA') {
      final mediaItems = data?.mediaItems ?? const <String>[];
      final caption = data?.caption;
      final images = <String>[];

      for (final mediaId in mediaItems) {
        _ArticleMediaEntity? mediaEntity;
        for (final e in mediaEntities) {
          if (e.mediaId == mediaId) {
            mediaEntity = e;
            break;
          }
        }
        if (mediaEntity == null) continue;

        if (mediaEntity.typename == 'ApiImage' &&
            mediaEntity.originalImgUrl != null) {
          images.add(
              '<img src="${escapeHtml(mediaEntity.originalImgUrl!)}" alt="${caption != null ? escapeHtml(caption) : ''}">');
        } else if (mediaEntity.typename == 'ApiVideo' &&
            mediaEntity.previewImageUrl != null) {
          final videoVariants = mediaEntity.variants
              .where((v) => v.contentType == 'video/mp4' && v.bitRate != null)
              .toList()
            ..sort((a, b) => (b.bitRate ?? 0).compareTo(a.bitRate ?? 0));
          final videoUrl =
              videoVariants.isNotEmpty ? videoVariants[0].url : null;
          final previewUrl = mediaEntity.previewImageUrl!;
          if (videoUrl != null && videoUrl.isNotEmpty) {
            images.add(
                '<video src="${escapeHtml(videoUrl)}" poster="${escapeHtml(previewUrl)}" controls></video>');
          } else {
            images.add(
                '<img src="${escapeHtml(previewUrl)}" alt="${caption != null ? escapeHtml(caption) : ''}">');
          }
        }
      }

      if (images.isNotEmpty && caption != null && caption.isNotEmpty) {
        return '<figure>${images.join('\n')}<figcaption>${escapeHtml(caption)}</figcaption></figure>';
      } else if (images.isNotEmpty) {
        return images.map((img) => '<figure>$img</figure>').join('\n');
      } else if (caption != null && caption.isNotEmpty) {
        return '<figure><figcaption>${escapeHtml(caption)}</figcaption></figure>';
      }
      return '';
    }

    if (type == 'MARKDOWN') {
      final markdown = data?.markdown ?? '';
      // Strip the wrapping ```...``` fences.
      final codeMatch =
          RegExp(r'^```(\w*)\n([\s\S]*?)\n?```$').firstMatch(markdown);
      if (codeMatch != null) {
        final lang = codeMatch[1]!;
        final code = codeMatch[2]!;
        final langAttr = lang.isNotEmpty
            ? ' class="language-${escapeHtml(lang)}" data-lang="${escapeHtml(lang)}"'
            : '';
        return '<pre><code$langAttr>${escapeHtml(code)}</code></pre>';
      }
      return '<pre><code>${escapeHtml(markdown)}</code></pre>';
    }

    return '';
  }

  String _renderInlineContent(
    _DraftBlock block,
    List<_EntityEntry> entityMap,
  ) {
    final text = block.text;
    if (text.isEmpty) return '';

    final markers = <_Marker>[];

    for (final range in block.inlineStyleRanges) {
      if (range.style == 'Bold') {
        markers.add(_Marker(range.offset, 'open', '<strong>'));
        markers.add(_Marker(range.offset + range.length, 'close', '</strong>'));
      }
    }

    for (final range in block.entityRanges) {
      final key = '${range.key}';
      _EntityEntry? entityEntry;
      for (final entry in entityMap) {
        if (entry.key == key) {
          entityEntry = entry;
          break;
        }
      }
      final url = entityEntry?.data?.url;
      if (entityEntry?.type == 'LINK' && url != null && url.isNotEmpty) {
        final safeUrl = escapeHtml(url);
        markers.add(_Marker(range.offset, 'open', '<a href="$safeUrl">'));
        markers.add(_Marker(range.offset + range.length, 'close', '</a>'));
      }
    }

    for (final mention in block.mentions) {
      final url = 'https://x.com/${escapeHtml(mention.text)}';
      markers.add(_Marker(mention.fromIndex, 'open', '<a href="$url">'));
      markers.add(_Marker(mention.toIndex, 'close', '</a>'));
    }

    for (final urlData in block.urls) {
      final url = escapeHtml(urlData.text);
      markers.add(_Marker(urlData.fromIndex, 'open', '<a href="$url">'));
      markers.add(_Marker(urlData.toIndex, 'close', '</a>'));
    }

    return _applyMarkers(text, markers);
  }
}

int _minInt(int a, int b) => a < b ? a : b;
int _maxInt(int a, int b) => a > b ? a : b;
