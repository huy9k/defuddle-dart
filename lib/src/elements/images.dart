// ignore_for_file: constant_identifier_names
/// Image standardization. Faithful port of `src/elements/images.ts`.
library;

import 'dart:convert';

import 'package:html/dom.dart';

import '../constants.dart';
import '../utils/dom.dart';
import 'math_base.dart' show ElementRule;

// Pre-compile regular expressions
final RegExp b64DataUrlRegex = RegExp(r'^data:image/([^;]+);base64,');
final RegExp imageUrlPattern =
    RegExp(r'\.(jpg|jpeg|png|webp|gif|avif)(\?.*)?$', caseSensitive: false);
final RegExp widthPattern = RegExp(r'\s(\d+)w');
final RegExp dprPattern = RegExp(r'dpr=(\d+(?:\.\d+)?)');
final RegExp urlPattern = RegExp(r'^([^\s]+)');
final RegExp filenamePattern = RegExp(
    r'^[\w\-\.\/\\]+\.(jpg|jpeg|png|gif|webp|svg)$',
    caseSensitive: false);
final RegExp datePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');
const int MIN_REPEATED_CAPTION_TEXT = 10;
// Explicit lazy-loading conventions, in precedence order. Other attributes are metadata.
const List<(String, List<String>)> LAZY_IMAGE_ATTRIBUTES = [
  ('src', ['data-src', 'data-original', 'data-lazy-src']),
  ('srcset', ['data-srcset', 'data-lazy-srcset']),
];

final String lazyImageSelector = [
  for (final (_, attrs) in LAZY_IMAGE_ATTRIBUTES)
    for (final attr in attrs) 'img[$attr]',
  'img[data-image-loader]',
].join(', ');

/// True when [node] is a descendant of [ancestor] (browser `contains`).
bool _contains(Node ancestor, Node node) {
  Node? current = node;
  while (current != null) {
    if (current == ancestor) return true;
    current = current.parentNode;
  }
  return false;
}

void _appendFragment(Node parent, DocumentFragment fragment) {
  while (fragment.nodes.isNotEmpty) {
    parent.appendChild(fragment.nodes.first);
  }
}

