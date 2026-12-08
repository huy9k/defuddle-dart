/// Public entry point. Port of `src/index.ts`.
///
/// Unlike upstream, Dart has no default export, so [Defuddle] is exported by
/// name and [parse] is the convenience wrapper over `parse()`.
library;

import 'package:html/dom.dart';

import 'src/defuddle.dart';
import 'src/types.dart';

export 'src/defuddle.dart' show Defuddle;
export 'src/types.dart'
    show DebugInfo, DebugRemoval, DefuddleOptions, DefuddleResponse;

/// Parse [doc] and return its content and metadata.
DefuddleResponse parse(Document doc, [DefuddleOptions? options]) =>
    Defuddle(doc, options ?? DefuddleOptions()).parse();
