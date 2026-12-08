/// Node-style entry point. Port of `src/node.ts`.
///
/// [defuddle] accepts a `Document` or an HTML string and returns the parsed
/// response with markdown already applied when requested.
library;

export 'src/node_api.dart' show defuddle;
export 'src/types.dart' show DefuddleOptions, DefuddleResponse;
