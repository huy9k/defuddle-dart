/// Hidden-element removal. Faithful port of `src/removals/hidden.ts`.
library;

import 'package:html/dom.dart';

import '../types.dart';
import '../utils.dart';
import '../utils/dom.dart';

void removeHiddenElements(Document doc, bool debug,
    [List<DebugRemoval>? debugRemovals]) {
  var count = 0;
  final elementsToRemove = <Element, String>{};

  // Check inline styles and CSS class-based hidden patterns.
  final hiddenStylePattern = RegExp(
      r'(?:^|;\s*)(?:display\s*:\s*none|visibility\s*:\s*hidden|opacity\s*:\s*0)(?:\s*;|\s*$)',
      caseSensitive: false);

  // Only use getComputedStyle in browser environments where it's meaningful.
  // In JSDOM/linkedom without stylesheets, it's extremely slow and unreliable.
  final defaultView = getWindow(doc);
  final isBrowser = defaultView != null;

  final allElements = doc.querySelectorAll('*');
  for (final element in allElements) {
    // Skip elements that contain math — sites like Wikipedia wrap MathML
    // in display:none spans for accessibility (the visible version is an
    // image/SVG fallback). We need to preserve these for math extraction.
    if (element.querySelector('math, [data-mathml], .katex-mathml') != null ||
        element.tagName.toLowerCase() == 'math') {
      continue;
    }

    // Check inline style for hidden patterns
    final style = element.getAttribute('style');
    if (style != null && hiddenStylePattern.hasMatch(style)) {
      final reason = style.contains('display')
          ? 'display:none'
          : style.contains('visibility')
              ? 'visibility:hidden'
              : 'opacity:0';
      elementsToRemove[element] = reason;
      count++;
      continue;
    }

    // Use getComputedStyle only in real browser environments
    if (isBrowser) {
      try {
        final computedStyle = getComputedStyle(element);
        var reason = '';
        if (computedStyle?.display == 'none') {
          reason = 'display:none';
        } else if (computedStyle?.visibility == 'hidden') {
          reason = 'visibility:hidden';
        } else if (computedStyle?.opacity == '0') {
          reason = 'opacity:0';
        }
        if (reason.isNotEmpty) {
          elementsToRemove[element] = reason;
          count++;
          continue;
        }
      } catch (e) {
        // ignore
      }
    }

    // Detect CSS framework hidden utilities (e.g. Tailwind's "hidden",
    // "sm:hidden", "not-machine:hidden")
    final className = element.getAttribute('class') ?? '';
    if (className.isNotEmpty) {
      final tokens = className.split(RegExp(r'\s+'));
      if (hasResponsiveShowClass(className)) continue;

      for (final token in tokens) {
        // empty:hidden only hides elements matching :empty.
        if (token.endsWith(':hidden') &&
            token.split(':').contains('empty') &&
            !matchesSafe(element, ':empty')) {
          continue;
        }

        // Match exact "hidden"/"invisible" and variant prefixes like
        // "sm:hidden", "lg:invisible". Skip Tailwind arbitrary variants
        // containing "[" (e.g. "[&_.class]:hidden", "group-[.state]:hidden")
        // — those are conditional state selectors, not unconditional hiding.
        final isExact = token == 'hidden' || token == 'invisible';
        final isVariant = !token.contains('[') &&
            (token.endsWith(':hidden') || token.endsWith(':invisible'));

        if (isExact || isVariant) {
          elementsToRemove[element] = 'class:$token';
          count++;
          break;
        }
      }
    }
  }

  // Batch remove all hidden elements
  elementsToRemove.forEach((el, reason) {
    if (debug && debugRemovals != null) {
      debugRemovals.add(DebugRemoval(
        step: 'removeHiddenElements',
        reason: reason,
        text: textPreview(el),
      ));
    }
    el.remove();
  });
  logDebug(debug, 'Removed hidden elements:', [count]);
}
