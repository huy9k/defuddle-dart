// ignore_for_file: constant_identifier_names, non_constant_identifier_names
/// Math extraction shared by the core and full builds. Faithful port of
/// `src/elements/math.base.ts`.
library;

import 'package:html/dom.dart';

import '../utils/dom.dart';
import '../utils/unicode_nfkc.dart';

/// Shared shape of an element-standardization rule, as declared by
/// `StandardizationRule` in `src/standardize.ts`. Lives here so every rules
/// module and `standardize.dart` can use one definition without a cycle.
typedef ElementRule = ({
  String selector,
  String element,
  String? fastCheck,
  Element Function(Element el, Document doc) transform,
});

class MathData {
  MathData({required this.mathml, required this.latex, required this.isBlock});

  final String mathml;
  final String? latex;
  final bool isBlock;
}

/// The document [node] belongs to (the browser `ownerDocument`).
Document? _ownerDocument(Node node) {
  Node current = node;
  while (true) {
    if (current is Document) return current;
    final parent = current.parentNode;
    if (parent == null) return null;
    current = parent;
  }
}

// --- MathJax CHTML (mjx-*) → MathML reconstruction -------------------------
//
// When MathJax v3 renders with the CHTML output and the page ships no
// assistive MathML, the original `<math>` is gone from the live DOM and the
// only math content left is the `mjx-*` render tree. That tree mirrors MathML
// closely — token tags (`mjx-mi`, `mjx-mo`, …) and structural tags
// (`mjx-mfrac`, `mjx-msub`, …) map back by stripping the `mjx-` prefix, glyphs
// live in `mjx-c`, and the rest are layout wrappers. We rebuild a `<math>` so
// the normal MathML→LaTeX path can take over.

// Math glyphs use the Mathematical Alphanumeric Symbols block (𝑧, 𝜎, …); NFKC
// folds them back to plain letters (z, σ). Invisible operators (function
// application, invisible times/separator) carry no LaTeX and are dropped.
final RegExp INVISIBLE_MATH_CHARS = RegExp('[\u2061\u2062\u2063\u2064]');

/// NFKC-fold mathematical alphanumerics, then drop invisible operators.
String normalizeMathGlyphs(String s) {
  final folded = StringBuffer();
  for (final rune in s.runes) {
    folded.write(mathAlphanumericNfkc[rune] ?? String.fromCharCode(rune));
  }
  return folded.toString().replaceAll(INVISIBLE_MATH_CHARS, '');
}

// Leaf token elements: their content is the (normalized) glyph text.
const Set<String> MJX_TOKEN_TAGS = {
  'mi', 'mo', 'mn', 'mtext', 'ms', 'mspace', 'mglyph', //
};
// Structural containers that map name-for-name and pass children through.
const Set<String> MJX_STRUCTURAL_TAGS = {
  'mrow', 'mstyle', 'mpadded', 'mphantom', 'menclose', 'merror', //
  'mtable', 'mtr', 'mtd', 'mlabeledtr',
};
// Layout-only artifacts that carry no math meaning.
const Set<String> MJX_DROP_TAGS = {
  'mjx-nstrut', 'mjx-dstrut', 'mjx-strut', 'mjx-line', 'mjx-spacer', //
  'mjx-break', 'mjx-mark',
};

Element? directChild(Element node, String tag) {
  for (final child in node.children) {
    if (child.tagName.toLowerCase() == tag) return child;
  }
  return null;
}

List<Node> flattenMjxChildren(Element? node, Document doc, [Element? skip]) {
  if (node == null) return [];
  final out = <Node>[];
  for (final child in node.children) {
    if (child == skip) continue;
    out.addAll(convertMjxNode(child, doc));
  }
  return out;
}

// Collapse a role's parts into a single MathML node (MathML scripts/fractions
// expect exactly one node per slot); wrap multiples in an mrow.
Node wrapParts(List<Node> parts, Document doc) {
  if (parts.length == 1) return parts[0];
  final mrow = doc.createElement('mrow');
  for (final p in parts) {
    mrow.appendChild(p);
  }
  return mrow;
}

Element buildEl(String name, List<Node> children, Document doc) {
  final el = doc.createElement(name);
  for (final c in children) {
    el.appendChild(c);
  }
  return el;
}

