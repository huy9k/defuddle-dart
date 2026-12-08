/// Math entry point. Faithful port of `src/elements/math.ts`.
///
/// Upstream re-exports from `math.full`, which converts MathML→LaTeX and
/// LaTeX→MathML via `mathml-to-latex` + Temml. The Dart port has no equivalent
/// libraries, so this re-exports the core build instead: LaTeX-only math is kept
/// as text (`latexToMathML` returns null), exactly like `math.core`.
library;

export 'math_base.dart' show MathData;
export 'math_core.dart' show createCleanMathEl, mathRules;
