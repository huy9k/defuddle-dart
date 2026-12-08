/// Upstream Defuddle version this port tracks.
///
/// Every release of this package declares the exact upstream JavaScript
/// release it was ported from. When debugging a parity issue, first confirm
/// the upstream tag matches before diffing behavior.
library;

/// The upstream `defuddle` npm version this port mirrors.
const String upstreamDefuddleVersion = '0.19.13';

/// The upstream git commit this port was cut from.
const String upstreamDefuddleCommit =
    'aabdc3156a69a45a14fce20b9e4d6c6f571dfb0d';

/// Human-readable provenance, surfaced by the CLI and README.
const String upstreamProvenance = 'defuddle $upstreamDefuddleVersion '
    '(github.com/kepano/defuddle@$upstreamDefuddleCommit)';
