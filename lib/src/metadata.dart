// ignore_for_file: constant_identifier_names
/// Metadata extraction. Faithful port of `src/metadata.ts`.
library;

import 'package:html/dom.dart';

import 'types.dart';
import 'utils.dart';
import 'utils/dom.dart';

/// Extracts page metadata (title, author, site, description, …) from a
/// document plus any schema.org data and meta tags already collected.
class MetadataExtractor {
  static DefuddleMetadata extract(
      Document doc, Object? schemaOrgData, List<MetaTagItem> metaTags,
      [String? pageUrl]) {
    var domain = '';
    var url = '';

    try {
      // Use the same page URL as extraction. Server-side DOMs may only expose
      // document.URL; about:blank should still allow metadata URL fallbacks.
      url = [pageUrl].whereType<String>().firstWhere(
          (value) => value.isNotEmpty && value != 'about:blank',
          orElse: () => '');

      // If no URL from location, try other sources
      if (url.isEmpty) {
        url = _firstNonEmpty([
          getMetaContent(metaTags, 'property', 'og:url'),
          getMetaContent(metaTags, 'property', 'twitter:url'),
          getSchemaProperty(schemaOrgData, 'url'),
          getSchemaProperty(schemaOrgData, 'mainEntityOfPage.url'),
          getSchemaProperty(schemaOrgData, 'mainEntity.url'),
          getSchemaProperty(schemaOrgData, 'WebSite.url'),
          doc.querySelector('link[rel="canonical"]')?.getAttribute('href') ??
              '',
        ]);
      }

      if (url.isNotEmpty) {
        try {
          domain = Uri.parse(url).host.replaceFirst(RegExp(r'^www\.'), '');
        } catch (e) {
          // ignore: avoid_print
          print('Failed to parse URL: $e');
        }
      }
    } catch (e) {
      // If URL parsing fails, try to get from base tag
      final baseTag = doc.querySelector('base[href]');
      if (baseTag != null) {
        try {
          url = baseTag.getAttribute('href') ?? '';
          domain = Uri.parse(url).host.replaceFirst(RegExp(r'^www\.'), '');
        } catch (e2) {
          // ignore: avoid_print
          print('Failed to parse base URL: $e2');
        }
      }
    }

    final siteName = getSiteName(schemaOrgData, metaTags);
    final cleaned = cleanTitle(
        getBestTitle(doc, schemaOrgData, metaTags, domain, siteName), siteName);
    final title = cleaned.title;
    final detectedSiteName = cleaned.detectedSiteName;
    final author = getAuthor(doc, schemaOrgData, metaTags);
    // Only use author as site fallback for short single-entity names (personal blogs);
    // multi-author strings with commas are not suitable as site identifiers.
    final authorAsSite =
        author.isNotEmpty && !author.contains(',') ? author : '';
    var site = siteName;
    if (site.isEmpty) site = detectedSiteName;
    if (site.isEmpty) site = authorAsSite;
    if (site.isEmpty) site = domain;

    return DefuddleMetadata(
      title: title,
      description: getDescription(schemaOrgData, metaTags),
      domain: domain,
      favicon: getFavicon(doc, url, metaTags),
      image: getImage(schemaOrgData, metaTags),
      language: getLanguage(doc, schemaOrgData, metaTags),
      published: getPublished(doc, schemaOrgData, metaTags, url),
      author: author,
      site: site,
      schemaOrgData: schemaOrgData,
      wordCount: 0,
      parseTime: 0,
    );
  }

  // Returns the first non-empty string in [values], or ''.
  static String _firstNonEmpty(List<String> values) {
    for (final v in values) {
      if (v.isNotEmpty) return v;
    }
    return '';
  }

  // Returns true if the string is not a usable metadata value — either an
  // unresolved template literal (e.g. "#author.fullName}", "#author.fullName",
  // "{{title}}") or a placeholder containing no letters/digits (e.g. ". .",
  // "-", "_") emitted by some CMSes when a field is empty. A leading hashtag
  // alone is real text ("#TidyTuesday week 12").
  static bool isPlaceholderValue(String s) {
    if (RegExp(r'[{}]').hasMatch(s) ||
        RegExp(r'^#[a-zA-Z_$][\w$]*(\.[\w$]+)+$').hasMatch(s)) {
      return true;
    }
    if (!RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(s)) return true;
    return false;
  }

