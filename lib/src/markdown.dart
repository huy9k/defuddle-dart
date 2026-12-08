/// HTML → Markdown conversion.
///
/// Port of `src/markdown.ts`. Upstream drives the JS `turndown` library; this
/// file reimplements `toMarkdown` / `createMarkdownContent` as a serializer over
/// `package:html`, reproducing turndown's default rules as customized upstream
/// (headings, lists, code blocks, tables, blockquotes, links, images, emphasis,
/// horizontal rules) plus every custom rule in the original.
library;

import 'dart:math' as math;

import 'package:html/dom.dart';

import 'types.dart';
import 'utils/code_fences.dart';
import 'utils/dom.dart';
import 'utils/mathml_to_latex.dart';

// --- Exported type helpers (were GenericElement in TypeScript) ---------------

/// True when [node] is an element, mirroring `isGenericElement`.
bool isGenericElement(Object? node) => node is Element;

/// Casts [node] to an element, mirroring `asGenericElement`.
Element asGenericElement(Object? node) => node as Element;

// --- Constants ---------------------------------------------------------------

// A task list item starts with its checkbox, directly or inside a loose item's
// first paragraph. The task-list-item class doesn't survive the attribute strip,
// so the position is what marks it.
final RegExp _listMarkerRe = RegExp(r'^\s*(?:[-*+]|\d+[.)])\s');
final RegExp _cellOneLineRe =
    RegExp(r'```[\s\S]*?```|\$\$[\s\S]*?\$\$|\$(?=\S)(?:[^$]*?\S)?\$(?!\d)');
final RegExp _widthDescriptorRe = RegExp(r'^(\d+)w,?$');
final RegExp _densityDescriptorRe = RegExp(r'^\d+(?:\.\d+)?x,?$');

// MathML element names, used to detect whether a `<math>` has real MathML to
// fall back on (vs. only a rendered-text annotation).
const Set<String> _mathmlNodeNames = {
  'annotation',
  'maction',
  'math',
  'menclose',
  'merror',
  'mfenced',
  'mfrac',
  'mi',
  'mmultiscripts',
  'mn',
  'mo',
  'mover',
  'mpadded',
  'mphantom',
  'mprescripts',
  'mroot',
  'mrow',
  'ms',
  'mspace',
  'msqrt',
  'mstyle',
  'msub',
  'msubsup',
  'msup',
  'mtable',
  'mtd',
  'mtext',
  'mtr',
  'munder',
  'munderover',
  'none',
  'semantics',
};

// MathML elements whose structure can't be faithfully represented by a flat
// rendered-text data-latex/alttext, so we prefer converting the MathML instead.
const Set<String> _complexMathmlNodeNames = {
  'menclose',
  'mfrac',
  'mmultiscripts',
  'mover',
  'mroot',
  'msqrt',
  'msub',
  'msubsup',
  'msup',
  'mtable',
  'mtd',
  'mtr',
  'munder',
  'munderover',
};

// A run of blockquote lines carrying nothing but `>` markers and whitespace,
// including the trailing-space hard break Turndown emits for a paragraph whose
// only content is a `<br>`. Keeps the first line of each run and drops the rest.
final RegExp _blankQuoteLineRun =
    RegExp(r'^([ \t]*>[ \t>]*)(?:\n[ \t]*>[ \t>]*)+$', multiLine: true);

const Set<String> _voidElements = {
  'area',
  'base',
  'br',
  'col',
  'embed',
  'hr',
  'img',
  'input',
  'link',
  'meta',
  'param',
  'source',
  'track',
  'wbr',
};

// Invalid CommonMark names expose the tag as Markdown text.
final RegExp _htmlTagName = RegExp(r'^[A-Za-z][A-Za-z0-9-]*$');
final RegExp _htmlAttributeName = RegExp(r'^[A-Za-z_:][A-Za-z0-9_.:-]*$');

// Replace raw-text elements so character references are decoded.
const Map<String, String> _rawTextReplacements = {
  'xmp': 'pre',
  'plaintext': 'pre'
};
const Set<String> _hiddenRawTextElements = {'noembed', 'noframes'};

// Inline HTML still parses Markdown; blank lines end HTML blocks.
final RegExp _markdownUnsafeChars = RegExp(r'''[\n\r&<>"'`\\\[\]]''');

final RegExp _literalMathCommand = RegExp(
  r'\\(?:text[a-z]*|mbox|hbox|vbox|verb|url|href|operatorname|tag|label|ref|eqref)(?![a-z])',
  caseSensitive: false,
);

// Turndown's block / void / meaningful-when-blank tag vocabularies.
const Set<String> _blockTags = {
  'ADDRESS',
  'ARTICLE',
  'ASIDE',
  'AUDIO',
  'BLOCKQUOTE',
  'BODY',
  'CANVAS',
  'CENTER',
  'DD',
  'DIR',
  'DIV',
  'DL',
  'DT',
  'FIELDSET',
  'FIGCAPTION',
  'FIGURE',
  'FOOTER',
  'FORM',
  'FRAMESET',
  'H1',
  'H2',
  'H3',
  'H4',
  'H5',
  'H6',
  'HEADER',
  'HGROUP',
  'HR',
  'HTML',
  'ISINDEX',
  'LI',
  'MAIN',
  'MENU',
  'NAV',
  'NOFRAMES',
  'NOSCRIPT',
  'OL',
  'OUTPUT',
  'P',
  'PRE',
  'SECTION',
  'TABLE',
  'TBODY',
  'TD',
  'TFOOT',
  'TH',
  'THEAD',
  'TR',
  'UL',
};

const Set<String> _voidTags = {
  'AREA',
  'BASE',
  'BR',
  'COL',
  'COMMAND',
  'EMBED',
  'HR',
  'IMG',
  'INPUT',
  'KEYGEN',
  'LINK',
  'META',
  'PARAM',
  'SOURCE',
  'TRACK',
  'WBR',
};

const Set<String> _meaningfulWhenBlankTags = {
  'A',
  'TABLE',
  'THEAD',
  'TBODY',
  'TFOOT',
  'TH',
  'TD',
  'IFRAME',
  'SCRIPT',
  'AUDIO',
  'VIDEO',
};

// --- Small helpers -----------------------------------------------------------

String _repeat(String character, int count) =>
    List<String>.filled(count, character).join();

String _trimLeadingNewlines(String string) =>
    string.replaceFirst(RegExp(r'^\n*'), '');

String _trimTrailingNewlines(String string) {
  var indexEnd = string.length;
  while (indexEnd > 0 && string[indexEnd - 1] == '\n') {
    indexEnd--;
  }
  return string.substring(0, indexEnd);
}

String _textContent(Node? node) => node == null ? '' : (node.text ?? '');

bool _isBlockElement(Node node) =>
    node is Element && _blockTags.contains(node.tagName);

bool _tagIs(Node node, String name) =>
    node is Element && node.tagName.toLowerCase() == name;

bool _tagIn(Node node, List<String> names) =>
    node is Element && names.contains(node.tagName.toLowerCase());

bool _isCodeNode(Node node) {
  Node? current = node;
  while (current != null) {
    if (current is Element && current.tagName == 'CODE') return true;
    current = current.parentNode;
  }
  return false;
}

bool _isPreOrCode(Element node) =>
    node.tagName == 'PRE' || node.tagName == 'CODE';

bool _hasTag(Element element, Set<String> tags) => tags
    .any((tag) => element.getElementsByTagName(tag.toLowerCase()).isNotEmpty);

bool _isBlankElement(Element node) {
  return !_voidTags.contains(node.tagName) &&
      !_meaningfulWhenBlankTags.contains(node.tagName) &&
      RegExp(r'^\s*$', caseSensitive: false).hasMatch(_textContent(node)) &&
      !_hasTag(node, _voidTags) &&
      !_hasTag(node, _meaningfulWhenBlankTags);
}

class _Edges {
  _Edges(this.leading, this.leadingAscii, this.leadingNonAscii, this.trailing,
      this.trailingNonAscii, this.trailingAscii);

  final String leading;
  final String leadingAscii;
  final String leadingNonAscii;
  final String trailing;
  final String trailingNonAscii;
  final String trailingAscii;
}

final RegExp _edgeWhitespaceRe = RegExp(
  r'^(([ \t\r\n]*)(\s*))(?:(?=\S)[\s\S]*\S)?((\s*?)([ \t\r\n]*))$',
);

