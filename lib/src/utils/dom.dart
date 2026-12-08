// ignore_for_file: implementation_imports
/// DOM helpers. Faithful port of `src/utils/dom.ts`, plus the small extension
/// layer `package:html` lacks (`matches`, `closest`, `getAttribute`, `tagName`,
/// `textContent`) and a selector adapter that tolerates `:has()` / `:scope`.
library;

import 'package:csslib/parser.dart' as css_parser;
import 'package:csslib/visitor.dart' as css_visitor;
import 'package:html/dom.dart';
// package:html does not expose a single-element matcher in 0.15.7; reuse the
// same evaluator its own `querySelector` uses.
import 'package:html/src/query_selector.dart' show SelectorEvaluator;
import 'package:html/parser.dart' show parseFragment;

// --- Extension layer over package:html ---------------------------------------

extension NodeExtensions on Node {
  /// Uppercase tag name for elements, `#text`/`#comment`/`#document` otherwise.
  String get nodeName {
    final node = this;
    if (node is Element) return node.tagName;
    if (node is Text) return '#text';
    if (node is Comment) return '#comment';
    if (node is Document) return '#document';
    if (node is DocumentFragment) return '#document-fragment';
    return '';
  }

  Element? get parentElement =>
      parentNode is Element ? parentNode as Element : null;

  Node? get previousSibling {
    final p = parentNode;
    if (p == null) return null;
    final i = p.nodes.indexOf(this);
    return i > 0 ? p.nodes[i - 1] : null;
  }

  Node? get nextSibling {
    final p = parentNode;
    if (p == null) return null;
    final i = p.nodes.indexOf(this);
    return i >= 0 && i + 1 < p.nodes.length ? p.nodes[i + 1] : null;
  }

  Element? get firstElementChild {
    for (final n in nodes) {
      if (n is Element) return n;
    }
    return null;
  }

  /// Append [node], detaching it from any previous parent first.
  void appendChild(Node node) {
    node.remove();
    nodes.add(node);
  }

  void removeChild(Node node) => node.remove();

  void replaceChildren() => nodes.clear();

  /// Raw attribute map access needs string keys; `AttributeName` keys stringify
  /// to `prefix:name`.
  String? getAttribute(String name) {
    final direct = attributes[name];
    if (direct != null) return direct;
    final lower = name.toLowerCase();
    for (final entry in attributes.entries) {
      if (entry.key.toString().toLowerCase() == lower) return entry.value;
    }
    return null;
  }

  void setAttribute(String name, String value) => attributes[name] = value;

  bool hasAttribute(String name) => getAttribute(name) != null;

  void removeAttribute(String name) {
    if (attributes.containsKey(name)) {
      attributes.remove(name);
      return;
    }
    final lower = name.toLowerCase();
    Object? key;
    for (final k in attributes.keys) {
      if (k.toString().toLowerCase() == lower) {
        key = k;
        break;
      }
    }
    if (key != null) attributes.remove(key);
  }

  String get textContent => text ?? '';

  set textContent(String value) => text = value;
}

extension ElementExtensions on Element {
  /// Uppercase tag name, matching the browser `tagName` contract.
  String get tagName => localName!.toUpperCase();

  String get innerHTML => innerHtml;

  set innerHTML(String value) => innerHtml = value;

  String get outerHTML => outerHtml;

  /// Browser-style alias for `classes`.
  CssClassSet get classList => classes;

  /// Browser-style alias for `clone(deep)`.
  Element cloneNode([bool deep = false]) => clone(deep);
}

extension NodeAliases on Node {
  /// Browser-style alias for `nodes`.
  List<Node> get childNodes => nodes;
}

// --- Selector adapter --------------------------------------------------------
//
// package:html's engine (csslib) does not implement `:has()` and may not
// implement `:scope`. We strip `:has(...)` / `:not(:has(...))` into post-filters
// and rewrite `:scope` to a temporary attribute on the root.