  // Returns the first candidate that is truthy and not a placeholder.
  // Takes thunks so expensive sources (schema tree walks, querySelectorAll)
  // are only evaluated until the first usable value is found.
  static String _firstValid(List<String Function()> thunks) {
    for (final thunk in thunks) {
      final v = thunk();
      if (v.isNotEmpty && !isPlaceholderValue(v)) return v;
    }
    return '';
  }

  static String getAuthor(
      Document doc, Object? schemaOrgData, List<MetaTagItem> metaTags) {
    // Meta tags - typically expect a single string, possibly comma-separated
    final authorsString = _firstValid([
      () => getMetaContent(metaTags, 'name', 'sailthru.author'),
      () => getMetaContent(metaTags, 'property', 'article:author'),
      () => getMetaContent(metaTags, 'property', 'author'),
      () => getMetaContent(metaTags, 'name', 'author'),
      () => getMetaContent(metaTags, 'name', 'byl'),
      () => getMetaContent(metaTags, 'name', 'authorList'),
    ]);
    if (authorsString.isNotEmpty) {
      final cleaned = cleanAuthorString(authorsString);
      if (cleaned.isNotEmpty) return cleaned;
    }

    // Conventions for research paper meta tags
    var authorsStrings = getMetaContents(metaTags, 'name', 'citation_author')
        .where((s) => !isPlaceholderValue(s))
        .toList();
    if (authorsStrings.isEmpty) {
      authorsStrings = getMetaContents(metaTags, 'property', 'dc.creator')
          .where((s) => !isPlaceholderValue(s))
          .toList();
    }
    if (authorsStrings.isNotEmpty) {
      return authorsStrings.map((s) {
        if (!s.contains(',')) return s.trim();
        final parts = RegExp(r'(.*),\s(.*)').firstMatch(s);
        if (parts != null && parts.groupCount == 2) {
          return '${parts.group(2)} ${parts.group(1)}';
        }
        return s.trim();
      }).join(', ');
    }

    // 2. Schema.org data - deduplicate if it's a list
    var schemaAuthors = getSchemaProperty(schemaOrgData, 'author.name');
    if (schemaAuthors.isEmpty) {
      schemaAuthors = getSchemaProperty(schemaOrgData, 'author.[].name');
    }

    if (schemaAuthors.isNotEmpty) {
      final parts = schemaAuthors
          .split(',')
          .map((part) => part.trim().replaceFirst(RegExp(r',$'), '').trim())
          .where((part) => part.isNotEmpty && !isPlaceholderValue(part))
          .toList();
      if (parts.isNotEmpty) {
        var uniqueSchemaAuthors = parts.toSet().toList();
        if (uniqueSchemaAuthors.length > 10) {
          uniqueSchemaAuthors = uniqueSchemaAuthors.sublist(0, 10);
        }
        return uniqueSchemaAuthors.join(', ');
      }
    }

    // 3. DOM elements

    // Short-circuit on rel="author": running before `.author` stops a container
    // that wraps a bio from contributing bio text to the collection below.
    final relAuthorEls =
        doc.querySelectorAll('a[rel~="author"], address[rel~="author"]');
    if (relAuthorEls.isNotEmpty && relAuthorEls.length <= 3) {
      final relNames = <String>[];
      for (final el in relAuthorEls) {
        final text = getVisibleText(el);
        final lower = text.toLowerCase();
        if (text.isNotEmpty &&
            text.length < 100 &&
            lower != 'author' &&
            lower != 'authors' &&
            !isPlaceholderValue(text)) {
          relNames.add(text);
        }
      }
      final uniqueRelNames = relNames.toSet().toList();
      if (uniqueRelNames.isNotEmpty) return uniqueRelNames.join(', ');
    }

    final collectedAuthorsFromDOM = <String>[];
    void addDomAuthor(String? value) {
      if (value == null || value.isEmpty) return;
      for (final namePart in value.split(',')) {
        final cleanedName = namePart
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim()
            .replaceFirst(RegExp(r',$'), '')
            .trim();
        final lowerCleanedName = cleanedName.toLowerCase();
        if (cleanedName.isNotEmpty &&
            lowerCleanedName != 'author' &&
            lowerCleanedName != 'authors' &&
            !isPlaceholderValue(cleanedName)) {
          collectedAuthorsFromDOM.add(cleanedName);
        }
      }
    }

    // maxMatches: skip ambiguous selectors with too many matches
    // (e.g. testimonials, comments, contributor lists)
    final domAuthorSelectors = <({String selector, int? maxMatches})>[
      (selector: '[itemprop="author"]', maxMatches: null),
      (selector: '.author', maxMatches: 3),
      (selector: '[href*="/author/"]', maxMatches: 3),
      (selector: '.authors a', maxMatches: 3),
    ];

    for (final entry in domAuthorSelectors) {
      final matches = doc.querySelectorAll(entry.selector);
      final maxMatches = entry.maxMatches;
      if (maxMatches != null && matches.length > maxMatches) continue;
      for (final el in matches) {
        addDomAuthor(getAuthorName(el));
      }
    }

    if (collectedAuthorsFromDOM.isNotEmpty) {
      var uniqueAuthors = collectedAuthorsFromDOM
          .map((name) => name.trim())
          .where((n) => n.isNotEmpty)
          .toSet()
          .toList();
      // Remove entries that are superstrings of a shorter entry already present
      if (uniqueAuthors.length > 1) {
        uniqueAuthors = uniqueAuthors
            .where((a) => !uniqueAuthors.any((b) => b != a && a.contains(b)))
            .toList();
      }
      if (uniqueAuthors.isNotEmpty) {
        if (uniqueAuthors.length > 10) {
          uniqueAuthors = uniqueAuthors.sublist(0, 10);
        }
        return uniqueAuthors.join(', ');
      }
    }

    // 4. Author near article heading (byline patterns and date-adjacent names)
    final h1 = doc.querySelector('h1');
    if (h1 != null) {
      // Check siblings of h1 for date-adjacent author names
      var sibling = h1.nextElementSibling;
      for (var i = 0; i < 3 && sibling != null; i++) {
        final siblingText = sibling.text.trim();
        // Check both combined text and individual children — some DOMs (e.g. linkedom)
        // omit whitespace between elements, which breaks word-boundary matching
        final childEls = sibling.querySelectorAll('p, time').toList();
        final hasDateChild =
            childEls.any((el) => parseDateText(el.text.trim()).isNotEmpty);
        final hasSiblingDate =
            parseDateText(siblingText).isNotEmpty || hasDateChild;
        if (hasSiblingDate) {
          final links = sibling.querySelectorAll('a');
          // Only treat the link as an author if there is exactly one —
          // multiple links indicate category/tag lists, not a byline.
          if (links.length == 1) {
            final linkText = links[0].text.trim().replaceAll('\u00a0', ' ');
            if (linkText.isNotEmpty &&
                linkText.length < 100 &&
                parseDateText(linkText).isEmpty) {
              return linkText;
            }
          }
          // Check for plain-text author in a non-date <p> child.
          // Guard: the date must be in a <p>/<time> child (not just anywhere in the
          // combined text), and the sibling must be a short metadata-only block
          // (< 300 chars) to avoid treating article sections as author bylines.
          if (hasDateChild && siblingText.length < 300) {
            for (final p in childEls) {
              if (p.tagName != 'P') continue;
              final pText = p.text.trim().replaceAll('\u00a0', ' ');
              if (pText.isNotEmpty &&
                  pText.length < 150 &&
                  parseDateText(pText).isEmpty) {
                return pText;
              }
            }
          }
        }
        sibling = sibling.nextElementSibling;
      }

      // Search for "By ..." bylines near h1: check siblings of h1
      // and siblings of its ancestor containers (up to 3 levels)
      Element? bylineScope = h1;
      for (var depth = 0; depth < 3 && bylineScope != null; depth++) {
        var bylineCandidate = bylineScope.previousElementSibling;
        // Check a few siblings before
        for (var i = 0; i < 3 && bylineCandidate != null; i++) {
          final bylineResult = extractByline(bylineCandidate);
          if (bylineResult != null) return bylineResult;
          bylineCandidate = bylineCandidate.previousElementSibling;
        }
        // Check a few siblings after
        bylineCandidate = bylineScope.nextElementSibling;
        for (var i = 0; i < 3 && bylineCandidate != null; i++) {
          final bylineResult = extractByline(bylineCandidate);
          if (bylineResult != null) return bylineResult;
          bylineCandidate = bylineCandidate.nextElementSibling;
        }
        bylineScope = bylineScope.parentElement;
      }
    }

    return '';
  }

