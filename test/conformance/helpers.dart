/// Conformance test helpers. Port of `tests/helpers.ts`.
library;

import 'dart:io';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import 'package:defuddle/src/utils/dom.dart' show stripTemplateElements;

class Fixture {
  Fixture(this.name, this.path);

  final String name;
  final String path;
}

/// All `.html` fixtures under `test/fixtures`.
List<Fixture> getFixtures() {
  final dir = Directory('test/fixtures');
  final files = dir
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.html'))
      .map((f) => f.uri.pathSegments.last)
      .toList()
    ..sort();
  return files.map((file) {
    final name = file.substring(0, file.length - '.html'.length);
    return Fixture(name, '${dir.path}/$file');
  }).toList();
}

/// Parse an HTML string into a Document.
Document parseDocument(String html) =>
    html_parser.parse(stripTemplateElements(html));

/// Sort attributes on every element so parser-specific ordering does not
/// affect comparison.
String normalizeHtmlAttributes(String html) {
  final doc = parseDocument('<html><body></body></html>');
  final container = doc.createElement('div');
  final fragment = html_parser.parseFragment(html);
  for (final node in fragment.nodes.toList()) {
    node.remove();
    container.nodes.add(node);
  }
  for (final el in container.querySelectorAll('*')) {
    final attrs = el.attributes.entries
        .map((e) => MapEntry(e.key.toString(), e.value))
        .toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    el.attributes.clear();
    for (final entry in attrs) {
      el.attributes[entry.key] = entry.value;
    }
  }
  return container.innerHtml;
}

/// Normalize SVG attribute ordering inside prose, leaving fenced code blocks
/// byte-for-byte identical.
String normalizeMarkdownHtml(String markdown) {
  final svgRe = RegExp(r'<svg\b[\s\S]*?<\/svg>', caseSensitive: false);
  final fenceRe = RegExp(r'^ {0,3}(`{3,}|~{3,})(.*)');

  String flush(String prose) => prose.replaceAllMapped(
        svgRe,
        (m) => normalizeHtmlAttributes(m[0]!),
      );

  var fence = '';
  final prose = StringBuffer();
  final result = StringBuffer();

  for (final line in markdown.split('\n')) {
    final marker = fenceRe.firstMatch(line);
    if (fence.isNotEmpty) {
      result.write('$line\n');
      if (marker != null &&
          marker[1]![0] == fence[0] &&
          marker[1]!.length >= fence.length &&
          marker[2]!.trim().isEmpty) {
        fence = '';
      }
    } else if (marker != null) {
      result.write(flush(prose.toString()));
      prose.clear();
      fence = marker[1]!;
      result.write('$line\n');
    } else {
      prose.write('$line\n');
    }
  }
  result.write(flush(prose.toString()));
  // Drop the trailing newline introduced by per-line writes when the source
  // did not end with one.
  final out = result.toString();
  return markdown.endsWith('\n') ? out : out.substring(0, out.length - 1);
}