final List<ElementRule> imageRules = [
  // Handle picture elements first to ensure we get the highest resolution
  (
    selector: 'picture',
    element: 'picture',
    fastCheck: null,
    transform: (el, doc) {
      final sourceElements = selectAll(el, 'source');
      final imgElement = selectOne(el, 'img');

      if (imgElement == null) {
        final bestSource = selectBestSource(sourceElements);
        if (bestSource != null) {
          final srcset = bestSource.getAttribute('srcset');
          if (srcset != null) {
            final newImg = doc.createElement('img');
            applySrcsetToImage(srcset, newImg);
            el.nodes.clear();
            el.appendChild(newImg);
            return el;
          }
        }
        return el;
      }

      String? bestSrcset;
      String? bestSrc;

      if (sourceElements.isNotEmpty) {
        final bestSource = selectBestSource(sourceElements);
        if (bestSource != null) {
          bestSrcset = bestSource.getAttribute('srcset');
          if (bestSrcset != null) {
            bestSrc = extractLargestUrlFromSrcset(bestSrcset);
          }
        }
      }

      if (bestSrcset != null) {
        imgElement.setAttribute('srcset', bestSrcset);
      }
      if (bestSrc != null && isValidImageUrl(bestSrc)) {
        imgElement.setAttribute('src', bestSrc);
      } else if (!imgElement.hasAttribute('src') ||
          !isValidImageUrl(imgElement.getAttribute('src') ?? '')) {
        final firstUrl = extractLargestUrlFromSrcset(
            imgElement.getAttribute('srcset') ?? bestSrcset ?? '');
        if (firstUrl != null && isValidImageUrl(firstUrl)) {
          imgElement.setAttribute('src', firstUrl);
        }
      }

      for (final source in selectAll(el, 'source').toList()) {
        source.remove();
      }

      return el;
    },
  ),

  // Handle custom <uni-image-full-width> elements
  (
    selector: 'uni-image-full-width',
    element: 'figure',
    fastCheck: null,
    transform: (el, doc) {
      final figure = doc.createElement('figure');
      final img = doc.createElement('img');

      // Find the original image element
      final originalImg = selectOne(el, 'img');
      if (originalImg == null) {
        // If no img inside, return an empty figure or maybe just the original element?
        // Returning empty figure for now, as it represents a failed conversion.
        return figure;
      }

      var bestSrc = originalImg.getAttribute('src'); // Default to src
      final dataLoadingAttr = originalImg.getAttribute('data-loading');
      if (dataLoadingAttr != null) {
        try {
          final dataLoading = jsonDecode(dataLoadingAttr);
          if (dataLoading is Map) {
            final desktop = dataLoading['desktop'];
            if (desktop is String && isValidImageUrl(desktop)) {
              bestSrc = desktop; // Prefer desktop URL
            }
          }
        } catch (_) {
          // Invalid data-loading JSON, skip
        }
      }
      if (bestSrc != null && isValidImageUrl(bestSrc)) {
        img.setAttribute('src', bestSrc);
      } else {
        // If no valid src found, maybe skip this image?
        return figure;
      }

      var altText = originalImg.getAttribute('alt');
      if (altText == null || altText.isEmpty) {
        altText = el.getAttribute('alt-text'); // Fallback to parent attribute
      }
      if (altText != null && altText.isNotEmpty) {
        img.setAttribute('alt', altText);
      }

      // Append the image to the figure
      figure.appendChild(img);

      // Find and add caption
      final figcaptionEl = selectOne(el, 'figcaption');
      if (figcaptionEl != null) {
        // Extract text content, potentially from nested elements like <p>
        final captionText = figcaptionEl.text.trim();
        if (captionText.length > 5) {
          // Basic check for meaningful caption
          final figcaption = doc.createElement('figcaption');
          // Try to get cleaner text from specific inner element if possible
          final richTextP = selectOne(figcaptionEl, '.rich-text p');
          if (richTextP != null) {
            transferContent(richTextP, figcaption);
          } else {
            figcaption.text = captionText;
          }
          figure.appendChild(figcaption);
        }
      }

      return figure;
    },
  ),

  // Promote only explicit lazy sources; never infer image URLs from metadata.
  (
    selector: lazyImageSelector,
    element: 'img',
    fastCheck: null,
    transform: (el, doc) {
      for (final (target, attrs) in LAZY_IMAGE_ATTRIBUTES) {
        String? source;
        for (final attr in attrs) {
          final value = el.getAttribute(attr)?.trim();
          if (value != null && value.isNotEmpty && !isDangerousUrl(value)) {
            source = value;
            break;
          }
        }
        if (source != null) el.setAttribute(target, source);
        for (final attr in attrs) {
          el.removeAttribute(attr);
        }
      }
      // This loader also remains on loaded images; use it only for missing or inline previews.
      final src = el.getAttribute('src') ?? '';
      final loader = el.getAttribute('data-image-loader')?.trim();
      if (loader != null &&
          loader.isNotEmpty &&
          !isDangerousUrl(loader) &&
          (src.isEmpty || isBase64Placeholder(src) || isSvgDataUrl(src))) {
        el.setAttribute('src', loader);
      }
      el.removeAttribute('data-image-loader');
      el.classes.remove('lazy');
      el.classes.remove('lazyload');
      el.removeAttribute('data-ll-status');
      el.removeAttribute('loading');
      return el;
    },
  ),

  // Handle span elements containing images with captions
  (
    selector: 'span:has(img)',
    element: 'span',
    fastCheck: null,
    transform: (el, doc) {
      try {
        final hasImage = containsImage(el);
        if (!hasImage) {
          return el;
        }

        // Skip spans that are content containers rather than image wrappers.
        // A span with block-level children (p, h1-h6, div, etc.) is a content
        // container that happens to contain images, not an image wrapper.
        for (final child in el.children) {
          if (BLOCK_LEVEL_ELEMENTS.contains(child.tagName.toLowerCase())) {
            return el;
          }
        }

        final images = findMainImages(el);
        if (images.isEmpty) {
          return el;
        }

        final caption = findCaption(el);

        // Process the images (might return the img itself or handle picture/source)
        final processedImages = images
            .map((image) =>
                keepImageLink(image, processImageElement(image, doc), el))
            .toList();

        if (caption != null && hasMeaningfulCaption(caption)) {
          final figure = createFigureWithCaption(processedImages, caption, doc);

          // Remove the original caption element from its parent
          // to prevent duplication, as the span itself might remain.
          caption.remove();

          return figure; // Replace the span (or its content) with the figure
        }

        // No meaningful caption: a single image replaces the span, several stay in it.
        return processedImages.length == 1 ? processedImages[0] : el;
      } catch (error) {
        // Failed to process span with image, return as-is
        return el;
      }
    },
  ),

  // Standardize complex image elements (figure, picture, source, figcaption)
  (
    selector: 'figure, p:has([class*="caption"])',
    element: 'figure',
    fastCheck: null,
    transform: (el, doc) {
      try {
        // A gallery's own figures are standardized one by one.
        if (!containsImage(el) || selectOne(el, 'figure') != null) {
          return el;
        }

        final images = findMainImages(el);
        final caption = findCaption(el);
        if (images.isEmpty ||
            caption == null ||
            !hasMeaningfulCaption(caption)) {
          return el;
        }

        return createFigureWithCaption(
            images.map((image) => keepImageLink(image, image, el)).toList(),
            caption,
            doc);
      } catch (error) {
        // Failed to process complex image element, return as-is
        return el;
      }
    },
  ),
];