  static String? extractByline(Element el) {
    // Check the element itself and its direct children for "By ..." text
    final candidates = <Element>[
      el,
      ...el.querySelectorAll('p, span, address')
    ];
    for (final candidate in candidates) {
      final text = candidate.text.trim().replaceAll('\u00a0', ' ');
      if (text.isNotEmpty && text.length < 50) {
        final bylineMatch =
            RegExp(r'^By\s+([A-Z].+)$', caseSensitive: false).firstMatch(text);
        if (bylineMatch != null) {
          return bylineMatch.group(1)!.trim();
        }
      }
    }
    return null;
  }

  static String cleanAuthorString(String s) {
    // Strip "By " prefix
    s = s.replaceFirst(RegExp(r'^by\s+', caseSensitive: false), '');
    // Remove URLs (including surrounding parentheses if the URL is wrapped in them)
    s = s.replaceAll(
        RegExp(r'\(?\s*https?:\/\/\S+\s*\)?', caseSensitive: false), '');
    // Normalize " and " to comma separator for consistent formatting
    s = s.replaceAll(RegExp(r',?\s+and\s+', caseSensitive: false), ', ');
    // Clean up leftover separators and whitespace
    s = s.replaceAll(RegExp(r'\s*[-–—|]\s*$'), '');
    return s.trim();
  }

