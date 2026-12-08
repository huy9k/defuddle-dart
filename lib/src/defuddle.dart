/// The core extraction pipeline. Faithful port of `src/defuddle.ts`.
///
/// Divergences forced by `package:html` / Dart:
/// - `doc.URL` does not exist, so the document URL is `options.url` or `''`.
/// - There is no CSSOM, so the mobile-styles pass returns an empty list.
/// - There is no shadow DOM, so only declarative roots and the
///   `data-defuddle-shadow` surrogate are hoisted.
/// - `Date.now()` and `performance.now()` become `DateTime` milliseconds.
library;

import 'dart:convert' show jsonDecode;
import 'dart:math' as math;

import 'package:html/dom.dart';

import 'constants.dart';
import 'elements/callouts.dart';
import 'elements/footnotes.dart';
import 'elements/images.dart';
import 'extractor_registry.dart';
import 'extractors/base.dart';
import 'metadata.dart';
import 'removals/content_patterns.dart';
import 'removals/hidden.dart';
import 'removals/metadata_block.dart';
import 'removals/scoring.dart';
import 'removals/selectors.dart';
import 'removals/small_images.dart';
import 'standardize.dart';
import 'types.dart';
import 'utils.dart';
import 'utils/dom.dart';

// ignore_for_file: constant_identifier_names, non_constant_identifier_names, slash_for_doc_comments

/// Keys from extractor variables that map to top-level response fields.
const Set<String> STANDARD_VARIABLE_KEYS = {
  'title',
  'author',
  'published',
  'site',
  'description',
  'image',
  'language',
};

final RegExp IMAGE_SIZE_WORD = RegExp(
    r'^(?:large|medium|small|thumb|thumbnail|full|original|scaled|\d+x\d+|\d+x|[wh]\d+|\d+[wh])$');

/// The image's file name without its extension and size words:
/// `portrait-large.webp` → `portrait`.
String imageStem(String src) {
  var path = src;
  try {
    final url = Uri.parse('https://example.invalid').resolve(src);
    // Image proxies such as Next.js /_next/image name the file in ?url=
    final proxied = url.queryParameters['url'];
    path = proxied != null ? url.resolve(proxied).path : url.path;
  } catch (_) {
    // Keep the raw src when it cannot be parsed as a URL.
  }
  final name = path
      .split('/')
      .last
      .toLowerCase()
      .replaceFirst(RegExp(r'\.[a-z0-9]+$'), '');
  return name
      .split(RegExp(r'[-_.@]+'))
      .where((word) => word.isNotEmpty && !IMAGE_SIZE_WORD.hasMatch(word))
      .join('-');
}

/// A mobile style rule captured from a `max-width` media query.
class _StyleChange {
  _StyleChange(this.selector, this.styles);

  final String selector;
  final String styles;
}

/// A candidate container with its content score and selector priority.
class _ContentCandidate {
  _ContentCandidate(this.element, this.score, this.selectorIndex);

  final Element element;
  final num score;
  final int selectorIndex;
}

/// An element paired with its score.
class _ScoredElement {
  _ScoredElement(this.element, this.score);

  final Element element;
  final num score;
}

/// True when [node] is [ancestor] or a descendant of it.
bool _containsNode(Node ancestor, Node node) {
  Node? current = node;
  while (current != null) {
    if (identical(current, ancestor)) return true;
    current = current.parentNode;
  }
  return false;
}

/// Return [value] when non-empty, else [fallback] (JS `value || fallback`).
String _orElse(String? value, String fallback) =>
    (value != null && value.isNotEmpty) ? value : fallback;

/// Shallow copy so an attempt's cover-image upgrade doesn't leak across retries.
DefuddleMetadata _copyMetadata(DefuddleMetadata m) => DefuddleMetadata(
      title: m.title,
      description: m.description,
      domain: m.domain,
      favicon: m.favicon,
      image: m.image,
      language: m.language,
      parseTime: m.parseTime,
      published: m.published,
      author: m.author,
      site: m.site,
      schemaOrgData: m.schemaOrgData,
      wordCount: m.wordCount,
    );

class Defuddle {
  Defuddle(Document doc, [DefuddleOptions? options])
      : _doc = doc,
        _options = options ?? DefuddleOptions(),
        _debug = (options?.debug ?? false);

  // Reassigned briefly during the schema.org fallback so re-extraction runs
  // against a sanitized clone instead of the caller's live document.
  Document _doc;
  final DefuddleOptions _options;
  final bool _debug;
  final Set<String> _parseErrors = {};
  Object? _schemaOrgData;
  bool _schemaOrgExtracted = false;
  List<MetaTagItem>? _metaTags;
  DefuddleMetadata? _metadata;
  List<_StyleChange>? _mobileStyles;
  Set<String>? _smallImages;
  BaseExtractor? _pipelineExtractor;

  /// The document URL. `package:html` exposes none, so only `options.url`.
  String get _docUrl => '';

  /**
   * Lazily extract and cache schema.org data. Must be called before
   * parse() strips script tags from the document.
   */
  Object? getSchemaOrgData() {
    if (!_schemaOrgExtracted) {
      _schemaOrgData = _extractSchemaOrgData(_doc);
      _schemaOrgExtracted = true;
    }
    return _schemaOrgData;
  }

  /// Parse the document and extract its main content.
  DefuddleResponse parse() {
    final startTime = DateTime.now().millisecondsSinceEpoch;
    return _withDebugErrors(_parse() ?? _fallbackResponse(startTime));
  }

  DefuddleResponse? _parse() {
    _parseErrors.clear();
    try {
      return _parseWithRetries();
    } catch (error) {
      _recordError(error);
      return null;
    }
  }

  DefuddleResponse? _parseWithRetries() {
    final startTime = DateTime.now().millisecondsSinceEpoch;

    // Try first with default settings.
    var result = _parseInternal();
    // Retry options don't reach site extractors, so their output can't change.
    final fromExtractor = result?.extractorType != null;

    // If result has very little content, try again without clutter removal.
    if (!fromExtractor && (result?.wordCount ?? 0) < 200) {
      _log('Initial parse returned very little content, trying again');
      final retryResult = _parseInternal(removePartialSelectors: false);

      // Only use the retry if it produces significantly more content. A small
      // increase likely means partial selectors correctly removed clutter from
      // a short article; a large increase (2x+) suggests they were too aggressive.
      if (retryResult != null &&
          (result == null || retryResult.wordCount > result.wordCount * 2)) {
        _log('Retry produced more content');
        result = retryResult;
      }
    }

    // If still very little content, the page may be an index/listing page or a
    // page that reveals content at runtime from a hidden wrapper. Retry once
    // with hidden-element removal disabled.
    if (!fromExtractor && (result?.wordCount ?? 0) < 50) {
      _log(
          'Still very little content, retrying without hidden-element removal');
      final hiddenRetry = _parseInternal(hideHidden: false);
      if (hiddenRetry != null &&
          (result == null || hiddenRetry.wordCount > result.wordCount * 2)) {
        _log('Hidden-element retry produced more content');
        result = hiddenRetry;
      }

      // Try targeting the largest hidden subtree directly to avoid body-level
      // leftovers (e.g. FPS counters) when hidden content is the real article.
      String? hiddenSelector;
      try {
        hiddenSelector = findLargestHiddenContentSelector();
      } catch (error) {
        _recordError(error);
      }
      if (hiddenSelector != null) {
        _log('Retrying with hidden content selector: $hiddenSelector');
        final hiddenSelectorRetry = _parseInternal(
          hideHidden: false,
          removePartialSelectors: false,
          contentSelector: hiddenSelector,
        );
        if (hiddenSelectorRetry != null &&
            (result == null ||
                hiddenSelectorRetry.wordCount > result.wordCount ||
                (hiddenSelectorRetry.wordCount >
                        math.max(20, result.wordCount * 0.7) &&
                    hiddenSelectorRetry.content.length <
                        result.content.length))) {
          _log('Hidden-selector retry produced better focused content');
          result = hiddenSelectorRetry;
        }
      }
    }

    // If still very little content, the page may be an index/listing page where
    // card elements were scored as non-content or removed by partial selectors
    // (e.g. "post-preview"). Retry with both disabled.
    if (!fromExtractor && (result?.wordCount ?? 0) < 50) {
      _log('Still very little content, retrying without scoring/partial '
          'selectors (possible index page)');
      final indexRetry = _parseInternal(
        removeLowScoring: false,
        removePartialSelectors: false,
        removeContentPatterns: false,
      );
      if (indexRetry != null &&
          (result == null || indexRetry.wordCount > result.wordCount)) {
        _log('Index page retry produced more content');
        result = indexRetry;
      }
    }

    // If schema.org has text content that is significantly longer than what we
    // extracted, the scorer likely picked the wrong element from a feed page.
    // A 1.5x threshold avoids triggering on small differences (e.g. just
    // related-content link text removed).
    final schemaText =
        _getSchemaText(result?.schemaOrgData ?? _metadata?.schemaOrgData);
    if (schemaText.isNotEmpty &&
        countHtmlWords(schemaText) > (result?.wordCount ?? 0) * 1.5) {
      // Re-extract from a sanitized clone so dangerous elements and URI
      // attributes in the matched element are stripped, without mutating the
      // caller's live document. Mobile styles / small images were cached during
      // the first parse, so the clone (which has no window) isn't re-measured.
      final liveDoc = _doc;
      try {
        final safeDoc = liveDoc.clone(true);
        _stripUnsafeElements(safeDoc.body);
        // So the selector below matches the DOM _parseInternal prepares.
        _prepareImages(safeDoc.body);
        _doc = safeDoc;
        final safeBody = _doc.body;
        final bestMatch = safeBody == null
            ? null
            : _findElementBySchemaText(safeBody, schemaText);
        if (bestMatch != null) {
          // Re-run the full pipeline with the schema-identified element as the
          // content root so it benefits from the same cleanup as normal extraction.
          final selector = getElementSelector(bestMatch);
          _log('Schema.org suggests a better content element, retrying with '
              'selector: $selector');
          final schemaRetry = _parseInternal(contentSelector: selector);
          if (schemaRetry != null &&
              (result == null || schemaRetry.wordCount > result.wordCount)) {
            result = schemaRetry;
          }
        } else {
          _log('Using schema.org text as content (DOM element not found)');
          final safeSchemaHtml = _sanitizeExtractorHtml(schemaText);
          if (result != null) {
            result.content = safeSchemaHtml;
            result.wordCount = countHtmlWords(safeSchemaHtml);
          } else {
            result = _metadataResponse(safeSchemaHtml, startTime);
          }
        }
      } catch (error) {
        _recordError(error);
      } finally {
        _doc = liveDoc;
      }
    }

    return result;
  }

