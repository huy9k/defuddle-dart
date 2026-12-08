/// Runs the upstream fixture corpus through this port and classifies results.
///
/// Shared by the conformance test and the `tool/conformance.dart` reporter.
library;

import 'dart:convert';
import 'dart:io';

import 'package:defuddle/node.dart';
import 'package:defuddle/src/types.dart';

import 'helpers.dart';

class ConformanceReport {
  ConformanceReport();

  final List<String> passing = [];
  final List<String> mismatches = [];
  final List<String> missingExpected = [];
  final Map<String, String> errors = {};

  int get total =>
      passing.length +
      mismatches.length +
      missingExpected.length +
      errors.length;
}

String _defaultUrl(String name) {
  final urlName = name.replaceFirst(RegExp(r'^[a-z]+--'), '');
  return 'https://$urlName';
}

String _comparable(DefuddleResponse r) {
  final meta = {
    'title': r.title,
    'author': r.author,
    'site': r.site,
    'published': r.published,
  };
  final preamble =
      '```json\n${const JsonEncoder.withIndent('  ').convert(meta)}\n```\n\n';
  return preamble + (r.contentMarkdown ?? '');
}

Future<FetchResponse> _offline(String url, [FetchInit? init]) async {
  throw Exception('network disabled in fixture tests');
}

/// Run every fixture. [onProgress] is called with each fixture name.
Future<ConformanceReport> runConformance(
    {void Function(String)? onProgress}) async {
  final report = ConformanceReport();
  final fixtures = getFixtures();

  for (final fixture in fixtures) {
    onProgress?.call(fixture.name);
    final html = File(fixture.path).readAsStringSync();

    var url = _defaultUrl(fixture.name);
    final frontmatter =
        RegExp(r'<!--\s*(\{"url":.*?\})\s*-->').firstMatch(html);
    if (frontmatter != null) {
      try {
        final map = jsonDecode(frontmatter[1]!) as Map<String, dynamic>;
        url = (map['url'] as String?) ?? url;
      } catch (_) {}
    }

    final doc = parseDocument(html);
    DefuddleResponse response;
    try {
      response = await defuddle(
        doc,
        url,
        DefuddleOptions(separateMarkdown: true, fetch: _offline),
      );
    } catch (e) {
      report.errors[fixture.name] = e.toString();
      continue;
    }

    final expectedFile = File('test/expected/${fixture.name}.md');
    if (!expectedFile.existsSync()) {
      report.missingExpected.add(fixture.name);
      continue;
    }

    final actual = normalizeMarkdownHtml(_comparable(response).trim());
    final expected =
        normalizeMarkdownHtml(expectedFile.readAsStringSync().trim());
    if (actual == expected) {
      report.passing.add(fixture.name);
    } else {
      report.mismatches.add(fixture.name);
    }
  }

  return report;
}