_Edges _edgeWhitespace(String string) {
  final m = _edgeWhitespaceRe.firstMatch(string);
  if (m == null) {
    return _Edges('', '', '', '', '', '');
  }
  return _Edges(
    m[1] ?? '',
    m[2] ?? '',
    m[3] ?? '',
    m[4] ?? '',
    m[5] ?? '',
    m[6] ?? '',
  );
}

String _escapeEntityLike(String value) => value.replaceAllMapped(
      RegExp(r'&(?=#\d+;|#x[\da-f]+;|[a-z][\da-z]*;)', caseSensitive: false),
      (_) => '&amp;',
    );

String _formatMarkdownLinkDestination(String href) {
  if (isDangerousUrl(href)) return '';
  var result = _escapeEntityLike(href).replaceAll('\\', '\\\\');
  result = result.replaceAllMapped(
    RegExp(r'[<>\u0000-\u001f\u007f]'),
    (m) => Uri.encodeComponent(m[0]!),
  );
  if (!RegExp(r'\s').hasMatch(result)) {
    return result.replaceAllMapped(RegExp(r'([()])'), (m) => '\\${m[1]}');
  }
  return '<$result>';
}

String _formatMarkdownLinkTitle(String? title) {
  if (title == null || title.isEmpty) return '';
  final cleaned = escapeHtml(title.replaceAll(RegExp(r'[\r\n]+'), ' '))
      .replaceAll('\\', '\\\\');
  return ' "$cleaned"';
}

String _formatFootnoteId(String id) => id.toLowerCase().replaceAllMapped(
      RegExp(r'[^a-z0-9_-]'),
      (m) => '%${m[0]!.codeUnitAt(0).toRadixString(16).padLeft(4, '0')}',
    );

String _decodeFragment(String fragment) {
  try {
    return Uri.decodeComponent(fragment);
  } catch (_) {
    return fragment;
  }
}

int _longestBacktickRun(String code) {
  var size = 0;
  for (final match in RegExp(r'`+').allMatches(code)) {
    size = math.max(size, match[0]!.length);
  }
  return size;
}

String _formatFencedCode(String code, [String language = '']) {
  final cleanCode = code.trim();
  final safeLanguage =
      language.trim().split(RegExp(r'\s')).first.replaceAll('`', '');
  // Table cells flatten fences into code spans, so count every backtick run.
  final fence = _repeat('`', math.max(3, _longestBacktickRun(cleanCode) + 1));
  return '\n$fence$safeLanguage\n$cleanCode\n$fence\n';
}

String _formatCodeSpan(String code) {
  final text = code.replaceAllMapped(RegExp(r'\s*\n\s*'), (_) => ' ').trim();
  final fence = _repeat('`', _longestBacktickRun(text) + 1);
  return '$fence $text $fence';
}

String _formatMath(String latex, bool block) {
  // Markdown without math support still parses HTML and links inside $...$.
  final tag = block
      ? RegExp(r'<(?=[!?/]|[a-z][a-z0-9-]*(?:[\s/>]|$)|[a-z][a-z0-9+.-]*:)',
          caseSensitive: false)
      : RegExp(r'<(?=[!?/]|[a-z][a-z0-9-]*[\s/>]|[a-z][a-z0-9+.-]*:)',
          caseSensitive: false);
  final safeLatex = latex
      .replaceAllMapped(RegExp(r'\n\s*\n'), (_) => '\n')
      .replaceAllMapped(tag, (_) => '< ')
      .replaceAllMapped(RegExp(r'\](?=[\(:\[])'), (_) => '] ');
  // Preserve significant spaces in text and literal arguments.
  if (safeLatex != latex && _literalMathCommand.hasMatch(latex)) {
    return block ? '\n${_formatFencedCode(latex)}\n' : _formatCodeSpan(latex);
  }
  const d = r'$';
  return block ? '\n$d$d\n$safeLatex\n$d$d\n' : '$d$safeLatex$d';
}

String _formatEmbed(String url) =>
    '\n![](${_formatMarkdownLinkDestination(url)})\n';

/// The href of a link around the image inside the figure, if any.
String _getImageLinkHref(Element img, Element figure) {
  Node? parent = img.parentNode;
  while (parent != null && !identical(parent, figure)) {
    if (parent is Element && parent.tagName == 'A') {
      return parent.getAttribute('href') ?? '';
    }
    parent = parent.parentNode;
  }
  return '';
}

String _getBestImageSrc(Element node) {
  final srcset = node.getAttribute('srcset');
  if (srcset != null && srcset.isNotEmpty) {
    var bestUrl = '';
    var bestWidth = 0;
    // Tokenize by whitespace instead of splitting on commas, because CDN image
    // URLs (e.g. Substack) can contain commas in the URL path.
    final tokens = srcset.trim().split(RegExp(r'\s+'));
    var urlParts = <String>[];
    for (final token in tokens) {
      final widthMatch = _widthDescriptorRe.firstMatch(token);
      if (widthMatch != null) {
        final width = int.parse(widthMatch[1]!);
        if (urlParts.isNotEmpty && width > bestWidth) {
          final url = urlParts.join(' ').replaceFirst(RegExp(r'^,\s*'), '');
          if (url.isNotEmpty && !isDangerousUrl(url)) {
            bestWidth = width;
            bestUrl = url;
          }
        }
        urlParts = <String>[];
      } else if (_densityDescriptorRe.hasMatch(token)) {
        // Density descriptor (e.g. 2x) — skip, not used for selection
        urlParts = <String>[];
      } else {
        urlParts.add(token);
      }
    }
    if (bestUrl.isNotEmpty) return bestUrl;
  }
  return node.getAttribute('src') ?? '';
}

String _encodeMarkdownUnsafe(String value) => value.replaceAllMapped(
      _markdownUnsafeChars,
      (m) => '&#${m[0]!.codeUnitAt(0)};',
    );

String _serializeInertHTML(Node node) {
  if (node is Text) return _encodeMarkdownUnsafe(node.data);
  if (node is! Element) return '';
  final localName = node.localName ?? node.tagName.toLowerCase();
  if (_hiddenRawTextElements.contains(localName.toLowerCase())) return '';
  final children = node.nodes.map(_serializeInertHTML).join('');
  final name = _rawTextReplacements[localName.toLowerCase()] ?? localName;
  if (!_htmlTagName.hasMatch(name)) return children;
  final attributes = node.attributes.entries
      .where((entry) => _htmlAttributeName.hasMatch(entry.key.toString()))
      .map((entry) => ' ${entry.key}="${_encodeMarkdownUnsafe(entry.value)}"')
      .join('');
  return _voidElements.contains(name.toLowerCase())
      ? '<$name$attributes>'
      : '<$name$attributes>$children</$name>';
}

// Direct conversion can receive unsanitized HTML.
String _sanitizedOuterHTML(Element element) {
  final clone = element.cloneNode(true);
  return stripUnsafeElements(clone) ? '' : _serializeInertHTML(clone);
}

String? _firstNonEmpty(List<String?> values) {
  for (final value in values) {
    if (value != null && value.isNotEmpty) return value;
  }
  return null;
}

String _lastChar(String value) =>
    value.isEmpty ? '' : value.substring(value.length - 1);

String _firstChar(String value) => value.isEmpty ? '' : value[0];

String _capitalize(String value) =>
    value.isEmpty ? '' : value[0].toUpperCase() + value.substring(1);

// --- Turndown core -----------------------------------------------------------

class _Options {
  String headingStyle = 'atx';
  String hr = '---';
  String bulletListMarker = '-';
  String codeBlockStyle = 'fenced';
  String fence = '```';
  String emDelimiter = '*';
  String strongDelimiter = '**';
  String br = '  ';
  bool preformattedCode = false;
}

class _Rule {
  _Rule({required this.filter, required this.replacement});

  final bool Function(Node node) filter;
  final String Function(String content, Node node) replacement;
}

class _NodeInfo {
  _NodeInfo({
    required this.node,
    required this.isBlock,
    required this.isCode,
    required this.isBlank,
    required this.leading,
    required this.trailing,
  });

  final Node node;
  final bool isBlock;
  final bool isCode;
  final bool isBlank;
  final String leading;
  final String trailing;
}