/// Wrap the image in a copy of the link it had inside the container, so
/// rebuilding a figure keeps linked images linked.
Element keepImageLink(Element original, Element image, Element container) {
  final link = closestElementOf(original, 'a');
  if (link == null || link == container || !_contains(container, link)) {
    return image;
  }
  final copy = link.cloneNode(false);
  copy.appendChild(image.cloneNode(true));
  return copy;
}

/// Creates a standard `<figure>` element containing images and a caption.
Element createFigureWithCaption(
    List<Element> images, Element captionElement, Document doc) {
  final figure = doc.createElement('figure');

  // Append clones of the images to prevent side effects
  for (final image in images) {
    figure.appendChild(image.cloneNode(true));
  }

  // Add caption
  final figcaption = doc.createElement('figcaption');
  final uniqueCaptionContent = extractUniqueCaptionContent(captionElement);
  _appendFragment(figcaption, parseHTML(doc, uniqueCaptionContent));
  figure.appendChild(figcaption);

  return figure;
}

/// Apply srcset to an image element
void applySrcsetToImage(String srcset, Element img) {
  img.setAttribute('srcset', srcset);

  // Use the largest srcset candidate as the src
  final firstUrl = extractLargestUrlFromSrcset(srcset);
  if (firstUrl != null && isValidImageUrl(firstUrl)) {
    img.setAttribute('src', firstUrl);
  }
}

/// Copy attributes from one element to another, excluding specified attributes
void copyAttributesExcept(
    Element source, Element target, List<String> excludeAttrs) {
  for (final entry in source.attributes.entries.toList()) {
    final name = entry.key.toString();
    if (!excludeAttrs.contains(name)) {
      target.setAttribute(name, entry.value);
    }
  }
}

