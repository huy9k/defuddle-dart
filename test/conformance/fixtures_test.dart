import 'dart:io';

import 'package:test/test.dart';

import 'runner.dart';

void main() {
  group('fixture conformance', () {
    test('matches upstream defuddle within known divergences', () async {
      final report = await runConformance();

      expect(
        report.errors,
        isEmpty,
        reason:
            'Fixtures threw exceptions:\n${report.errors.entries.map((e) => '${e.key}: ${e.value}').join('\n')}',
      );
      expect(report.missingExpected, isEmpty,
          reason:
              'Fixtures without an expected file: ${report.missingExpected}');

      final baseline = File('test/conformance/baseline.txt')
          .readAsLinesSync()
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty && !line.startsWith('#'))
          .toSet();

      final unexpected = report.mismatches
          .where((name) => !baseline.contains(name))
          .toList()
        ..sort();

      expect(
        unexpected,
        isEmpty,
        reason:
            'New parity mismatches not recorded in baseline.txt: $unexpected',
      );
    }, timeout: const Timeout(Duration(minutes: 5)));
  });
}
