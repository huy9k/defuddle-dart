/// Prints a conformance report over the upstream fixture corpus.
///
///   dart run tool/conformance.dart
library;

import '../test/conformance/runner.dart';

Future<void> main(List<String> args) async {
  final report = await runConformance();

  print('total: ${report.total}');
  print('passing: ${report.passing.length}');
  print('mismatches: ${report.mismatches.length}');
  print('missing expected: ${report.missingExpected.length}');
  print('errors: ${report.errors.length}');

  if (args.contains('--list-errors')) {
    report.errors.forEach((name, err) => print('ERROR $name: $err'));
  }
  if (args.contains('--list-mismatches')) {
    for (final name in report.mismatches) {
      print('MISMATCH $name');
    }
  }
  if (args.contains('--list-missing')) {
    for (final name in report.missingExpected) {
      print('MISSING $name');
    }
  }

  final pass = report.passing.length;
  final tested = report.total;
  print(
      'pass rate: ${(100 * pass / (tested == 0 ? 1 : tested)).toStringAsFixed(1)}%');
}
