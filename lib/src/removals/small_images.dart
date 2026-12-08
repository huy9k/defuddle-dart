// ignore_for_file: non_constant_identifier_names, constant_identifier_names
/// Small image/element removal. Faithful port of `src/removals/small-images.ts`.
library;

import 'package:html/dom.dart';

import '../elements/images.dart';
import '../elements/math_base.dart';
import '../utils.dart';
import '../utils/dom.dart';

final RegExp STYLE_WIDTH_PATTERN = RegExp(r'width\s*:\s*(\d+)');
final RegExp STYLE_HEIGHT_PATTERN = RegExp(r'height\s*:\s*(\d+)');
// Matches width hints in CDN image URLs: ?w=48, &width=48, /w:48/, /width:48/
final RegExp URL_WIDTH_PATTERN = RegExp(r'(?:width[=:/]|[/,?&]w[_:=])(\d+)');

/// JS `parseInt` for leading integer digits.
int _parseIntValue(String? value) {
  if (value == null) return 0;
  final match = RegExp(r'^\s*([+-]?\d+)').firstMatch(value);
  return match == null ? 0 : int.parse(match.group(1)!);
}

/// JS `parseFloat` for leading decimal digits.
double _parseFloatValue(String? value) {
  if (value == null) return 0;
  final match = RegExp(r'^\s*([+-]?\d*\.?\d+)').firstMatch(value);
  return match == null ? 0 : double.parse(match.group(1)!);
}

String? getElementIdentifier(Element element) {
  // Try to create a unique identifier using various attributes
  if (element.tagName.toLowerCase() == 'img') {
    // For lazy-loaded images, use data-src as identifier if available
    final dataSrc = element.getAttribute('data-src');
    if (dataSrc != null && dataSrc.isNotEmpty) {
      return 'src:$dataSrc';
    }

    final src = element.getAttribute('src') ?? '';
    final srcset = element.getAttribute('srcset') ?? '';
    final dataSrcset = element.getAttribute('data-srcset');

    if (src.isNotEmpty) return 'src:$src';
    if (srcset.isNotEmpty) return 'srcset:$srcset';
    if (dataSrcset != null && dataSrcset.isNotEmpty) {
      return 'srcset:$dataSrcset';
    }
  }

  final id = element.id;
  final className = getClassName(element);
  final viewBox = element.tagName.toLowerCase() == 'svg'
      ? element.getAttribute('viewBox') ?? ''
      : '';

  if (id.isNotEmpty) return 'id:$id';
  if (viewBox.isNotEmpty) return 'viewBox:$viewBox';
  if (className.isNotEmpty) return 'class:$className';

  return null;
}