/// Check if a string is a base64 placeholder image
bool isBase64Placeholder(String src) {
  // Check if it's a base64 data URL
  final match = b64DataUrlRegex.firstMatch(src);

  if (match == null) {
    return false;
  }

  // Skip SVG images as they can be meaningful even when small
  if (match[1] == 'svg+xml') {
    return false;
  }

  // Check if the base64 part is too small (likely a placeholder)
  final b64starts = match[0]!.length;
  final b64length = src.length - b64starts;

  // If less than 133 bytes (100 bytes after base64 encoding), it's likely a placeholder
  return b64length < 133;
}

/// Check if a string is an SVG data URL
bool isSvgDataUrl(String src) {
  return src.startsWith('data:image/svg+xml');
}

/// Check if a string is a valid image URL
bool isValidImageUrl(String src) {
  // Skip data URLs (both base64 and SVG)
  if (src.startsWith('data:')) {
    return false;
  }

  // Skip empty or invalid URLs
  if (src.trim().isEmpty) {
    return false;
  }

  // Check if it's a valid image URL
  return imageUrlPattern.hasMatch(src) ||
      src.contains('image') ||
      src.contains('img') ||
      src.contains('photo');
}

/// Check if an element or its children contain an image
bool containsImage(Element element) {
  // Check if element itself is an image
  if (isImageElement(element)) {
    return true;
  }

  // Check if element contains an image
  final images = selectAll(element, 'img, video, picture, source');
  return images.isNotEmpty;
}

/// Check if an element is an image element
bool isImageElement(Element element) {
  final tagName = element.tagName.toLowerCase();
  return tagName == 'img' ||
      tagName == 'video' ||
      tagName == 'picture' ||
      tagName == 'source';
}

/// Find the content images in a container, in document order. A `<picture>`
/// counts as one image, and placeholders are skipped.
List<Element> findMainImages(Element element) {
  if (isImageElement(element)) {
    return [element];
  }

  final images = selectAll(element, 'picture, img').where((node) {
    return node.tagName.toLowerCase() == 'picture' ||
        (closestElementOf(node, 'picture') == null &&
            !isPlaceholderImage(node));
  }).toList();
  if (images.isNotEmpty) {
    return images;
  }

  final fallback = selectOne(element, 'video') ??
      selectOne(element, 'source') ??
      selectOne(element, 'img, picture, source, video');
  return fallback != null ? [fallback] : [];
}

bool isPlaceholderImage(Element img) {
  final src = img.getAttribute('src') ?? '';
  return isSvgDataUrl(src) || isBase64Placeholder(src);
}