final RegExp _notHasRe = RegExp(r':not\(:has\(([^)]*)\)\)');
final RegExp _hasRe = RegExp(r':has\(([^)]*)\)');
final RegExp _nthOfTypeRe = RegExp(r':nth-of-type\(\s*(\d+)\s*\)');
final RegExp _nthChildRe = RegExp(r':nth-child\(\s*(\d+)\s*\)');
final RegExp _ciNotAttrRe = RegExp(
    r''':not\(\s*\[([\w:-]+)\s*([\^$*~|]?=)\s*(?:"([^"]*)"|'([^']*)'|([^\]\s]+))\s+i\]\s*\)''');
final RegExp _ciAttrRe = RegExp(
    r'''\[([\w:-]+)\s*([\^$*~|]?=)\s*(?:"([^"]*)"|'([^']*)'|([^\]\s]+))\s+i\]''');
const String _scopeAttr = 'data-defuddle-scope';

class _CiAttr {
  _CiAttr(this.name, this.op, this.value);
  final String name;
  final String op;
  final String value;
}

_CiAttr _ciFromMatch(Match m) => _CiAttr(
      m[1]!,
      m[2]!,
      m[3] ?? m[4] ?? m[5] ?? '',
    );

bool _ciAttrMatch(Element el, _CiAttr c) {
  final raw = el.getAttribute(c.name);
  if (raw == null) return false;
  final v = raw.toLowerCase();
  final target = c.value.toLowerCase();
  return switch (c.op) {
    '=' => v == target,
    '~=' => v.split(RegExp(r'\s+')).any((t) => t.isNotEmpty && t == target),
    '|=' => v == target || v.startsWith('$target-'),
    '^=' => v.startsWith(target),
    r'$=' => v.endsWith(target),
    '*=' => v.contains(target),
    _ => false,
  };
}

/// 1-based position among the parent's element children with the same tag.
bool _nthOfType(Element el, int n) {
  final parent = el.parentNode;
  if (parent == null) return false;
  var index = 0;
  for (final child in parent.nodes) {
    if (child is Element && child.localName == el.localName) {
      index++;
      if (identical(child, el)) return index == n;
    }
  }
  return false;
}

/// 1-based position among the parent's element children.
bool _nthChild(Element el, int n) {
  final parent = el.parentNode;
  if (parent == null) return false;
  var index = 0;
  for (final child in parent.nodes) {
    if (child is Element) {
      index++;
      if (identical(child, el)) return index == n;
    }
  }
  return false;
}

/// A selector reduced to base CSS plus manual predicates for the tokens the
/// engine cannot evaluate (`:has`, case-insensitive attributes).
class _PreparedSelector {
  _PreparedSelector(this.cleaned, this.positive, this.negative);
  final String cleaned;
  final List<bool Function(Element)> positive;
  final List<bool Function(Element)> negative;
}

_PreparedSelector _prepare(String selector) {
  final positive = <bool Function(Element)>[];
  final negative = <bool Function(Element)>[];
  var cleaned = selector;

  cleaned = cleaned.replaceAllMapped(_notHasRe, (m) {
    final arg = m[1]!;
    negative.add((e) => selectAll(e, arg).isEmpty);
    return '';
  });
  cleaned = cleaned.replaceAllMapped(_hasRe, (m) {
    final arg = m[1]!;
    positive.add((e) => selectAll(e, arg).isNotEmpty);
    return '';
  });
  cleaned = cleaned.replaceAllMapped(_ciNotAttrRe, (m) {
    final c = _ciFromMatch(m);
    negative.add((e) => !_ciAttrMatch(e, c));
    return '';
  });
  cleaned = cleaned.replaceAllMapped(_ciAttrRe, (m) {
    final c = _ciFromMatch(m);
    positive.add((e) => _ciAttrMatch(e, c));
    return '';
  });
  cleaned = cleaned.replaceAllMapped(_nthOfTypeRe, (m) {
    final n = int.parse(m[1]!);
    positive.add((e) => _nthOfType(e, n));
    return '';
  });
  cleaned = cleaned.replaceAllMapped(_nthChildRe, (m) {
    final n = int.parse(m[1]!);
    positive.add((e) => _nthChild(e, n));
    return '';
  });

  return _PreparedSelector(cleaned.trim(), positive, negative);
}