  /**
   * Extract text content from schema.org data (e.g. SocialMediaPosting,
   * Article).
   */
  String _getSchemaText(Object? schemaOrgData, [int depth = 0]) {
    if (schemaOrgData == null || depth > 10) return '';

    final List<Object?> items =
        schemaOrgData is List ? schemaOrgData.cast<Object?>() : [schemaOrgData];
    for (final item in items) {
      // Recurse into nested arrays.
      if (item is List) {
        final found = _getSchemaText(item, depth + 1);
        if (found.isNotEmpty) return found;
        continue;
      }
      if (item is Map<String, Object?>) {
        final text = item['text'];
        if (text is String && text.isNotEmpty) return text;
        final articleBody = item['articleBody'];
        if (articleBody is String && articleBody.isNotEmpty) return articleBody;
        // Traverse @graph arrays (common in JSON-LD with multiple entities).
        final graph = item['@graph'];
        if (graph is List) {
          final found = _getSchemaText(graph, depth + 1);
          if (found.isNotEmpty) return found;
        }
      }
    }
    return '';
  }

  void _ensureMetadata() {
    _metaTags ??= _collectMetaTags();
    _metadata ??= MetadataExtractor.extract(
        _doc, getSchemaOrgData(), _metaTags!, _options.url);
  }

  DefuddleMetadata _emptyMetadata() {
    var domain = '';
    try {
      domain = _options.url != null ? Uri.parse(_options.url!).host : '';
    } catch (_) {
      // Invalid URL: leave the domain empty.
    }
    return DefuddleMetadata(
      title: '',
      description: '',
      domain: domain,
      favicon: '',
      image: '',
      language: '',
      published: '',
      author: '',
      site: '',
      schemaOrgData: null,
    );
  }

  DefuddleResponse _metadataResponse(String content, int startTime) {
    // Preprocessing may have failed before metadata was initialized.
    try {
      _ensureMetadata();
    } catch (error) {
      _recordError(error);
    }
    final metadata = _metadata ?? _emptyMetadata();
    final parseTime = DateTime.now().millisecondsSinceEpoch - startTime;
    return DefuddleResponse(
      content: content,
      title: metadata.title,
      description: metadata.description,
      domain: metadata.domain,
      favicon: metadata.favicon,
      image: metadata.image,
      language: metadata.language,
      parseTime: parseTime,
      published: metadata.published,
      author: metadata.author,
      site: metadata.site,
      schemaOrgData: metadata.schemaOrgData,
      wordCount: countHtmlWords(content),
      metaTags: _metaTags,
    );
  }

  void _recordError(Object error) {
    // ignore: avoid_print
    print('Defuddle Error processing document: $error');
    _parseErrors.add(error.toString());
  }

  DefuddleResponse _withDebugErrors(DefuddleResponse result) {
    if (_debug && _parseErrors.isNotEmpty) {
      final existing = result.debug;
      result.debug = DebugInfo(
        contentSelector: existing?.contentSelector ?? '',
        removals: existing?.removals ?? <DebugRemoval>[],
        errors: _parseErrors.toList(),
      );
    }
    return result;
  }

  // Defer the body fallback so it cannot outscore extracted content.
  DefuddleResponse _fallbackResponse(int startTime) =>
      _metadataResponse(_serializeFallbackBody(), startTime);

  /**
   * Serialize the body for the fallback/error paths, where extraction found no
   * content and we return the whole body. Sanitizes a CLONE so the caller's live
   * document is never mutated.
   */
  String _serializeFallbackBody() {
    final body = _doc.body;
    if (body == null) return '';
    final safeBody = body.cloneNode(true);
    if (_options.removeImages) {
      removeImages(safeBody);
    } else {
      try {
        _prepareImages(safeBody);
      } catch (error) {
        _recordError(error);
      }
    }
    _stripUnsafeElements(safeBody);
    return resolveContentUrls(serializeHTML(safeBody));
  }

  bool _stripUnsafeElements(Element? body) =>
      body != null ? stripUnsafeElements(body) : false;

