/// Full entry point. Port of `src/index.full.ts`.
///
/// Exposes the same surface as `defuddle.dart` plus the standalone markdown
/// helpers. Upstream's `index.full.ts` wraps the class so `parse()` applies
/// markdown; here callers either set `markdown` on the options or call
/// [toMarkdown] themselves, since Dart has no default export to swap.
library;

export 'src/markdown.dart' show createMarkdownContent, toMarkdown;
export 'defuddle.dart';
