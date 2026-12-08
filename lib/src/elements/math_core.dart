/// Math rules. Port of `src/elements/math.core.ts`, extended to fill
/// `data-latex` from MathML because the `mathml-to-latex` port is available.
///
/// Upstream's full/node build converts MathML→LaTeX here (via
/// `getLatexFromElement`) and stores it in `data-latex` before whitespace
/// cleanup runs. Markdown then prefers that attribute. Keeping the same order is
/// what preserves spaces inside `<mtext>`.
library;

import 'package:html/dom.dart';

import '../utils/mathml_to_latex.dart';
import 'math_base.dart';

/// Best-effort LaTeX for an element: existing LaTeX attributes first, then a
/// MathML→LaTeX conversion. Mirrors `math.full.ts` minus the Temml direction.
String? getLatexFromElement(Element el) {
  final basic = getBasicLatexFromElement(el);
  if (basic != null && basic.isNotEmpty) return basic;

  final mathData = getMathMLFromElement(el);
  final mathml = mathData?.mathml;
  if (mathml != null && mathml.isNotEmpty) {
    try {
      final converted = convertMathMLToLatex(mathml);
      if (converted.isNotEmpty) return converted;
    } catch (_) {
      // Fall through to null; the caller keeps the MathML content.
    }
  }
  return null;
}

/// Clean math element. When no LaTeX was supplied, derive it from the MathML.
Element createCleanMathEl(
    MathData? mathData, String? latex, bool isBlock, Document doc) {
  final effectiveLatex = (latex != null && latex.isNotEmpty)
      ? latex
      : _latexFromMathData(mathData);
  return createMathElement(mathData, effectiveLatex, isBlock, doc);
}

String? _latexFromMathData(MathData? mathData) {
  final mathml = mathData?.mathml;
  if (mathml == null || mathml.isEmpty) return null;
  try {
    final converted = convertMathMLToLatex(mathml);
    return converted.isEmpty ? null : converted;
  } catch (_) {
    return null;
  }
}

final List<ElementRule> mathRules = createMathRules(getLatexFromElement);