  /**
   * Remove duplicate images within figures and adjacent elements, keeping the
   * highest resolution version.
   */
  void _deduplicateImages(Element body) {
    for (final figure in selectAll(body, 'figure')) {
      final figImgs = selectAll(figure, 'img')
          .where((img) =>
              closestElementOf(img, 'noscript') == null &&
              img.parentElement != null)
          .toList();
      if (figImgs.length < 2) continue;

      // A copy has the same file name apart from size words, and the same alt
      // or none, so a gallery's different images stay apart.
      final groups = <String, List<Element>>{};
      final unlabeled = <String, List<Element>>{};
      for (final img in figImgs) {
        final src = _orElse(
            img.getAttribute('src'),
            _orElse(
                extractLargestUrlFromSrcset(img.getAttribute('srcset') ?? ''),
                ''));
        if (src.isEmpty || src.startsWith('data:')) continue;
        final alt = (img.getAttribute('alt') ?? '').trim();
        final stem = imageStem(src);
        final target = alt.isNotEmpty ? groups : unlabeled;
        final key = alt.isNotEmpty ? '$alt\n$stem' : stem;
        (target[key] ??= <Element>[]).add(img);
      }
      for (final entry in unlabeled.entries) {
        final stem = entry.key;
        final imgs = entry.value;
        String? labeled;
        for (final key in groups.keys) {
          if (key.endsWith('\n$stem')) {
            labeled = key;
            break;
          }
        }
        if (labeled != null) {
          groups[labeled]!.addAll(imgs);
        } else {
          groups[stem] = imgs;
        }
      }

      for (final group in groups.values) {
        if (group.length < 2) continue;
        // Same-src images with alt text are legitimate repeats, not dupes.
        if ((group[0].getAttribute('alt') ?? '').trim().isNotEmpty &&
            group.every((img) =>
                img.getAttribute('src') == group[0].getAttribute('src'))) {
          continue;
        }
        _keepBestImage(group);
      }
    }

    // Also deduplicate images outside figures rendered twice by lazy-load
    // hydration: a placeholder/low-res copy alongside the real one. Only
    // collapse genuinely adjacent <img> — distinct article images separated by
    // text are real content even with boilerplate alt text (#286).
    final imgs = selectAll(body, 'img');
    for (var i = 0; i < imgs.length - 1; i++) {
      final img = imgs[i];
      if (img.parentElement == null) continue; // already removed as a loser
      if (closestElementOf(img, 'noscript') != null ||
          closestElementOf(img, 'figure') != null) {
        continue;
      }

      final alt = (img.getAttribute('alt') ?? '').trim();
      if (alt.isEmpty) continue;
      final src = img.getAttribute('src') ?? '';
      if (src.isEmpty || src.startsWith('data:')) continue;

      final other = imgs[i + 1];
      if (other.parentElement == null) continue;
      if (closestElementOf(other, 'noscript') != null ||
          closestElementOf(other, 'figure') != null) {
        continue;
      }

      if ((other.getAttribute('alt') ?? '').trim() != alt) continue;
      final otherSrc = other.getAttribute('src') ?? '';
      if (otherSrc.isEmpty || otherSrc.startsWith('data:')) continue;
      if (otherSrc == src) continue; // legitimate repeat (same image twice)

      // Require true adjacency: only whitespace/wrapper markup between them.
      if (!_noVisibleContentBetween(img, other)) continue;

      _keepBestImage([img, other]);
    }

    // Remove lightbox duplicate images: a standalone <img> whose src matches the
    // href of a sibling <a> that already contains its own <img>.
    for (final img in selectAll(body, 'img')) {
      if (img.parentElement == null) continue;
      if (closestElementOf(img, 'a, figure, noscript') != null) continue;

      final src = img.getAttribute('src') ?? '';
      if (src.isEmpty || src.startsWith('data:')) continue;

      final parent = img.parentElement!;
      final normalizedSrc = _normalizeSrc(src);
      for (final link in selectAll(parent, ':scope > a[href]')) {
        if (selectOne(link, 'img') == null) continue;
        final href = link.getAttribute('href') ?? '';
        if (normalizedSrc == _normalizeSrc(href)) {
          img.remove();
          break;
        }
      }
    }
  }

  void _keepBestImage(List<Element> group) {
    var best = group[0];
    for (var i = 1; i < group.length; i++) {
      final winner = _pickBestImage(best, group[i]);
      final loser = identical(winner, best) ? group[i] : best;
      // Keep the alt text and fallback src a copy had and the winner lacks.
      for (final attr in const ['alt', 'src']) {
        final value = (loser.getAttribute(attr) ?? '').trim();
        if (value.isNotEmpty &&
            (winner.getAttribute(attr) ?? '').trim().isEmpty) {
          winner.setAttribute(attr, value);
        }
      }
      loser.remove();
      best = winner;
    }
  }

  /**
   * True when nothing but whitespace and wrapper markup sits between `a` and
   * `b` in document order (`a` must precede `b`).
   */
  bool _noVisibleContentBetween(Node a, Node b) {
    Node? next(Node? node) {
      if (node == null) return null;
      if (node.firstChild != null) return node.firstChild;
      Node? n = node;
      while (n != null) {
        if (n.nextSibling != null) return n.nextSibling;
        n = n.parentNode;
      }
      return null;
    }

    for (var node = next(a); node != null && node != b; node = next(node)) {
      if (node.nodeType == Node.TEXT_NODE) {
        if ((node.textContent() ?? '').trim().isNotEmpty) return false;
      }
    }
    return true;
  }

  /// Strip protocol and query string for loose URL comparison.
  String _normalizeSrc(String url) =>
      url.replaceFirst(RegExp(r'^https?://'), '').split('?').first;

  /**
   * Remove the cover/hero image from content when it matches the page's
   * metadata image (og:image). Returns the highest-resolution URL from the
   * image's srcset (if available) so callers can upgrade the metadata image.
   */
  String? _removeCoverImage(Element body, String metadataImage) {
    if (metadataImage.isEmpty) return null;

    final metaNorm = _normalizeSrc(metadataImage);

    for (final img in selectAll(body, 'img')) {
      final src = img.getAttribute('src') ?? '';
      if (src.isEmpty || src.startsWith('data:')) continue;
      if (_normalizeSrc(src) != metaNorm) continue;

      final bestUrl = _getLargestImageSrc(img);

      // Don't remove if inside a figure with a caption (intentional content use).
      final figure = closestElementOf(img, 'figure');
      if (figure != null && selectOne(figure, 'figcaption') != null) {
        return bestUrl;
      }

      img.remove();
      return bestUrl;
    }
    return null;
  }

  // Matches width hints in CDN image URLs:
  //   imgproxy: /width:1300/ or /w:1300/
  //   Cloudinary: /w_1300/ or ,w_1300,
  //   Query param: ?w=1300 or &width=1300 or ?width=1300
  //   Next.js: ?w=1300
  static final RegExp _urlWidthPattern =
      RegExp(r'(?:width[=:/]|[/,?&]w[_:=])(\d+)');

  Element _pickBestImage(Element a, Element b) {
    // Tier 1: prefer images with srcset or inside <picture>.
    final tierA = a.getAttribute('srcset') != null
        ? 2
        : closestElementOf(a, 'picture') != null
            ? 1
            : 0;
    final tierB = b.getAttribute('srcset') != null
        ? 2
        : closestElementOf(b, 'picture') != null
            ? 1
            : 0;
    if (tierA != tierB) return tierA > tierB ? a : b;

    // Tier 2: compare URL width hints within the same tier.
    final widthA = Defuddle._urlWidth(a);
    final widthB = Defuddle._urlWidth(b);
    if (widthA != widthB) return widthA > widthB ? a : b;

    return a;
  }

  static int _urlWidth(Element img) {
    final src = img.getAttribute('src') ?? '';
    final m = Defuddle._urlWidthPattern.firstMatch(src);
    return m != null ? int.tryParse(m[1]!) ?? 0 : 0;
  }

  /// Runs on a copy: these fixes would reload images on the caller's live page.
  void _prepareImages(Element? body) {
    if (body == null) return;
    _normalizeAttributes(body);
    _resolveNoscriptImages(body);
  }

  /**
   * Rename non-standard HTML attributes to their canonical lowercase forms.
   * React SSR outputs camelCase attributes like "srcSet" that some parsers
   * preserve verbatim.
   */
  void _normalizeAttributes(Element body) {
    const renames = [
      ['srcSet', 'srcset'],
    ];
    for (final el in selectAll(body, 'img, source')) {
      for (final rename in renames) {
        final value = el.getAttribute(rename[0]);
        if (value != null) {
          el.removeAttribute(rename[0]);
          el.setAttribute(rename[1], value);
        }
      }
    }
  }

  void _resolveNoscriptImages(Element body) {
    for (final noscript in selectAll(body, 'noscript')) {
      // Try direct child query first. In browsers with JS enabled, noscript
      // content is raw text: innerHTML is entity-encoded, textContent is raw.
      Element? noscriptImg = selectOne(noscript, 'img');
      if (noscriptImg == null) {
        var html = noscript.innerHTML;
        if (!html.contains('<img')) {
          html = noscript.textContent() ?? '';
        }
        if (!html.contains('<img')) continue;
        final fragment = parseHTML(_doc, html);
        noscriptImg = selectOne(fragment, 'img');
      }
      if (noscriptImg == null) continue;

      final realSrc = noscriptImg.getAttribute('src') ?? '';
      if (realSrc.isEmpty || realSrc.startsWith('data:')) continue;

      final alt = noscriptImg.getAttribute('alt');
      final parent = noscript.parentElement;
      if (parent == null) continue;

      var matched = false;
      for (final img in selectAll(parent, ':scope > img')) {
        final src = img.getAttribute('src') ?? '';
        if (!src.startsWith('data:')) continue;
        // Match by alt text; require a non-empty alt to avoid false matches.
        if (alt == null || alt.isEmpty || img.getAttribute('alt') != alt) {
          continue;
        }

        img.setAttribute('src', realSrc);
        final srcset = noscriptImg.getAttribute('srcset') ?? '';
        if (srcset.isNotEmpty) {
          img.setAttribute('srcset', srcset);
        }
        matched = true;
        break;
      }

      // No matching sibling img — promote the noscript img directly, only inside
      // lazy-loading contexts and only when no JS-hydrated image already exists.
      if (!matched && _isLazyImageContext(noscript)) {
        final container = closestElementOf(noscript, 'figure') ?? parent;
        var hasRealImage = false;
        for (final img in selectAll(container, 'img')) {
          if (closestElementOf(img, 'noscript') != null) continue;
          final src = img.getAttribute('src') ?? '';
          if (src.isNotEmpty && !src.startsWith('data:')) {
            hasRealImage = true;
            break;
          }
        }
        if (!hasRealImage) {
          final promotedImg = noscriptImg.cloneNode(true);
          parent.insertBefore(promotedImg, noscript);
        }
      }
    }
  }