List<Node> convertMjxNode(Element node, Document doc) {
  final tag = node.tagName.toLowerCase();

  if (tag == 'mjx-c') {
    final text = normalizeMathGlyphs(node.text);
    return text.isNotEmpty ? [Text(text)] : [];
  }
  if (MJX_DROP_TAGS.contains(tag)) return [];
  if (!tag.startsWith('mjx-')) return [];

  final name = tag.substring(4); // strip 'mjx-'

  if (MJX_TOKEN_TAGS.contains(name)) {
    final text = normalizeMathGlyphs(node.text);
    // Drop tokens left empty after stripping invisible operators.
    if (text.isEmpty && name != 'mspace') return [];
    final el = doc.createElement(name);
    if (text.isNotEmpty) el.text = text;
    return [el];
  }

  if (MJX_STRUCTURAL_TAGS.contains(name)) {
    return [buildEl(name, flattenMjxChildren(node, doc), doc)];
  }

  switch (name) {
    case 'mfrac':
      {
        final num =
            wrapParts(flattenMjxChildren(selectOne(node, 'mjx-num'), doc), doc);
        final den =
            wrapParts(flattenMjxChildren(selectOne(node, 'mjx-den'), doc), doc);
        return [
          buildEl('mfrac', [num, den], doc)
        ];
      }
    case 'msqrt':
      {
        // The radicand sits in mjx-box; mjx-surd holds the √ glyph (implicit in MathML).
        final box = selectOne(node, 'mjx-box');
        return [buildEl('msqrt', flattenMjxChildren(box ?? node, doc), doc)];
      }
    case 'msub':
    case 'msup':
      {
        final script = directChild(node, 'mjx-script');
        final base = wrapParts(flattenMjxChildren(node, doc, script), doc);
        final sup = wrapParts(flattenMjxChildren(script, doc), doc);
        return [
          buildEl(name, [base, sup], doc)
        ];
      }
    case 'msubsup':
      {
        final script = directChild(node, 'mjx-script');
        final base = wrapParts(flattenMjxChildren(node, doc, script), doc);
        // CHTML stacks the script as [sup, sub] (top→bottom); MathML msubsup
        // expects [base, sub, sup], so the script parts are reversed.
        final parts = flattenMjxChildren(script, doc);
        final sub = parts.length > 1
            ? parts[parts.length - 1]
            : (parts.isNotEmpty ? parts[0] : doc.createElement('mrow'));
        final sup = parts.length > 1 ? parts[0] : doc.createElement('mrow');
        return [
          buildEl('msubsup', [base, sub, sup], doc)
        ];
      }
    case 'munder':
    case 'mover':
    case 'munderover':
      {
        // CHTML lays limits out as [over?, box[ munder[ base, under? ] ]];
        // read the role wrappers directly and emit MathML order.
        final base = wrapParts(
            flattenMjxChildren(selectOne(node, 'mjx-base'), doc), doc);
        final under = selectOne(node, 'mjx-under');
        final over = selectOne(node, 'mjx-over');
        if (name == 'munder') {
          return [
            buildEl('munder',
                [base, wrapParts(flattenMjxChildren(under, doc), doc)], doc)
          ];
        }
        if (name == 'mover') {
          return [
            buildEl('mover',
                [base, wrapParts(flattenMjxChildren(over, doc), doc)], doc)
          ];
        }
        return [
          buildEl(
              'munderover',
              [
                base,
                wrapParts(flattenMjxChildren(under, doc), doc),
                wrapParts(flattenMjxChildren(over, doc), doc),
              ],
              doc)
        ];
      }
    default:
      // Layout wrapper (mjx-frac, mjx-num, mjx-box, mjx-script, …): transparent.
      return flattenMjxChildren(node, doc);
  }
}

/// Rebuild a `<math>` element from a MathJax CHTML `mjx-math` render tree.
/// Returns null when there is nothing to recover (e.g. an unrendered
/// `mjx-lazy` placeholder).
MathData? reconstructMathMLFromMjx(Element mjxMath, Document doc) {
  final math = doc.createElement('math');
  math.setAttribute('xmlns', 'http://www.w3.org/1998/Math/MathML');

  for (final child in mjxMath.children) {
    for (final n in convertMjxNode(child, doc)) {
      math.appendChild(n);
    }
  }

  if (math.nodes.isEmpty) return null;

  final isBlock = mjxMath.getAttribute('display') == 'true';
  if (isBlock) math.setAttribute('display', 'block');

  return MathData(mathml: math.outerHTML, latex: null, isBlock: isBlock);
}