/// Find caption in an element
Element? findCaption(Element element) {
  // Check for existing figcaption
  final figcaption = selectOne(element, 'figcaption');
  if (figcaption != null) {
    return figcaption;
  }

  // Check for elements with caption-related classes or attributes
  const captionSelectors = [
    '[class*="caption"]',
    '[class*="description"]',
    '[class*="alt"]',
    '[class*="title"]',
    '[class*="credit"]',
    '[class*="text"]',
    '[class*="post-thumbnail-text"]',
    '[class*="image-caption"]',
    '[class*="photo-caption"]',
    '[aria-label]',
    '[title]',
  ];

  // Track found captions to avoid duplicates
  final foundCaptions = <String>{};

  // Combine selectors for a single query
  final combinedSelector = captionSelectors.join(', ');
  final captionElements = selectAll(element, combinedSelector);

  for (final captionEl in captionElements) {
    // Skip if this is the image element itself
    if (isImageElement(captionEl)) {
      continue;
    }

    // Check if this element has text content
    final textContent = captionEl.text.trim();
    if (textContent.isNotEmpty) {
      // Check if we've already found this caption text
      if (!foundCaptions.contains(textContent)) {
        foundCaptions.add(textContent);
        return captionEl;
      }
    }
  }

  // Check for alt attribute on image
  final imgElement = selectOne(element, 'img');
  if (imgElement != null && imgElement.hasAttribute('alt')) {
    final altText = imgElement.getAttribute('alt');
    if (altText != null && altText.trim().isNotEmpty) {
      // Create a new element for the alt text
      final captionEl = Element.tag('div');
      captionEl.text = altText;
      return captionEl;
    }
  }

  // Check for sibling elements that might contain captions
  // This is useful for cases like the example where the caption is in a sibling div
  final parentElement = element.parentElement;
  if (parentElement != null) {
    final siblings = parentElement.children;

    for (final sibling in siblings) {
      if (sibling == element) continue;

      // Check if the sibling has caption-related classes
      final hasCaptionClass = sibling.classes.any((cls) =>
          cls.contains('caption') ||
          cls.contains('credit') ||
          cls.contains('text') ||
          cls.contains('description'));

      if (hasCaptionClass) {
        final textContent = sibling.text.trim();
        if (textContent.isNotEmpty) {
          return sibling;
        }
      }
    }
  }

  // Look for text elements that follow an image within the same parent
  // This handles cases like <p><img><em>caption</em></p>
  final imgElements = selectAll(element, 'img');
  for (final img in imgElements) {
    final parent = img.parentElement;
    if (parent == null) continue;

    // Look for text elements that follow the image
    var nextElement = img.nextElementSibling;
    while (nextElement != null) {
      // Check if it's a text element (em, strong, span, etc.)
      if (const ['EM', 'STRONG', 'SPAN', 'I', 'B', 'SMALL', 'CITE']
          .contains(nextElement.tagName)) {
        final textContent = nextElement.text.trim();
        if (textContent.isNotEmpty) {
          return nextElement;
        }
      }
      nextElement = nextElement.nextElementSibling;
    }
  }

  // Check for text elements that are children of the same parent as the image
  // This handles cases like <span><img><em>caption</em></span>
  for (final img in imgElements) {
    final parent = img.parentElement;
    if (parent == null) continue;

    // Get all text elements in the parent
    final textElements =
        selectAll(parent, 'em, strong, span, i, b, small, cite');
    for (final textEl in textElements) {
      // Skip if this is the image itself
      if (textEl == img) continue;

      final textContent = textEl.text.trim();
      if (textContent.isNotEmpty) {
        return textEl;
      }
    }
  }

  return null;
}

/// Extract unique caption content to avoid duplication
String extractUniqueCaptionContent(Element caption) {
  // Get all text nodes and elements with text content
  final textNodes = <String>[];
  final processedTexts = <String>{};
  var repeatsText = false;

  // Helper function to process a node
  void processNode(Node node) {
    if (node is Text) {
      final text = node.text.trim();
      // Separators like ", " repeat in ordinary captions; only longer text counts as a copy.
      if (processedTexts.contains(text)) {
        repeatsText = true;
      } else if (text.isNotEmpty) {
        textNodes.add(text);
        if (text.length >= MIN_REPEATED_CAPTION_TEXT) processedTexts.add(text);
      }
    } else if (node is Element) {
      // Process child nodes
      for (final child in node.nodes.toList()) {
        processNode(child);
      }
    }
  }

  // Process all child nodes
  for (final child in caption.nodes.toList()) {
    processNode(child);
  }

  // Keep the caption's markup (links, emphasis, citations) unless it repeats
  // text or holds images, which the text-only version leaves out.
  if (!repeatsText &&
      selectOne(caption, 'img, picture, video, figure') == null) {
    return serializeHTML(caption).trim();
  }

  // If we found unique text nodes, use them
  if (textNodes.isNotEmpty) {
    return textNodes.join(' ');
  }

  // Otherwise, just use the inner HTML but try to clean it up
  final html = serializeHTML(caption);

  return html;
}