// Find small IMG and SVG elements
Set<String> findSmallImages(Document doc, bool debug) {
  const MIN_DIMENSION = 33;
  final smallImages = <String>{};
  var processedCount = 0;

  final elements = doc.querySelectorAll('img, svg');

  for (final element in elements) {
    final attrWidth = _parseIntValue(element.getAttribute('width'));
    final attrHeight = _parseIntValue(element.getAttribute('height'));

    // For SVGs, use viewBox dimensions as fallback when no explicit width/height
    var viewBoxWidth = 0.0, viewBoxHeight = 0.0;
    if (element.tagName.toLowerCase() == 'svg') {
      final viewBox = element.getAttribute('viewBox');
      if (viewBox != null) {
        final parts = viewBox.split(RegExp(r'[\s,]+'));
        if (parts.length == 4) {
          viewBoxWidth = _parseFloatValue(parts[2]);
          viewBoxHeight = _parseFloatValue(parts[3]);
        }
      }
    }

    // Check inline style dimensions
    final style = element.getAttribute('style') ?? '';
    final styleWidth =
        _parseIntValue(STYLE_WIDTH_PATTERN.firstMatch(style)?.group(1));
    final styleHeight =
        _parseIntValue(STYLE_HEIGHT_PATTERN.firstMatch(style)?.group(1));

    // Browser-only measurements (getComputedStyle, getBoundingClientRect) are
    // unavailable in package:html, so computed dimensions stay zero. Only
    // attribute/style/viewBox dimensions are read.
    const computedWidth = 0, computedHeight = 0;

    final widths = <num>[
      attrWidth,
      styleWidth,
      computedWidth,
      viewBoxWidth,
    ].where((d) => d > 0).toList();
    final heights = <num>[
      attrHeight,
      styleHeight,
      computedHeight,
      viewBoxHeight,
    ].where((d) => d > 0).toList();

    // Fallback: when no explicit dimensions, check srcset 1x URL width hint.
    // Images served at ≤32px via CDN params (e.g. ?w=32 1x) are icons.
    if (widths.isEmpty &&
        heights.isEmpty &&
        element.tagName.toLowerCase() == 'img') {
      final srcset = element.getAttribute('srcset') ?? '';
      // Find the 1x descriptor entry (or the smallest width descriptor)
      final oneXMatch = RegExp(r'(\S+)\s+1x').firstMatch(srcset);
      if (oneXMatch != null) {
        final urlWidth = _parseIntValue(
            URL_WIDTH_PATTERN.firstMatch(oneXMatch.group(1)!)?.group(1));
        if (urlWidth > 0) widths.add(urlWidth);
      }
    }

    if (widths.isNotEmpty || heights.isNotEmpty) {
      final effectiveWidth = widths.isNotEmpty
          ? widths.reduce((a, b) => a < b ? a : b)
          : double.infinity;
      final effectiveHeight = heights.isNotEmpty
          ? heights.reduce((a, b) => a < b ? a : b)
          : double.infinity;

      if (effectiveWidth < MIN_DIMENSION || effectiveHeight < MIN_DIMENSION) {
        // Skip math/equation images
        if (element.tagName.toLowerCase() == 'img') {
          final alt = element.getAttribute('alt') ?? '';
          if (LOOKS_LIKE_LATEX_RE.hasMatch(alt)) continue;
          if (element.classes.contains('latex') ||
              element.classes.contains('tex')) {
            continue;
          }
          if (element.getAttribute('data-latex') != null ||
              element.getAttribute('data-math') != null) {
            continue;
          }
        }

        final identifier = getElementIdentifier(element);
        if (identifier != null) {
          smallImages.add(identifier);
          processedCount++;
        }
      }
    }
  }

  logDebug(debug, 'Found small elements:', [processedCount]);
  return smallImages;
}

void removeSmallImages(Document doc, Set<String> smallImages, bool debug) {
  var removedCount = 0;

  for (final tag in ['img', 'svg']) {
    final elements = doc.getElementsByTagName(tag);
    for (final element in elements.toList()) {
      // Remove images with no source information at all (broken/empty images)
      // or unresolvable base64 placeholder images (e.g. lazy-loaded images
      // where JS never ran to inject the real URL)
      if (tag == 'img') {
        final src = element.getAttribute('src') ?? '';
        final hasAltSrc = (element.getAttribute('srcset') ?? '').isNotEmpty ||
            (element.getAttribute('data-src') ?? '').isNotEmpty ||
            (element.getAttribute('data-srcset') ?? '').isNotEmpty ||
            (element.getAttribute('data-lazy-src') ?? '').isNotEmpty ||
            (element.getAttribute('data-original') ?? '').isNotEmpty;
        if (src.isEmpty && !hasAltSrc) {
          element.remove();
          removedCount++;
          continue;
        }
        // Base64 placeholder with no alternative source — unresolvable.
        // Skip images inside <picture>; the picture transform will
        // resolve them from <source> srcsets.
        if (!hasAltSrc &&
            closestElementOf(element, 'picture') == null &&
            isBase64Placeholder(src)) {
          element.remove();
          removedCount++;
          continue;
        }
      }
      final identifier = getElementIdentifier(element);
      if (identifier != null && smallImages.contains(identifier)) {
        element.remove();
        removedCount++;
      }
    }
  }

  logDebug(debug, 'Removed small elements:', [removedCount]);
}