/// Flatten a tagged single equation (`\tag{…}`) back into an inline expression.
///
/// MathJax renders `equation \tag{x}` as an `<mtable>` whose only row is an
/// `<mlabeledtr>`: the first `<mtd>` holds the `(x)` label, the rest holds the
/// equation. MathML Core dropped `mlabeledtr`, so native MathML renderers (e.g.
/// Obsidian's reader) can't lay the table out and collapse the whole equation
/// into a vertical stack. It also breaks the MathML→LaTeX conversion, which
/// emits a bogus `\begin{matrix}` wrapping the label and the equation together.
///
/// Unwrap the table into the equation content with the label appended on the
/// right, so it renders horizontally everywhere. Multi-row tables (genuine
/// aligned systems) are left untouched.
void flattenTaggedEquationTables(Element mathEl) {
  final tables = selectAll(mathEl, 'mtable');
  for (final table in tables) {
    final rows = table.children.where((child) {
      final name = child.tagName.toLowerCase();
      return name == 'mtr' || name == 'mlabeledtr';
    }).toList();
    if (rows.length != 1) continue;

    final row = rows[0];
    if (row.tagName.toLowerCase() != 'mlabeledtr') continue;

    final cells = row.children
        .where((child) => child.tagName.toLowerCase() == 'mtd')
        .toList();
    if (cells.length < 2) continue;

    // In an mlabeledtr the first cell is the equation number/label; the
    // remaining cells are the equation itself.
    final labelCell = cells[0];
    final contentCells = cells.sublist(1);
    final replacement = Element.tag('mrow');

    for (final cell in contentCells) {
      while (cell.firstChild != null) {
        replacement.appendChild(cell.firstChild!);
      }
    }

    if (labelCell.nodes.isNotEmpty) {
      final spacer = Element.tag('mspace');
      spacer.setAttribute('width', '2em');
      replacement.appendChild(spacer);
      while (labelCell.firstChild != null) {
        replacement.appendChild(labelCell.firstChild!);
      }
    }

    if (table.parentNode != null) table.replaceWith(replacement);
  }
}

/// Clone a math element, flatten tagged-equation tables, and serialize it.
String serializeNormalizedMathML(Element mathEl) {
  final clone = mathEl.cloneNode(true);
  flattenTaggedEquationTables(clone);
  return clone.outerHTML;
}

MathData? getMathMLFromElement(Element el) {
  // 1. Direct MathML content
  if (el.tagName.toLowerCase() == 'math') {
    final isBlock = el.getAttribute('display') == 'block';
    return MathData(
      mathml: serializeNormalizedMathML(el),
      latex: el.getAttribute('alttext'),
      isBlock: isBlock,
    );
  }

  // 2. MathML in data-mathml attribute
  final mathmlStr = el.getAttribute('data-mathml');
  if (mathmlStr != null && mathmlStr.isNotEmpty) {
    final doc = _ownerDocument(el) ?? Document();
    final fragment = parseHTML(doc, mathmlStr);
    final mathElement = selectOne(fragment, 'math');
    if (mathElement != null) {
      final isBlock = mathElement.getAttribute('display') == 'block';
      return MathData(
        mathml: serializeNormalizedMathML(mathElement),
        latex: mathElement.getAttribute('alttext'),
        isBlock: isBlock,
      );
    }
  }

  // 3. MathJax assistive MathML
  final assistiveMmlContainer =
      selectOne(el, '.MJX_Assistive_MathML, mjx-assistive-mml');

  if (assistiveMmlContainer != null) {
    final mathElement = selectOne(assistiveMmlContainer, 'math');

    if (mathElement != null) {
      // Check both the math element and container for display mode
      final mathDisplayAttr = mathElement.getAttribute('display');
      final containerDisplayAttr =
          assistiveMmlContainer.getAttribute('display');
      final isBlock =
          mathDisplayAttr == 'block' || containerDisplayAttr == 'block';

      return MathData(
        mathml: serializeNormalizedMathML(mathElement),
        latex: mathElement.getAttribute('alttext'),
        isBlock: isBlock,
      );
    }
  }

  // 4. KaTeX MathML
  final katexMathml = selectOne(el, '.katex-mathml math');
  if (katexMathml != null) {
    return MathData(
      mathml: serializeNormalizedMathML(katexMathml),
      latex: null, // We'll get LaTeX separately for KaTeX
      isBlock: false, // We'll determine this from container
    );
  }

  // 5. MathJax v3 CHTML render tree (no assistive MathML / annotation) —
  // reconstruct MathML from the mjx-* tree. Unrendered mjx-lazy placeholders
  // have no mjx-math and fall through to null (the formula is simply dropped).
  final mjxMath =
      el.tagName.toLowerCase() == 'mjx-math' ? el : selectOne(el, 'mjx-math');
  if (mjxMath != null) {
    final doc = _ownerDocument(el) ?? Document();
    final reconstructed = reconstructMathMLFromMjx(mjxMath, doc);
    if (reconstructed != null) return reconstructed;
  }

  return null;
}