  static String getSiteName(Object? schemaOrgData, List<MetaTagItem> metaTags) {
    final candidate = _firstValid([
      () => getSchemaProperty(schemaOrgData, 'publisher.name'),
      () => getMetaContent(metaTags, 'property', 'og:site_name'),
      () => getMetaContent(metaTags, 'name', 'og:site_name'),
      () => getSchemaProperty(schemaOrgData, 'WebSite.name'),
      () => getSchemaProperty(schemaOrgData, 'sourceOrganization.name'),
      () => getMetaContent(metaTags, 'name', 'copyright'),
      () => getSchemaProperty(schemaOrgData, 'copyrightHolder.name'),
      () => getSchemaProperty(schemaOrgData, 'isPartOf.name'),
      () => getMetaContent(metaTags, 'name', 'application-name'),
    ]);

    // Reject candidates that are too long to be a real site name —
    // some pages set og:site_name to the full page title.
    if (candidate.isNotEmpty && countWords(candidate) > 6) {
      return '';
    }

    return candidate;
  }

  static String getBestTitle(Document doc, Object? schemaOrgData,
      List<MetaTagItem> metaTags, String domain, String siteName) {
    final candidates = [
      getMetaContent(metaTags, 'property', 'og:title'),
      getMetaContent(metaTags, 'name', 'twitter:title'),
      getSchemaProperty(schemaOrgData, 'headline'),
      getMetaContent(metaTags, 'name', 'title'),
      getMetaContent(metaTags, 'name', 'sailthru.title'),
      doc.querySelector('title')?.text.trim() ?? '',
      doc.querySelector('h1')?.text.trim() ?? '',
    ].where((c) => c.isNotEmpty && !isPlaceholderValue(c)).toList();

    if (candidates.isEmpty) return '';

    final authorMeta = getMetaContent(metaTags, 'property', 'author').isNotEmpty
        ? getMetaContent(metaTags, 'property', 'author')
        : getMetaContent(metaTags, 'name', 'author');

    // Pre-normalize identifiers once rather than per candidate
    final authorNorm = authorMeta.trim().toLowerCase();
    final siteNorm = siteName.trim().toLowerCase();
    final domainNorm = domain.isNotEmpty
        ? domain
            .replaceFirst(RegExp(r'\.[^.]+$'), '')
            .toLowerCase()
            .replaceAll(RegExp(r'[^a-z0-9]'), '')
        : '';

    // Return the first candidate that isn't a site identifier (brand/domain name).
    // Falls back to the first candidate if all are identifiers.
    for (final c in candidates) {
      if (!isSiteIdentifier(c, authorNorm, siteNorm, domainNorm)) return c;
    }
    return candidates[0];
  }

  static bool isSiteIdentifier(
      String candidate, String authorNorm, String siteNorm, String domainNorm) {
    final norm = candidate.trim().toLowerCase();

    if (authorNorm.isNotEmpty && norm == authorNorm) return true;
    if (siteNorm.isNotEmpty && norm == siteNorm) return true;

    if (domainNorm.isNotEmpty) {
      final candidateNorm = norm.replaceAll(RegExp(r'[^a-z0-9]'), '');
      if (candidateNorm == domainNorm) return true;
    }

    return false;
  }

