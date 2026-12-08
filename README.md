# defuddle-dart

A Dart port of [Defuddle](https://github.com/kepano/defuddle) — extract the main
content and metadata from web pages.

**Bound upstream version:** `defuddle@0.19.13`
(`github.com/kepano/defuddle@aabdc3156a69a45a14fce20b9e4d6c6f571dfb0d`).

Every release of this package tracks one upstream release. That mapping lives in
`lib/src/version.dart` and the `pubspec.yaml` version. When a parity bug appears,
confirm the upstream tag first, then diff against it.

## Targets

One pure-Dart core runs on:

- Dart server and CLI (`dart run bin/defuddle.dart`)
- Flutter native
- Flutter web

The DOM layer is `package:html` plus a small adapter (`lib/src/utils/dom.dart`)
that supplies `matches`/`closest` and tolerant handling of `:has`, `:scope`,
`[attr="x" i]`, and `:nth-of-type`. It has no CSSOM, so browser-only
`getComputedStyle` heuristics are inert (matching the original Node bundle).

## Usage

Parse a `Document` (any source — `package:html`, a fetched page, etc.):

```dart
import 'package:html/parser.dart' show parse;
import 'package:defuddle/node.dart';

final doc = parse(html);
final result = await defuddle(doc, 'https://example.com/article');

print(result.title);
print(result.content);          // cleaned HTML
```

Ask for Markdown:

```dart
final result = await defuddle(
  doc,
  'https://example.com/article',
  DefuddleOptions(separateMarkdown: true),
);
print(result.contentMarkdown);
```

For synchronous parsing from an existing `Document`, use `package:defuddle/defuddle.dart`:

```dart
import 'package:defuddle/defuddle.dart';
final result = parse(doc, DefuddleOptions());
```

`package:defuddle/full.dart` additionally exports `toMarkdown` and
`createMarkdownContent`.

## CLI

```bash
# Local file
dart run bin/defuddle.dart parse page.html

# URL
dart run bin/defuddle.dart parse https://example.com/article

# Markdown / JSON / frontmatter
dart run bin/defuddle.dart parse page.html --markdown
dart run bin/defuddle.dart parse page.html --json
dart run bin/defuddle.dart parse page.html --frontmatter
```

Options: `-o/--output`, `-m/--markdown`, `-j/--json`, `-f/--frontmatter`,
`-p/--property`, `--debug`, `-l/--lang`, `-u/--user-agent`.

## Conformance

This port ships the upstream fixture corpus and compares its Markdown output
against `defuddle@0.19.13`.

```bash
dart run tool/conformance.dart
```

Current status: **250 / 250 fixtures match (100%)**, zero crashes.

`test/conformance/baseline.txt` is the regression guard: it is empty, and any
new mismatch fails the suite. Math now goes through a hand-ported
`mathml-to-latex` (`lib/src/utils/mathml_to_latex.dart`), and MathJax CHTML
glyphs are NFKC-folded before conversion.

Intentional non-goals:

- **LaTeX → MathML (Temml):** not ported. LaTeX-only math is preserved as
  `data-latex` text (core-bundle behavior). Markdown sources that already carry
  LaTeX are unaffected.
- **CSSOM:** no `getComputedStyle`/stylesheet model, so browser-only layout
  heuristics are inert (matching the original Node bundle).
- **Node CONNECT proxy:** not portable via `package:http`.

## Development

The single validation gate:

```bash
make handoff
```

It runs `dart format --set-exit-if-changed`, `dart analyze --fatal-warnings`,
and `dart test` (smoke + fixture conformance).

Layout mirrors upstream `src/` 1:1 under `lib/src/` (`foo-bar.ts` →
`foo_bar.dart`, `_base.ts` → `base.dart`). See `CONVENTIONS.md`.

## License

MIT, matching upstream.