class _Turndown {
  _Turndown(this.options) {
    _array = _defaultRules(options);
  }

  final _Options options;
  late final List<_Rule> _array;
  final List<_Rule> _keepRules = [];
  final List<_Rule> _removeRules = [];

  late String Function(String) escape;

  void addRule(_Rule rule) => _array.insert(0, rule);

  void keep(List<String> tags) {
    _keepRules.insert(
      0,
      _Rule(
        filter: (node) => _tagIn(node, tags),
        replacement: (content, node) =>
            _keepReplacement(_sanitizedOuterHTML(node as Element), node),
      ),
    );
  }

  void remove(List<String> tags) {
    _removeRules.insert(
      0,
      _Rule(filter: (node) => _tagIn(node, tags), replacement: (_, __) => ''),
    );
  }

  static String _keepReplacement(String html, Node node) =>
      _isBlockElement(node) ? '\n\n$html\n\n' : html;

  String turndown(String input) {
    if (input.isEmpty) return '';
    final root = _parseRoot(input);
    _collapseWhitespace(
      root,
      isPre: options.preformattedCode ? _isPreOrCode : null,
    );
    final output = _process(root);
    return _postProcess(output);
  }

  Element _parseRoot(String input) {
    final fragment = DocumentFragment.html(
      '<x-turndown id="turndown-root">$input</x-turndown>',
    );
    final root = selectOne(fragment, '#turndown-root');
    if (root != null) return root;
    // Degenerate input: wrap manually so processing always has a root.
    return Element.tag('x-turndown')..innerHTML = input;
  }

  _NodeInfo _nodeInfo(Node node) {
    final isBlock = _isBlockElement(node);
    final isCode = _isCodeNode(node);
    final isBlank = node is Element && _isBlankElement(node);
    var leading = '';
    var trailing = '';
    if (node is Element && !(isBlock || (options.preformattedCode && isCode))) {
      final edges = _edgeWhitespace(_textContent(node));
      leading = edges.leading;
      trailing = edges.trailing;
      // abandon leading ASCII WS if left-flanked by ASCII WS
      if (edges.leadingAscii.isNotEmpty &&
          _isFlankedByWhitespace('left', node)) {
        leading = edges.leadingNonAscii;
      }
      // abandon trailing ASCII WS if right-flanked by ASCII WS
      if (edges.trailingAscii.isNotEmpty &&
          _isFlankedByWhitespace('right', node)) {
        trailing = edges.trailingNonAscii;
      }
    }
    return _NodeInfo(
      node: node,
      isBlock: isBlock,
      isCode: isCode,
      isBlank: isBlank,
      leading: leading,
      trailing: trailing,
    );
  }

  bool _isFlankedByWhitespace(String side, Element node) {
    final sibling = side == 'left' ? node.previousSibling : node.nextSibling;
    if (sibling == null) return false;
    final regExp = side == 'left' ? RegExp(r' $') : RegExp(r'^ ');
    if (sibling is Text) return regExp.hasMatch(sibling.data);
    if (options.preformattedCode &&
        sibling is Element &&
        sibling.tagName == 'CODE') {
      return false;
    }
    if (sibling is Element && !_isBlockElement(sibling)) {
      return regExp.hasMatch(_textContent(sibling));
    }
    return false;
  }

  String _process(Node parent) {
    var output = '';
    for (final node in List<Node>.from(parent.nodes)) {
      final info = _nodeInfo(node);
      var replacement = '';
      if (node is Text) {
        replacement = info.isCode ? node.data : escape(node.data);
      } else if (node is Element) {
        replacement = _replacementForNode(info);
      }
      output = _join(output, replacement);
    }
    return output;
  }

  String _replacementForNode(_NodeInfo info) {
    final rule = _forNode(info);
    var content = _process(info.node);
    if (info.leading.isNotEmpty || info.trailing.isNotEmpty) {
      content = content.trim();
    }
    return info.leading + rule.replacement(content, info.node) + info.trailing;
  }

  _Rule _forNode(_NodeInfo info) {
    if (info.isBlank) return _blankRule;
    final match = _findRule(_array, info.node) ??
        _findRule(_keepRules, info.node) ??
        _findRule(_removeRules, info.node);
    return match ?? _defaultRule;
  }

  _Rule get _blankRule => _Rule(
        filter: (_) => true,
        replacement: (_, node) => _isBlockElement(node) ? '\n\n' : '',
      );

  _Rule get _defaultRule => _Rule(
        filter: (_) => true,
        replacement: (content, node) =>
            _isBlockElement(node) ? '\n\n$content\n\n' : content,
      );

  static _Rule? _findRule(List<_Rule> rules, Node node) {
    for (final rule in rules) {
      if (rule.filter(node)) return rule;
    }
    return null;
  }

  String _postProcess(String output) {
    var result = output.replaceFirst(RegExp(r'^[\t\r\n]+'), '');
    result = result.replaceFirst(RegExp(r'[\t\r\n\s]+$'), '');
    return result;
  }

  static String _join(String output, String replacement) {
    final s1 = _trimTrailingNewlines(output);
    final s2 = _trimLeadingNewlines(replacement);
    final nls = math.max(
      output.length - s1.length,
      replacement.length - s2.length,
    );
    final separator = '\n\n'.substring(0, math.min(nls, 2));
    return s1 + separator + s2;
  }
}

void _collapseWhitespace(
  Element root, {
  bool Function(Element)? isPre,
}) {
  final preTest = isPre ?? (node) => node.tagName == 'PRE';
  if (root.nodes.isEmpty || preTest(root)) return;

  Text? prevText;
  var keepLeadingWs = false;

  Node? prev;
  var node = _next(prev, root, preTest);
  while (node != null && !identical(node, root)) {
    if (node is Text) {
      var text = node.data.replaceAll(RegExp(r'[ \r\n\t]+'), ' ');

      if ((prevText == null || RegExp(r' $').hasMatch(prevText.data)) &&
          !keepLeadingWs &&
          text.isNotEmpty &&
          text[0] == ' ') {
        text = text.substring(1);
      }

      if (text.isEmpty) {
        node = _removeNode(node);
        continue;
      }

      node.data = text;
      prevText = node;
    } else if (node is Element) {
      if (_isBlockElement(node) || node.tagName == 'BR') {
        if (prevText != null) {
          prevText.data = prevText.data.replaceFirst(RegExp(r' $'), '');
        }
        prevText = null;
        keepLeadingWs = false;
      } else if (_voidTags.contains(node.tagName) || preTest(node)) {
        // Avoid trimming space around non-block, non-BR void elements.
        prevText = null;
        keepLeadingWs = true;
      } else if (prevText != null) {
        keepLeadingWs = false;
      }
    } else {
      node = _removeNode(node);
      continue;
    }

    final nextNode = _next(prev, node, preTest);
    prev = node;
    node = nextNode;
  }

  if (prevText != null) {
    prevText.data = prevText.data.replaceFirst(RegExp(r' $'), '');
    if (prevText.data.isEmpty) _removeNode(prevText);
  }
}

Node? _removeNode(Node node) {
  final next = node.nextSibling ?? node.parentNode;
  node.remove();
  return next;
}

Node? _next(Node? prev, Node current, bool Function(Element) isPre) {
  final descended = prev != null && identical(prev.parentNode, current);
  final currentIsPre = current is Element && isPre(current);
  if (descended || currentIsPre) {
    return current.nextSibling ?? current.parentNode;
  }
  if (current.nodes.isNotEmpty) return current.nodes.first;
  return current.nextSibling ?? current.parentNode;
}

