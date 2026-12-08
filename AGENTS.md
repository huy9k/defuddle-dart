# Agent Guidelines

Nouns and local exceptions only. Portable rules live in the global `AGENTS.md`.

## Design & Boundaries

- **Single Authority** — `lib/src/version.dart` is the declared upstream binding
  (`upstreamDefuddleVersion` + commit). Bump it with `pubspec.yaml` together;
  never let the port and the binding drift.
- **Shape Follows Tier** — `lib/src/` mirrors upstream `src/` one-to-one
  (`foo-bar.ts` → `foo_bar.dart`, `_base.ts` → `base.dart`). Do not regroup files;
  the directory layout is the diff surface against upstream.

## Contracts & Interfaces

- **The Contract Carries the Shape** — `package:html` has no `matches`/`closest`
  and no `:has`, `:scope`, `[attr="x" i]`, or `:nth-*`. Route any such selector
  through `selectAll` / `selectOne` / `matchesSafe` / `closestElementOf` in
  `lib/src/utils/dom.dart`; a native `querySelector` silently returns nothing.
- **Sole Residency Folds Inward** — the DOM adapter is the only place that emulates
  CSS selector features. Never re-implement selector logic at a call site.

## Data & Resources

- **Pay For What The Screen Needs** — the fixture corpus in `test/fixtures` and
  `test/expected` is the parity oracle. Never change an expected file to match
  buggy output; fix the port or record the name in
  `test/conformance/baseline.txt` with a reason.

## Integration & Failure

- **Silent Failure Is the Enemy of Integration** — `getComputedStyle` /
  `styleSheets` stubs return null by design (no CSSOM). Keep the null guards; do
  not introduce a fake CSS model.
- **`package:html` hoists `<template>` children** as siblings (linkedom hides them
  in `.content`). Strip inert templates at the parse boundary with
  `stripTemplateElements` (`utils/dom.dart`); it deliberately keeps templates with
  `id`/`shadowroot*` so React streaming and declarative shadow roots still work.
  Never blanket-remove all templates.

## Continuity & Feedback

- **Status, Not Chatter** — the single gate is `make handoff`
  (format-check + analyze + test). Do not run ad-hoc `tsc`/`jest`-style checks.

## Knowledge & Craft

- **Constraints You Care About Are Executable** — parity is enforced by
  `test/conformance/fixtures_test.dart` against `baseline.txt`, not by prose.
- **Known divergence** — LaTeX→MathML (`temml`) is not ported; LaTeX-only math is
  preserved as `data-latex` text. MathML→LaTeX *is* ported
  (`lib/src/utils/mathml_to_latex.dart`, a Dart port of `mathml-to-latex@1.8.0`;
  reference source in `tool/_reference/`).
