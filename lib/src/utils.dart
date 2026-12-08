/// Small shared helpers. Faithful port of `src/utils.ts`.
///
/// The browser-`getComputedStyle` helpers return null in every Dart target:
/// `package:html` has no CSSOM. Only the browser bundle of the original used
/// these values, and the pipeline already guards on a null result.
library;

import 'package:html/dom.dart';

import 'utils/dom.dart';

/// Computed-style placeholder. Always empty in Dart; the pipeline only reads
/// these fields behind a null check.
class ComputedStyle {
  const ComputedStyle({
    this.display = '',
    this.visibility = '',
    this.opacity = '',
    this.color = '',
  });

  final String display;
  final String visibility;
  final String opacity;
  final String color;
}

/// A window placeholder — `package:html` documents have no `defaultView`.
class WindowLike {
  const WindowLike();
}

bool isElement(Node? node) => node is Element;

bool isTextNode(Node? node) => node is Text;

/// Detect SVG elements. linkedom/JSDOM disagree on `namespaceURI`, so match a
/// nearest `<svg>` ancestor as well.
bool isSVGElement(Element el) =>
    closestElementOf(el, 'svg') != null ||
    el.namespaceUri == 'http://www.w3.org/2000/svg';

/// Always null in Dart (no CSSOM). Signature kept for call-site parity.
ComputedStyle? getComputedStyle(Element element) => null;

/// Always null in Dart.
WindowLike? getWindow(Document doc) => null;

/// First 200 characters of an element's text, trimmed.
String textPreview(Element el) {
  final text = (el.text).trim();
  return text.length <= 200 ? text : text.substring(0, 200);
}

/// Log a debug line when debug mode is on.
void logDebug(bool debug, String message, [List<Object?>? args]) {
  if (!debug) return;
  // ignore: avoid_print
  if (args == null || args.isEmpty) {
    print('Defuddle: $message');
  } else {
    print('Defuddle: $message ${args.join(' ')}');
  }
}

/// CJK character ranges for use in regex character classes (BMP only).
const String cjkCharRanges =
    '\\u3040-\\u309f\\u30a0-\\u30ff\\u3400-\\u4dbf\\u4e00-\\u9fff\\uf900-\\ufaff\\uac00-\\ud7af';

final RegExp _nbspRe = RegExp('\u00A0');
final RegExp _singleQuoteRe = RegExp('[\u2018\u2019\u201A\u201B]');
final RegExp _dashRe = RegExp('[\u2012\u2013\u2014\u2015]');
final RegExp _doubleQuoteRe = RegExp('[\u201C\u201D\u201E\u201F]');
final RegExp _ellipsisRe = RegExp('\u2026');
final RegExp _spaceRe = RegExp(r'\s+');

/// Canonicalize text for title/heading comparison.
String normalizeText(String text) {
  return text
      .replaceAll(_nbspRe, ' ')
      .replaceAll(_singleQuoteRe, "'")
      .replaceAll(_dashRe, '-')
      .replaceAll(_doubleQuoteRe, '"')
      .replaceAll(_ellipsisRe, '...')
      .replaceAll(_spaceRe, ' ')
      .trim()
      .toLowerCase();
}

/// Count words, treating CJK characters as one word each.
int countWords(String text) {
  if (text.isEmpty) return 0;

  var cjkCount = 0;
  var wordCount = 0;
  var inWord = false;

  for (var i = 0; i < text.length; i++) {
    final code = text.codeUnitAt(i);
    final isCjk = (code >= 0x3040 && code <= 0x309f) ||
        (code >= 0x30a0 && code <= 0x30ff) ||
        (code >= 0x3400 && code <= 0x4dbf) ||
        (code >= 0x4e00 && code <= 0x9fff) ||
        (code >= 0xf900 && code <= 0xfaff) ||
        (code >= 0xac00 && code <= 0xd7af);

    if (isCjk) {
      cjkCount++;
      inWord = false;
    } else if (code <= 32) {
      inWord = false;
    } else if (!inWord) {
      wordCount++;
      inWord = true;
    }
  }

  return cjkCount + wordCount;
}