  /**
   * Detect whether a `<noscript>` is inside a lazy-loading image wrapper
   * (vs. a standalone tracking pixel that should not be promoted).
   */
  bool _isLazyImageContext(Element noscript) {
    if (closestElementOf(noscript, 'figure') != null) return true;

    final parent = noscript.parentElement;
    if (parent != null) {
      for (final sibling in parent.children) {
        if (identical(sibling, noscript)) continue;
        if (getClassName(sibling).toLowerCase().contains('lazy')) return true;
      }
      final parentCls = getClassName(parent).toLowerCase();
      if (parentCls.contains('image') ||
          parentCls.contains('img') ||
          parentCls.contains('picture') ||
          parentCls.contains('photo') ||
          parentCls.contains('media')) {
        return true;
      }
    }

    return false;
  }

  /**
   * Find the smallest DOM element whose text contains the search phrase and
   * whose word count is at least 80% of the expected count.
   */
  Element? _findElementBySchemaText(Element root, String schemaText) {
    final firstPara = schemaText.split(RegExp(r'\n\s*\n')).first.trim();
    final searchPhrase = firstPara.length <= 100
        ? firstPara.trim()
        : firstPara.substring(0, 100).trim();
    if (searchPhrase.isEmpty) return null;

    final schemaWordCount = countWords(schemaText);
    Element? bestMatch;
    var bestSize = double.infinity;

    for (final el in root.querySelectorAll('*')) {
      if (identical(el, root)) continue;

      final elText = el.textContent() ?? '';
      if (!elText.contains(searchPhrase)) continue;

      final elWords = countWords(elText);
      if (elWords >= schemaWordCount * 0.8 && elWords < bestSize) {
        bestSize = elWords.toDouble();
        bestMatch = el;
      }
    }

    return bestMatch;
  }

  String? findLargestHiddenContentSelector() {
    if (_doc.body == null) return null;

    // Search the DOM a contentSelector retry queries: shadow-root hoisting and
    // streamed-content swaps move elements and shift sibling positions.
    final doc = _doc.clone(true);
    flattenShadowRoots(_doc, doc);
    _prepareImages(doc.body);
    resolveStreamedContent(doc);
    final body = doc.body;
    if (body == null) return null;

    final candidates = selectAll(body, HIDDEN_EXACT_SKIP_SELECTOR)
        .where((el) => !(el.getAttribute('class') ?? '').contains('math'))
        .toList();

    Element? best;
    var bestWords = 0;
    for (final el in candidates) {
      final words = countWords(el.textContent() ?? '');
      if (words > bestWords) {
        best = el;
        bestWords = words;
      }
    }

    if (best == null || bestWords < 30) return null;
    return getElementSelector(best);
  }

  /**
   * Get the largest available src from an img element, checking srcset for
   * higher-resolution versions.
   */
  String _getLargestImageSrc(Element img) {
    final srcset = img.getAttribute('srcset') ?? '';
    if (srcset.isEmpty) return img.getAttribute('src') ?? '';

    // Parse srcset entries: each ends with a width descriptor (e.g. "424w").
    // URLs may contain commas, so split on width descriptors.
    final entryPattern = RegExp(r'(.+?)\s+(\d+(?:\.\d+)?)w');
    var bestUrl = '';
    var bestWidth = 0.0;
    var lastIndex = 0;

    for (final match in entryPattern.allMatches(srcset)) {
      var url = match[1]!.trim();
      if (lastIndex > 0) {
        url = url.replaceFirst(RegExp(r'^,\s*'), '');
      }
      lastIndex = match.end;

      final width = double.parse(match[2]!);
      if (url.isNotEmpty && width > bestWidth) {
        bestWidth = width;
        bestUrl = url;
      }
    }

    var url = bestUrl.isNotEmpty ? bestUrl : img.getAttribute('src') ?? '';

    // Strip CDN width/crop constraints to get the full resolution image
    // (e.g. Cloudinary-style params: ,w_852,c_limit → removed).
    url =
        url.replaceAll(RegExp(r',w_\d+'), '').replaceAll(RegExp(r',c_\w+'), '');

    return url;
  }

  /**
   * Parse the document asynchronously. Checks for extractors that prefer async
   * before sync, then falls back to async extractors if sync parse yields no
   * content.
   */
  Future<DefuddleResponse> parseAsync() async {
    if (_options.useAsync != false) {
      final asyncResult = await _tryAsyncExtractor(preferred: true);
      if (asyncResult != null && asyncResult.content.trim().isNotEmpty) {
        return asyncResult;
      }
    }

    final startTime = DateTime.now().millisecondsSinceEpoch;
    final result = _parse();

    if ((result != null && result.wordCount > 0) ||
        _options.useAsync == false) {
      return _withDebugErrors(result ?? _fallbackResponse(startTime));
    }

    final asyncResult = await _tryAsyncExtractor(preferred: false);
    // Images and embeds can be valid content with no words.
    if (asyncResult != null && asyncResult.content.trim().isNotEmpty) {
      return _withDebugErrors(asyncResult);
    }
    return _withDebugErrors(result ?? _fallbackResponse(startTime));
  }

  /**
   * Fetch only async variables (e.g. transcript) without re-parsing. Safe to
   * call after parse() — uses cached schema.org data since parse() strips script
   * tags from the document.
   */
  Future<Map<String, String>?> fetchAsyncVariables() async {
    if (_options.useAsync == false) return null;

    try {
      final url = _options.url ?? _docUrl;
      final schemaOrgData = getSchemaOrgData();
      final extractorOpts = ExtractorOptions(
        includeReplies: _options.includeReplies ?? 'extractors',
        language: _options.language,
        fetch: _options.fetch,
      );
      final extractor = ExtractorRegistry.findPreferredAsyncExtractor(
          _doc, url, schemaOrgData, extractorOpts);

      if (extractor != null) {
        final extracted = await extractor.extractAsync();
        return getExtractorVariables(extracted.variables);
      }
    } catch (error) {
      // ignore: avoid_print
      print('Defuddle Error fetching async variables: $error');
    }

    return null;
  }

  Future<DefuddleResponse?> _tryAsyncExtractor(
      {required bool preferred}) async {
    try {
      final url = _options.url ?? _docUrl;
      final schemaOrgData = getSchemaOrgData();
      final extractorOpts = ExtractorOptions(
        includeReplies: _options.includeReplies ?? 'extractors',
        language: _options.language,
        fetch: _options.fetch,
      );
      final extractor = preferred
          ? ExtractorRegistry.findPreferredAsyncExtractor(
              _doc, url, schemaOrgData, extractorOpts)
          : ExtractorRegistry.findAsyncExtractor(
              _doc, url, schemaOrgData, extractorOpts);

      if (extractor != null) {
        final startTime = DateTime.now().millisecondsSinceEpoch;
        final extracted = await extractor.extractAsync();
        final pageMetaTags = _collectMetaTags();
        final metadata =
            MetadataExtractor.extract(_doc, schemaOrgData, pageMetaTags, url);
        return buildExtractorResponse(
            extracted, metadata, startTime, extractor, pageMetaTags);
      }
    } catch (error) {
      // ignore: avoid_print
      print('Defuddle Error in async extraction: $error');
    }

    return null;
  }

