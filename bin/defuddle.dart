/// `defuddle` executable. Port of the shebang block in `src/cli.ts`.
///
/// Upstream provenance: `upstreamProvenance` in `lib/src/version.dart`
/// (defuddle 0.19.13, github.com/kepano/defuddle). Bump it only together with
/// the port.
library;

import 'dart:io';

import 'package:defuddle/src/cli.dart';

Future<void> main(List<String> args) async {
  exitCode = await runCli(args);
}
