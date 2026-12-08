// ignore_for_file: constant_identifier_names
/// Substack extractor. Port of `src/extractors/substack.ts`.
library;

import 'dart:convert';

import 'package:html/dom.dart';

import '../types.dart';
import '../utils/dom.dart';
import 'base.dart';

const String INJECTED_ATTR = 'data-defuddle-substack-post';

class _SubstackPostData {
  _SubstackPostData({
    this.title,
    this.subtitle,
    this.bodyHtml,
    this.postDate,
    this.canonicalUrl,
    this.publishedBylines,
  });

  final String? title;
  final String? subtitle;
  final String? bodyHtml;
  final String? postDate;
  final String? canonicalUrl;
  final List<Map<String, Object?>>? publishedBylines;

  static _SubstackPostData? fromJson(Object? json) {
    if (json is! Map) return null;
    final map = json.cast<String, Object?>();
    final bylinesRaw = map['publishedBylines'];
    List<Map<String, Object?>>? bylines;
    if (bylinesRaw is List) {
      bylines = [
        for (final b in bylinesRaw)
          if (b is Map) b.cast<String, Object?>(),
      ];
    }
    return _SubstackPostData(
      title: map['title'] as String?,
      subtitle: map['subtitle'] as String?,
      bodyHtml: map['body_html'] as String?,
      postDate: map['post_date'] as String?,
      canonicalUrl: map['canonical_url'] as String?,
      publishedBylines: bylines,
    );
  }
}

class SubstackExtractor extends BaseExtractor {
  SubstackExtractor(
    Document document,
    String url, {
    Object? schemaOrgData,
    ExtractorOptions? options,
  }) : super(document, url, schemaOrgData: schemaOrgData, options: options) {
    // Check for rendered post body first (browser/extension context, after React
    // hydration).
    if (document.querySelector('div.body.markup') != null) {
      _postData = _extractPreloadData();
      _postContentSelector = 'div.body.markup';
      return;
    }

    // Fall back to window._preloads script (SSR/curl/worker context).
    _postData = _extractPreloadData();
    final preloadBody = _postData?.bodyHtml;
    if (preloadBody != null && preloadBody.isNotEmpty) {
      _injectedHtml = preloadBody;
      _postContentSelector = '[$INJECTED_ATTR]';
      return;
    }

    // Fall back to Notes extraction (ProseMirror editor div).
    // On permalink note pages, the main note is inside a feedPermalinkUnit
    // container. Other ProseMirror elements belong to feed recommendations.
    final permalinkUnit =
        document.querySelector('[class*="feedPermalinkUnit"]');
    _noteText = (permalinkUnit ?? document)
        .querySelector('div.ProseMirror.FeedProseMirror');
    if (_noteText != null) {
      final feedCommentBody = closestElementOf(
        _noteText,
        '[class*="feedCommentBody"]:not([class*="feedCommentBodyInner"])',
      );
      if (feedCommentBody != null) {
        // imageGrid can be a sibling of feedCommentBody or of its parent
        // wrapper.
        final candidates = [
          feedCommentBody.nextElementSibling,
          feedCommentBody.parentElement?.nextElementSibling,
        ];
        for (final el in candidates) {
          if (el != null &&
              (el.getAttribute('class') ?? '').contains('imageGrid')) {
            _noteImage = el;
            break;
          }
        }
      }
    }
  }

  Element? _noteText;
  Element? _noteImage;
  _SubstackPostData? _postData;
  String? _postContentSelector;
  String _injectedHtml = '';

  @override
  bool canExtract() => _postContentSelector != null || _noteText != null;

  @override
  void prepareDocument(Document doc) {
    appendWrapper(doc, INJECTED_ATTR, _injectedHtml);
  }

  @override
  ExtractorResult extract() {
    if (_postContentSelector != null) {
      return _extractPost();
    }
    return _extractNote();
  }

  ExtractorResult _extractPost() {
    final title = _postData?.title ?? _metaContent('og:title');
    final description = _postData?.subtitle ?? _metaContent('og:description');
    final bylines = _postData?.publishedBylines;
    final author = (bylines != null && bylines.isNotEmpty
            ? bylines.first['name'] as String?
            : null) ??
        document.querySelector('a[href*="substack.com/@"]')?.text.trim() ??
        '';
    final publishedRaw = _postData?.postDate;
    final published = (publishedRaw != null && publishedRaw.isNotEmpty)
        ? publishedRaw
        : _parseDateFromByline();

    return ExtractorResult(
      content: '',
      contentHtml: '',
      contentSelector: _postContentSelector,
      variables: {
        'title': title,
        'author': author,
        'site': 'Substack',
        'description': description,
        'published': published,
      },
    );
  }

  ExtractorResult _extractNote() {
    final textHtml = _noteText!.outerHTML;
    final imageHtml = _buildImageHtml();
    final content = imageHtml.isNotEmpty ? '$textHtml\n$imageHtml' : textHtml;

    final title = _metaContent('og:title');
    final description = _metaContent('og:description');
    final author = title.replaceFirst(RegExp(r'\s*\(@[^)]+\)\s*$'), '').trim();

    return ExtractorResult(
      content: content,
      contentHtml: content,
      variables: {
        'title': title,
        'author': author,
        'site': 'Substack',
        'description': description,
      },
    );
  }