  static ({String title, String detectedSiteName}) cleanTitle(
      String title, String siteName) {
    if (title.isEmpty) {
      return (title: title, detectedSiteName: '');
    }

    const separators = r'[|\-–—/·]';

    // Try site-name-based removal.
    // Skip if the site name equals the title (broken metadata) or is too
    // long to be a real site name (some pages set og:site_name to the title).
    if (siteName.isNotEmpty &&
        siteName.toLowerCase() != title.toLowerCase() &&
        countWords(siteName) <= 6) {
      final siteNameLower = siteName.toLowerCase();

      // First try exact match: "Title | Site Name" or "Site Name | Title"
      final siteNameEscaped = siteName.replaceAllMapped(
          RegExp(r'[.*+?^${}()|[\]\\]'), (m) => '\\${m[0]}');
      final patterns = [
        '\\s*$separators\\s*$siteNameEscaped\\s*\$',
        '^\\s*$siteNameEscaped\\s*$separators\\s*',
      ];

      for (final pattern in patterns) {
        final regex = RegExp(pattern, caseSensitive: false);
        if (regex.hasMatch(title)) {
          return (
            title: title.replaceAll(regex, '').trim(),
            detectedSiteName: siteName
          );
        }
      }

      // Fuzzy match: the title may use an abbreviated site name.
      // e.g. og:site_name="MDN Web Docs" but title ends with "| MDN".
      // Split on all separators and strip trailing/leading segments that
      // are substrings of the known site name.
      final allSepPattern = RegExp('\\s+$separators\\s+');
      final allPositions = <({int index, int length})>[];
      for (final sepMatch in allSepPattern.allMatches(title)) {
        allPositions
            .add((index: sepMatch.start, length: sepMatch.group(0)!.length));
      }

      if (allPositions.isNotEmpty) {
        // Try suffix: if the last segment matches the site name, also strip
        // adjacent category segments (e.g. "CORS - HTTP | MDN" → "CORS").
        final lastPos = allPositions[allPositions.length - 1];
        final lastSegment = title
            .substring(lastPos.index + lastPos.length)
            .trim()
            .toLowerCase();
        if (lastSegment.isNotEmpty && siteNameLower.contains(lastSegment)) {
          // Walk backwards to also strip category breadcrumbs
          // (short segments between the title and the site name)
          var cutIndex = lastPos.index;
          for (var i = allPositions.length - 2; i >= 0; i--) {
            final pos = allPositions[i];
            final segment =
                title.substring(pos.index + pos.length, cutIndex).trim();
            if (countWords(segment) > 3) break;
            cutIndex = pos.index;
          }
          return (
            title: title.substring(0, cutIndex).trim(),
            detectedSiteName: siteName
          );
        }

        // Try prefix: if the first segment matches the site name, strip it
        final firstPos = allPositions[0];
        final prefixSegment =
            title.substring(0, firstPos.index).trim().toLowerCase();
        if (prefixSegment.isNotEmpty && siteNameLower.contains(prefixSegment)) {
          // Walk forward to strip adjacent category breadcrumbs
          var cutIndex = firstPos.index + firstPos.length;
          for (var i = 1; i < allPositions.length; i++) {
            final pos = allPositions[i];
            final segment = title.substring(cutIndex, pos.index).trim();
            if (countWords(segment) > 3) break;
            cutIndex = pos.index + pos.length;
          }
          return (
            title: title.substring(cutIndex).trim(),
            detectedSiteName: siteName
          );
        }
      }
    }

    // Heuristic fallback: if the title contains a separator with a short
    // segment on one end (likely a site name) and a longer segment on
    // the other (the article title), strip the short segment.

    // Strong separators (|, /, ·) — unambiguous, check both suffix and prefix
    final strongResult = trySeparatorSplit(title, RegExp(r'\s+([|/·])\s+'), {
      'guard': (int tW, int sW) => sW <= 3 && tW >= 2 && tW >= sW * 2,
    });
    if (strongResult != null) return strongResult;

    // Dash separators (-, –, —) — commonly used within titles, so we
    // only strip suffix position with stricter guards
    final dashResult = trySeparatorSplit(title, RegExp(r'\s+[-–—]\s+'), {
      'suffixOnly': true,
      'guard': (int tW, int sW) => sW <= 2 && tW >= 2 && tW > sW,
    });
    if (dashResult != null) return dashResult;

    return (title: title.trim(), detectedSiteName: '');
  }