String? getBasicLatexFromElement(Element el) {
  // Direct data-latex attribute
  final dataLatex = el.getAttribute('data-latex');
  if (dataLatex != null && dataLatex.isNotEmpty) {
    return dataLatex;
  }
  final dataMath = el.getAttribute('data-math');
  if (dataMath != null && dataMath.isNotEmpty) {
    return dataMath;
  }
  final parentElement = el.parentElement;
  final parentDataEntry =
      parentElement != null && parentElement.classes.contains('hurmet-tex')
          ? parentElement.getAttribute('data-entry')
          : null;
  if (parentDataEntry != null && parentDataEntry.isNotEmpty) {
    return parentDataEntry;
  }

  // WordPress LaTeX images
  if (el.tagName.toLowerCase() == 'img' && el.classes.contains('latex')) {
    // Try alt text first as it's cleaner
    final altLatex = el.getAttribute('alt');
    if (altLatex != null && altLatex.isNotEmpty) {
      return altLatex;
    }

    // Fallback to extracting from URL
    final src = el.getAttribute('src');
    if (src != null) {
      final match = RegExp(r'latex\.php\?latex=([^&]+)').firstMatch(src);
      if (match != null) {
        try {
          return Uri.decodeComponent(match[1]!)
              .replaceAll('+', ' ') // Replace + with spaces
              .replaceAll('%5C', '\\'); // Fix escaped backslashes
        } catch (_) {
          // Malformed percent-encoding; fall through to the other formats.
        }
      }
    }
  }

  // LaTeX in annotation
  final annotation = selectOne(el, 'annotation[encoding="application/x-tex"]');
  if (annotation != null && annotation.text.isNotEmpty) {
    return annotation.text.trim();
  }

  // KaTeX formats
  if (matchesSafe(el, '.katex')) {
    final katexAnnotation =
        selectOne(el, '.katex-mathml annotation[encoding="application/x-tex"]');
    if (katexAnnotation != null && katexAnnotation.text.isNotEmpty) {
      return katexAnnotation.text.trim();
    }
  }

  // MathJax scripts
  if (matchesSafe(el, 'script[type="math/tex"]') ||
      matchesSafe(el, 'script[type="math/tex; mode=display"]')) {
    return el.text.trim().isNotEmpty ? el.text.trim() : null;
  }

  // Check for sibling script element
  if (parentElement != null) {
    final siblingScript = selectOne(parentElement,
        'script[type="math/tex"], script[type="math/tex; mode=display"]');
    if (siblingScript != null) {
      return siblingScript.text.trim().isNotEmpty
          ? siblingScript.text.trim()
          : null;
    }
  }

  // For <math> elements, textContent gives clean Unicode (e.g. "f′", "a~")
  // Only safe for <math> — other containers (mjx-container, .katex) have garbage textContent
  if (el.tagName.toLowerCase() == 'math' && el.text.trim().isNotEmpty) {
    return el.text.trim();
  }

  // Fallback to alt text only
  return el.getAttribute('alt');
}