  String _metaContent(String property) =>
      document
          .querySelector('meta[property="$property"]')
          ?.getAttribute('content') ??
      '';

  String _parseDateFromByline() {
    final byline = document.querySelector('[class*="byline-wrapper"]');
    if (byline == null) return '';
    // textContent runs adjacent words together (e.g. "ZhutovFeb") — insert space
    // at case boundaries.
    final text = byline.text
        .trim()
        .replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}');
    // Match "Feb 24, 2026" style (Substack uses abbreviated month names).
    const abbrevMonths = 'Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec';
    const monthMap = <String, String>{
      'Jan': '01',
      'Feb': '02',
      'Mar': '03',
      'Apr': '04',
      'May': '05',
      'Jun': '06',
      'Jul': '07',
      'Aug': '08',
      'Sep': '09',
      'Oct': '10',
      'Nov': '11',
      'Dec': '12',
    };
    final match = RegExp(
      '\\b($abbrevMonths)\\s+(\\d{1,2}),?\\s+(\\d{4})\\b',
    ).firstMatch(text);
    if (match != null) {
      final month = monthMap[match[1]];
      final day = match[2]!.padLeft(2, '0');
      return '${match[3]}-$month-${day}T00:00:00+00:00';
    }
    return '';
  }

  _SubstackPostData? _extractPreloadData() {
    final preloadsJsonScript = document.querySelector('script#preloads-json');
    final preloadText = preloadsJsonScript?.text;
    if (preloadText != null && preloadText.isNotEmpty) {
      try {
        final data = jsonDecode(preloadText);
        final post = _extractPostFromData(data);
        if (post?.bodyHtml != null && post!.bodyHtml!.isNotEmpty) return post;
      } catch (_) {
        // ignore parse errors
      }
    }

    final scripts = document.querySelectorAll('script').toList();
    for (final script in scripts) {
      final text = script.text;
      if (!text.contains('window._preloads') || !text.contains('body_html')) {
        continue;
      }

      final jsonParseIdx = text.indexOf('JSON.parse("');
      if (jsonParseIdx == -1) continue;

      const marker = 'JSON.parse("';
      final startIdx = jsonParseIdx + marker.length;
      var i = startIdx;
      while (i < text.length) {
        if (text[i] == '\\') {
          i += 2;
        } else if (text[i] == '"') {
          break;
        } else {
          i++;
        }
      }

      try {
        final innerStr = text.substring(startIdx, i);
        final jsonString = jsonDecode('"$innerStr"') as String;
        final data = jsonDecode(jsonString);
        final post = _extractPostFromData(data, initialPostOnly: true);
        if (post?.bodyHtml != null && post!.bodyHtml!.isNotEmpty) return post;
      } catch (_) {
        // ignore parse errors
      }
    }
    return null;
  }

  _SubstackPostData? _extractPostFromData(Object? data,
      {bool initialPostOnly = false}) {
    if (data is! Map) return null;
    final map = data.cast<String, Object?>();
    Object? post;
    if (!initialPostOnly) {
      post = map['post'];
      if (post == null) {
        final feedData = map['feedData'];
        if (feedData is Map) post = (feedData['initialPost'] as Map?)?['post'];
      }
    } else {
      final feedData = map['feedData'];
      if (feedData is Map) post = (feedData['initialPost'] as Map?)?['post'];
    }
    return _SubstackPostData.fromJson(post);
  }

  String _buildImageHtml() {
    if (_noteImage == null) return '';

    final ogImage = _metaContent('og:image');
    if (ogImage.isNotEmpty)
      return '<img src="${escapeHtml(ogImage)}" alt="" />';

    final img = _noteImage!.querySelector('img');
    if (img == null) return '';
    final src = _getLargestSrc(img);
    return src.isNotEmpty ? '<img src="${escapeHtml(src)}" alt="" />' : '';
  }

  String _getLargestSrc(Element img) {
    final srcset = img.getAttribute('srcset') ?? '';
    if (srcset.isNotEmpty) {
      final entryPattern = RegExp(r'(.+?)\s+(\d+(?:\.\d+)?)w');
      var bestUrl = '';
      var bestWidth = 0.0;
      var lastIndex = 0;
      for (final match in entryPattern.allMatches(srcset)) {
        var entryUrl = match[1]!.trim();
        if (lastIndex > 0) {
          entryUrl = entryUrl.replaceFirst(RegExp(r'^,\s*'), '');
        }
        lastIndex = match.end;
        final width = double.parse(match[2]!);
        if (entryUrl.isNotEmpty && width > bestWidth) {
          bestWidth = width;
          bestUrl = entryUrl;
        }
      }
      if (bestUrl.isNotEmpty) {
        return bestUrl
            .replaceAll(RegExp(r',w_\d+'), '')
            .replaceAll(RegExp(r',c_\w+'), '');
      }
    }
    return img.getAttribute('src') ?? '';
  }
}
