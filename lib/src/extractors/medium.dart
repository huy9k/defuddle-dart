/// Medium extractor. Port of `src/extractors/medium.ts`.
library;

import 'package:html/dom.dart';

import '../types.dart';
import '../utils/dom.dart';
import 'base.dart';

/// Replace [el] with all of its child nodes.
void _unwrap(Element el) {
  final parent = el.parentNode;
  if (parent == null) return;
  final index = parent.nodes.indexOf(el);
  final children = el.nodes.toList();
  el.remove();
  for (var i = 0; i < children.length; i++) {
    final child = children[i];
    child.remove();
    parent.nodes.insert(index + i, child);
  }
}

class MediumExtractor extends BaseExtractor {
  MediumExtractor(
    Document document,
    String url, {
    Object? schemaOrgData,
    ExtractorOptions? options,
  })  : _article = document.querySelector('article.meteredContent') ??
            document.querySelector('article'),
        super(document, url, schemaOrgData: schemaOrgData, options: options);

  final Element? _article;

  @override
  bool canExtract() {
    if (_article == null) return false;

    // Verify this is a Medium page.
    if (_article.classList.contains('meteredContent')) return true;
    final siteName = document
            .querySelector('meta[property="og:site_name"]')
            ?.getAttribute('content') ??
        '';
    final appName = document
            .querySelector('meta[property="al:android:app_name"]')
            ?.getAttribute('content') ??
        '';
    return siteName == 'Medium' || appName == 'Medium';
  }

  @override
  ExtractorResult extract() {
    final title = _getTitle();
    final subtitle = _getSubtitle();
    final author = _getAuthor();
    final publication = _getPublication();
    final description = subtitle.isNotEmpty ? subtitle : _getDescription();

    return ExtractorResult(
      content: '',
      contentHtml: '',
      // Tell defuddle to run the standard pipeline on the article element.
      contentSelector: 'article',
      extractedContent: {
        'publication': publication,
      },
      variables: {
        'title': title,
        'author': author,
        'site': publication.isNotEmpty ? publication : 'Medium',
        'description': description,
      },
    );
  }

  @override
  void prepareDocument(Document doc) {
    final article = doc.querySelector('article.meteredContent') ??
        doc.querySelector('article');
    if (article != null) _cleanArticle(article);
  }

  /// Remove Medium UI elements before the standard pipeline reads the article.
  void _cleanArticle(Element article) {
    // Unwrap role="button" containers around images — the pipeline removes
    // [role="button"] elements which would kill the images.
    for (final btn
        in article.querySelectorAll('figure [role="button"]').toList()) {
      _unwrap(btn);
    }

    // Also remove role="button" on tooltip containers around author info.
    for (final el in article.querySelectorAll('[role="tooltip"]')) {
      el.removeAttribute('role');
    }

    // Remove subscription promo banners (links to medium.com/plans).
    for (final link
        in article.querySelectorAll('a[href*="medium.com/plans"]').toList()) {
      // Remove the closest block-level ancestor that wraps only the promo.
      final wrapper = closestElementOf(link, 'div');
      if (wrapper != null && !identical(wrapper, article)) {
        wrapper.remove();
      } else {
        link.remove();
      }
    }

    // Remove related article previews.
    for (final el in article.querySelectorAll('[data-testid="post-preview"]')) {
      el.remove();
    }

    // Remove engagement buttons.
    for (final el in article.querySelectorAll(
        '[data-testid*="Clap"], [data-testid*="Bookmark"], [data-testid*="Share"], [data-testid*="Response"]')) {
      el.remove();
    }

    // Remove author photo, name, and read time.
    for (final el in article.querySelectorAll(
        '[data-testid="authorPhoto"], [data-testid="authorName"], [data-testid="storyReadTime"]')) {
      el.remove();
    }

    // Remove UI text, dates, read-time, and standalone noise.
    const uiText = <String>{
      'Member-only story',
      'Listen',
      'Share',
      'Top highlight',
      '·',
      'Press enter or click to view image in full size',
    };
    for (final el in article.querySelectorAll('p, span, div')) {
      final text = el.text.trim();
      if (text.isEmpty) continue;
      if (uiText.contains(text)) {
        el.remove();
        continue;
      }
      if (RegExp(r'^\w{3}\s+\d{1,2},\s+\d{4}').hasMatch(text) &&
          text.length < 30) {
        el.remove();
        continue;
      }
      if (RegExp(r'^·\s*\d+\s*\w+\s*ago$').hasMatch(text)) {
        el.remove();
        continue;
      }
      if (RegExp(r'^·?\s*\d+\s*min\s*read$').hasMatch(text)) el.remove();
    }
  }

  String _getTitle() {
    final storyTitle = document.querySelector('[data-testid="storyTitle"]');
    if (storyTitle != null) return storyTitle.text.trim();
    return _article?.querySelector('h1')?.text.trim() ?? '';
  }

  String _getSubtitle() =>
      document.querySelector('.pw-subtitle-paragraph')?.text.trim() ?? '';

  String _getAuthor() =>
      document.querySelector('[data-testid="authorName"]')?.text.trim() ?? '';

  String _getPublication() {
    final meta = document.querySelector('meta[property="og:site_name"]');
    final siteName = meta?.getAttribute('content') ?? '';
    if (siteName.isNotEmpty && siteName != 'Medium') return siteName;

    final schemas =
        schemaOrgData is List ? schemaOrgData as List : [schemaOrgData];
    for (final rawSchema in schemas) {
      if (rawSchema is! Map) continue;
      final publisher = rawSchema['publisher'];
      if (publisher is Map) {
        final name = publisher['name'];
        if (name is String && name.isNotEmpty) return name;
      }
    }

    return '';
  }

  String _getDescription() {
    if (_article == null) return '';
    // Clean a copy so the description skips UI text without changing the page.
    final article = _article.cloneNode(true);
    _cleanArticle(article);
    final paragraphs = article.querySelectorAll('p');
    for (final p in paragraphs) {
      final text = p.text.trim();
      // Skip empty, short punctuation-only, or numeric paragraphs.
      if (text.length < 3 || RegExp(r'^[\d\W]+$').hasMatch(text)) continue;
      final limited = text.length > 140 ? text.substring(0, 140) : text;
      return limited.replaceAll(RegExp(r'\s+'), ' ');
    }
    return '';
  }
}