bool isBlockDisplay(Element el) {
  // Check explicit display attribute
  final displayAttr = el.getAttribute('display');
  if (displayAttr == 'block') {
    return true;
  }

  // Check common class names
  final classNames = getClassName(el).toLowerCase();
  if (classNames.contains('display') || classNames.contains('block')) {
    return true;
  }

  // Check container classes
  final container = closestElementOf(
      el, '.katex-display, .MathJax_Display, [data-display="block"]');
  if (container != null) {
    return true;
  }

  // Check if preceded by block element
  final prevElement = el.previousElementSibling;
  if (prevElement != null && prevElement.tagName.toLowerCase() == 'p') {
    return true;
  }

  // Check specific formats
  if (matchesSafe(el, '.mwe-math-fallback-image-display')) {
    return true;
  }

  // Check KaTeX display mode
  if (matchesSafe(el, '.katex')) {
    // KaTeX elements are inline by default
    // Only block if explicitly marked as display
    return closestElementOf(el, '.katex-display') != null;
  }

  // Check MathJax v3 display attribute
  if (el.hasAttribute('display')) {
    return el.getAttribute('display') == 'true';
  }

  // Check MathJax script display attribute
  if (matchesSafe(el, 'script[type="math/tex; mode=display"]')) {
    return true;
  }

  // Check parent container display attribute
  final parentContainer = closestElementOf(el, '[display]');
  if (parentContainer != null) {
    return parentContainer.getAttribute('display') == 'true';
  }

  return false;
}

// Cheap presence check before running the full mathSelectors scan.
// Must remain a subset of mathSelectors — every selector here should also appear there.
const String mathFastCheck =
    'math, mjx-container, .MathJax, .katex, img.latex, [data-math], [data-latex], script[type^="math/"]';

// Shared selector for math elements
final String mathSelectors = [
  // WordPress LaTeX images
  'img.latex[src*="latex.php"]',

  // MathJax elements (v2 and v3)
  'span.MathJax',
  'mjx-container',
  'script[type="math/tex"]',
  'script[type="math/tex; mode=display"]',
  '.MathJax_Preview + script[type="math/tex"]',
  '.MathJax_Display',
  '.MathJax_SVG',
  '.MathJax_MathML',

  // MediaWiki math elements
  '.mwe-math-element',
  '.mwe-math-fallback-image-inline',
  '.mwe-math-fallback-image-display',
  '.mwe-math-mathml-inline',
  '.mwe-math-mathml-display',

  // KaTeX elements
  '.katex',
  '.katex-display',
  '.katex-mathml',
  '.katex-html',
  '[data-katex]',
  'script[type="math/katex"]',

  // Generic math elements and other formats
  'math',
  '[data-math]',
  '[data-latex]',
  '[data-tex]',
  'script[type^="math/"]',
  'annotation[encoding="application/x-tex"]',
].join(',');

// Precompiled regexes for named query parameters used by LaTeX rendering services.
// latex/tex/eq/math = generic; chl = Google Charts
final List<RegExp> LATEX_PARAM_REGEXES = ['latex', 'chl', 'tex', 'eq', 'math']
    .map((param) => RegExp('[?&]$param=([^&#]+)', caseSensitive: false))
    .toList();
final RegExp LOOKS_LIKE_LATEX_RE = RegExp(r'\\[a-zA-Z]{2,}');

/// Extract LaTeX from an image src URL by detecting URL-encoded LaTeX commands.
/// Works with any LaTeX rendering service without hardcoding domain names.
String? extractLatexFromImageSrc(String src) {
  // Try named query parameters
  for (final re in LATEX_PARAM_REGEXES) {
    final match = re.firstMatch(src);
    if (match != null) {
      final latex = decodeLatex(match[1]!);
      if (latex != null) return latex;
    }
  }

  // Try the full query string as bare LaTeX (e.g. CodeCogs, mimeTeX)
  final queryMatch = RegExp(r'\?([^#]+)').firstMatch(src);
  if (queryMatch != null) {
    final latex = decodeLatex(queryMatch[1]!);
    if (latex != null) return latex;
  }

  // Try URL path segments containing encoded LaTeX
  final pathPart = src.split('?')[0];
  final segments = pathPart.split('/');
  for (var i = segments.length - 1; i >= 0; i--) {
    if (RegExp(r'%5[Cc]').hasMatch(segments[i])) {
      final latex = decodeLatex(segments[i]);
      if (latex != null) return latex;
    }
  }

  return null;
}

/// Decode a URL-encoded string and return it if it contains a LaTeX command.
String? decodeLatex(String raw) {
  try {
    final decoded = Uri.decodeComponent(raw.replaceAll('+', ' '));
    return LOOKS_LIKE_LATEX_RE.hasMatch(decoded) ? decoded : null;
  } catch (_) {
    return null;
  }
}