  static ({String title, String detectedSiteName})? trySeparatorSplit(
    String title,
    RegExp pattern,
    Map<String, Object?> opts,
  ) {
    final positions = <({int index, int length})>[];
    for (final match in pattern.allMatches(title)) {
      positions.add((index: match.start, length: match.group(0)!.length));
    }
    if (positions.isEmpty) return null;

    final guard = opts['guard']! as bool Function(int, int);
    final suffixOnly = opts['suffixOnly'] == true;

    // Try suffix: split at last separator
    final last = positions[positions.length - 1];
    final suffixTitle = title.substring(0, last.index).trim();
    final suffixSite = title.substring(last.index + last.length).trim();
    if (guard(countWords(suffixTitle), countWords(suffixSite))) {
      return (title: suffixTitle, detectedSiteName: suffixSite);
    }

    // Try prefix: split at first separator
    if (!suffixOnly) {
      final first = positions[0];
      final prefixSite = title.substring(0, first.index).trim();
      final prefixTitle = title.substring(first.index + first.length).trim();
      if (guard(countWords(prefixTitle), countWords(prefixSite))) {
        return (title: prefixTitle, detectedSiteName: prefixSite);
      }
    }

    return null;
  }

  static String getDescription(
      Object? schemaOrgData, List<MetaTagItem> metaTags) {
    return _firstValid([
      () => getMetaContent(metaTags, 'name', 'description'),
      () => getMetaContent(metaTags, 'property', 'description'),
      () => getMetaContent(metaTags, 'property', 'og:description'),
      () => getSchemaProperty(schemaOrgData, 'description'),
      () => getMetaContent(metaTags, 'name', 'twitter:description'),
      () => getMetaContent(metaTags, 'name', 'sailthru.description'),
    ]);
  }

  static String getImage(Object? schemaOrgData, List<MetaTagItem> metaTags) {
    return _firstNonEmpty([
      getMetaContent(metaTags, 'property', 'og:image'),
      getMetaContent(metaTags, 'name', 'twitter:image'),
      getSchemaProperty(schemaOrgData, 'image.url'),
      getMetaContent(metaTags, 'name', 'sailthru.image.full'),
    ]);
  }

  static String getLanguage(
      Document doc, Object? schemaOrgData, List<MetaTagItem> metaTags) {
    // 1. <html lang="...">
    final htmlLang = doc.querySelector('html')?.getAttribute('lang')?.trim();
    if (htmlLang != null && htmlLang.isNotEmpty) {
      return normalizeLangCode(htmlLang);
    }

    // 2. Content-Language meta tag
    final contentLang =
        getMetaContent(metaTags, 'name', 'content-language').isNotEmpty
            ? getMetaContent(metaTags, 'name', 'content-language')
            : getMetaContent(metaTags, 'property', 'og:locale');
    if (contentLang.isNotEmpty) return normalizeLangCode(contentLang);

    // 3. http-equiv Content-Language (stored as name in our meta tag collection)
    final httpEquivLang =
        selectOne(doc, 'meta[http-equiv="Content-Language" i]')
            ?.getAttribute('content')
            ?.trim();
    if (httpEquivLang != null && httpEquivLang.isNotEmpty) {
      return normalizeLangCode(httpEquivLang);
    }

    // 4. Schema.org
    final schemaLang = getSchemaProperty(schemaOrgData, 'inLanguage');
    if (schemaLang.isNotEmpty) return normalizeLangCode(schemaLang);

    return '';
  }

  /// Normalize language codes to BCP 47 format (e.g. en_US -> en-US)
  static String normalizeLangCode(String code) {
    // Replace underscores with hyphens (og:locale uses en_US)
    return code.replaceAll('_', '-');
  }

  static String getFavicon(
      Document doc, String baseUrl, List<MetaTagItem> metaTags) {
    final iconFromMeta =
        getMetaContent(metaTags, 'property', 'og:image:favicon');
    if (iconFromMeta.isNotEmpty) return iconFromMeta;

    final iconLink =
        doc.querySelector("link[rel='icon']")?.getAttribute('href');
    if (iconLink != null && iconLink.isNotEmpty) return iconLink;

    final shortcutLink =
        doc.querySelector("link[rel='shortcut icon']")?.getAttribute('href');
    if (shortcutLink != null && shortcutLink.isNotEmpty) return shortcutLink;

    // Only try to construct favicon URL if we have a valid HTTP base URL
    if (baseUrl.isNotEmpty && RegExp(r'^https?:\/\/').hasMatch(baseUrl)) {
      try {
        return Uri.parse(baseUrl).resolve('/favicon.ico').toString();
      } catch (e) {
        // Silently fail for invalid URLs
      }
    }

    return '';
  }

