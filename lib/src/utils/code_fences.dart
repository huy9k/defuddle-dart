/// Fenced-code-block helpers. Port of `src/utils/code-fences.ts`.
library;

// A fence delimiter, after any blockquote markers and list indentation.
final RegExp _fenceLine = RegExp(r'^(?:[ \t]*>)*[ \t]*(`{3,}|~{3,})(.*)$');

/// Marks the lines of a Markdown document that belong to fenced code blocks,
/// delimiters included.
List<bool> fencedLines(List<String> lines) {
  String? openFence;
  return lines.map((line) {
    final match = _fenceLine.firstMatch(line);
    if (openFence == null) {
      // A backtick fence's info string can't hold a backtick, so "```a```" is
      // inline code.
      if (match != null && !(match[1]![0] == '`' && match[2]!.contains('`'))) {
        openFence = match[1];
      }
      return openFence != null;
    }
    if (match != null &&
        match[1]![0] == openFence![0] &&
        match[1]!.length >= openFence!.length &&
        match[2]!.trim().isEmpty) {
      openFence = null;
    }
    return true;
  }).toList();
}

/// Applies [transform] to a Markdown document without changing its fenced code
/// blocks.
String transformOutsideCodeFences(
  String markdown,
  String Function(String text) transform,
) {
  final lines = markdown.split('\n');
  final inFence = fencedLines(lines);
  if (!inFence.contains(true)) return transform(markdown);

  var marker = '\uE000';
  while (markdown.contains(marker)) {
    marker += '\uE000';
  }

  final blocks = <String>[];
  final outside = <String>[];
  for (var i = 0; i < lines.length; i++) {
    if (!inFence[i]) {
      outside.add(lines[i]);
      continue;
    }
    final start = i;
    while (i + 1 < lines.length && inFence[i + 1]) {
      i++;
    }
    outside.add('$marker${blocks.length}$marker');
    blocks.add(lines.sublist(start, i + 1).join('\n'));
  }

  final placeholder =
      RegExp('^${RegExp.escape(marker)}(\\d+)${RegExp.escape(marker)}\$');
  return transform(outside.join('\n')).split('\n').map((line) {
    final match = placeholder.firstMatch(line);
    return match != null ? blocks[int.parse(match[1]!)] : line;
  }).join('\n');
}