/// Check whether the document includes a MathJax or KaTeX library script.
/// This is used as a gate so we only scan for raw `$`-delimited LaTeX on
/// pages that are known to use a math rendering library.
bool hasMathLibrary(Document doc) {
  // Check for MathJax/KaTeX script src
  final scripts = doc.querySelectorAll('script[src]');
  for (final s in scripts) {
    final src = (s.getAttribute('src') ?? '').toLowerCase();
    if (src.contains('mathjax') || src.contains('katex')) return true;
  }
  // Check for MathJax config objects
  final inlineScripts = doc.querySelectorAll('script:not([src])');
  for (final s in inlineScripts) {
    final text = s.text;
    if (RegExp(r'MathJax\s*[.=]').hasMatch(text) ||
        RegExp('katex', caseSensitive: false).hasMatch(text)) {
      return true;
    }
  }
  return false;
}

// Combined regex for LaTeX delimiters. Ordered so longer/greedier
// delimiters match first: $$…$$, \[…\], $…$, \(…\).
final RegExp LATEX_DELIM_RE = RegExp(
  r'\$\$([\s\S]+?)\$\$'
  r'|\\\[([\s\S]+?)\\\]'
  r'|\$([^\s$][^$]*[^\s$]|[^\s$])\$'
  r'|\\\(([\s\S]+?)\\\)',
);

final RegExp LATEX_CMD_RE = RegExp(r'\\[a-zA-Z]');
final RegExp LATEX_STRUCT_RE = RegExp(r'[_^{}]');

bool containsLatexCommand(String s) =>
    LATEX_CMD_RE.hasMatch(s) || LATEX_STRUCT_RE.hasMatch(s);

const Set<String> RAW_LATEX_SKIP_TAGS = {
  'PRE', 'CODE', 'SCRIPT', 'STYLE', 'MATH', 'SVG', 'TEXTAREA', //
};

/// One piece of a text node split around LaTeX delimiters: either a literal
/// run ([text] is set) or a math span ([latex] is set).
class LatexPart {
  LatexPart.text(this.text)
      : latex = null,
        isBlock = false;
  LatexPart.math(this.latex, this.isBlock) : text = null;

  final String? text;
  final String? latex;
  bool isBlock;
}

/// Scan text nodes inside [element] for raw LaTeX delimiters (`$...$`,
/// `$$...$$`, `\(...\)`, `\[...\]`) and wrap each match in a `<math>`
/// element so the existing math pipeline can process them.
///
/// Only runs when a MathJax or KaTeX script tag is present in the document,
/// to avoid false positives on pages that use `$` for currency.
void wrapRawLatexDelimiters(Element element, Document doc) {
  if (!hasMathLibrary(doc)) return;

  // Skip if the page already has rendered math elements — the normal
  // math pipeline will handle those.
  if (selectOne(element, mathFastCheck) != null) return;

  final textNodes = <Text>[];

  void walk(Node node) {
    if (node is Element && RAW_LATEX_SKIP_TAGS.contains(node.tagName)) return;
    if (node is Text) {
      textNodes.add(node);
    } else {
      for (final child in node.nodes.toList()) {
        walk(child);
      }
    }
  }

  walk(element);

  for (final textNode in textNodes) {
    final text = textNode.text;
    if (!text.contains(r'$') &&
        !text.contains(r'\(') &&
        !text.contains(r'\[')) {
      continue;
    }

    // First pass: collect all valid LaTeX matches (block display TBD)
    final parts = <LatexPart>[];
    var lastIndex = 0;
    var hasBlockMath = false;

    for (final match in LATEX_DELIM_RE.allMatches(text)) {
      // Groups: 1=$$…$$, 2=\[…\], 3=$…$, 4=\(…\)
      final blockContent = match[1] ?? match[2];
      final inlineContent = match[3] ?? match[4];
      final isBlock = blockContent != null;
      final latex = (blockContent ?? inlineContent)!.trim();
      // Backslash delimiters (\[…\], \(…\)) are unambiguous math markers.
      // Dollar delimiters need the heuristic to avoid matching currency.
      final isBackslashDelim = match[2] != null || match[4] != null;
      if (!isBackslashDelim && !containsLatexCommand(latex)) continue;

      if (lastIndex < match.start) {
        parts.add(LatexPart.text(text.substring(lastIndex, match.start)));
      }
      if (isBlock) hasBlockMath = true;
      parts.add(LatexPart.math(latex, isBlock));
      lastIndex = match.end;
    }

    if (parts.isEmpty) continue;
    if (lastIndex < text.length) {
      parts.add(LatexPart.text(text.substring(lastIndex)));
    }

    // Determine if $$...$$ should be forced inline: block only when
    // the text node is the sole content of its parent paragraph.
    if (hasBlockMath) {
      final hasSurroundingText =
          parts.any((p) => p.text != null && p.text!.trim().isNotEmpty);
      final parent = textNode.parentElement;
      final parentHasOtherContent = parent != null &&
          parent.nodes.any((n) =>
              n != textNode &&
              ((n is Text && n.text.trim().isNotEmpty) || n is Element));

      if (hasSurroundingText || parentHasOtherContent) {
        for (final part in parts) {
          if (part.text == null) part.isBlock = false;
        }
      }
    }

    final frag = DocumentFragment();
    for (final part in parts) {
      if (part.text != null) {
        frag.appendChild(Text(part.text!));
      } else {
        final mathEl = doc.createElement('math');
        mathEl.setAttribute('xmlns', 'http://www.w3.org/1998/Math/MathML');
        mathEl.setAttribute('display', part.isBlock ? 'block' : 'inline');
        mathEl.setAttribute('data-latex', part.latex!);
        mathEl.text = part.latex!;
        frag.appendChild(mathEl);
      }
    }
    final parentNode = textNode.parentNode;
    if (parentNode != null) {
      while (frag.nodes.isNotEmpty) {
        parentNode.insertBefore(frag.nodes.first, textNode);
      }
      textNode.remove();
    }
  }
}