  static String getPublished(Document doc, Object? schemaOrgData,
      List<MetaTagItem> metaTags, String url) {
    final result = _firstValid([
      () => getSchemaProperty(schemaOrgData, 'datePublished'),
      () => getMetaContent(metaTags, 'name', 'publishDate'),
      () => getMetaContent(metaTags, 'property', 'article:published_time'),
      () =>
          doc
              .querySelector('abbr[itemprop="datePublished"]')
              ?.getAttribute('title')
              ?.trim() ??
          '',
      () => getTimeElement(doc, url),
      () => getMetaContent(metaTags, 'name', 'sailthru.date'),
    ]);
    if (result.isNotEmpty) return result;

    // Look for date text near the article heading. Scan both directions:
    // many layouts put the date in a byline below the <h1>, but others (e.g.
    // openai.com) place it in a header block immediately above the title.
    final h1 = doc.querySelector('h1');
    if (h1 != null) {
      String scan(
          Element? start, Element? Function(Element) step, bool childrenOnly) {
        var sibling = start;
        for (var i = 0; i < 3 && sibling != null; i++) {
          // Check individual children first — some DOMs (e.g. linkedom) omit whitespace
          // between elements, which breaks word-boundary matching on combined text
          for (final child in sibling.querySelectorAll('p, time').toList()) {
            final parsed = parseDateText(child.text.trim());
            if (parsed.isNotEmpty) return parsed;
          }
          // Above the title, only trust dates in explicit <p>/<time> elements:
          // header blocks there mix in breadcrumbs/categories whose loose text
          // (e.g. "Blog | March 1, 2026") is navigation, not the article's date.
          if (!childrenOnly) {
            final parsed = parseDateText(sibling.text.trim());
            if (parsed.isNotEmpty) return parsed;
          }
          sibling = step(sibling);
        }
        return '';
      }

      final found = _firstValid([
        () => scan(h1.nextElementSibling, (el) => el.nextElementSibling, false),
        () => scan(
            h1.previousElementSibling, (el) => el.previousElementSibling, true),
      ]);
      if (found.isNotEmpty) return found;
    }

    return '';
  }

  static String getMetaContent(
      List<MetaTagItem> metaTags, String attr, String value) {
    final contents = getMetaContents(metaTags, attr, value);
    return contents.isNotEmpty ? contents[0] : '';
  }

  static List<String> getMetaContents(
      List<MetaTagItem> metaTags, String attr, String value) {
    return metaTags
        .where((tag) {
          final attributeValue = attr == 'name' ? tag.name : tag.property;
          return attributeValue?.toLowerCase() == value.toLowerCase();
        })
        .map((tag) => tag.content?.trim() ?? '')
        .toList();
  }

  static String getTimeElement(Document doc, String url) {
    // Skip <time> elements that belong to a link pointing at a different page —
    // related/suggested-post cards wrap their own date in an <a>, and that date is
    // not the current article's (see #295, openai.com blog).
    for (final element in doc.querySelectorAll('time').toList()) {
      if (isLinkedToOtherPage(element, url)) continue;
      final content =
          element.getAttribute('datetime')?.trim() ?? element.text.trim();
      if (content.isNotEmpty) return content;
    }
    return '';
  }

  // True when `el` sits inside an <a> linking to another page on the SAME site —
  // i.e. a related/suggested-post card whose date is not the current article's
  // (see #295, openai.com). Links to the same page (self/permalink, in-page anchor)
  // and links to external sites (e.g. an article date that links to its social-media
  // thread) are kept, since those still describe the current article.
  static bool isLinkedToOtherPage(Element el, String pageUrl) {
    if (pageUrl.isEmpty) return false;
    final anchor = closestElementOf(el, 'a[href]');
    if (anchor == null) return false;
    final href = (anchor.getAttribute('href') ?? '').trim();
    if (href.isEmpty || href.startsWith('#')) return false;
    try {
      final target = Uri.parse(pageUrl).resolve(href);
      final current = Uri.parse(pageUrl);
      if (origin(target) != origin(current)) {
        return false; // external link — keep
      }
      String norm(String p) => p.replaceAll(RegExp(r'/+$'), '');
      return norm(target.path) != norm(current.path);
    } catch (_) {
      return false;
    }
  }

  /// `scheme://host:port` triple, mirroring the browser `URL.origin` contract.
  static String origin(Uri uri) =>
      '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}';

  static const Map<String, String> MONTH_MAP = {
    'january': '01',
    'february': '02',
    'march': '03',
    'april': '04',
    'may': '05',
    'june': '06',
    'july': '07',
    'august': '08',
    'september': '09',
    'october': '10',
    'november': '11',
    'december': '12',
  };