List<_Rule> _defaultRules(_Options options) {
  return <_Rule>[
    // paragraph
    _Rule(
      filter: (node) => _tagIs(node, 'p'),
      replacement: (content, _) => '\n\n$content\n\n',
    ),
    // lineBreak
    _Rule(
      filter: (node) => _tagIs(node, 'br'),
      replacement: (_, __) => '${options.br}\n',
    ),
    // heading
    _Rule(
      filter: (node) =>
          node is Element && RegExp(r'^H[1-6]$').hasMatch(node.tagName),
      replacement: (content, node) {
        final level = int.parse((node as Element).tagName.substring(1));
        return '\n\n${_repeat('#', level)} $content\n\n';
      },
    ),
    // blockquote
    _Rule(
      filter: (node) => _tagIs(node, 'blockquote'),
      replacement: (content, _) {
        var c = content.replaceFirst(RegExp(r'^\n+'), '');
        c = c.replaceFirst(RegExp(r'\n+$'), '');
        c = c.replaceAllMapped(RegExp('^', multiLine: true), (_) => '> ');
        return '\n\n$c\n\n';
      },
    ),
    // list
    _Rule(
      filter: (node) => _tagIn(node, ['ul', 'ol']),
      replacement: (content, node) {
        final parent = node.parentNode;
        if (parent is Element &&
            parent.tagName == 'LI' &&
            parent.children.isNotEmpty &&
            identical(parent.children.last, node)) {
          return '\n$content';
        }
        return '\n\n$content\n\n';
      },
    ),
    // listItem
    _Rule(
      filter: (node) => _tagIs(node, 'li'),
      replacement: (content, node) {
        var c = content.replaceFirst(RegExp(r'^\n+'), '');
        c = c.replaceFirst(RegExp(r'\n+$'), '\n');
        c = c.replaceAllMapped(RegExp('\n', multiLine: true), (_) => '\n    ');
        var prefix = '${options.bulletListMarker}   ';
        final parent = node.parentNode;
        if (parent is Element && parent.tagName == 'OL') {
          final start = parent.getAttribute('start');
          final index = parent.children.indexOf(node as Element);
          prefix = start != null
              ? '${int.parse(start) + index}.  '
              : '${index + 1}.  ';
        }
        final nextSibling = node.nextSibling;
        return prefix +
            c +
            (nextSibling != null && !RegExp(r'\n$').hasMatch(c) ? '\n' : '');
      },
    ),
    // fencedCodeBlock
    _Rule(
      filter: (node) =>
          options.codeBlockStyle == 'fenced' &&
          node is Element &&
          node.tagName == 'PRE' &&
          node.nodes.isNotEmpty &&
          node.nodes.first is Element &&
          (node.nodes.first as Element).tagName == 'CODE',
      replacement: (_, node) {
        final codeElement = (node as Element).nodes.first as Element;
        final className = codeElement.getAttribute('class') ?? '';
        final language =
            RegExp(r'language-(\S+)').firstMatch(className)?[1] ?? '';
        final code = _textContent(codeElement);
        return '\n\n${options.fence}$language\n'
            '${code.replaceFirst(RegExp(r'\n$'), '')}\n'
            '${options.fence}\n\n';
      },
    ),
    // horizontalRule
    _Rule(
      filter: (node) => _tagIs(node, 'hr'),
      replacement: (_, __) => '\n\n${options.hr}\n\n',
    ),
    // inlineLink
    _Rule(
      filter: (node) =>
          node is Element &&
          node.tagName == 'A' &&
          (node.getAttribute('href') ?? '').isNotEmpty,
      replacement: (content, node) {
        var href = (node as Element).getAttribute('href') ?? '';
        href = href.replaceAllMapped(RegExp(r'([()])'), (m) => '\\${m[1]}');
        final title = _cleanAttribute((node).getAttribute('title'));
        final titlePart =
            title.isNotEmpty ? ' "${title.replaceAll('"', '\\"')}"' : '';
        return '[$content]($href$titlePart)';
      },
    ),
    // emphasis
    _Rule(
      filter: (node) => _tagIn(node, ['em', 'i']),
      replacement: (content, _) => content.trim().isEmpty
          ? ''
          : '${options.emDelimiter}$content${options.emDelimiter}',
    ),
    // strong
    _Rule(
      filter: (node) => _tagIn(node, ['strong', 'b']),
      replacement: (content, _) => content.trim().isEmpty
          ? ''
          : '${options.strongDelimiter}$content${options.strongDelimiter}',
    ),
    // code
    _Rule(
      filter: (node) {
        if (node is! Element || node.tagName != 'CODE') return false;
        final parent = node.parentNode;
        final hasSiblings =
            node.previousSibling != null || node.nextSibling != null;
        final isCodeBlock =
            parent is Element && parent.tagName == 'PRE' && !hasSiblings;
        return !isCodeBlock;
      },
      replacement: (content, _) {
        if (content.isEmpty) return '';
        final c = content.replaceAll(RegExp(r'\r?\n|\r'), ' ');
        final extraSpace =
            RegExp(r'^`|^ .*?[^ ].* $|`$').hasMatch(c) ? ' ' : '';
        var delimiter = '`';
        final matches = RegExp(r'`+').allMatches(c).map((m) => m[0]!).toSet();
        while (matches.contains(delimiter)) {
          delimiter += '`';
        }
        return '$delimiter$extraSpace$c$extraSpace$delimiter';
      },
    ),
    // image
    _Rule(
      filter: (node) => _tagIs(node, 'img'),
      replacement: (_, node) {
        final el = node as Element;
        final alt = _cleanAttribute(el.getAttribute('alt'));
        final src = el.getAttribute('src') ?? '';
        final title = _cleanAttribute(el.getAttribute('title'));
        final titlePart = title.isNotEmpty ? ' "$title"' : '';
        return src.isNotEmpty ? '![$alt]($src$titlePart)' : '';
      },
    ),
  ];
}

String _cleanAttribute(String? attribute) =>
    attribute == null ? '' : attribute.replaceAll(RegExp(r'(\n+\s*)+'), '\n');

// --- Table / math / callout helpers -----------------------------------------

String _handleNestedEquations(Element element) {
  final mathElements = selectAll(element, 'math');
  if (mathElements.isEmpty) return '';
  return mathElements.map((mathElement) {
    final annotation =
        selectOne(mathElement, 'annotation[encoding="application/x-tex"]');
    final latex =
        annotation != null && _textContent(annotation).trim().isNotEmpty
            ? _textContent(annotation).trim()
            : (mathElement.getAttribute('alttext')?.trim() ?? '');
    if (latex.isNotEmpty) {
      final isInline =
          closestElementOf(mathElement, '.ltx_eqn_inline') != null ||
              closestElementOf(mathElement, '.mwe-math-element-inline') != null;
      return _formatMath(latex, !isInline);
    }
    return '';
  }).join('\n\n');
}

String _cleanupTableHTML(Element element) {
  const allowedAttributes = [
    'src',
    'href',
    'style',
    'align',
    'width',
    'height',
    'rowspan',
    'colspan',
    'bgcolor',
    'scope',
    'valign',
    'headers',
  ];

  void cleanElement(Element el) {
    for (final key in el.attributes.keys.toList()) {
      final name = key.toString();
      if (!allowedAttributes.contains(name)) {
        el.removeAttribute(name);
      }
    }
    for (final child in List<Node>.from(el.nodes)) {
      if (child is Element) cleanElement(child);
    }
  }

  // Create a clone of the table to avoid modifying the original DOM.
  final tableClone = element.cloneNode(true);
  cleanElement(tableClone);
  return stripUnsafeElements(tableClone) ? '' : _serializeInertHTML(tableClone);
}

String _extractLatex(Element element) {
  final annotation =
      selectOne(element, 'annotation[encoding="application/x-tex"]');
  if (annotation != null && _textContent(annotation).trim().isNotEmpty) {
    return _textContent(annotation).trim();
  }

  final latex = element.getAttribute('data-latex');
  final alttext = element.getAttribute('alttext');
  final hasMathML = _hasMathMLChildren(element);
  final hasComplexMathML = _hasComplexMathMLChildren(element);

  if (latex != null &&
      latex.isNotEmpty &&
      (!hasMathML || _isTrustworthyLatexAttribute(latex, hasComplexMathML))) {
    return latex.trim();
  } else if (alttext != null &&
      alttext.isNotEmpty &&
      (!hasMathML || _isTrustworthyLatexAttribute(alttext, hasComplexMathML))) {
    return alttext.trim();
  }

  // Fallback: convert MathML → LaTeX for renderers like MathJax SVG that embed
  // no LaTeX. Fails silently when mathml-to-latex is unavailable (core bundle).
  if (element.tagName.toLowerCase() == 'math' && hasMathML) {
    final converted = _convertMathMLToLatexElement(element);
    if (converted.isNotEmpty) return converted;
  }

  if (latex != null && latex.isNotEmpty) return latex.trim();
  if (alttext != null && alttext.isNotEmpty) return alttext.trim();
  return '';
}