  /// Returns null when content selection or extraction fails.
  DefuddleResponse? _parseInternal({
    bool? removePartialSelectors,
    bool? hideHidden,
    bool? removeLowScoring,
    bool? removeContentPatterns,
    String? contentSelector,
  }) {
    final startTime = DateTime.now().millisecondsSinceEpoch;
    final profile = <String, int>{};
    final doProfile = _options.profile;
    T profileStep<T>(String name, T Function() fn) {
      if (!doProfile) return fn();
      final t = DateTime.now().millisecondsSinceEpoch;
      final result = fn();
      profile[name] = DateTime.now().millisecondsSinceEpoch - t;
      return result;
    }

    // Guard against empty/broken documents (e.g. empty HTML, bot-blocked pages).
    if (_doc.documentElement == null) {
      final empty = _emptyMetadata();
      return DefuddleResponse(
        content: '',
        title: empty.title,
        description: empty.description,
        domain: empty.domain,
        favicon: empty.favicon,
        image: empty.image,
        language: empty.language,
        published: empty.published,
        author: empty.author,
        site: empty.site,
        schemaOrgData: empty.schemaOrgData,
        parseTime: DateTime.now().millisecondsSinceEpoch - startTime,
        wordCount: 0,
      );
    }

    // Merge retry overrides over the configured options.
    final removeExactSelectors = _options.removeExactSelectors;
    final removePartial =
        removePartialSelectors ?? _options.removePartialSelectors;
    final removeHidden = hideHidden ?? _options.removeHiddenElements;
    final removeLow = removeLowScoring ?? _options.removeLowScoring;
    final removePatterns =
        removeContentPatterns ?? _options.removeContentPatterns;
    final standardize = _options.standardize;
    final includeReplies = _options.includeReplies ?? 'extractors';
    final contentSel = contentSelector ?? _options.contentSelector;

    final debugRemovals = <DebugRemoval>[];

    // Extract schema.org data (cached — must happen before _stripUnsafeElements
    // removes scripts).
    final schemaOrgData = getSchemaOrgData();

    _ensureMetadata();
    final pageMetaTags = _metaTags ?? <MetaTagItem>[];
    // Copied so an attempt's cover image upgrade doesn't leak into later attempts.
    final metadata = _copyMetadata(_metadata ?? _emptyMetadata());

    try {
      // Use site-specific extractor first, if there is one.
      final url = _options.url ?? _docUrl;
      final extractorOpts = ExtractorOptions(
        includeReplies: includeReplies,
        language: _options.language,
        fetch: _options.fetch,
      );
      if (_pipelineExtractor == null) {
        final extractor = ExtractorRegistry.findExtractor(
            _doc, url, schemaOrgData, extractorOpts);
        if (extractor != null && extractor.canExtract()) {
          final extracted = extractor.extract();
          if (extracted.contentSelector != null) {
            _pipelineExtractor = extractor;
            try {
              final pipelineResult = _parseInternal(
                contentSelector: extracted.contentSelector,
                removeLowScoring: false,
                hideHidden: false,
              );
              if (pipelineResult == null) return null;
              final variables = getExtractorVariables(extracted.variables);
              final v = extracted.variables;
              pipelineResult.title = _orElse(v?['title'], pipelineResult.title);
              pipelineResult.description =
                  _orElse(v?['description'], pipelineResult.description);
              pipelineResult.author =
                  _orElse(v?['author'], pipelineResult.author);
              pipelineResult.published =
                  _orElse(v?['published'], pipelineResult.published);
              pipelineResult.site = _orElse(v?['site'], pipelineResult.site);
              pipelineResult.language =
                  _orElse(v?['language'], pipelineResult.language);
              pipelineResult.extractorType = extractor.runtimeType
                  .toString()
                  .replaceAll('Extractor', '')
                  .toLowerCase();
              if (variables != null) pipelineResult.variables = variables;
              return pipelineResult;
            } finally {
              _pipelineExtractor = null;
            }
          }
          return buildExtractorResponse(
              extracted, metadata, startTime, extractor, pageMetaTags);
        }
      }

      // Continue if there is no extractor...

      // Evaluate mobile styles and sizes on original document (cached across retries).
      _mobileStyles ??= _evaluateMediaQueries(_doc);
      final mobileStyles = _mobileStyles!;

      // Find small images in original document (cached across retries).
      _smallImages ??= findSmallImages(_doc, _debug);
      final smallImages = _smallImages!;

      // Clone document.
      late Document clone;
      profileStep('cloneDocument', () {
        clone = _doc.clone(true);
      });

      // Flatten shadow DOM content into the clone.
      profileStep('flattenShadowRoots', () => flattenShadowRoots(_doc, clone));

      _pipelineExtractor?.prepareDocument(clone);

      // Normalize attribute casing (e.g. React SSR "srcSet") and promote
      // <noscript> images before any image processing.
      profileStep('prepareImages', () => _prepareImages(clone.body));

      // Resolve React streaming SSR suspense boundaries.
      profileStep(
          'resolveStreamedContent', () => resolveStreamedContent(clone));

      if (_options.removeImages) {
        removeImages(clone);
      }

      // Apply mobile styles to clone.
      profileStep(
          'applyMobileStyles', () => _applyMobileStyles(clone, mobileStyles));

      // Find main content.
      final mainContent = profileStep<Element?>('findMainContent', () {
        Element? found;
        if (contentSel != null) {
          try {
            found = selectOne(clone, contentSel);
          } catch (e) {
            _log('Invalid contentSelector, falling back to auto-detection: '
                '$contentSel $e');
            _parseErrors
                .add('Invalid contentSelector "$contentSel": ${e.toString()}');
          }
          _log('Using contentSelector: $contentSel '
              '${found != null ? 'found' : 'not found'}');
        }
        found ??= findMainContent(clone);

        // If the selected element is inside defuddle extractor output, expand to
        // the whole container so post + comments stay together.
        if (found != null) {
          final defuddleAncestor = closestElementOf(found, '[data-defuddle]');
          if (defuddleAncestor != null) {
            found = defuddleAncestor;
          }
        }

        // If we fell back to <body>, try using schema.org articleBody/text to
        // find a more specific content element within the DOM.
        if (found != null && found.tagName.toLowerCase() == 'body') {
          final schemaText = _getSchemaText(schemaOrgData);
          if (schemaText.isNotEmpty) {
            final body = clone.body;
            final schemaContent = body == null
                ? null
                : _findElementBySchemaText(body, schemaText);
            if (schemaContent != null) {
              _log('Found content element via schema.org text');
              return schemaContent;
            }
          }
        }
        return found;
      });

      if (mainContent == null) {
        return null;
      }

      // Generate before removals and unsafe-root neutralization, so sibling
      // positions, id, and classes match the DOM a contentSelector retry queries.
      final debugSelector = _debug ? getElementSelector(mainContent) : '';

      // Remove h1-adjacent date/author metadata blocks from the content.
      profileStep('removeMetadataBlock', () {
        if (metadata.published.isNotEmpty || metadata.author.isNotEmpty) {
          removeMetadataBlock(mainContent);
        }
        // Remove <wbr> elements — word break hints that carry no content but
        // cause unwanted whitespace during standardization.
        for (final el in mainContent.querySelectorAll('wbr')) {
          el.remove();
        }
      });

      // Pull in footnote sections that live outside the main content element.
      profileStep('adoptExternalFootnotes', () {
        if (standardize) {
          adoptExternalFootnotes(mainContent, clone);
        }
      });

      // Standardize footnotes before cleanup (CSS sidenotes use display:none).
      profileStep('standardizeFootnotesCallouts', () {
        if (standardize) {
          standardizeFootnotes(mainContent);
          standardizeCallouts(mainContent);
        }
      });

      // Remove small images.
      profileStep('removeSmallImages', () {
        if (_options.removeSmallImages) {
          removeSmallImages(clone, smallImages, _debug);
        }
      });

      // Remove hidden elements using computed styles.
      profileStep('removeHiddenElements', () {
        if (removeHidden) {
          removeHiddenElements(clone, _debug, debugRemovals);
        }
      });

      // Remove "eyebrow" category labels before selector removal.
      profileStep('removeEyebrowLabel', () {
        if (removePatterns) {
          removeEyebrowLabel(mainContent, _debug, debugRemovals);
        }
      });

      // Remove clutter using selectors — deterministic removal of known
      // non-content elements by class/id. Runs before scoring.
      profileStep('removeBySelector', () {
        if (removeExactSelectors || removePartial) {
          removeBySelector(
            clone,
            _debug,
            removeExactSelectors,
            removePartial,
            mainContent,
            debugRemovals,
            removeHidden == false,
          );
        }
      });

      // Remove non-content blocks by scoring (link density, text ratios, etc.).
      profileStep('removeLowScoring', () {
        if (removeLow) {
          ContentScorer.scoreAndRemove(
              clone, _debug, debugRemovals, mainContent);
        }
      });

      // Remove elements by content patterns (read time, boilerplate, cards).
      profileStep('removeByContentPattern', () {
        if (removePatterns) {
          final url = _options.url ?? _docUrl;
          removeByContentPattern(mainContent, _debug, url, metadata.title,
              metadata.description, debugRemovals);
        }
      });

      // Normalize the main content.
      profileStep('standardizeContent', () {
        if (standardize) {
          standardizeContent(
              mainContent, metadata, _doc, _debug, doProfile ? profile : null);
        }
      });

      // Resolve relative URLs to absolute.
      profileStep(
          'resolveRelativeUrls', () => resolveRelativeUrls(mainContent));

      // Remove duplicate images (same alt, different resolution) after all image
      // processing and URL resolution is complete.
      _deduplicateImages(mainContent);

      // Remove cover/hero image that duplicates the metadata image. If the
      // content image has a higher-resolution srcset URL, upgrade metadata.
      final bestCoverUrl = _removeCoverImage(mainContent, metadata.image);
      if (bestCoverUrl != null && bestCoverUrl.isNotEmpty) {
        metadata.image = bestCoverUrl;
      }

      // Strip dangerous elements and URI attributes from the final output. Runs
      // unconditionally — the only guaranteed sanitization boundary on this path.
      final unsafeContentRoot = _stripUnsafeElements(mainContent);

      // Never serialize an unsafe root, even after neutralization.
      final content = unsafeContentRoot ? '' : mainContent.outerHTML;
      final endTime = DateTime.now().millisecondsSinceEpoch;

      final result = DefuddleResponse(
        content: content,
        title: metadata.title,
        description: metadata.description,
        domain: metadata.domain,
        favicon: metadata.favicon,
        image: metadata.image,
        language: metadata.language,
        published: metadata.published,
        author: metadata.author,
        site: metadata.site,
        schemaOrgData: metadata.schemaOrgData,
        wordCount: countHtmlWords(content),
        parseTime: endTime - startTime,
        metaTags: pageMetaTags,
      );

      if (_debug) {
        result.debug = DebugInfo(
          contentSelector: debugSelector,
          removals: debugRemovals,
        );
      }

      if (_options.profile) {
        result.profile = profile;
      }

      return result;
    } catch (error) {
      _recordError(error);
      return null;
    }
  }