/// Check if a caption is meaningful enough to warrant a figure element
bool hasMeaningfulCaption(Element caption) {
  // Get the text content
  final textContent = caption.text.trim();

  // If it's just a URL or very short, it's not meaningful
  if (textContent.length < 10 ||
      textContent.startsWith('http://') ||
      textContent.startsWith('https://')) {
    return false;
  }

  // Check if it's just a filename or path
  if (filenamePattern.hasMatch(textContent)) {
    return false;
  }

  // Check if it's just a number or date
  if (RegExp(r'^\d+$').hasMatch(textContent) ||
      datePattern.hasMatch(textContent)) {
    return false;
  }

  return true;
}

/// Process an image element
Element processImageElement(Element element, Document doc) {
  final tagName = element.tagName.toLowerCase();

  // Handle different types of image elements
  if (tagName == 'img') {
    return processImgElement(element, doc);
  } else if (tagName == 'picture') {
    // The picture rule modifies the img inside the picture and returns the picture itself.
    // This function might be called by rules like 'span:has(img)' or 'figure'.
    // If it receives a picture element processed by the picture rule, it should extract the img inside.
    final imgInside = selectOne(element, 'img');
    return imgInside != null
        ? processImgElement(imgInside, doc)
        : element.cloneNode(true);
  } else if (tagName == 'source') {
    return processSourceElement(element, doc);
  }

  // Default case: return a clone
  return element.cloneNode(true);
}

/// Process an img element
Element processImgElement(Element element, Document doc) {
  // For img elements, check if it's a placeholder
  final src = element.getAttribute('src') ?? '';
  if (isBase64Placeholder(src) || isSvgDataUrl(src)) {
    // Try to find a better image in the parent
    final parent = element.parentElement;
    if (parent != null) {
      // Look for source elements with data-srcset
      final sourceElements = selectAll(parent, 'source');
      final filteredSources = <Element>[];

      for (final source in sourceElements) {
        if (source.hasAttribute('data-srcset') &&
            source.getAttribute('data-srcset') != '') {
          filteredSources.add(source);
        }
      }

      if (filteredSources.isNotEmpty) {
        // Create a new img element with the data-src
        final newImg = doc.createElement('img');
        final dataSrc = element.getAttribute('data-src');
        if (dataSrc != null && !isSvgDataUrl(dataSrc)) {
          newImg.setAttribute('src', dataSrc);
        }

        // Copy other attributes
        copyAttributesExcept(element, newImg, ['src']);

        return newImg;
      }
    }
  }

  // Return a clone of the img element
  return element.cloneNode(true);
}

/// Process a source element
Element processSourceElement(Element element, Document doc) {
  // For source elements, create a new img element
  final newImg = doc.createElement('img');

  // Get the srcset from the source
  final srcset = element.getAttribute('srcset');
  if (srcset != null) {
    applySrcsetToImage(srcset, newImg);
  }

  // Try to find a related img element to copy other attributes
  final parent = element.parentElement;
  if (parent != null) {
    final imgElements = selectAll(parent, 'img');
    final filteredImgElements = <Element>[];

    for (final img in imgElements) {
      final src = img.getAttribute('src') ?? '';
      if (!isBase64Placeholder(src) && !isSvgDataUrl(src) && src != '') {
        filteredImgElements.add(img);
      }
    }

    if (filteredImgElements.isNotEmpty) {
      copyAttributesExcept(filteredImgElements[0], newImg, ['src', 'srcset']);

      // If we still don't have a valid src, use the img's src
      if (!newImg.hasAttribute('src') ||
          !isValidImageUrl(newImg.getAttribute('src') ?? '')) {
        final imgSrc = filteredImgElements[0].getAttribute('src');
        if (imgSrc != null && isValidImageUrl(imgSrc)) {
          newImg.setAttribute('src', imgSrc);
        }
      }
    } else {
      // If no good img found, look for one with data-src
      final dataSrcImg = selectOne(parent, 'img[data-src]');
      if (dataSrcImg != null) {
        copyAttributesExcept(dataSrcImg, newImg, ['src', 'srcset']);

        // If we still don't have a valid src, use the data-src
        if (!newImg.hasAttribute('src') ||
            !isValidImageUrl(newImg.getAttribute('src') ?? '')) {
          final dataSrc = dataSrcImg.getAttribute('data-src');
          if (dataSrc != null && isValidImageUrl(dataSrc)) {
            newImg.setAttribute('src', dataSrc);
          }
        }
      }
    }
  }

  return newImg;
}

