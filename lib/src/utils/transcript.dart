// ignore_for_file: constant_identifier_names
/// Standardized transcript HTML and text construction.
///
/// Port of `src/utils/transcript.ts`. Used by YouTube (and potentially other
/// video/audio extractors) to produce consistent transcript markup.
library;

import 'dom.dart';

/// A grouped transcript segment with a start time and speaker info.
class TranscriptSegment {
  TranscriptSegment({
    required this.start,
    required this.text,
    required this.speakerChange,
    this.speaker,
  });

  /// Start time in seconds.
  final num start;

  /// Segment text (plain, not HTML-escaped).
  final String text;

  /// Whether this segment starts a new speaker turn.
  final bool speakerChange;

  /// Speaker index for CSS classes.
  final int? speaker;
}

/// A chapter heading with a start time.
class TranscriptChapter {
  TranscriptChapter({required this.title, required this.start});

  final String title;

  /// Start time in seconds.
  final num start;
}

/// The HTML and plain-text forms of a transcript.
class TranscriptResult {
  TranscriptResult({required this.html, required this.text});

  final String html;
  final String text;
}

/// Sites whose extractors emit transcript markup.
const List<String> TRANSCRIPT_SITES = ['bilibili', 'youtube'];

/// A transcript site identifier.
typedef TranscriptSite = String;

final Set<String> _transcriptSiteSet = TRANSCRIPT_SITES.toSet();

final RegExp _transcriptClassToken =
    RegExp(r'^(?:transcript|transcript-segment|timestamp|speaker-\d+)$');

/// Is this class token part of the markup [buildTranscript] emits? obsidian-
/// clipper's reader syncs the transcript to the player through
/// `.youtube.transcript`, `.transcript-segment` and `.timestamp[data-timestamp]`.
bool isTranscriptClass(String token) =>
    _transcriptSiteSet.contains(token) || _transcriptClassToken.hasMatch(token);

String _pad2(int value) => value.toString().padLeft(2, '0');

/// Format seconds as a human-readable timestamp (M:SS or H:MM:SS).
String formatTimestamp(num seconds) {
  final h = (seconds / 3600).floor();
  final m = ((seconds % 3600) / 60).floor();
  final s = (seconds % 60).floor();

  if (h > 0) {
    return '$h:${_pad2(m)}:${_pad2(s)}';
  }
  return '$m:${_pad2(s)}';
}

/// Build transcript HTML and text from segments and optional chapters.
///
/// [site] is the site identifier for the wrapper class (e.g. "youtube").
TranscriptResult buildTranscript(
  TranscriptSite site,
  List<TranscriptSegment> segments, [
  List<TranscriptChapter> chapters = const [],
]) {
  final sortedChapters = [...chapters]
    ..sort((a, b) => a.start.compareTo(b.start));
  var chapterIdx = 0;

  final htmlParts = <String>[];
  final textParts = <String>[];

  for (final segment in segments) {
    // Insert chapter headings before this segment
    while (chapterIdx < sortedChapters.length &&
        sortedChapters[chapterIdx].start <= segment.start) {
      final title = sortedChapters[chapterIdx].title;
      htmlParts.add('<h3>${escapeHtml(title)}</h3>');
      if (textParts.isNotEmpty) textParts.add('');
      textParts.add('### $title');
      textParts.add('');
      chapterIdx++;
    }

    final timestamp = formatTimestamp(segment.start);
    final speakerClass =
        segment.speaker != null ? ' speaker-${segment.speaker}' : '';
    final tsHtml =
        '<strong><span class="timestamp" data-timestamp="${segment.start}">$timestamp</span></strong>';
    htmlParts.add(
        '<p class="transcript-segment$speakerClass">$tsHtml · ${escapeHtml(segment.text)}</p>');

    if (segment.speakerChange && textParts.isNotEmpty) {
      textParts.add('');
    }
    textParts.add('**$timestamp** · ${segment.text}');
  }

  return TranscriptResult(
    html: '<div class="$site transcript">\n<h2>Transcript</h2>\n'
        '${htmlParts.join('\n')}\n</div>',
    text: textParts.join('\n'),
  );
}