  int countHtmlWords(String content) {
    // Strip HTML tags and decode common entities without DOM parsing.
    final text = content
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll(RegExp(r'&nbsp;', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'&amp;', caseSensitive: false), '&')
        .replaceAll(RegExp(r'&lt;', caseSensitive: false), '<')
        .replaceAll(RegExp(r'&gt;', caseSensitive: false), '>')
        .replaceAll(RegExp(r'&quot;', caseSensitive: false), '"')
        .replaceAll(RegExp(r'&#\d+;'), ' ')
        .replaceAll(RegExp(r'&\w+;'), ' ');

    return countWords(text);
  }

  void _log(String message, [Object? arg]) {
    if (!_debug) return;
    // ignore: avoid_print
    print(arg == null ? 'Defuddle: $message' : 'Defuddle: $message $arg');
  }

  /**
   * Evaluate `max-width` media queries. `package:html` exposes no CSSOM, so
   * this mirrors the upstream Node branch and returns an empty list.
   */
  List<_StyleChange> _evaluateMediaQueries(Document doc) => <_StyleChange>[];

  void _applyMobileStyles(Document doc, List<_StyleChange> mobileStyles) {
    for (final change in mobileStyles) {
      try {
        for (final element in selectAll(doc, change.selector)) {
          element.setAttribute(
              'style', (element.getAttribute('style') ?? '') + change.styles);
        }
      } catch (_) {
        // ignore: avoid_print
        print(
            'Defuddle Error applying styles for selector: ${change.selector}');
      }
    }
  }

  void removeImages(Node root) {
    for (final image in selectAll(root, 'img')) {
      image.remove();
    }
  }

  Element? findMainContent(Document doc) {
    // Find all potential content containers.
    final candidates = <_ContentCandidate>[];

    for (var index = 0; index < ENTRY_POINT_ELEMENTS.length; index++) {
      final selector = ENTRY_POINT_ELEMENTS[index];
      for (final element in selectAll(doc, selector)) {
        // Base score from selector priority (earlier = higher).
        num score = (ENTRY_POINT_ELEMENTS.length - index) * 40;

        // Add score based on content analysis.
        score += ContentScorer.scoreElement(element);

        candidates.add(_ContentCandidate(element, score, index));
      }
    }

    if (candidates.isEmpty) {
      // Fall back to scoring block elements.
      return findContentByScoring(doc);
    }

    // Sort by score descending.
    candidates.sort((a, b) => b.score.compareTo(a.score));

    if (_debug) {
      _log('Content candidates: ${candidates.map((c) => '${c.element.tagName} '
          '${getElementSelector(c.element)} ${c.score}').toList()}');
    }

    // If we only matched body, try table-based detection.
    if (candidates.length == 1 &&
        candidates[0].element.tagName.toLowerCase() == 'body') {
      final tableContent = findTableBasedContent(doc);
      if (tableContent != null) {
        return tableContent;
      }
    }

    // If the top candidate contains a child candidate that matched a
    // higher-priority selector, prefer the most specific (deepest) child. Only
    // prefer the child if it has meaningful content (>50 words). Skip this when
    // the parent contains multiple children matching the same selector — that
    // indicates a listing/portfolio page where the parent is the real container.
    final top = candidates[0];
    var best = top;
    for (var i = 1; i < candidates.length; i++) {
      final child = candidates[i];
      final childWords = countWords(child.element.textContent() ?? '');
      if (child.selectorIndex < best.selectorIndex &&
          _containsNode(best.element, child.element) &&
          childWords > 50) {
        // Count how many candidates share this selector index inside the top
        // element. Use top (not best) as the stable reference.
        var siblingsAtIndex = 0;
        for (final c in candidates) {
          if (c.selectorIndex == child.selectorIndex &&
              _containsNode(top.element, c.element)) {
            if (++siblingsAtIndex > 1) break;
          }
        }
        if (siblingsAtIndex > 1) {
          // Multiple articles/cards inside the parent — it's a listing page.
          continue;
        }
        best = child;
      }
    }
    if (!identical(best, top)) {
      return best.element;
    }