/// All descendants of [root] matching [selector], tolerant of unsupported
/// tokens. Splits groups on top-level commas and evaluates each group's
/// `:has` / case-insensitive predicates in isolation.
List<Element> selectAll(Node root, String selector) {
  final groups = splitSelectorGroups(selector);
  final scopeRoot =
      root is Element && selector.contains(':scope') ? root : null;
  if (scopeRoot != null) scopeRoot.attributes[_scopeAttr] = '';

  final seen = <Element>{};
  try {
    for (final group in groups) {
      final prepared = _prepare(group);
      var cleaned = prepared.cleaned;
      if (scopeRoot != null) {
        cleaned = cleaned.replaceAll(':scope', '[$_scopeAttr]');
      }
      var base = cleaned.trim();
      if (base.isEmpty) base = '*';

      var elements = _tryQueryAll(root, base);
      if (prepared.positive.isNotEmpty) {
        elements = elements
            .where((e) => prepared.positive.every((p) => p(e)))
            .toList();
      }
      if (prepared.negative.isNotEmpty) {
        elements = elements
            .where((e) => prepared.negative.every((p) => p(e)))
            .toList();
      }
      seen.addAll(elements);
    }
  } finally {
    scopeRoot?.removeAttribute(_scopeAttr);
  }
  // Restore document order: the original `querySelectorAll` returns matches
  // in tree order, but splitting selector groups reorders them. Processing a
  // descendant before its wrapper changes pipeline behavior.
  return _orderByDocument(root, seen);
}

List<Element> _orderByDocument(Node root, Set<Element> matched) {
  if (matched.isEmpty) return const [];
  final ordered = <Element>[];
  void walk(Node node) {
    for (final child in node.nodes) {
      if (child is! Element) continue;
      if (matched.contains(child)) ordered.add(child);
      walk(child);
    }
  }

  walk(root);
  return ordered;
}

/// First descendant of [root] matching [selector].
Element? selectOne(Node root, String selector) {
  final all = selectAll(root, selector);
  return all.isEmpty ? null : all.first;
}

/// `matches()` with `:has()` / case-insensitive-attribute support.
bool matchesSafe(Element el, String selector) {
  final prepared = _prepare(selector);
  final base = prepared.cleaned;
  var ok = base.isEmpty ? true : _tryMatches(el, base);
  if (ok) ok = prepared.positive.every((p) => p(el));
  if (ok) ok = prepared.negative.every((p) => p(el));
  return ok;
}

/// `closest()` with `:has()` support. Named to avoid clashing with any future
/// `package:html` member.
Element? closestElementOf(Element? el, String selector) {
  var current = el;
  while (current != null) {
    if (matchesSafe(current, selector)) return current;
    current = current.parentElement;
  }
  return null;
}

List<Element> _tryQueryAll(Node root, String selector) {
  try {
    if (root is Document) return root.querySelectorAll(selector);
    if (root is Element) return root.querySelectorAll(selector);
    if (root is DocumentFragment) return root.querySelectorAll(selector);
  } catch (_) {
    // Unsupported selector for this engine — skip gracefully.
  }
  return const <Element>[];
}

bool _tryMatches(Element el, String selector) {
  try {
    final errors = <css_parser.Message>[];
    final css_visitor.SelectorGroup? group =
        css_parser.parseSelectorGroup(selector, errors: errors);
    if (group == null || errors.isNotEmpty) return false;
    return SelectorEvaluator().matches(el, group);
  } catch (_) {
    return false;
  }
}