// --- Shared rule construction for the core and full builds -------------------
//
// The builds differ only in how they find LaTeX and whether LaTeX-only math
// can be converted to MathML; math.core and math.full supply those pieces.

typedef LatexToMathML = Element? Function(
    String latex, bool isBlock, Document doc);

Element createMathElement(
  MathData? mathData,
  String? latex,
  bool isBlock,
  Document doc, [
  LatexToMathML? latexToMathML,
]) {
  final cleanMathEl = doc.createElement('math');

  cleanMathEl.setAttribute('xmlns', 'http://www.w3.org/1998/Math/MathML');
  cleanMathEl.setAttribute('display', isBlock ? 'block' : 'inline');
  cleanMathEl.setAttribute('data-latex', latex ?? '');

  // First try to use existing MathML content
  if (mathData != null && mathData.mathml.isNotEmpty) {
    final fragment = parseHTML(doc, mathData.mathml);
    final mathContent = selectOne(fragment, 'math');
    if (mathContent != null) {
      transferContent(mathContent, cleanMathEl);
    }
  }
  // If no MathML but we have LaTeX, convert it when possible or keep it as text
  else if (latex != null && latex.isNotEmpty) {
    final mathContent = latexToMathML?.call(latex, isBlock, doc);
    if (mathContent != null) {
      transferContent(mathContent, cleanMathEl);
    } else {
      cleanMathEl.text = latex;
    }
  }

  return cleanMathEl;
}

const String MATH_SCRIPT_CLEANUP_SELECTOR =
    'script[type^="math/"], .MathJax_Preview, '
    'script[type="text/javascript"][src*="mathjax"], '
    'script[type="text/javascript"][src*="katex"]';

List<ElementRule> createMathRules(
  String? Function(Element el) getLatex, {
  LatexToMathML? latexToMathML,
}) =>
    [
      (
        selector: mathSelectors,
        element: 'math',
        fastCheck: mathFastCheck,
        transform: (el, doc) {
          final mathData = getMathMLFromElement(el);
          final latex = getLatex(el);
          final isBlock = isBlockDisplay(el);
          // Create nodes in the element's own document; the pipeline passes the
          // original document while standardizing a clone.
          final cleanMathEl = createMathElement(mathData, latex, isBlock,
              _ownerDocument(el) ?? doc, latexToMathML);

          // Clean up any associated math scripts after we've extracted their content.
          // Skip when el itself is a math script — it will be replaced by the
          // caller, and removing siblings here would destroy unprocessed scripts.
          final parentElement = el.parentElement;
          if (parentElement != null &&
              !matchesSafe(el, 'script[type^="math/"]')) {
            for (final script
                in selectAll(parentElement, MATH_SCRIPT_CLEANUP_SELECTOR)
                    .toList()) {
              script.remove();
            }
          }

          return cleanMathEl;
        },
      ),
    ];