  static String parseDateText(String text) {
    // "26 February 2025" or "Wednesday, 26 February 2025"
    var match = RegExp(
            r'\b(\d{1,2})\s+(January|February|March|April|May|June|July|August|September|October|November|December)\s+(\d{4})\b',
            caseSensitive: false)
        .firstMatch(text);
    if (match != null) {
      final day = match.group(1)!.padLeft(2, '0');
      final month = MONTH_MAP[match.group(2)!.toLowerCase()];
      return '${match.group(3)}-$month-${day}T00:00:00+00:00';
    }

    // "February 26, 2025" or "June 5, 2023"
    match = RegExp(
            r'\b(January|February|March|April|May|June|July|August|September|October|November|December)\s+(\d{1,2}),?\s+(\d{4})\b',
            caseSensitive: false)
        .firstMatch(text);
    if (match != null) {
      final month = MONTH_MAP[match.group(1)!.toLowerCase()];
      final day = match.group(2)!.padLeft(2, '0');
      return '${match.group(3)}-$month-${day}T00:00:00+00:00';
    }

    return '';
  }

  static String getVisibleText(Element el) {
    final clone = el.cloneNode(true);
    for (final s in clone.querySelectorAll('script, style, noscript')) {
      s.remove();
    }
    return clone.text.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  // Author cards often wrap name + role + avatar in one element.
  // Clone once, strip non-visible content, then prefer a short child
  // over the full (potentially concatenated) text.
  static String getAuthorName(Element el) {
    final clone = el.cloneNode(true);
    for (final s in clone.querySelectorAll('script, style, noscript')) {
      s.remove();
    }
    final text = clone.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isEmpty) return '';

    for (final child in clone.querySelectorAll('span, a, p')) {
      final childText = child.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (childText.length >= 2 &&
          childText.length <= 50 &&
          childText != text) {
        return childText;
      }
    }

    return text.length <= 100 ? text : '';
  }

  static String getSchemaProperty(Object? schemaOrgData, String property,
      [String defaultValue = '']) {
    if (schemaOrgData == null) return defaultValue;

    try {
      var results = _searchSchema(schemaOrgData, property.split('.'), '', true);
      if (results.isEmpty) {
        results = _searchSchema(schemaOrgData, property.split('.'), '', false);
      }
      final unique = results.where((r) => r.isNotEmpty).toSet().toList();
      return unique.isNotEmpty ? unique.join(', ') : defaultValue;
    } catch (error) {
      // ignore: avoid_print
      print('Error in getSchemaProperty for $property: $error');
      return defaultValue;
    }
  }

  static List<String> _searchSchema(
      Object? data, List<String> props, String fullPath, bool isExactMatch) {
    if (data is String) {
      return props.isEmpty ? [data] : [];
    }

    if (data is! Map<Object?, Object?> && data is! List<Object?>) {
      return [];
    }

    if (data is List<Object?>) {
      final currentProp = props.isNotEmpty ? props[0] : null;
      if (currentProp != null && RegExp(r'^\[\d+\]$').hasMatch(currentProp)) {
        final index =
            int.parse(currentProp.substring(1, currentProp.length - 1));
        if (index >= 0 && index < data.length) {
          return _searchSchema(
              data[index], props.sublist(1), fullPath, isExactMatch);
        }
        return [];
      }

      if (props.isEmpty &&
          data.every((item) => item is String || item is num)) {
        return data.map((item) => item.toString()).toList();
      }

      return data
          .expand((item) => _searchSchema(item, props, fullPath, isExactMatch))
          .toList();
    }

    final map = data as Map<Object?, Object?>;
    final currentProp = props.isNotEmpty ? props[0] : null;
    final remainingProps = props.length > 1 ? props.sublist(1) : <String>[];

    if (currentProp == null || currentProp.isEmpty) {
      if (map['name'] != null) return ['${map['name']}'];
      return [];
    }

    if (map.containsKey(currentProp)) {
      return _searchSchema(map[currentProp], remainingProps,
          fullPath.isNotEmpty ? '$fullPath.$currentProp' : currentProp, true);
    }

    if (!isExactMatch) {
      final nestedResults = <String>[];
      for (final key in map.keys) {
        final value = map[key];
        if (value is Map<Object?, Object?> || value is List<Object?>) {
          final results = _searchSchema(value, props,
              fullPath.isNotEmpty ? '$fullPath.$key' : '$key', false);
          nestedResults.addAll(results);
        }
      }
      if (nestedResults.isNotEmpty) {
        return nestedResults;
      }
    }

    return [];
  }
}
