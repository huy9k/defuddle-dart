/// YAML frontmatter builder. Faithful port of `src/frontmatter.ts`.
library;

import 'types.dart';
import 'utils.dart';

/// Count words, treating each CJK character as one word (mirrors [countWords]),
/// and truncate the text once [maxWords] is exceeded.
String _truncateWords(String text, int maxWords) {
  var words = 0;
  var inWord = false;

  for (var i = 0; i < text.length; i++) {
    final code = text.codeUnitAt(i);
    final isCJK = (code >= 0x3040 && code <= 0x309f) ||
        (code >= 0x30a0 && code <= 0x30ff) ||
        (code >= 0x3400 && code <= 0x4dbf) ||
        (code >= 0x4e00 && code <= 0x9fff) ||
        (code >= 0xf900 && code <= 0xfaff) ||
        (code >= 0xac00 && code <= 0xd7af);

    if (isCJK) {
      words++;
      inWord = false;
    } else if (code <= 32) {
      inWord = false;
    } else if (!inWord) {
      words++;
      inWord = true;
    }

    if (words > maxWords) {
      return '${text.substring(0, i).trimRight()}…';
    }
  }
  return text;
}

/// Build a YAML frontmatter block ("---\n…\n---\n\n") from extracted metadata.
/// Shared by the CLI (`--frontmatter`) and the defuddle.md worker so both emit
/// identical output. `source:` is only emitted when a [sourceUrl] is provided
/// (CLI stdin/file input has no URL).
String buildFrontmatter(DefuddleResponse result, [String? sourceUrl]) {
  final lines = <String>['---'];

  // Escape a string for use as a YAML double-quoted value
  String esc(String s) => s.replaceAll('"', '\\"').replaceAll('\n', ' ');

  if (result.title.isNotEmpty) lines.add('title: "${esc(result.title)}"');
  if (result.author.isNotEmpty) lines.add('author: "${esc(result.author)}"');
  if (result.site.isNotEmpty) lines.add('site: "${esc(result.site)}"');
  if (result.published.isNotEmpty) lines.add('published: ${result.published}');
  if (sourceUrl != null) lines.add('source: "$sourceUrl"');
  if (result.domain.isNotEmpty) lines.add('domain: "${result.domain}"');
  if (result.language.isNotEmpty) lines.add('language: "${result.language}"');
  if (result.description.isNotEmpty) {
    final desc = countWords(result.description) > 300
        ? _truncateWords(result.description, 300)
        : result.description;
    lines.add('description: "${esc(desc)}"');
  }
  if (result.wordCount != 0) lines.add('word_count: ${result.wordCount}');

  lines.add('---');
  return '${lines.join('\n')}\n\n';
}