bool _hasMathMLChildren(Element element) {
  for (final child in element.children) {
    final namespace = child.namespaceUri;
    if (namespace == 'http://www.w3.org/1998/Math/MathML' ||
        _mathmlNodeNames.contains(child.tagName.toLowerCase())) {
      return true;
    }
  }
  return false;
}

bool _hasComplexMathMLChildren(Element element) {
  bool visit(Element node) {
    if (_complexMathmlNodeNames.contains(node.tagName.toLowerCase())) {
      return true;
    }
    return node.children.any(visit);
  }

  return visit(element);
}

/// Convert a `<math>` element's Markup to LaTeX via the hand-ported library.
String _convertMathMLToLatexElement(Element element) {
  final mathml = element.outerHTML
      .replaceAll('&amp;nbsp;', '&#xA0;')
      .replaceAll('&nbsp;', '&#xA0;');
  try {
    return convertMathMLToLatex(mathml).trim();
  } catch (_) {
    // Conversion failed; fall through to data-latex/alttext.
    return '';
  }
}

bool _isLikelyLatexSource(String value) =>
    RegExp(r'\\[a-zA-Z]+|[_^{}]|[$&]|\\\\|\\begin\{').hasMatch(value);

bool _isTrustworthyLatexAttribute(String value, bool hasComplexMathML) {
  if (_isLikelyLatexSource(value)) return true;

  final trimmed = value.trim();
  if (trimmed.isEmpty) return false;

  if (hasComplexMathML) return false;

  // Rendered prose fragments such as "fan-outfan-in" can be written into
  // data-latex by upstream normalizers. Keep simple symbolic text like "AB",
  // "A, B", or "∑", but prefer MathML for hyphenated word fragments.
  return !RegExp(r'[a-zA-Z]{3,}-[a-zA-Z]{2,}').hasMatch(trimmed);
}

bool _hasLatexEnvironment(String value) =>
    RegExp(r'\\begin\{[^}]+\}').hasMatch(value);

String _formatBlockLatex(String value) {
  final latex = value.trim();
  if (latex.isEmpty) return latex;

  // mathml-to-latex wraps an unfenced <mtable> in a bare matrix environment. In
  // block math these are aligned equation systems rather than matrices, so
  // realign at the & columns.
  final bareMatrix =
      RegExp(r'^\\begin\{matrix\}([\s\S]*?)\\end\{matrix\}$').firstMatch(latex);
  if (bareMatrix != null && !_hasLatexEnvironment(bareMatrix[1]!)) {
    return '\\begin{aligned}\n${bareMatrix[1]!.trim()}\n\\end{aligned}';
  }

  if (_hasLatexEnvironment(latex)) return latex;

  if (latex.contains('\\\\') || latex.contains('&')) {
    return '\\begin{aligned}\n$latex\n\\end{aligned}';
  }

  return latex;
}

bool _isOnlyMathInParagraph(Element element) {
  final parent = element.parentNode;
  if (parent is! Element || parent.tagName.toLowerCase() != 'p') {
    return false;
  }

  final elementChildren = parent.children;
  if (elementChildren.length != 1 || !identical(elementChildren[0], element)) {
    return false;
  }

  return parent.nodes.every((child) =>
      identical(child, element) ||
      (child is Text && child.data.trim().isEmpty));
}

Element? _getLeadingCheckbox(Element li) {
  Element parent = li;
  for (var depth = 0; depth < 2; depth++) {
    final first = parent.nodes
        .where((child) => !(child is Text && child.data.trim().isEmpty))
        .toList();
    if (first.isEmpty) return null;
    final firstNode = first.first;
    if (firstNode is! Element) return null;
    if (firstNode.tagName == 'INPUT') {
      return (firstNode.getAttribute('type') ?? '').toLowerCase() == 'checkbox'
          ? firstNode
          : null;
    }
    if (firstNode.tagName != 'P') return null;
    parent = firstNode;
  }
  return null;
}

String _matchLanguage(String? className) => className == null
    ? ''
    : (RegExp(r'language-(\w+)').firstMatch(className)?[1] ?? '');

Document? _ownerDocument(Node node) {
  Node? current = node;
  while (current != null) {
    if (current is Document) return current;
    current = current.parentNode;
  }
  return null;
}

Element? _getElementById(Document doc, String id) {
  for (final el in doc.getElementsByTagName('*')) {
    if (el.getAttribute('id') == id) return el;
  }
  return null;
}

// --- Public entry points -----------------------------------------------------

