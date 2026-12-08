// ignore_for_file: constant_identifier_names
/// New York Times extractor. Port of `src/extractors/nytimes.ts`.
library;

import 'dart:convert';

import 'package:html/dom.dart';

import '../types.dart';
import 'base.dart';

const String INJECTED_ATTR = 'data-defuddle-nyt';

class NytimesExtractor extends BaseExtractor {
  NytimesExtractor(
    Document document,
    String url, {
    Object? schemaOrgData,
    ExtractorOptions? options,
  }) : super(document, url, schemaOrgData: schemaOrgData, options: options) {
    _preloadedData = _extractPreloadData();

    final data = _preloadedData;
    if (data != null) {
      final body = _asMap(data['sprinkledBody']) ?? _asMap(data['body']);
      final content = body?['content'];
      if (content is List && content.isNotEmpty) {
        _renderedHtml = _renderBlocks(content);
        _contentSelector = '[$INJECTED_ATTR]';
      }
    }
  }

  Map<String, Object?>? _preloadedData;
  String? _contentSelector;
  String _renderedHtml = '';

  @override
  bool canExtract() => _contentSelector != null;

  @override
  void prepareDocument(Document doc) {
    appendWrapper(doc, INJECTED_ATTR, _renderedHtml);
  }

  @override
  ExtractorResult extract() {
    final article = _preloadedData!;

    final title = _asMap(article['headline'])?['default'] as String? ?? '';
    final bylines = article['bylines'];
    var authors = '';
    if (bylines is List && bylines.isNotEmpty) {
      final creators = _asMap(bylines.first)?['creators'];
      if (creators is List) {
        authors = creators
            .map((c) => _asMap(c)?['displayName'])
            .whereType<String>()
            .join(', ');
      }
    }
    final published = article['firstPublished'] as String? ?? '';
    final description = article['summary'] as String? ?? '';

    return ExtractorResult(
      content: '',
      contentHtml: '',
      contentSelector: _contentSelector,
      variables: {
        'title': title,
        'author': authors,
        'published': published,
        'description': description,
      },
    );
  }

  Map<String, Object?>? _extractPreloadData() {
    final scripts = document.querySelectorAll('script:not([src])').toList();
    for (final script in scripts) {
      final text = script.text;
      if (!text.contains('window.__preloadedData')) continue;

      final match = RegExp(
        r'window\.__preloadedData\s*=\s*({[\s\S]+})\s*;?\s*$',
      ).firstMatch(text);
      if (match == null) continue;

      try {
        // NYT JSON contains JS `undefined` values — replace with null.
        final raw =
            match[1]!.replaceAll(RegExp(r'(?<=:)undefined(?=[,}\]])'), 'null');
        final data = jsonDecode(raw);
        final initialData = _asMap(data)?['initialData'];
        final dataNode = _asMap(initialData)?['data'];
        return _asMap(dataNode)?['article'] as Map<String, Object?>?;
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  String _renderBlocks(List<Object?> blocks) {
    final parts = <String>[];

    for (final rawBlock in blocks) {
      final block = _asMap(rawBlock);
      if (block == null) continue;

      switch (block['__typename']) {
        case 'ParagraphBlock':
          parts.add('<p>${_renderInlines(_listOf(block['content']))}</p>');
          break;

        case 'Heading2Block':
          parts.add('<h2>${_renderInlines(_listOf(block['content']))}</h2>');
          break;

        case 'Heading3Block':
          parts.add('<h3>${_renderInlines(_listOf(block['content']))}</h3>');
          break;

        case 'Heading4Block':
          parts.add('<h4>${_renderInlines(_listOf(block['content']))}</h4>');
          break;

        case 'ImageBlock':
          final media = _asMap(block['media']);
          if (media == null) break;

          final src = _getBestImageUrl(media);
          if (src == null || src.isEmpty) break;

          final alt = _escapeAttr((media['altText'] as String?) ??
              (_asMap(media['caption'])?['text'] as String?) ??
              '');
          final caption = _asMap(media['caption'])?['text'] as String? ?? '';
          final credit = media['credit'] as String? ?? '';
          final figcaptionParts = [
            if (caption.isNotEmpty) caption,
            if (credit.isNotEmpty) credit,
          ];

          if (figcaptionParts.isNotEmpty) {
            parts.add('<figure>'
                '<img src="${_escapeAttr(src)}" alt="$alt">'
                '<figcaption>${_escapeHtml(figcaptionParts.join(' '))}</figcaption>'
                '</figure>');
          } else {
            parts.add('<img src="${_escapeAttr(src)}" alt="$alt">');
          }
          break;

        case 'HeaderBasicBlock':
        case 'Dropzone':
          // Skip structural blocks.
          break;

        default:
          // Handle unknown blocks that have inline content.
          final content = _listOf(block['content']);
          if (content.isNotEmpty) {
            parts.add('<p>${_renderInlines(content)}</p>');
          }
          break;
      }
    }

    return parts.join('\n');
  }

  String _renderInlines(List<Object?> inlines) {
    if (inlines.isEmpty) return '';

    return inlines.map((rawInline) {
      final inline = _asMap(rawInline);
      if (inline == null) return '';
      var text = _escapeHtml(inline['text'] as String? ?? '');
      final formats = inline['formats'];
      if (formats is! List || formats.isEmpty) return text;

      for (final rawFmt in formats) {
        final fmt = _asMap(rawFmt);
        if (fmt == null) continue;
        switch (fmt['__typename']) {
          case 'BoldFormat':
            text = '<strong>$text</strong>';
            break;
          case 'ItalicFormat':
            text = '<em>$text</em>';
            break;
          case 'LinkFormat':
            final linkUrl = fmt['url'] as String?;
            if (linkUrl != null) {
              text = '<a href="${_escapeAttr(linkUrl)}">$text</a>';
            }
            break;
        }
      }

      return text;
    }).join('');
  }

  String? _getBestImageUrl(Map<String, Object?> media) {
    final crops = media['crops'];
    if (crops is! List || crops.isEmpty) return null;

    // Prefer superJumbo > jumbo > articleLarge.
    const preferred = ['superJumbo', 'jumbo', 'articleLarge'];

    for (final name in preferred) {
      for (final rawCrop in crops) {
        final renditions = _asMap(rawCrop)?['renditions'];
        if (renditions is! List) continue;
        for (final rawRendition in renditions) {
          final rendition = _asMap(rawRendition);
          if (rendition?['name'] == name) {
            final url = rendition?['url'] as String?;
            if (url != null && url.isNotEmpty) return url;
          }
        }
      }
    }

    // Fall back to any rendition with a URL.
    for (final rawCrop in crops) {
      final renditions = _asMap(rawCrop)?['renditions'];
      if (renditions is List && renditions.isNotEmpty) {
        final url = _asMap(renditions.first)?['url'] as String?;
        if (url != null && url.isNotEmpty) return url;
      }
    }

    return null;
  }

  String _escapeHtml(String text) => text
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');

  String _escapeAttr(String text) => text
      .replaceAll('&', '&amp;')
      .replaceAll('"', '&quot;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');
}

Map<String, Object?>? _asMap(Object? value) =>
    value is Map ? value.cast<String, Object?>() : null;

List<Object?> _listOf(Object? value) => value is List ? value : const [];
