/// Writes the actual output for one fixture to /tmp/defuddle-actual.md.
///
///   dart run tool/diff_fixture.dart hidden--nodes
///   diff -u test/expected/hidden--nodes.md /tmp/defuddle-actual.md
library;

import 'dart:convert';
import 'dart:io';

import 'package:defuddle/node.dart';
import 'package:defuddle/src/types.dart';

import '../test/conformance/helpers.dart';

Future<void> main(List<String> args) async {
  final name = args[0];
  final html = File('test/fixtures/$name.html').readAsStringSync();
  final frontmatter = RegExp(r'<!--\s*(\{"url":.*?\})\s*-->').firstMatch(html);
  var url = 'https://${name.replaceFirst(RegExp(r'^[a-z]+--'), '')}';
  if (frontmatter != null) {
    final map = jsonDecode(frontmatter[1]!) as Map<String, dynamic>;
    url = (map['url'] as String?) ?? url;
  }
  final doc = parseDocument(html);
  Future<FetchResponse> offline(String u, [FetchInit? i]) async =>
      throw Exception('network disabled');
  final r = await defuddle(
    doc,
    url,
    DefuddleOptions(separateMarkdown: true, fetch: offline),
  );
  final meta = {
    'title': r.title,
    'author': r.author,
    'site': r.site,
    'published': r.published,
  };
  final out =
      '```json\n${const JsonEncoder.withIndent('  ').convert(meta)}\n```\n\n'
      '${r.contentMarkdown ?? ''}';
  File('/tmp/defuddle-actual.md').writeAsStringSync(out);
  print('wrote /tmp/defuddle-actual.md (words=${r.wordCount})');
}