/// Convert HTML [content] to Markdown. [url] is kept for signature parity.
String createMarkdownContent(String content, String url) {
  final options = _Options()
    ..headingStyle = 'atx'
    ..hr = '---'
    ..bulletListMarker = '-'
    ..codeBlockStyle = 'fenced'
    ..emDelimiter = '*'
    ..preformattedCode = true;

  final turndownService = _Turndown(options);

  // Escape tag-like sequences (e.g. a post titled "Monte<video>") in text nodes
  // so CommonMark renderers such as Obsidian don't parse them as raw HTML and
  // swallow the following content. Only escape "<" that opens an HTML tag — a
  // name directly followed by whitespace, "/", or ">". Email/URL autolinks like
  // <a@b.com> or <https://x> have "@"/":" after the name and are left intact.
  turndownService.escape = (String s) {
    final escaped = _baseEscape(s);
    if (!escaped.contains('<')) return escaped;
    var out = escaped.replaceAllMapped(
      RegExp(r'<(?=/?[A-Za-z][A-Za-z0-9-]*(?:\s|/?>))'),
      (_) => r'\<',
    );
    // A tag or autolink can span adjacent text nodes.
    out = out.replaceFirstMapped(
      RegExp(r'<(?=[^<>\s]*$)'),
      (_) => r'\<',
    );
    out = out.replaceAllMapped(RegExp(r'<([^<>\s]+)>'), (m) {
      final destination = m[1]!;
      return isDangerousUrl(destination, allowInlineImage: false)
          ? '\\${m[0]}'
          : m[0]!;
    });
    return out;
  };

  String escapeInlineText(String value) => _escapeEntityLike(
        _baseEscape(value.replaceAll(RegExp(r'[\r\n]+'), ' '))
            .replaceAll('<', r'\<'),
      );

  // Table
  turndownService.addRule(_Rule(
    filter: (node) => _tagIs(node, 'table'),
    replacement: (content, node) {
      if (node is! Element) return content;

      // Check if it's an equation table (ArXiv, Wikipedia)
      if (node.classList.contains('ltx_equation') ||
          node.classList.contains('ltx_eqn_table') ||
          node.classList.contains('numblk')) {
        return _handleNestedEquations(node);
      }

      // Detect layout tables (used for styling/positioning, not data).
      final hasNestedTables = selectAll(node, 'table').isNotEmpty;
      final directCells = selectAll(node, 'td, th')
          .where((cell) => isDirectTableChild(cell, node))
          .toList();

      Element? captionElement;
      for (final child in node.nodes) {
        if (child is Element && child.tagName == 'CAPTION') {
          captionElement = child;
          break;
        }
      }
      final caption = captionElement != null
          ? turndownService.turndown(serializeHTML(captionElement)).trim()
          : '';
      final captionPrefix = caption.isNotEmpty ? '$caption\n\n' : '';

      if (hasNestedTables || directCells.length <= 1) {
        final directRows = selectAll(node, 'tr')
            .where((row) => isDirectTableChild(row, node))
            .toList();
        final cellCounts = directRows
            .map((tr) => directCells
                .where((cell) => identical(cell.parentNode, tr))
                .length)
            .toList();
        final isSingleColumn = directRows.isNotEmpty &&
            cellCounts.toSet().length == 1 &&
            cellCounts.first <= 1;

        // Layout tables are used for positioning, not data: a single column, or
        // any table whose cells embed nested tables (real data tables don't).
        if (isSingleColumn || hasNestedTables) {
          final flattened = directCells.map(serializeHTML).join('');
          return '\n\n$captionPrefix'
              '${turndownService.turndown(flattened)}\n\n';
        }
      }

      // Check if the table has colspan or rowspan
      final cells = selectAll(node, 'td, th');
      final hasComplexStructure = cells.any((cell) =>
          cell.hasAttribute('colspan') || cell.hasAttribute('rowspan'));

      if (hasComplexStructure) {
        final cleanedTable = _cleanupTableHTML(node);
        return '\n\n$cleanedTable\n\n';
      }

      // Process simple tables.
      final rowElements = selectAll(node, 'tr')
          .where((tr) => isDirectTableChild(tr, node))
          .toList();
      final rows = rowElements.map((row) {
        final cellElements = selectAll(row, 'td, th')
            .where((cell) => identical(cell.parentNode, row))
            .toList();
        return cellElements.map((cell) {
          // A Markdown table row is one line, so a cell's lines join with <br>,
          // except inside math and code, which stay on one line as before.
          var cellContent =
              turndownService.turndown(serializeHTML(cell)).replaceAllMapped(
                    _cellOneLineRe,
                    (m) =>
                        m[0]!.replaceAllMapped(RegExp(r'\s*\n\s*'), (_) => ' '),
                  );
          cellContent = cellContent
              .split(RegExp(r'\n+'))
              .map((line) => line.trim())
              .where((line) => line.isNotEmpty)
              .join('<br>');
          // Escape pipe characters
          cellContent = cellContent.replaceAll('|', r'\|');
          return cellContent;
        }).toList();
      }).toList();

      if (rows.isEmpty) return content;

      // A markdown table's width is fixed by its separator row; parsers drop
      // body cells beyond it and pad rows that fall short. Size every row to
      // the widest one.
      final columnCount = rows.map((row) => row.length).reduce(math.max);
      if (columnCount == 0) return content;

      String formatRow(List<String> cells) {
        final padded = cells.length < columnCount
            ? [...cells, ...List<String>.filled(columnCount - cells.length, '')]
            : cells;
        return '| ${padded.join(' | ')} |';
      }

      final separatorRow =
          '| ${List<String>.filled(columnCount, '---').join(' | ')} |';

      final tableContent = [
        formatRow(rows[0]),
        separatorRow,
        ...rows.skip(1).map(formatRow),
      ].join('\n');

      return '\n\n$captionPrefix$tableContent\n\n';
    },
  ));

  turndownService.remove(['style', 'script']);

  // Keep iframes, video, audio, sup, and sub elements
  turndownService
      .keep(['iframe', 'video', 'audio', 'sup', 'sub', 'svg', 'math']);

  turndownService.addRule(_Rule(
    filter: (node) => _tagIs(node, 'button'),
    replacement: (content, _) => content,
  ));

  turndownService.addRule(_Rule(
    filter: (node) => _tagIn(node, ['ul', 'ol']),
    replacement: (content, node) {
      final c = content.trim();

      final parent = node.parentNode;
      // A ul/ol directly inside another ul/ol (not in <li>)
      final isMalformedNestedInList = parent is Element &&
          (parent.tagName == 'UL' || parent.tagName == 'OL');

      if (isMalformedNestedInList) {
        // Tab indentation for malformed markup
        return '${c.split('\n').map((line) => line.isNotEmpty ? '\t$line' : line).join('\n')}\n';
      }

      return '\n$c\n';
    },
  ));

  // Lists with tab indentation
  turndownService.addRule(_Rule(
    filter: (node) => _tagIs(node, 'li'),
    replacement: (content, node) {
      if (node is! Element) return content;

      // Handle task list items
      final checkbox = _getLeadingCheckbox(node);
      var taskListMarker = '';

      if (checkbox != null) {
        // Remove the checkbox from content since we'll add markdown checkbox
        content = content.replaceFirst(RegExp(r'<input[^>]*>'), '');
        taskListMarker = checkbox.hasAttribute('checked') ? '[x] ' : '[ ] ';
      }

      final lines = content.replaceFirst(RegExp(r'\n+$'), '').split('\n');
      final inFence = fencedLines(lines);
      // Keep one blank line between the item's blocks, so a paragraph, quote,
      // table or code block after the first line stays its own block. A nested
      // list can follow its line directly, which keeps tight lists tight.
      content = <String?>[
        for (var i = 0; i < lines.length; i++)
          () {
            final line = lines[i];
            if (line.isNotEmpty || inFence[i]) {
              return i == 0 ? line : '\t$line';
            }
            final next = lines.skip(i + 1).firstWhere(
                  (l) => l.isNotEmpty,
                  orElse: () => '',
                );
            final prev = i > 0 ? lines[i - 1] : '';
            final separatesBlocks = prev.isNotEmpty &&
                next.isNotEmpty &&
                !_listMarkerRe.hasMatch(next);
            return separatesBlocks ? '' : null;
          }(),
      ].whereType<String>().join('\n');

      var prefix = '${options.bulletListMarker} ';
      final parent = node.parentNode;

      if (parent is Element && parent.tagName == 'OL') {
        final start = parent.getAttribute('start');
        var index = 1;
        final children = parent.children;
        for (var i = 0; i < children.length; i++) {
          if (identical(children[i], node)) {
            index = i + 1;
            break;
          }
        }
        prefix = '${start != null ? int.parse(start) + index - 1 : index}. ';
      }

      final nextSibling = node.nextSibling;
      return prefix +
          taskListMarker +
          content.trim() +
          (nextSibling != null && !content.endsWith('\n') ? '\n' : '');
    },
  ));

  turndownService.addRule(_Rule(
    filter: (node) => _tagIs(node, 'figure'),
    replacement: (content, node) {
      if (node is! Element) return content;

      // A gallery's own figures convert one by one.
      if (selectOne(node, 'figure') != null) return content;

      final images = selectAll(node, 'img');
      final figcaption = selectOne(node, 'figcaption');

      if (images.isEmpty) return content;

      // If the figure contains <p> elements outside of <figcaption>, it's a
      // content wrapper (e.g. Medium's layout), not an image figure.
      final hasParagraphsOutsideFigcaption = selectAll(node, 'p').any((p) {
        Node? ancestor = p.parentNode;
        while (ancestor != null && !identical(ancestor, node)) {
          if (ancestor is Element && ancestor.tagName == 'FIGCAPTION') {
            return false;
          }
          ancestor = ancestor.parentNode;
        }
        return true;
      });
      if (hasParagraphsOutsideFigcaption) return content;

      final imageMarkdown = images
          .map((img) {
            final alt = escapeInlineText(img.getAttribute('alt') ?? '');
            final src = _formatMarkdownLinkDestination(_getBestImageSrc(img));
            if (src.isEmpty) return alt;
            final href = _getImageLinkHref(img, node);
            return href.isNotEmpty
                ? '[![$alt]($src)](${_formatMarkdownLinkDestination(href)})'
                : '![$alt]($src)';
          })
          .where((markdown) => markdown.isNotEmpty)
          .join('\n\n');
      var caption = '';

      if (figcaption != null) {
        final tagSpan = selectOne(figcaption, '.ltx_tag_figure');
        final tagText = tagSpan != null ? _textContent(tagSpan).trim() : '';

        final captionMarkdown =
            turndownService.turndown(serializeHTML(figcaption));

        // Combine tag and processed caption
        caption = '${escapeInlineText(tagText)} $captionMarkdown'.trim();
      }

      return '$imageMarkdown\n\n$caption\n\n';
    },
  ));

  // Prefer the highest-resolution image from srcset over the small fallback.
  turndownService.addRule(_Rule(
    filter: (node) => _tagIs(node, 'img'),
    replacement: (content, node) {
      if (node is! Element) return content;
      final alt = escapeInlineText(node.getAttribute('alt') ?? '');
      final src = _formatMarkdownLinkDestination(_getBestImageSrc(node));
      final titlePart = _formatMarkdownLinkTitle(node.getAttribute('title'));
      return src.isNotEmpty ? '![$alt]($src$titlePart)' : '';
    },
  ));

  // Use Obsidian format for YouTube embeds and tweets
  turndownService.addRule(_Rule(
    filter: (node) {
      if (node is! Element) return false;
      final src = node.getAttribute('src');
      return src != null &&
          src.isNotEmpty &&
          (RegExp(r'(?:youtube\.com|youtube-nocookie\.com|youtu\.be)')
                  .hasMatch(src) ||
              RegExp(r'(?:twitter\.com|x\.com)').hasMatch(src));
    },
    replacement: (content, node) {
      if (node is! Element) return content;
      final src = node.getAttribute('src');
      if (src != null && src.isNotEmpty) {
        final youtubeMatch = RegExp(
                r'(?:https?:\/\/)?(?:www\.)?(?:youtube\.com|youtube-nocookie\.com|youtu\.be)\/(?:embed\/|watch\?v=)?([a-zA-Z0-9_-]+)')
            .firstMatch(src);
        if (youtubeMatch != null && youtubeMatch[1] != null) {
          return _formatEmbed(
              'https://www.youtube.com/watch?v=${youtubeMatch[1]}');
        }
        // Direct URL: /user/status/id
        final tweetDirectMatch = RegExp(
                r'(?:https?:\/\/)?(?:www\.)?(?:twitter\.com|x\.com)\/([A-Za-z0-9_]+)\/status\/([0-9]+)')
            .firstMatch(src);
        if (tweetDirectMatch != null) {
          return _formatEmbed(
              'https://x.com/${tweetDirectMatch[1]}/status/${tweetDirectMatch[2]}');
        }
        // Platform embed: ?id=
        final tweetEmbedMatch = RegExp(
                r'(?:https?:\/\/)?(?:platform\.)?twitter\.com\/embed\/Tweet\.html\?.*?id=([0-9]+)')
            .firstMatch(src);
        if (tweetEmbedMatch != null) {
          return _formatEmbed('https://x.com/i/status/${tweetEmbedMatch[1]}');
        }
      }
      return content;
    },
  ));

  turndownService.addRule(_Rule(
    filter: (node) => _tagIs(node, 'mark'),
    replacement: (content, _) => '==$content==',
  ));

  turndownService.addRule(_Rule(
    filter: (node) =>
        node is Element &&
        (node.tagName == 'DEL' ||
            node.tagName == 'S' ||
            node.tagName == 'STRIKE'),
    replacement: (content, _) => '~~$content~~',
  ));

  turndownService.addRule(_Rule(
    filter: (node) => _tagIs(node, 'a'),
    replacement: (content, node) {
      if (node is! Element) return content;
      final href = node.getAttribute('href');
      if (href == null || href.isEmpty) return content;
      final title = _formatMarkdownLinkTitle(node.getAttribute('title'));
      final destination = _formatMarkdownLinkDestination(href);
      if (destination.isEmpty) return content;
      return '[$content]($destination$title)';
    },
  ));

  // Add a new custom rule for complex link structures
  turndownService.addRule(_Rule(
    filter: (node) =>
        node is Element &&
        node.tagName == 'A' &&
        node.nodes.length > 1 &&
        node.nodes.any((child) =>
            child is Element && RegExp(r'^H[1-6]$').hasMatch(child.tagName)),
    replacement: (content, node) {
      if (node is! Element) return content;
      final href = node.getAttribute('href');
      final title = node.getAttribute('title');

      // Extract the heading — use outerHTML to preserve the heading tag
      final headingNode = selectOne(node, 'h1, h2, h3, h4, h5, h6');

      final headingContent = headingNode != null
          ? turndownService.turndown(headingNode.outerHTML)
          : '';

      // Remove the heading from the content
      headingNode?.remove();

      // Convert the remaining content
      final remainingContent = turndownService.turndown(serializeHTML(node));

      // Construct the new markdown
      var markdown = '$headingContent\n\n$remainingContent\n\n';
      final destination = _formatMarkdownLinkDestination(href ?? '');
      if (destination.isNotEmpty) {
        markdown +=
            '[View original]($destination${_formatMarkdownLinkTitle(title)})';
      }

      return markdown;
    },
  ));

  turndownService.addRule(_Rule(
    filter: (node) =>
        node is Element &&
        node.tagName == 'OL' &&
        node.classList.contains('ltx_enumerate'),
    replacement: (content, node) {
      if (node is! Element) return content;

      final items = <String>[];
      final children = node.children;
      for (var index = 0; index < children.length; index++) {
        final item = children[index];
        final itemContent = serializeHTML(item).replaceFirst(
          RegExp(r'^<span class="ltx_tag ltx_tag_item">\d+\.<\/span>\s*'),
          '',
        );
        items.add('${index + 1}. ${turndownService.turndown(itemContent)}');
      }

      return '\n\n${items.join('\n\n')}\n\n';
    },
  ));

  turndownService.addRule(_Rule(
    filter: (node) {
      if (node is! Element) return false;
      final id = node.getAttribute('id');
      return node.tagName == 'SUP' && id != null && id.startsWith('fnref:');
    },
    replacement: (content, node) {
      if (node is! Element) return content;
      final id = node.getAttribute('id')!;
      final referenceId = id.substring('fnref:'.length);
      // Nested conversions may not contain the footnote definition.
      final anchor = selectOne(node, 'a[href^="#fn:"]');
      final href = anchor?.getAttribute('href');
      final rawLinked = href == null
          ? ''
          : (href.length > '#fn:'.length ? href.substring('#fn:'.length) : '');
      final linkedId = _decodeFragment(rawLinked);
      final ownerDoc = _ownerDocument(node);
      final String primaryId;
      if (linkedId.isNotEmpty) {
        primaryId = linkedId;
      } else if (ownerDoc != null &&
          _getElementById(ownerDoc, 'fn:$referenceId') != null) {
        primaryId = referenceId;
      } else {
        primaryId = referenceId.replaceFirst(RegExp(r'-\d+$'), '');
      }
      return '[^${_formatFootnoteId(primaryId)}]';
    },
  ));

  // Footnotes list
  turndownService.addRule(_Rule(
    filter: (node) {
      if (node is! Element) return false;
      final parent = node.parentNode;
      return node.tagName == 'OL' &&
          parent is Element &&
          parent.getAttribute('id') == 'footnotes';
    },
    replacement: (content, node) {
      if (node is! Element) return content;

      final references = node.children.map((li) {
        String? id;
        final liId = li.getAttribute('id');
        if (liId != null) {
          if (liId.startsWith('fn:')) {
            id = liId.replaceFirst('fn:', '');
          } else {
            final match =
                RegExp(r'cite_note-(.+)').firstMatch(liId.split('/').last);
            id = match?[1] ?? liId;
          }
        }

        // Remove the leading sup element if its content matches the footnote id
        final supElement = selectOne(li, 'sup');
        if (supElement != null &&
            id != null &&
            _textContent(supElement).trim() == id) {
          supElement.remove();
        }

        final referenceContent = turndownService.turndown(serializeHTML(li));
        // Remove the backlink from the footnote content
        final cleanedContent =
            referenceContent.replaceFirst(RegExp(r'\s*↩︎$'), '').trim();
        return '[^${_formatFootnoteId(id ?? '')}]: $cleanedContent';
      }).join('\n\n');
      return '\n\n$references\n\n';
    },
  ));

  // General removal rules for various website elements
  turndownService.addRule(_Rule(
    filter: (node) {
      if (node is! Element) return false;
      // Remove the Defuddle backlink from the footnote content
      if ((node.getAttribute('href') ?? '').contains('#fnref')) return true;
      if (node.classList.contains('footnote-backref')) return true;
      return false;
    },
    replacement: (_, __) => '',
  ));

  turndownService.addRule(_Rule(
    filter: (node) =>
        node is Text &&
        node.parentNode != null &&
        node.parentNode is Element &&
        (node.parentNode as Element).tagName == 'TD',
    replacement: (content, _) => content,
  ));

  turndownService.addRule(_Rule(
    filter: (node) => _tagIs(node, 'pre'),
    replacement: (content, node) {
      if (node is! Element) return content;

      final codeElement = selectOne(node, 'code');
      if (codeElement == null) return content;

      final language = _firstNonEmpty([
            codeElement.getAttribute('data-lang'),
            codeElement.getAttribute('data-language'),
            _matchLanguage(codeElement.getAttribute('class')),
            node.getAttribute('data-language'),
          ]) ??
          '';
      final code = _textContent(codeElement);

      return _formatFencedCode(code, language);
    },
  ));

  turndownService.addRule(_Rule(
    filter: (node) {
      if (node is! Element) return false;
      return node.tagName.toLowerCase() == 'math' ||
          node.classList.contains('mwe-math-element') ||
          node.classList.contains('mwe-math-fallback-image-inline') ||
          node.classList.contains('mwe-math-fallback-image-display');
    },
    replacement: (content, node) {
      if (node is! Element) return content;

      var latex = _extractLatex(node);

      // Remove leading and trailing whitespace
      latex = latex.trim();

      // Check if the math element is within a table
      final isInTable = closestElementOf(node, 'table') != null;

      // Check if it's an inline or block math element
      final parent = node.parentNode;
      final previousSibling = parent is Element ? parent.previousSibling : null;
      final isBlock = !isInTable &&
          (node.getAttribute('display') == 'block' ||
              node.classList.contains('mwe-math-fallback-image-display') ||
              _isOnlyMathInParagraph(node) ||
              (parent is Element &&
                  parent.classList.contains('mwe-math-element') &&
                  previousSibling is Element &&
                  previousSibling.tagName.toLowerCase() == 'p'));

      if (isBlock) {
        latex = _formatBlockLatex(latex);
        return _formatMath(latex, true);
      } else {
        // For inline math, ensure there's a space before and after if needed
        final prevNode = node.previousSibling;
        final nextNode = node.nextSibling;
        final prevChar = _lastChar(_textContent(prevNode));
        final nextChar = _firstChar(_textContent(nextNode));

        final isStartOfLine = prevNode == null ||
            (prevNode is Text && prevNode.data.trim().isEmpty);
        final isEndOfLine = nextNode == null ||
            (nextNode is Text && nextNode.data.trim().isEmpty);

        // Turndown already moves edge whitespace outside the element.
        final text = _textContent(node);
        final leftSpace = (!isStartOfLine &&
                !RegExp(r'^\s').hasMatch(text) &&
                RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(prevChar))
            ? ' '
            : '';
        final rightSpace = (!isEndOfLine &&
                !RegExp(r'\s$').hasMatch(text) &&
                RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(nextChar))
            ? ' '
            : '';

        return '$leftSpace${_formatMath(latex, false)}$rightSpace';
      }
    },
  ));

  turndownService.addRule(_Rule(
    filter: (node) =>
        node is Element &&
        (node.classList.contains('math') || node.classList.contains('katex')),
    replacement: (content, node) {
      if (node is! Element) return content;

      // Try to find the original LaTeX content
      // 1. Check data-latex attribute
      var latex = node.getAttribute('data-latex');

      // 2. If no data-latex, try to get from .katex-mathml
      if (latex == null || latex.isEmpty) {
        final mathml = selectOne(
            node, '.katex-mathml annotation[encoding="application/x-tex"]');
        latex = mathml != null ? _textContent(mathml) : '';
      }

      // 3. If still no content, use text content as fallback
      if (latex.isEmpty) {
        latex = _textContent(node).trim();
      }

      // Determine if it's an inline formula
      final mathElement = selectOne(node, '.katex-mathml math');
      final isInline = node.classList.contains('math-inline') ||
          (mathElement != null &&
              mathElement.getAttribute('display') != 'block');

      return _formatMath(latex, !isInline);
    },
  ));

  // All callout types (GitHub alerts, Bootstrap alerts, callout asides) are
  // standardized to div.callout[data-callout] in callouts.ts
  turndownService.addRule(_Rule(
    filter: (node) =>
        node is Element &&
        (node.getAttribute('data-callout') ?? '').isNotEmpty &&
        node.classList.contains('callout'),
    replacement: (content, node) {
      if (node is! Element) return content;
      final rawType = node.getAttribute('data-callout') ?? 'note';
      final type =
          RegExp(r'^[a-z0-9_-]+$', caseSensitive: false).hasMatch(rawType)
              ? rawType
              : 'note';

      // Fold indicator: data-callout-fold="-" means collapsed, "+" means
      // collapsible but open, absent means not foldable.
      final fold = node.getAttribute('data-callout-fold');
      final foldIndicator = fold == '-' || fold == '+' ? fold : '';

      // Extract title from .callout-title-inner
      final titleInner = selectOne(node, '.callout-title-inner');
      final title = escapeInlineText(
          (titleInner != null ? _textContent(titleInner).trim() : '').isNotEmpty
              ? _textContent(titleInner!).trim()
              : _capitalize(type));

      // Remove the title from the DOM so it doesn't appear in content
      final titleDiv = selectOne(node, '.callout-title');
      titleDiv?.remove();

      // Re-convert without the title element
      final contentEl = selectOne(node, '.callout-content');
      final calloutContent = contentEl != null
          ? turndownService.turndown(serializeHTML(contentEl))
          : turndownService.turndown(serializeHTML(node));

      final lines = _trimmedLines(calloutContent);
      final quotedContent = lines.map((line) => '> $line').join('\n');

      return '\n\n> [!$type]$foldIndicator $title\n$quotedContent\n\n';
    },
  ));

  try {
    // Strip <wbr> tags — word break opportunity hints that are invisible in
    // browsers but would insert unwanted spaces during Turndown conversion.
    content =
        content.replaceAll(RegExp(r'<wbr\s*/?>', caseSensitive: false), '');

    var markdown = turndownService.turndown(content);

    // Remove the title from the beginning of the content if it exists
    final titleMatch = RegExp(r'^# .+\n+').firstMatch(markdown);
    if (titleMatch != null) {
      markdown = markdown.substring(titleMatch.end);
    }

    markdown = transformOutsideCodeFences(markdown, (text) {
      final result = text
          // Remove any empty links e.g. [](example.com) that remain, and lines
          // left empty by them. But don't affect image links like ![](image.jpg)
          .replaceAll(
              RegExp(r'^[ \t]*(?<!!)\[]\([^)]+\)[ \t]*\n', multiLine: true), '')
          .replaceAll(RegExp(r'(?<!!)\[]\([^)]+\)'), '')
          // Add a space between exclamation marks and image syntax ![ e.g.
          // "Yey!![IMG](url)" becomes "Yey! ![IMG](url)" to prevent the parser
          // from misinterpreting the ! as part of the image markup. Also handles
          // linked images: "Yey![![IMG](src)](href)"
          .replaceAll(RegExp(r'!(?=!\[|\[!\[)'), '! ')
          // Remove any consecutive newlines more than two
          .replaceAll(RegExp(r'\n{3,}'), '\n\n')
          // Collapse runs of empty blank blockquote lines that start with a >
          .replaceAllMapped(_blankQuoteLineRun, (m) => m[1]!);
      return result;
    });

    return markdown.trim();
  } catch (error) {
    // ignore: avoid_print
    print('Error converting HTML to Markdown: $error');
    final runs =
        RegExp(r'`+').allMatches(content).map((m) => m[0]!.length + 1).toList();
    final fence = _repeat('`', [3, ...runs].reduce(math.max));
    return 'Partial conversion completed with errors. Original HTML:\n\n'
        '${fence}html\n$content\n$fence';
  }
}