    return top.element;
  }

  Element? findTableBasedContent(Document doc) {
    // First check if this looks like an old-style table-based layout.
    final tables = doc.getElementsByTagName('table');
    final hasTableLayout = tables.any((table) {
      final width = int.tryParse(table.getAttribute('width') ?? '0') ?? 0;
      final styleWidth = _computedWidthPx(table);
      final tableClass = getClassName(table).toLowerCase();
      return width > 400 ||
          styleWidth > 400 ||
          table.getAttribute('align') == 'center' ||
          tableClass.contains('content') ||
          tableClass.contains('article') ||
          // Multi-column layout: a row with 2+ cells, one with an explicit width.
          table.getElementsByTagName('tr').any((row) {
            final cells = row.children.where((c) => c.tagName == 'TD').toList();
            return cells.length >= 2 &&
                cells.any((c) => (c.getAttribute('width') ?? '').isNotEmpty);
          });
    });

    if (!hasTableLayout) {
      return null; // Don't try table-based extraction for modern layouts.
    }

    final cells = doc.getElementsByTagName('td');
    final bestCell = ContentScorer.findBestElement(cells);
    if (bestCell == null) return null;

    // If there's more text outside the best cell than inside it, tables are
    // peripheral (TOC, intro boxes, data tables) — not the main container.
    final bestCellWords = countWords(bestCell.textContent() ?? '');
    final bodyRoot = doc.body ?? doc.documentElement;
    final bodyWords = countWords(bodyRoot?.textContent() ?? '');
    if (bestCellWords * 2 < bodyWords) {
      return null;
    }

    return bestCell;
  }

  /// A table's computed width, always 0: no CSSOM in Dart.
  int _computedWidthPx(Element table) => 0;

  Element? findContentByScoring(Document doc) {
    final scored = <_ScoredElement>[];

    for (final element in selectAll(doc, BLOCK_ELEMENTS_SELECTOR)) {
      final score = ContentScorer.scoreElement(element);
      if (score > 0) {
        scored.add(_ScoredElement(element, score));
      }
    }

    if (scored.isEmpty) return null;
    scored.sort((a, b) => b.score.compareTo(a.score));
    return scored.first.element;
  }

  String getElementSelector(Element element) {
    final parts = <String>[];
    Element? current = element;

    while (current != null && !identical(current, _doc.documentElement)) {
      var selector = current.tagName.toLowerCase();
      final idSelector =
          current.id.isNotEmpty ? classOrIdSelector('id', current.id) : null;
      // Class tokens split on ASCII whitespace only, like DOMTokenList.
      final classNames = idSelector != null
          ? <String>[]
          : getClassName(current)
              .split(RegExp(r'[\t\n\f\r ]+'))
              .where((name) => classOrIdSelector('class', name) != null)
              .toList();
      selector += idSelector ??
          classNames.map((name) => classOrIdSelector('class', name)).join('');
      if (idSelector == null && current.parentElement != null) {
        final siblings = current.parentElement!.children;
        final tagName = current.tagName;
        final sameTag =
            siblings.where((sibling) => sibling.tagName == tagName).toList();
        // Compare tokens directly instead of relying on each engine's matches().
        if (sameTag
                .where((sibling) => classNames
                    .every((name) => sibling.classList.contains(name)))
                .length >
            1) {
          selector +=
              ':nth-of-type(${sameTag.indexWhere((s) => identical(s, current)) + 1})';
        }
      }
      parts.insert(0, selector);
      current = current.parentElement;
    }

    return parts.join(' > ');
  }

  // Move footnote sections that live outside the main content element into it.
  void adoptExternalFootnotes(Element mainContent, Node root) {
    final body = root is Document ? root.body : (root as Element);
    if (body == null || identical(mainContent, body)) return;

    for (final el in selectAll(body, 'div, section, aside')) {
      final className = getClassName(el);
      final id = el.id;
      if (!RegExp('footnote', caseSensitive: false).hasMatch(className) &&
          !RegExp('footnote', caseSensitive: false).hasMatch(id)) {
        continue;
      }

      if (_containsNode(mainContent, el) || _containsNode(el, mainContent)) {
        continue;
      }

      final heading = selectOne(el, 'h1, h2, h3, h4, h5, h6');
      if (heading == null ||
          !FOOTNOTE_SECTION_RE.hasMatch((heading.textContent() ?? '').trim())) {
        continue;
      }

      mainContent.appendChild(el);
    }
  }

  /// Resolve relative URLs to absolute within a DOM element.
  void resolveRelativeUrls(Element element) {
    final docUrl = _options.url ?? _docUrl;
    if (docUrl.isEmpty) return;

    // Respect <base href> for relative URL resolution, matching browser behavior.
    var baseUrl = docUrl;
    final baseEl = _doc.querySelector('base[href]');
    if (baseEl != null) {
      final baseHref = baseEl.getAttribute('href');
      if (baseHref != null && baseHref.isNotEmpty) {
        try {
          baseUrl = Uri.parse(docUrl).resolve(baseHref).toString();
        } catch (_) {
          // Invalid base href, fall back to document URL.
        }
      }
    }

    String resolve(String url) {
      // Some pages ship escaped quoted hrefs like \"mailto:...\" in templates.
      // Normalize these before URL resolution.
      final normalized = url
          .trim()
          .replaceFirst(RegExp("^\\\\?[\"']+"), '')
          .replaceFirst(RegExp("\\\\?[\"']+\$"), '');
      // Fragment-only hrefs reference anchors within the same document.
      if (normalized.startsWith('#')) return normalized;
      try {
        final base = Uri.parse(baseUrl);
        if (!base.hasScheme) return normalized.isNotEmpty ? normalized : url;
        var resolved = base.resolve(normalized);
        // JS `new URL()` canonicalizes an authority-only URL to a trailing
        // slash; Dart's Uri does not. Match the browser/original behavior.
        if (resolved.hasAuthority &&
            resolved.path.isEmpty &&
            (resolved.scheme == 'http' || resolved.scheme == 'https')) {
          resolved = resolved.replace(path: '/');
        }
        return resolved.toString();
      } catch (_) {
        return normalized.isNotEmpty ? normalized : url;
      }
    }

    for (final el in element.querySelectorAll('[href]')) {
      final href = el.getAttribute('href');
      if (href != null && href.isNotEmpty) {
        el.setAttribute('href', resolve(href));
      }
    }

    for (final el in element.querySelectorAll('[src]')) {
      final src = el.getAttribute('src');
      if (src != null && src.isNotEmpty) {
        el.setAttribute('src', resolve(src));
      }
    }

    for (final el in element.querySelectorAll('[srcset]')) {
      final srcset = el.getAttribute('srcset');
      if (srcset == null || srcset.isEmpty) continue;
      // Parse srcset using width/density descriptors as delimiters, not commas.
      final entryPattern = RegExp(r'(.+?)\s+(\d+(?:\.\d+)?[wx])');
      final entries = <String>[];
      var lastIdx = 0;

      for (final match in entryPattern.allMatches(srcset)) {
        var url = match[1]!.trim();
        if (lastIdx > 0) {
          url = url.replaceFirst(RegExp(r'^,\s*'), '');
        }
        lastIdx = match.end;
        entries.add('${resolve(url)} ${match[2]}');
      }

      if (entries.isNotEmpty) {
        el.setAttribute('srcset', entries.join(', '));
      } else {
        // Fallback: simple comma split for srcsets without descriptors.
        final resolved = srcset.split(',').map((entry) {
          final parts = entry.trim().split(RegExp(r'\s+'));
          if (parts.isNotEmpty && parts[0].isNotEmpty) {
            parts[0] = resolve(parts[0]);
          }
          return parts.join(' ');
        }).join(', ');
        el.setAttribute('srcset', resolved);
      }
    }

    for (final el in element.querySelectorAll('[poster]')) {
      final poster = el.getAttribute('poster');
      if (poster != null && poster.isNotEmpty) {
        el.setAttribute('poster', resolve(poster));
      }
    }
  }

  /// Hoist server-parsed declarative shadow roots into the light DOM.
  void flattenDeclarativeShadowRoots(Document clone) {
    final body = clone.body;
    if (body == null) return;

    // Hoisting can expose nested templates; bound the traversal depth.
    for (var depth = 0; depth < 10; depth++) {
      final templates =
          selectAll(body, 'template[shadowrootmode], template[shadowroot]')
              .where((template) {
        // Prefer the standard attribute when both forms are present.
        final mode = (template.getAttribute('shadowrootmode') ??
                template.getAttribute('shadowroot') ??
                '')
            .toLowerCase();
        return mode == 'open' || mode == 'closed';
      }).toList();
      if (templates.isEmpty) return;

      for (final template in templates) {
        final host = template.parentNode;
        if (host == null) continue;
        // package:html has no `.content`; template children live in `nodes`.
        final source = template;
        while (true) {
          final child = source.firstChild;
          if (child == null) break;
          host.insertBefore(child, template);
        }
        template.remove();
      }
    }
  }

  /**
   * Flatten shadow DOM content into a cloned document. package:html has no
   * shadow DOM, so only declarative roots and the `data-defuddle-shadow`
   * surrogate stamped by an external main-world script are hoisted.
   */
  void flattenShadowRoots(Document original, Document clone) {
    if (original.body == null || clone.body == null) return;

    // Capture references before hoisting shifts positional indices.
    final origElements = selectAll(original.body!, '*');
    final cloneElements = selectAll(clone.body!, '*');

    // Server DOMs leave declarative roots as inert templates; browsers do not.
    flattenDeclarativeShadowRoots(clone);

    // Read data-defuddle-shadow attributes stamped by an external script.
    final shadowData = <(Element, String)>[];
    for (var i = 0; i < origElements.length; i++) {
      final origEl = origElements[i];
      final shadowHtml = origEl.getAttribute('data-defuddle-shadow');
      if (shadowHtml == null || shadowHtml.isEmpty) continue;
      if (i >= cloneElements.length) continue;

      final cloneEl = cloneElements[i];
      shadowData.add((cloneEl, shadowHtml));
      // Keep the live page's copy so retries and later parses can read it.
      cloneEl.removeAttribute('data-defuddle-shadow');
    }
    for (final (cloneEl, html) in shadowData) {
      replaceShadowHost(cloneEl, html, clone);
    }
  }

  /**
   * Resolve React streaming SSR suspense boundaries. React places content in
   * hidden divs (id="S:0") and template placeholders (id="B:0") with $RC scripts
   * to swap them. Since we don't execute scripts, we perform the swap manually.
   */
  void resolveStreamedContent(Document doc) {
    final scripts = selectAll(doc, 'script');
    final swaps = <(String, String)>[];
    final rcPattern = RegExp(r'\$RC\("(B:\d+)","(S:\d+)"\)');

    for (final script in scripts) {
      final text = script.textContent() ?? '';
      if (!text.contains(r'$RC(')) continue;
      for (final match in rcPattern.allMatches(text)) {
        swaps.add((match[1]!, match[2]!));
      }
    }

    if (swaps.isEmpty) return;

    var swapCount = 0;
    for (final (templateId, contentId) in swaps) {
      final template = _byId(doc, templateId);
      final content = _byId(doc, contentId);
      if (template == null || content == null) continue;

      final parent = template.parentNode;
      if (parent == null) continue;

      // Remove the fallback/skeleton content after the template until the
      // <!--/$--> comment marker.
      var next = template.nextSibling;
      var foundMarker = false;
      while (next != null) {
        final following = next.nextSibling;
        if (next is Comment && next.data == r'/$') {
          next.remove();
          foundMarker = true;
          break;
        }
        next.remove();
        next = following;
      }

      // Skip swap if marker wasn't found — malformed streaming output.
      if (!foundMarker) continue;

      // Insert content children before the template position.
      while (true) {
        final child = content.firstChild;
        if (child == null) break;
        parent.insertBefore(child, template);
      }

      // Clean up the template and hidden div.
      template.remove();
      content.remove();
      swapCount++;
    }

    if (swapCount > 0) {
      _log('Resolved streamed content: $swapCount suspense boundaries');
    }
  }

  /// Element lookup by id, tolerant of ids with CSS-special characters.
  Element? _byId(Document doc, String id) => selectOne(doc, '[id="$id"]');

  /**
   * Replace a shadow DOM host element with a div containing its shadow content.
   * Custom elements (tag names with hyphens) would re-initialize when inserted
   * into a live DOM, recreating their shadow roots and hiding the content.
   */
  void replaceShadowHost(Element el, String shadowHtml, Document doc) {
    final fragment = parseHTML(doc, shadowHtml);
    if (el.tagName.contains('-')) {
      // Custom element — replace with a div to prevent re-initialization.
      final div = doc.createElement('div');
      div.appendChild(fragment);
      final parent = el.parentNode;
      if (parent != null) {
        parent.nodes[parent.nodes.indexOf(el)] = div;
      }
    } else {
      el.text = '';
      el.appendChild(fragment);
    }
  }

  /// Resolve relative URLs in an HTML string.
  String resolveContentUrls(String html) {
    final baseUrl = _options.url ?? _docUrl;
    if (baseUrl.isEmpty) return html;

    final container = _doc.createElement('div');
    container.appendChild(parseHTML(_doc, html));
    resolveRelativeUrls(container);
    return serializeHTML(container);
  }

  Object? _extractSchemaOrgData(Document doc) {
    final schemaScripts = selectAll(doc, 'script[type="application/ld+json"]');
    final rawSchemaItems = <Object?>[];

    for (final script in schemaScripts) {
      var jsonContent = script.textContent() ?? '';

      try {
        jsonContent = jsonContent
            .replaceAll(
                RegExp(r'/\*[\s\S]*?\*/|^\s*//.*$', multiLine: true), '')
            .replaceFirstMapped(
                RegExp(r'^\s*<!\[CDATA\[([\s\S]*?)\]\]>\s*$'), (m) => m[1]!)
            .replaceAll(RegExp(r'^\s*(?:\*/|/\*)\s*'), '')
            .replaceAll(RegExp(r'\s*(?:\*/|/\*)\s*$'), '')
            .trim();

        final Object? jsonData = jsonDecode(jsonContent);

        if (jsonData is Map<String, Object?>) {
          final graph = jsonData['@graph'];
          if (graph is List) {
            rawSchemaItems.addAll(graph);
          } else {
            rawSchemaItems.add(jsonData);
          }
        } else {
          rawSchemaItems.add(jsonData);
        }
      } catch (error) {
        // ignore: avoid_print
        print('Defuddle: Error parsing schema.org data: $error');
        if (_debug) {
          // ignore: avoid_print
          print('Defuddle: Problematic JSON content: $jsonContent');
        }
      }
    }

    Object? decodeStringsInObject(Object? item) {
      if (item is String) {
        return _decodeHTMLEntities(item);
      } else if (item is List) {
        return item.map(decodeStringsInObject).toList();
      } else if (item is Map<String, Object?>) {
        final newItem = <String, Object?>{};
        item.forEach((key, value) {
          newItem[key] = decodeStringsInObject(value);
        });
        return newItem;
      }
      return item;
    }

    return rawSchemaItems.map(decodeStringsInObject).toList();
  }

  List<MetaTagItem> _collectMetaTags() {
    final pageMetaTags = <MetaTagItem>[];
    for (final meta in selectAll(_doc, 'meta')) {
      final name = meta.getAttribute('name');
      final property = meta.getAttribute('property');
      final content = meta.getAttribute('content');
      if (content != null && content.isNotEmpty) {
        pageMetaTags.add(MetaTagItem(
          name: name,
          property: property,
          content: _decodeHTMLEntities(content),
        ));
      }
    }
    return pageMetaTags;
  }

  String _decodeHTMLEntities(String text) => decodeHTMLEntities(_doc, text);

  /// Build a [DefuddleResponse] from an extractor result with metadata.
  DefuddleResponse buildExtractorResponse(
    ExtractorResult extracted,
    DefuddleMetadata metadata,
    int startTime,
    BaseExtractor extractor,
    List<MetaTagItem> pageMetaTags,
  ) {
    final contentHtml = _sanitizeExtractorHtml(extracted.contentHtml);
    final variables = getExtractorVariables(extracted.variables);
    final v = extracted.variables;
    return DefuddleResponse(
      content: contentHtml,
      title: _orElse(v?['title'], metadata.title),
      description: _orElse(v?['description'], metadata.description),
      domain: metadata.domain,
      favicon: metadata.favicon,
      image: metadata.image,
      language: _orElse(v?['language'], metadata.language),
      published: _orElse(v?['published'], metadata.published),
      author: _orElse(v?['author'], metadata.author),
      site: _orElse(v?['site'], metadata.site),
      schemaOrgData: metadata.schemaOrgData,
      wordCount: countHtmlWords(contentHtml),
      parseTime: DateTime.now().millisecondsSinceEpoch - startTime,
      extractorType: extractor.runtimeType
          .toString()
          .replaceAll('Extractor', '')
          .toLowerCase(),
      metaTags: pageMetaTags,
      variables: variables,
    );
  }

  /**
   * Sanitize and finalize HTML produced by site extractors.
   *
   * Extractors build their output from template strings, so unlike the main
   * pipeline their output never passes through the DOM-based attribute
   * sanitizer. Parsing into a DOM and running the same `_stripUnsafeElements`
   * pass neutralizes any injection regardless of which extractor produced it.
   * Relative-URL resolution runs on the same parsed DOM, and
   * `standardizeExtractorOutput` applies the cleanup the main pipeline gets
   * from `standardizeContent`.
   */
  String _sanitizeExtractorHtml(String html) {
    if (html.isEmpty) return html;
    final container = _doc.createElement('div');
    container.appendChild(parseHTML(_doc, html));
    if (_options.removeImages) {
      removeImages(container);
    }
    _stripUnsafeElements(container);
    resolveRelativeUrls(container);
    standardizeExtractorOutput(container, _debug);
    return serializeHTML(container);
  }

  /**
   * Filter extractor variables to only include custom ones (exclude standard
   * fields already mapped to top-level properties).
   */
  Map<String, String>? getExtractorVariables(Map<String, String>? variables) {
    if (variables == null) return null;
    final custom = <String, String>{};
    var hasCustom = false;
    variables.forEach((key, value) {
      if (!STANDARD_VARIABLE_KEYS.contains(key)) {
        custom[key] = value;
        hasCustom = true;
      }
    });
    return hasCustom ? custom : null;
  }
}