/// Extract the highest-resolution URL from a srcset attribute.
/// Markdown keeps a single src, so pick the largest candidate rather than the
/// first (which is usually the smallest).
/// Handles URLs that contain commas (e.g., Substack CDN URLs like
/// https://substackcdn.com/image/fetch/$s_!YemM!,w_424,c_limit,f_webp/...)
/// by parsing based on width/density descriptors rather than splitting on commas.
String? extractLargestUrlFromSrcset(String srcset) {
  if (srcset.trim().isEmpty) return null;

  final trimmed = srcset.trim();

  // Match srcset entries by finding URL + descriptor pairs.
  // Each entry ends with a width descriptor (e.g., "424w") or density descriptor (e.g., "2x").
  // The URL is everything before the whitespace that precedes the descriptor.
  // This handles URLs containing commas (which would break a simple comma-split).
  final entryPattern = RegExp(r'(.+?)\s+(\d+(?:\.\d+)?)[wx]');
  var lastIndex = 0;
  String? bestUrl;
  var bestSize = -1.0;

  for (final match in entryPattern.allMatches(trimmed)) {
    // Extract URL from this entry, trimming any leading comma+whitespace from previous entry
    var url = match[1]!.trim();
    if (lastIndex > 0) {
      // Remove leading comma separator from previous entry
      url = url.replaceFirst(RegExp(r'^,\s*'), '');
    }

    lastIndex = match.end;

    if (url.isEmpty) continue;

    // Skip SVG data URLs
    if (isSvgDataUrl(url)) continue;

    final size = double.parse(match[2]!);
    if (size > bestSize) {
      bestSize = size;
      bestUrl = url;
    }
  }

  if (bestUrl != null) return bestUrl;

  // Fallback: try extracting URL before first whitespace (for srcset with single entry and no descriptor)
  final urlMatch = urlPattern.firstMatch(trimmed);
  if (urlMatch != null && urlMatch[1] != null && !isSvgDataUrl(urlMatch[1]!)) {
    return urlMatch[1];
  }

  return null;
}

/// Select the best source element from a list of sources
/// based on media queries and srcset values
Element? selectBestSource(List<Element> sources) {
  if (sources.isEmpty) {
    return null;
  }

  // If only one source, return it
  if (sources.length == 1) {
    return sources[0];
  }

  // First, try to find a source without media queries (default)
  for (final source in sources) {
    if (!source.hasAttribute('media')) {
      return source;
    }
  }

  // If no default source, try to find the highest resolution source
  // by analyzing the srcset values
  Element? bestSource;
  var maxResolution = 0.0;

  for (final source in sources) {
    final srcset = source.getAttribute('srcset');
    if (srcset == null) continue;

    // Extract width and DPR from srcset
    final widthMatch = widthPattern.firstMatch(srcset);
    final dprMatch = dprPattern.firstMatch(srcset);

    if (widthMatch != null && widthMatch[1] != null) {
      final width = int.parse(widthMatch[1]!);
      final dpr = dprMatch != null && dprMatch[1] != null
          ? double.parse(dprMatch[1]!)
          : 1.0;

      // Calculate effective resolution (width * DPR)
      final resolution = width * dpr;

      if (resolution > maxResolution) {
        maxResolution = resolution;
        bestSource = source;
      }
    }
  }

  // If we found a source with resolution, return it
  if (bestSource != null) {
    return bestSource;
  }

  // If no resolution found, return the first source
  return sources[0];
}