List<String> _trimmedLines(String text) => text.trim().split('\n');

/// Applies the markdown conversion to a [DefuddleResponse].
void toMarkdown(
  DefuddleResponse result,
  DefuddleOptions options,
  String url,
) {
  if (options.markdown) {
    result.content = createMarkdownContent(result.content, url);
  } else if (options.separateMarkdown) {
    result.contentMarkdown = createMarkdownContent(result.content, url);
  }
}

// --- Turndown escape table ---------------------------------------------------

/// Turndown's `escape` implementation, before the tag-like-sequence override.
String _baseEscape(String input) {
  var s = input;
  s = s.replaceAll('\\', '\\\\');
  s = s.replaceAll('*', r'\*');
  s = s.replaceAllMapped(RegExp(r'^-'), (_) => r'\-');
  s = s.replaceAllMapped(RegExp(r'^\+ '), (_) => r'\+ ');
  s = s.replaceAllMapped(RegExp(r'^(=+)'), (m) => '\\${m[1]}');
  s = s.replaceAllMapped(RegExp(r'^(#{1,6}) '), (m) => '\\${m[1]} ');
  s = s.replaceAll('`', r'\`');
  s = s.replaceAllMapped(RegExp(r'^~~~'), (_) => r'\~~~');
  s = s.replaceAll('[', r'\[');
  s = s.replaceAll(']', r'\]');
  s = s.replaceAllMapped(RegExp(r'^>'), (_) => r'\>');
  s = s.replaceAll('_', r'\_');
  s = s.replaceAllMapped(RegExp(r'^(\d+)\. '), (m) => '${m[1]}\\. ');
  return s;
}