/// Split a selector list on commas that are not inside brackets, parens, or
/// quotes.
List<String> splitSelectorGroups(String selector) {
  final parts = <String>[];
  final buffer = StringBuffer();
  var depth = 0;
  String? quote;
  for (var i = 0; i < selector.length; i++) {
    final ch = selector[i];
    if (quote != null) {
      buffer.write(ch);
      if (ch == quote) quote = null;
      continue;
    }
    if (ch == '"' || ch == "'") {
      quote = ch;
      buffer.write(ch);
      continue;
    }
    if (ch == '(' || ch == '[') depth++;
    if (ch == ')' || ch == ']') depth--;
    if (ch == ',' && depth == 0) {
      parts.add(buffer.toString());
      buffer.clear();
      continue;
    }
    buffer.write(ch);
  }
  final tail = buffer.toString();
  if (tail.trim().isNotEmpty) parts.add(tail);
  return parts;
}

// --- Ported helpers ----------------------------------------------------------

/// Move all child nodes from [source] to [target], clearing [target] first.
void transferContent(Node source, Node target) {
  target.replaceChildren();
  while (source.nodes.isNotEmpty) {
    final child = source.nodes.first;
    child.remove();
    target.nodes.add(child);
  }
}

/// Read an element's inner HTML.
String serializeHTML(Element el) => el.innerHtml;

/// Decode HTML entities in a string via a `<textarea>`.
String decodeHTMLEntities(Document doc, String text) {
  final textarea = Element.tag('textarea')..innerHtml = text;
  return textarea.text;
}

