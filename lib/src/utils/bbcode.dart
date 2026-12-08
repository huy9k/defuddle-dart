/// Converts Steam/forum-style BBCode to HTML.
///
/// Port of `src/utils/bbcode.ts`. Core tags are standard across phpBB,
/// vBulletin, MyBB, SMF, XenForo, and Steam. Steam-specific tags
/// (e.g. `[previewyoutube]`) are included.
library;

import 'dom.dart';

RegExp _ci(String pattern) => RegExp(pattern, caseSensitive: false);

/// Converts a BBCode string to HTML.
String bbcodeToHtml(String bbcode) {
  var html = bbcode;

  // Headings
  html = html.replaceAllMapped(
      _ci(r'\[h1\]([\s\S]*?)\[\/h1\]'), (m) => '<h1>${m[1]}</h1>');
  html = html.replaceAllMapped(
      _ci(r'\[h2\]([\s\S]*?)\[\/h2\]'), (m) => '<h2>${m[1]}</h2>');
  html = html.replaceAllMapped(
      _ci(r'\[h3\]([\s\S]*?)\[\/h3\]'), (m) => '<h3>${m[1]}</h3>');

  // Inline formatting
  html = html.replaceAllMapped(
      _ci(r'\[b\]([\s\S]*?)\[\/b\]'), (m) => '<strong>${m[1]}</strong>');
  html = html.replaceAllMapped(
      _ci(r'\[i\]([\s\S]*?)\[\/i\]'), (m) => '<em>${m[1]}</em>');
  html = html.replaceAllMapped(
      _ci(r'\[u\]([\s\S]*?)\[\/u\]'), (m) => '<u>${m[1]}</u>');
  html = html.replaceAllMapped(
      _ci(r'\[s\]([\s\S]*?)\[\/s\]'), (m) => '<s>${m[1]}</s>');

  // Links: [url=...] or [url="..."]
  html = html.replaceAllMapped(
    _ci(r'''\[url=["']?([^"'\]]+)["']?\]([\s\S]*?)\[\/url\]'''),
    (m) {
      final href = m[1]!;
      final text = m[2]!;
      if (isDangerousUrl(href)) return text;
      return '<a href="$href">$text</a>';
    },
  );

  // Images
  html = html.replaceAllMapped(
      _ci(r'\[img\]([\s\S]*?)\[\/img\]'), (m) => '<img src="${m[1]}">');

  // Steam: YouTube preview [previewyoutube="videoId;full"][/previewyoutube]
  html = html.replaceAllMapped(
    _ci(r'''\[previewyoutube=["']?([^;'"]+)[^"'\]]*["']?\]\[\/previewyoutube\]'''),
    (m) => '<img src="https://www.youtube.com/watch?v=${m[1]}">',
  );

  // Lists
  html = html.replaceAllMapped(_ci(r'\[list\]([\s\S]*?)\[\/list\]'), (m) {
    final inner = m[1]!;
    final items = inner.replaceAllMapped(
      _ci(r'\[\*\]([\s\S]*?)(?=\[\*\]|\[\/list\]|$)'),
      (mm) => '<li>${mm[1]}</li>',
    );
    return '<ul>$items</ul>';
  });
  html = html.replaceAllMapped(_ci(r'\[olist\]([\s\S]*?)\[\/olist\]'), (m) {
    final inner = m[1]!;
    final items = inner.replaceAllMapped(
      _ci(r'\[\*\]([\s\S]*?)(?=\[\*\]|\[\/olist\]|$)'),
      (mm) => '<li>${mm[1]}</li>',
    );
    return '<ol>$items</ol>';
  });

  // Blockquote
  html = html.replaceAllMapped(
    _ci(r'\[quote(?:=[^\]]+)?\]([\s\S]*?)\[\/quote\]'),
    (m) => '<blockquote>${m[1]}</blockquote>',
  );

  // Code
  html = html.replaceAllMapped(
    _ci(r'\[code\]([\s\S]*?)\[\/code\]'),
    (m) => '<pre><code>${m[1]}</code></pre>',
  );

  // Spoiler
  html = html.replaceAllMapped(
    _ci(r'\[spoiler\]([\s\S]*?)\[\/spoiler\]'),
    (m) => '<details><summary>Spoiler</summary>${m[1]}</details>',
  );

  // Paragraphs: [p]...[/p]
  html = html.replaceAllMapped(_ci(r'\[p\]([\s\S]*?)\[\/p\]'), (m) {
    final withBreaks = m[1]!.replaceAll('\n', '<br>');
    return '<p>$withBreaks</p>';
  });

  // Any remaining newlines as line breaks (content outside [p] tags)
  html = html.replaceAll('\n', '<br>');

  // Strip any remaining unrecognized BBCode tags
  html = html.replaceAll(RegExp(r'\[[^\]]+\]'), '');

  return html;
}