/// Escape HTML special characters.
String escapeHtml(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// Safely get an element's class name.
String getClassName(Element el) =>
    el.attributes['class'] ?? el.getAttribute('class') ?? '';

final RegExp _responsiveShowRe = RegExp(
    r'^(sm|md|lg|xl|2xl|min-\[|max-\[):(?:block|flex|grid|inline|table|contents)');

/// True when a class string contains responsive Tailwind show utilities.
bool hasResponsiveShowClass(String className) =>
    className.split(RegExp(r'\s+')).any((t) => _responsiveShowRe.hasMatch(t));

final RegExp _dangerousWhitespaceRe = RegExp(r'[\s\u0000-\u001F]+');

/// True when a URL uses a dangerous protocol.
bool isDangerousUrl(String url, {bool allowInlineImage = true}) {
  final normalized = url.replaceAll(_dangerousWhitespaceRe, '').toLowerCase();
  if (normalized.startsWith('javascript:') || normalized.startsWith('blob:')) {
    return true;
  }
  if (normalized.startsWith('data:')) {
    return !(allowInlineImage && normalized.startsWith('data:image/'));
  }
  return false;
}

const Set<String> _unsafeElementTags = {
  'SCRIPT',
  'STYLE',
  'NOSCRIPT',
  'TEMPLATE',
  'FRAME',
  'FRAMESET',
  'OBJECT',
  'EMBED',
  'APPLET',
  'BASE',
  'ANIMATE',
  'SET',
  'ANIMATEMOTION',
  'ANIMATETRANSFORM',
  'ANIMATECOLOR',
  'DISCARD',
};

const String unsafeElementSelector =
    'script:not([type^="math/"]), style, noscript, template, frame, frameset, '
    'object, embed, applet, base, animate, set, animatemotion, '
    'animatetransform, animatecolor, discard, animateMotion, '
    'animateTransform, animateColor, math title';

const Set<String> _urlAttributes = {
  'href',
  'src',
  'action',
  'formaction',
  'xlink:href',
};

bool _isUnsafeElement(Element el) {
  final tag = el.tagName.toUpperCase();
  if (tag == 'SCRIPT') {
    return !(el.getAttribute('type') ?? '').toLowerCase().startsWith('math/');
  }
  if (tag == 'TITLE') return closestElementOf(el, 'math') != null;
  return _unsafeElementTags.contains(tag);
}

void _neutralizeUnsafeElement(Element el) {
  el.attributes.clear();
  el.nodes.clear();
}

/// Strip unsafe elements/attributes from [root]. Returns true if the root
/// itself was unsafe and had to be neutralized.
bool stripUnsafeElements(Element root) {
  final unsafeRoot = _isUnsafeElement(root);
  if (unsafeRoot) _neutralizeUnsafeElement(root);

  for (final el in selectAll(root, unsafeElementSelector)) {
    el.remove();
  }

  final all = [root, ...selectAll(root, '*')];
  for (final el in all) {
    final keys = el.attributes.keys.toList();
    for (final key in keys) {
      final name = key.toString().toLowerCase();
      if (name.startsWith('on') || name == 'srcdoc') {
        el.attributes.remove(key);
      } else if (_urlAttributes.contains(name)) {
        final value = el.attributes[key] ?? '';
        // SVG data URLs can run scripts in iframes.
        final allowInlineImage =
            !(name == 'src' && el.tagName.toUpperCase() == 'IFRAME');
        if (isDangerousUrl(value, allowInlineImage: allowInlineImage)) {
          el.attributes.remove(key);
        }
      }
    }
  }

  return unsafeRoot;
}

/// True if [el] belongs directly to [ancestor] with no intervening TABLE.
bool isDirectTableChild(Node el, Node ancestor) {
  var parent = el.parentNode;
  while (parent != null && parent != ancestor) {
    if (parent is Element && parent.tagName == 'TABLE') return false;
    parent = parent.parentNode;
  }
  return parent == ancestor;
}

/// Document order without relying on compareDocumentPosition.
bool isNodeBefore(Node node, Node other) {
  if (node == other) return false;
  List<Node> ancestors(Node current) {
    final path = <Node>[];
    Node? n = current;
    while (n != null) {
      path.add(n);
      n = n.parentNode;
    }
    return path;
  }

  final left = ancestors(node);
  final right = ancestors(other);
  if (left.last != right.last) return false;
  while (left.isNotEmpty && right.isNotEmpty && left.last == right.last) {
    left.removeLast();
    right.removeLast();
  }
  if (left.isEmpty) return true;
  if (right.isEmpty) return false;
  Node? sibling = left.last.nextSibling;
  while (sibling != null) {
    if (sibling == right.last) return true;
    sibling = sibling.nextSibling;
  }
  return false;
}

/// Remove `<template>` blocks from an HTML string.
///
/// `package:html` hoists template children out as siblings (linkedom keeps them
/// in `.content`, invisible to traversal). Stripping them at the parse boundary
/// makes template markup inert, matching the browser/upstream behavior.
String stripTemplateElements(String html) => html.replaceAll(
    RegExp(
      r'<template\b(?![^>]*\b(?:id|shadowrootmode|shadowroot)\b)[^>]*>[\s\S]*?</template\s*>',
      caseSensitive: false,
    ),
    '');

/// Parse an HTML string into a DocumentFragment.
DocumentFragment parseHTML(Document doc, String html) {
  if (html.isEmpty) return DocumentFragment();
  return parseFragment(html);
}

final RegExp _plainCssIdentRe = RegExp(r'^(?:--|-?[a-zA-Z_])[a-zA-Z0-9_-]*$');
final RegExp _unselectableValueRe = RegExp(r'\x00|[^\S\t\n\f\r ]');
final RegExp _escapeQuotesRe = RegExp(r'["\\]');
final RegExp _controlRe = RegExp(r'[\x01-\x1f\x7f]');

/// Build a selector matching a class token or ID, or null if it cannot be
/// round-tripped through the engine.
String? classOrIdSelector(String attribute, String value) {
  if (value.isEmpty || _unselectableValueRe.hasMatch(value)) return null;
  if (_plainCssIdentRe.hasMatch(value)) {
    return (attribute == 'class' ? '.' : '#') + value;
  }
  final escaped = value
      .replaceAllMapped(_escapeQuotesRe, (m) => '\\${m[0]}')
      .replaceAllMapped(
        _controlRe,
        (m) => '\\${m[0]!.codeUnitAt(0).toRadixString(16)} ',
      );
  return '[$attribute${attribute == 'class' ? '~' : ''}="$escaped"]';
}
