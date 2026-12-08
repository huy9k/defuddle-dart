// ignore_for_file: constant_identifier_names
/// YouTube extractor. Port of `src/extractors/youtube.ts`.
library;

import 'dart:convert' as convert;

import 'package:html/dom.dart';

import '../types.dart';
import '../utils.dart';
import '../utils/dom.dart';
import '../utils/transcript.dart';
import 'base.dart';

const String _cjkSentencePunct = '\u3002\uFF01\uFF1F'; // 。！？
const String _cjkCloseQuotes = '\u300D\u300F\uFF09'; // 」』）

final RegExp _sentenceEnd = RegExp(
    '[.!?$_cjkSentencePunct]["\'\\u2019\\u201D)$_cjkCloseQuotes]*\\s*\$');
final RegExp _questionEnd =
    RegExp('[?\\uFF1F]["\'\\u2019\\u201D)$_cjkCloseQuotes]*\\s*\$');
final RegExp _speakerMarker = RegExp(r'^(>>|-\s)');
final RegExp _speakerStrip = RegExp(r'^(>>\s*|-\s+)');
final RegExp _trailingComma = RegExp(r',\s*$');
const int _TRANSCRIPT_GROUP_GAP_SECONDS = 20;
const int _TRANSCRIPT_MAX_GROUP_SECONDS = 30;

// Latin: sentence punct + optional quotes + whitespace + uppercase letter.
// CJK: fullwidth sentence punct + optional close quotes + any CJK character.
final RegExp _midTextSentenceBoundary = RegExp(
  '^(.*[.!?]["\'\\u2019\\u201D)]*)\\s+([A-Z].*)\$'
  '|^(.*[$_cjkSentencePunct][$_cjkCloseQuotes]*)([$cjkCharRanges].*)\$',
);
const int _TURN_MERGE_MAX_WORDS = 80;
const int _TURN_MERGE_MAX_SPAN_SECONDS = 45;
const int _SHORT_UTTERANCE_MAX_WORDS = 3;
const int _FIRST_GROUP_MERGE_MIN_WORDS = 8;

// Unofficial InnerTube API. Uses Android client context to get caption URLs.
const String _INNERTUBE_API_URL =
    'https://www.youtube.com/youtubei/v1/player?prettyPrint=false';
const String _INNERTUBE_CLIENT_VERSION = '20.10.38';
const Map<String, Object?> _INNERTUBE_CONTEXT = {
  'client': {
    'clientName': 'ANDROID',
    'clientVersion': _INNERTUBE_CLIENT_VERSION
  },
};
const String _INNERTUBE_USER_AGENT =
    'com.google.android.youtube/$_INNERTUBE_CLIENT_VERSION (Linux; U; Android 14)';
const String _INNERTUBE_NEXT_URL =
    'https://www.youtube.com/youtubei/v1/next?prettyPrint=false';
const Map<String, Object?> _INNERTUBE_IOS_CONTEXT = {
  'client': {'clientName': 'IOS', 'clientVersion': '20.10.3'},
};
const Map<String, Object?> _INNERTUBE_WEB_CONTEXT = {
  'client': {'clientName': 'WEB', 'clientVersion': '2.20240101.00.00'},
};

Object? _at(Object? o, String key) => o is Map ? o[key] : null;
String _s(Object? o) => o is String ? o : '';
List<Object?> _list(Object? o) =>
    o is List ? o.cast<Object?>() : const <Object?>[];

class _TranscriptSelectors {
  const _TranscriptSelectors({
    required this.segments,
    required this.timestamp,
    required this.text,
    this.chapters,
  });

  final String segments;
  final String timestamp;
  final String text;
  final String? chapters;
}

const _TranscriptSelectors _DESKTOP_TRANSCRIPT_SELECTORS = _TranscriptSelectors(
  segments: 'ytd-transcript-segment-renderer',
  timestamp: '.segment-timestamp',
  text: '.segment-text',
);

const _TranscriptSelectors _MOBILE_TRANSCRIPT_SELECTORS = _TranscriptSelectors(
  segments: 'transcript-segment-view-model',
  timestamp: '.ytwTranscriptSegmentViewModelTimestamp',
  text: 'span.yt-core-attributed-string',
  chapters: 'timeline-chapter-view-model h3',
);

class _TranscriptResult {
  _TranscriptResult(
      {required this.html, required this.text, this.languageCode});

  final String html;
  final String text;
  final String? languageCode;
}

class _Chapter {
  _Chapter(this.title, this.start);
  final String title;
  final num start;
}

class _Seg {
  _Seg(this.start, this.text);
  final num start;
  final String text;
}

class _Turn {
  _Turn(this.start, this.segments, this.speakerChange, [this.speaker]);
  final num start;
  final List<_Seg> segments;
  final bool speakerChange;
  final int? speaker;
}

class YoutubeExtractor extends BaseExtractor {
  YoutubeExtractor(
    super.document,
    super.url, {
    super.schemaOrgData,
    super.options,
  });

  final Map<String, Object?> _inlineJsonCache = {};
  String? _videoId;

  @override
  bool canExtract() => true;

  @override
  bool canExtractAsync() => true;

  @override
  bool prefersAsync() => true;

  @override
  ExtractorResult extract() =>
      _buildResult(_extractTranscriptFromExistingDom());

  @override
  Future<ExtractorResult> extractAsync() async {
    final existingTranscript = _extractTranscriptFromExistingDom();

    if (_shouldUseExistingDomTranscript(existingTranscript)) {
      return _buildResult(existingTranscript);
    }

    final transcript = await _fetchTranscript() ??
        existingTranscript ??
        await _extractTranscriptFromOpenedDom();
    return _buildResult(transcript);
  }

  String _normalizeLanguageCode(String? code) =>
      (code ?? '').trim().replaceAll('_', '-').toLowerCase();

  // True if languageCode satisfies preferredLang, matching base languages.
  bool _languageCodeMatchesPreference(
      String? languageCode, String? preferredLang) {
    final a = _normalizeLanguageCode(languageCode);
    final b = _normalizeLanguageCode(preferredLang);
    if (a.isEmpty || b.isEmpty) return false;
    if (a == b) return true;
    final aBase = a.split('-')[0];
    final bBase = b.split('-')[0];
    return aBase == bBase && (a == aBase || b == bBase);
  }

  bool _shouldUseExistingDomTranscript(_TranscriptResult? transcript) {
    if (transcript == null) return false;
    final language = options?.language;
    if (language == null || language.isEmpty) return true;
    return _languageCodeMatchesPreference(transcript.languageCode, language);
  }

  List<Object?> _getCaptionTracks(Object? playerData) {
    final renderer =
        _at(_at(playerData, 'captions'), 'playerCaptionsTracklistRenderer');
    return _list(_at(renderer, 'captionTracks'));
  }

  // More permissive than _languageCodeMatchesPreference: also matches across
  // regional variants as a last resort.
  Object? _findPreferredCaptionTrack(
    List<Object?> captionTracks,
    String? preferredLang,
  ) {
    final norm = _normalizeLanguageCode(preferredLang);
    if (norm.isEmpty) return null;
    final base = norm.split('-')[0];
    final normalized = captionTracks
        .map((t) =>
            (t: t, code: _normalizeLanguageCode(_s(_at(t, 'languageCode')))))
        .toList();

    Object? findBest(bool Function(({Object? t, String code})) predicate) {
      final matches = normalized.where(predicate).toList();
      if (matches.isEmpty) return null;
      for (final m in matches) {
        if (_s(_at(m.t, 'kind')) != 'asr') return m.t;
      }
      return matches[0].t;
    }

    return findBest((m) => m.code == norm) ??
        findBest((m) => m.code == base) ??
        findBest((m) => m.code.split('-')[0] == base);
  }

  String _languageBase(String? code) =>
      _normalizeLanguageCode(code).split('-')[0];

  bool _isEnglishTrack(Object? track) =>
      _languageBase(_s(_at(track, 'languageCode'))) == 'en';

  bool _isIndexOf(Object? value, List<Object?> list) =>
      value is num &&
      value == value.roundToDouble() &&
      value >= 0 &&
      value < list.length;

  List<Object?> _getAudioTracks(Object? playerData) {
    final renderer =
        _at(_at(playerData, 'captions'), 'playerCaptionsTracklistRenderer');
    return _list(_at(renderer, 'audioTracks'));
  }

  Object? _getDefaultAudioTrack(Object? playerData) {
    final audioTracks = _getAudioTracks(playerData);
    final index = _at(
        _at(_at(playerData, 'captions'), 'playerCaptionsTracklistRenderer'),
        'defaultAudioTrackIndex');
    if (_isIndexOf(index, audioTracks)) {
      return audioTracks[(index as num).toInt()];
    }
    return audioTracks.length == 1 ? audioTracks[0] : null;
  }

  Object? _getDefaultCaptionTrack(
    List<Object?> captionTracks,
    Object? playerData,
  ) {
    final renderer =
        _at(_at(playerData, 'captions'), 'playerCaptionsTracklistRenderer');
    if (renderer == null || captionTracks.isEmpty) return null;

    final audioTrack = _getDefaultAudioTrack(playerData);
    final explicitTrack =
        audioTrack ?? _firstOrNull(_getAudioTracks(playerData));
    final candidates = [
      _at(explicitTrack, 'defaultCaptionTrackIndex'),
      _at(renderer, 'defaultCaptionTrackIndex'),
    ];
    for (final value in candidates) {
      if (_isIndexOf(value, captionTracks)) {
        return captionTracks[(value as num).toInt()];
      }
    }

    final audioLanguage = _s(_at(audioTrack, 'audioTrackId')).isNotEmpty
        ? _s(_at(audioTrack, 'audioTrackId')).split('.')[0]
        : null;
    final manualTracks = captionTracks
        .where((track) => _s(_at(track, 'kind')) != 'asr')
        .toList();
    return _findPreferredCaptionTrack(manualTracks, audioLanguage) ??
        _findPreferredCaptionTrack(captionTracks, audioLanguage);
  }

  Object? _getOriginalLanguageTrack(
    List<Object?> captionTracks,
    Object? playerData,
  ) {
    bool isAsr(Object? track) => _s(_at(track, 'kind')) == 'asr';
    final indices =
        _at(_getDefaultAudioTrack(playerData), 'captionTrackIndices');
    final associatedTracks =
        (indices is List ? indices.cast<Object?>() : const <Object?>[])
            .where((value) => _isIndexOf(value, captionTracks))
            .map((index) => captionTracks[(index as num).toInt()])
            .toList();
    Object? asrTrack = _firstOrNull(associatedTracks.where(isAsr)) ??
        _firstOrNull(captionTracks.where(isAsr));
    final base = _languageBase(_s(_at(asrTrack, 'languageCode')));
    if (base.isEmpty) return null;

    final manualOriginal = _firstOrNull(captionTracks.where((track) =>
        _s(_at(track, 'kind')) != 'asr' &&
        _languageBase(_s(_at(track, 'languageCode'))) == base));
    return manualOriginal ?? asrTrack;
  }

  Object? _pickCaptionTrack(List<Object?> captionTracks, Object? playerData) {
    if (captionTracks.isEmpty) return null;

    final preferredLang = options?.language;
    if (preferredLang != null && preferredLang.isNotEmpty) {
      final match = _findPreferredCaptionTrack(captionTracks, preferredLang);
      if (match != null) return match;
    }

    final defaultTrack = _getDefaultCaptionTrack(captionTracks, playerData);
    if (defaultTrack != null) return defaultTrack;

    final originalTrack = _getOriginalLanguageTrack(captionTracks, playerData);
    if (originalTrack != null) return originalTrack;

    final nonAsr = captionTracks
        .where((track) => _s(_at(track, 'kind')) != 'asr')
        .toList();
    final pool = nonAsr.isNotEmpty ? nonAsr : captionTracks;
    return _firstOrNull(pool.where(_isEnglishTrack)) ?? pool[0];
  }

  String _getTrackDisplayName(Object? track) {
    final simpleText = _s(_at(_at(track, 'name'), 'simpleText'));
    if (simpleText.isNotEmpty) return simpleText;
    final runs = _list(_at(_at(track, 'name'), 'runs'));
    return runs.map((run) => _s(_at(run, 'text'))).join('').trim();
  }

  String _normalizeLanguageLabel(String label) => label
      .replaceAll(RegExp(r'\s*\([^)]*\)\s*'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .toLowerCase();

  String? _getTranscriptLanguageCodeFromDom() {
    final langButton = document.querySelector(
      'ytd-engagement-panel-section-list-renderer[target-id="engagement-panel-searchable-transcript"] #footer yt-sort-filter-sub-menu-renderer yt-dropdown-menu button',
    );
    final selectedLabel = langButton?.tc.trim();
    final captionTracks = _getCaptionTracks(_getValidatedPlayerResponse());
    final onlyTrack = captionTracks.length == 1 ? captionTracks[0] : null;

    if (selectedLabel == null || selectedLabel.isEmpty) {
      return _s(_at(onlyTrack, 'languageCode'));
    }

    final normalizedSelectedLabel = _normalizeLanguageLabel(selectedLabel);
    final matchingTrack = _firstOrNull(captionTracks.where((track) =>
        _normalizeLanguageLabel(_getTrackDisplayName(track)) ==
        normalizedSelectedLabel));

    final matched = _s(_at(matchingTrack, 'languageCode'));
    return matched.isNotEmpty ? matched : _s(_at(onlyTrack, 'languageCode'));
  }

  List<_Chapter> _getInlineChapters() {
    final videoId = _getVideoId();
    final inlineData = _parseInlineJson('ytInitialData');
    if (inlineData == null) return [];

    // After YouTube SPA navigation, ytInitialData is stale. Validate it belongs
    // to the current video before using it.
    if (videoId.isNotEmpty) {
      final currentVideoId = _s(_at(
          _at(_at(inlineData, 'currentVideoEndpoint'), 'watchEndpoint'),
          'videoId'));
      final endpointVideoId =
          _s(_at(_at(_at(inlineData, 'endpoint'), 'watchEndpoint'), 'videoId'));
      if (currentVideoId != videoId && endpointVideoId != videoId) return [];
    }

    final chapters = _extractChaptersFromPlayerBar(inlineData);
    if (chapters.isNotEmpty) return chapters;

    return _extractChaptersFromEngagementPanels(inlineData);
  }

  Element? _getTranscriptContainer() {
    // Desktop YouTube.
    final desktop = document.querySelector(
      'ytd-engagement-panel-section-list-renderer[target-id="engagement-panel-searchable-transcript"] #segments-container',
    );
    if (desktop != null) return desktop;

    // Mobile YouTube (m.youtube.com).
    return document.querySelector(
      'ytm-macro-markers-list-renderer .ytm-macro-markers-list-container',
    );
  }

  _TranscriptSelectors? _getTranscriptSelectors(Element container) {
    if (selectAll(container, 'ytd-transcript-segment-renderer').isNotEmpty) {
      return _DESKTOP_TRANSCRIPT_SELECTORS;
    }
    if (selectAll(container, 'transcript-segment-view-model').isNotEmpty) {
      return _MOBILE_TRANSCRIPT_SELECTORS;
    }
    return null;
  }

  _TranscriptResult? _buildTranscriptFromContainer(
    Element container,
    List<_Chapter> chapters,
  ) {
    if (container.children.isEmpty) return null;

    final selectors = _getTranscriptSelectors(container);
    if (selectors == null) return null;

    final segments = <_Seg>[];

    // Extract chapters from DOM if the format supports inline chapters.
    final domChapters = <_Chapter>[];
    if (selectors.chapters != null) {
      for (final ch in selectAll(container, selectors.chapters!)) {
        final title = ch.tc.trim();
        if (title.isEmpty) continue;

        // Walk up to panel item, then to next sibling to find the timestamp.
        final panelItem =
            closestElementOf(ch, 'macro-markers-panel-item-view-model');
        final nextTimestamp = panelItem?.nextSibling is Element
            ? (panelItem!.nextSibling as Element)
                .querySelector(selectors.timestamp)
            : null;
        final timeStr = nextTimestamp?.tc.trim() ?? '';
        final seconds = _parseTimestamp(timeStr);
        if (seconds != null) {
          domChapters.add(_Chapter(title, seconds));
        }
      }
    }

    for (final seg in selectAll(container, selectors.segments)) {
      final timestampEl = seg.querySelector(selectors.timestamp);
      final textEl = seg.querySelector(selectors.text);
      if (timestampEl == null || textEl == null) continue;

      final timeStr = timestampEl.tc.trim();
      final text = textEl.tc.trim();
      if (text.isEmpty) continue;

      final seconds = _parseTimestamp(timeStr);
      if (seconds != null) {
        segments.add(_Seg(seconds, text));
      }
    }

    if (segments.isEmpty) return null;

    final effectiveChapters = chapters.isNotEmpty ? chapters : domChapters;
    final groups = _groupTranscriptSegments(segments);
    final built = buildTranscript(
        'youtube', groups, _toTranscriptChapters(effectiveChapters));

    return _TranscriptResult(
      html: built.html,
      text: built.text,
      languageCode: _getTranscriptLanguageCodeFromDom(),
    );
  }

  _TranscriptResult? _extractTranscriptFromExistingDom() {
    try {
      final container = _getTranscriptContainer();
      if (container == null) return null;

      return _buildTranscriptFromContainer(container, _getInlineChapters());
    } catch (_) {
      return null;
    }
  }

  ExtractorResult _buildResult(_TranscriptResult? transcript) {
    final videoData = _getVideoData();
    final channelName = _getChannelName(videoData);
    final description = _s(_at(videoData, 'description'));
    final formattedDescription = _formatDescription(description);
    var contentHtml =
        '<iframe width="560" height="315" src="https://www.youtube.com/embed/${_getVideoId()}" title="YouTube video player" frameborder="0" allow="accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture; web-share" referrerpolicy="strict-origin-when-cross-origin" allowfullscreen></iframe>$formattedDescription';

    if (transcript != null && transcript.html.isNotEmpty) {
      contentHtml += transcript.html;
    }

    final thumbnail = _at(videoData, 'thumbnailUrl');
    final image =
        thumbnail is List && thumbnail.isNotEmpty ? _s(thumbnail[0]) : '';

    final variables = <String, String>{
      'title': _s(_at(videoData, 'name')),
      'author': channelName,
      'site': 'YouTube',
      'image': image,
      'published': _s(_at(videoData, 'uploadDate')),
      'description': description.length > 200
          ? description.substring(0, 200).trim()
          : description.trim(),
    };

    if (transcript != null && transcript.text.isNotEmpty) {
      variables['transcript'] = transcript.text;
    }

    final languageCode = transcript?.languageCode;
    if (languageCode != null && languageCode.isNotEmpty) {
      variables['language'] = languageCode;
    }

    return ExtractorResult(
      content: contentHtml,
      contentHtml: contentHtml,
      extractedContent: {
        'videoId': _getVideoId(),
        'author': channelName,
      },
      variables: variables,
    );
  }

  String _formatDescription(String description) =>
      '<p>${escapeHtml(description).replaceAll('\n', '<br>')}</p>';

  Object? _getVideoData() {
    final videoId = _getVideoId();

    final scripts = selectAll(document, 'script[type="application/ld+json"]');
    Object? fallbackVideoObject;

    for (final script in scripts) {
      try {
        final data = convert.jsonDecode(script.tc);
        final items = data is List ? data : [data];
        Object? videoObject;
        for (final item in items) {
          if (_at(item, '@type') != 'VideoObject') continue;
          if (videoId.isEmpty) {
            videoObject = item;
            break;
          }
          final id = _firstNonEmpty([
            _s(_at(item, '@id')),
            _s(_at(item, 'url')),
            _s(_at(item, 'embedUrl')),
          ]);
          if (id.contains(videoId)) {
            videoObject = item;
            break;
          }
        }
        if (videoObject != null &&
            _s(_at(videoObject, 'description')).isNotEmpty) {
          return videoObject;
        }
        if (videoObject != null &&
            (_at(videoObject, 'comment') != null ||
                fallbackVideoObject == null)) {
          fallbackVideoObject = videoObject;
        }
      } catch (_) {
        // Ignore invalid JSON.
      }
    }

    if (fallbackVideoObject != null) return fallbackVideoObject;

    // Fall back to og:* meta tags.
    if (videoId.isNotEmpty) {
      final ogUrl = document
              .querySelector('meta[property="og:url"]')
              ?.getAttribute('content') ??
          '';
      if (ogUrl.contains(videoId)) {
        return <String, Object?>{
          'name': document
                  .querySelector('meta[property="og:title"]')
                  ?.getAttribute('content') ??
              '',
          'description': document
                  .querySelector('meta[property="og:description"]')
                  ?.getAttribute('content') ??
              '',
          'thumbnailUrl': document
                  .querySelector('meta[property="og:image"]')
                  ?.getAttribute('content') ??
              '',
        };
      }
    }

    return <String, Object?>{};
  }

  String _getChannelName(Object? videoData) {
    final fromDom = _getChannelNameFromDom();
    if (fromDom.isNotEmpty) return fromDom;

    final fromPlayer = _getChannelNameFromPlayerResponse();
    if (fromPlayer.isNotEmpty) return fromPlayer;

    return _s(_at(videoData, 'author'));
  }

  String _getChannelNameFromDom() {
    const ownerSelectors = [
      'ytd-video-owner-renderer #channel-name a[href^="/@"]',
      '#owner-name a[href^="/@"]',
    ];

    for (final selector in ownerSelectors) {
      final element = document.querySelector(selector);
      final value = element?.tc.trim();
      if (value != null && value.isNotEmpty) return value;
    }

    return _getChannelNameFromMicrodata();
  }

  String _getChannelNameFromMicrodata() {
    final authorRoot = document.querySelector('[itemprop="author"]');
    if (authorRoot == null) return '';

    final metaName = authorRoot.querySelector('meta[itemprop="name"]');
    final metaContent = metaName?.getAttribute('content');
    if (metaContent != null && metaContent.isNotEmpty)
      return metaContent.trim();

    final linkName = authorRoot.querySelector('link[itemprop="name"]');
    final linkContent = linkName?.getAttribute('content');
    if (linkContent != null && linkContent.isNotEmpty)
      return linkContent.trim();

    final text = authorRoot.querySelector('[itemprop="name"], a, span');
    return text?.tc.trim() ?? '';
  }

  String _getChannelNameFromPlayerResponse() {
    final data = _getValidatedPlayerResponse();
    if (data == null) return '';

    final author = _s(_at(_at(data, 'videoDetails'), 'author'));
    if (author.isNotEmpty) return author;
    final owner = _s(_at(_at(data, 'videoDetails'), 'ownerChannelName'));
    if (owner.isNotEmpty) return owner;
    return _s(_at(_at(_at(data, 'microformat'), 'playerMicroformatRenderer'),
        'ownerChannelName'));
  }

  /// Returns ytInitialPlayerResponse only if its video ID matches the expected
  /// video (stale after SPA navigation).
  Object? _getValidatedPlayerResponse([String? videoIdArg]) {
    final videoId = videoIdArg ?? _getVideoId();
    if (videoId.isEmpty) return null;
    final data = _parseInlineJson('ytInitialPlayerResponse');
    if (data == null) return null;
    final detailVideoId = _s(_at(_at(data, 'videoDetails'), 'videoId'));
    final microformatVideoId = _s(_at(
        _at(_at(data, 'microformat'), 'playerMicroformatRenderer'),
        'externalVideoId'));
    return (detailVideoId == videoId || microformatVideoId == videoId)
        ? data
        : null;
  }

  Object? _parseInlineJson(String globalName) {
    if (_inlineJsonCache.containsKey(globalName)) {
      return _inlineJsonCache[globalName];
    }

    final scripts = selectAll(document, 'script');
    for (final script in scripts) {
      final text = script.tc;
      if (!text.contains(globalName)) continue;

      final startIndex = text.indexOf('{', text.indexOf(globalName));
      if (startIndex == -1) continue;

      // Braces inside strings, such as in a video title, don't count.
      var depth = 0;
      var scan = 'code';
      for (var i = startIndex; i < text.length; i++) {
        final char = text[i];
        if (scan == 'escape') {
          scan = 'string';
        } else if (scan == 'string') {
          if (char == '\\') {
            scan = 'escape';
          } else if (char == '"') {
            scan = 'code';
          }
        } else if (char == '"') {
          scan = 'string';
        } else if (char == '{') {
          depth += 1;
        } else if (char == '}') {
          depth -= 1;
          if (depth == 0) {
            final jsonText = text.substring(startIndex, i + 1);
            try {
              final parsed = convert.jsonDecode(jsonText);
              _inlineJsonCache[globalName] = parsed;
              return parsed;
            } catch (_) {
              break;
            }
          }
        }
      }
    }

    return null;
  }

  Future<_TranscriptResult?> _fetchTranscript() async {
    try {
      final videoId = _getVideoId();
      if (videoId.isEmpty) return null;

      final chaptersFuture = _fetchChapters(videoId);

      // Start caption XML fetch from inline data immediately.
      final inlineTrack = _getInlineCaptionTrack();
      final inlineXmlFuture = inlineTrack != null
          ? _fetchCaptionXml(inlineTrack, chaptersFuture)
          : null;

      // API-based path: fetch player data for fresh caption tracks.
      final playerData = await _fetchPlayerData(videoId);
      final apiTrack = playerData != null
          ? _pickCaptionTrack(_getCaptionTracks(playerData), playerData)
          : null;

      // If the API returned a different/better track, fetch its XML.
      final apiBase = _s(_at(apiTrack, 'baseUrl'));
      final inlineBase = _s(_at(inlineTrack, 'baseUrl'));
      final apiXmlFuture = apiBase.isNotEmpty && apiBase != inlineBase
          ? _fetchCaptionXml(apiTrack!, chaptersFuture)
          : null;

      final apiResult = apiXmlFuture != null ? await apiXmlFuture : null;
      if (apiResult != null) return apiResult;

      return inlineXmlFuture != null ? await inlineXmlFuture : null;
    } catch (_) {
      return null;
    }
  }

  Object? _getInlineCaptionTrack() {
    final data = _getValidatedPlayerResponse();
    final tracks = _getCaptionTracks(data);
    if (tracks.isEmpty) return null;
    final track = _pickCaptionTrack(tracks, data);
    return _s(_at(track, 'baseUrl')).isNotEmpty ? track : null;
  }

  Future<_TranscriptResult?> _fetchCaptionXml(
    Object track,
    Future<List<_Chapter>> chaptersFuture,
  ) async {
    try {
      // Validate URL to prevent SSRF in server-side contexts.
      final baseUrl = _s(_at(track, 'baseUrl'));
      Uri captionUrl;
      try {
        captionUrl = Uri.parse(baseUrl);
      } catch (_) {
        return null;
      }
      if (!captionUrl.host.endsWith('.youtube.com')) return null;

      final captionHeaders = <String, String>{'User-Agent': 'Mozilla/5.0'};
      final language = options?.language;
      if (language != null && language.isNotEmpty) {
        captionHeaders['Accept-Language'] = language;
      }
      final response = await fetch(baseUrl, FetchInit(headers: captionHeaders));
      if (!response.ok) return null;

      String xml;
      try {
        xml = await response.text();
      } catch (_) {
        return null;
      }
      if (xml.isEmpty) return null;

      final chapters = await chaptersFuture;
      return _parseTranscriptXml(xml, _s(_at(track, 'languageCode')), chapters);
    } catch (_) {
      return null;
    }
  }

  /// Fallback that opens YouTube's transcript panel is unsupported in Dart:
  /// `package:html` has no live DOM, mutation events, or scripted clicks.
  Future<_TranscriptResult?> _extractTranscriptFromOpenedDom() async => null;

  Future<Object?> _fetchPlayerData(String videoId) async {
    // Try the iOS client first — no special User-Agent required.
    try {
      final iosHeaders = <String, String>{'Content-Type': 'application/json'};
      final language = options?.language;
      if (language != null && language.isNotEmpty) {
        iosHeaders['Accept-Language'] = language;
      }
      final resp = await fetch(
        _INNERTUBE_API_URL,
        FetchInit(
          method: 'POST',
          headers: iosHeaders,
          body: convert.jsonEncode({
            'context': _INNERTUBE_IOS_CONTEXT,
            'videoId': videoId,
          }),
        ),
      );
      if (resp.ok) {
        final data = resp.json();
        if (_getCaptionTracks(data).isNotEmpty) return data;
      }
    } catch (_) {
      // iOS client failed — fall through to the Android client.
    }

    // Try the Android client.
    try {
      final headers = <String, String>{
        'Content-Type': 'application/json',
        'User-Agent': _INNERTUBE_USER_AGENT,
      };
      final language = options?.language;
      if (language != null && language.isNotEmpty) {
        headers['Accept-Language'] = language;
      }
      final resp = await fetch(
        _INNERTUBE_API_URL,
        FetchInit(
          method: 'POST',
          headers: headers,
          body: convert.jsonEncode({
            'context': _INNERTUBE_CONTEXT,
            'videoId': videoId,
          }),
        ),
      );
      if (resp.ok) {
        final data = resp.json();
        if (_getCaptionTracks(data).isNotEmpty) return data;
      }
    } catch (_) {
      // Android client failed — fall through to the WEB client.
    }

    // Try the WEB client as last API fallback.
    try {
      final webHeaders = <String, String>{'Content-Type': 'application/json'};
      final language = options?.language;
      if (language != null && language.isNotEmpty) {
        webHeaders['Accept-Language'] = language;
      }
      final resp = await fetch(
        _INNERTUBE_API_URL,
        FetchInit(
          method: 'POST',
          headers: webHeaders,
          body: convert.jsonEncode({
            'context': _INNERTUBE_WEB_CONTEXT,
            'videoId': videoId,
          }),
        ),
      );
      if (resp.ok) {
        final data = resp.json();
        if (_getCaptionTracks(data).isNotEmpty) return data;
      }
    } catch (_) {
      // Fall through to validated inline data below.
    }

    // Last resort: inline data matching the requested video ID.
    final fallbackData = _getValidatedPlayerResponse(videoId);
    if (_getCaptionTracks(fallbackData).isNotEmpty) return fallbackData;

    return null;
  }

  Future<List<_Chapter>> _fetchChapters(String videoId) async {
    final inlineChapters = _getInlineChapters();
    if (inlineChapters.isNotEmpty) return inlineChapters;

    try {
      final chapterHeaders = <String, String>{
        'Content-Type': 'application/json'
      };
      final language = options?.language;
      if (language != null && language.isNotEmpty) {
        chapterHeaders['Accept-Language'] = language;
      }
      final resp = await fetch(
        _INNERTUBE_NEXT_URL,
        FetchInit(
          method: 'POST',
          headers: chapterHeaders,
          body: convert.jsonEncode({
            'context': _INNERTUBE_WEB_CONTEXT,
            'videoId': videoId,
          }),
        ),
      );
      if (!resp.ok) return [];
      final data = resp.json();

      // Try chapterRenderer from the player bar (explicit chapters).
      final chapters = _extractChaptersFromPlayerBar(data);
      if (chapters.isNotEmpty) return chapters;

      // Fall back to macroMarkersListItemRenderer from engagement panels.
      return _extractChaptersFromEngagementPanels(data);
    } catch (_) {
      return [];
    }
  }

  List<_Chapter> _extractChaptersFromPlayerBar(Object? data) {
    final chapters = <_Chapter>[];
    final panels = _at(
      _at(
        _at(
          _at(
            _at(data, 'playerOverlays'),
            'playerOverlayRenderer',
          ),
          'decoratedPlayerBarRenderer',
        ),
        'decoratedPlayerBarRenderer',
      ),
      'playerBar',
    );
    final markersMap =
        _at(_at(panels, 'multiMarkersPlayerBarRenderer'), 'markersMap');
    if (markersMap is! List) return chapters;

    for (final panel in markersMap) {
      final markers = _at(_at(panel, 'value'), 'chapters');
      if (markers is! List) continue;
      for (final marker in markers) {
        final ch = _at(marker, 'chapterRenderer');
        if (ch == null) continue;
        final title = _s(_at(_at(ch, 'title'), 'simpleText'));
        final startMs = _at(ch, 'timeRangeStartMillis');
        if (title.isNotEmpty && startMs is num) {
          chapters.add(_Chapter(title, startMs / 1000));
        }
      }
    }

    return chapters;
  }

  List<_Chapter> _extractChaptersFromEngagementPanels(Object? data) {
    final chapters = <_Chapter>[];
    final panels = _at(data, 'engagementPanels');
    if (panels is! List) return chapters;

    for (final panel in panels) {
      final content =
          _at(_at(panel, 'engagementPanelSectionListRenderer'), 'content');
      final items = _at(_at(content, 'macroMarkersListRenderer'), 'contents');
      if (items is! List) continue;

      for (final item in items) {
        final renderer = _at(item, 'macroMarkersListItemRenderer');
        if (renderer == null) continue;
        final title = _s(_at(_at(renderer, 'title'), 'simpleText'));
        final timeStr = _s(_at(_at(renderer, 'timeDescription'), 'simpleText'));
        if (title.isEmpty || timeStr.isEmpty) continue;

        final seconds = _parseTimestamp(timeStr);
        if (seconds != null) chapters.add(_Chapter(title, seconds));
      }
    }

    return chapters;
  }

  num? _parseTimestamp(String ts) {
    final parts = ts.split(':').map((p) => num.tryParse(p)).toList();
    if (parts.any((p) => p == null)) return null;
    if (parts.length == 3) {
      return parts[0]! * 3600 + parts[1]! * 60 + parts[2]!;
    }
    if (parts.length == 2) return parts[0]! * 60 + parts[1]!;
    return null;
  }

  _TranscriptResult? _parseTranscriptXml(
    String xml,
    String languageCode, [
    List<_Chapter> chapters = const [],
  ]) {
    final segments = <_Seg>[];

    // Handle srv3 format: <p t="ms" d="ms"><s>word</s>...</p>.
    final pRegex = RegExp(r'<p\s+t="(\d+)"[^>]*>([\s\S]*?)</p>');
    for (final match in pRegex.allMatches(xml)) {
      final startMs = int.parse(match[1]!);
      final inner = match[2]!;

      // Extract text from <s> children, or use raw text.
      var text = '';
      final sRegex = RegExp(r'<s[^>]*>([^<]*)</s>');
      for (final sMatch in sRegex.allMatches(inner)) {
        text += sMatch[1]!;
      }

      // Fall back to stripping all tags if no <s> elements.
      if (text.isEmpty) {
        text = inner.replaceAll(RegExp(r'<[^>]+>'), '');
      }

      // Collapse subtitle line breaks to spaces.
      text = text.replaceAll('\n', ' ').replaceAll(RegExp(r'\s{2,}'), ' ');

      // Decode HTML entities.
      text = _decodeEntities(text);

      if (text.trim().isNotEmpty) {
        segments.add(_Seg(startMs / 1000, text.trim()));
      }
    }

    // Fall back to simple format: <text start="s" dur="s">content</text>.
    if (segments.isEmpty) {
      final textRegex =
          RegExp(r'<text\s+start="([^"]*)"[^>]*>([\s\S]*?)</text>');
      for (final match in textRegex.allMatches(xml)) {
        final start = num.tryParse(match[1]!);
        if (start == null) continue;
        final text = _decodeEntities(match[2]!
            .replaceAll(RegExp(r'<[^>]+>'), '')
            .replaceAll('\n', ' ')
            .replaceAll(RegExp(r'\s{2,}'), ' '));
        if (text.trim().isNotEmpty) {
          segments.add(_Seg(start, text.trim()));
        }
      }
    }

    if (segments.isEmpty) return null;

    final groups = _groupTranscriptSegments(segments);
    final built =
        buildTranscript('youtube', groups, _toTranscriptChapters(chapters));

    return _TranscriptResult(
        html: built.html, text: built.text, languageCode: languageCode);
  }

  String _decodeEntities(String text) => text
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'")
      .replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'),
          (m) => String.fromCharCode(int.parse(m[1]!, radix: 16)))
      .replaceAllMapped(
          RegExp(r'&#(\d+);'), (m) => String.fromCharCode(int.parse(m[1]!)));

  String _getVideoId() {
    if (_videoId == null) {
      try {
        final uri = Uri.parse(url);
        if (uri.host == 'youtu.be') {
          _videoId = uri.path.replaceFirst(RegExp(r'^/'), '');
        } else if (uri.path.contains('/shorts/')) {
          _videoId = uri.path.split('/shorts/')[1].split('/')[0];
        } else {
          _videoId = uri.queryParameters['v'] ?? '';
        }
      } catch (_) {
        _videoId = '';
      }
    }
    return _videoId!;
  }

  /// Group raw transcript segments into readable blocks.
  List<TranscriptSegment> _groupTranscriptSegments(List<_Seg> segments) {
    if (segments.isEmpty) return [];

    final hasSpeakerMarkers =
        segments.any((s) => _speakerMarker.hasMatch(s.text));
    return hasSpeakerMarkers
        ? _groupBySpeaker(segments)
        : _groupBySentence(segments);
  }

  /// Group segments by speaker turns, then by sentences within each turn.
  List<TranscriptSegment> _groupBySpeaker(List<_Seg> segments) {
    // First pass: collect segments into speaker turns.
    final turns = <_Turn>[];
    _Turn? currentTurn;
    var speakerIndex = -1;

    var prevSegText = '';
    for (final seg in segments) {
      final isSpeakerChange = _speakerMarker.hasMatch(seg.text);
      final cleanText = seg.text.replaceFirst(_speakerStrip, '');

      // Only treat a marker as a real speaker change if the previous segment
      // ended at a sentence boundary.
      final prevEndsWithComma = _trailingComma.hasMatch(prevSegText);
      final prevEndedSentence =
          (_sentenceEnd.hasMatch(prevSegText) || prevSegText.isEmpty) &&
              !prevEndsWithComma;
      final isRealSpeakerChange = isSpeakerChange && prevEndedSentence;

      if (isRealSpeakerChange) {
        if (currentTurn != null) turns.add(currentTurn);
        speakerIndex = (speakerIndex + 1) % 2;
        currentTurn =
            _Turn(seg.start, [_Seg(seg.start, cleanText)], true, speakerIndex);
      } else {
        if (currentTurn == null) {
          currentTurn = _Turn(seg.start, [], false);
        }
        currentTurn.segments.add(_Seg(seg.start, cleanText));
      }
      prevSegText = cleanText;
    }
    if (currentTurn != null) turns.add(currentTurn);

    // Split turns that start with a short affirmative.
    _splitAffirmativeTurns(turns);

    // Second pass: split each turn into sentence groups, then merge runs.
    final groups = <TranscriptSegment>[];
    for (final turn in turns) {
      final sentenceGroups = turn.speaker == null
          ? _groupBySentence(turn.segments)
          : _mergeSentenceGroupsWithinTurn(_groupBySentence(turn.segments));
      for (var i = 0; i < sentenceGroups.length; i++) {
        final g = sentenceGroups[i];
        groups.add(TranscriptSegment(
          start: g.start,
          text: g.text,
          speakerChange: i == 0 && turn.speakerChange,
          speaker: turn.speaker,
        ));
      }
    }

    return groups;
  }

  /// Split turns that start with a short affirmative response followed by
  /// longer content.
  void _splitAffirmativeTurns(List<_Turn> turns) {
    final affirmativePattern = RegExp(
        r'^(mhm|yeah|yes|yep|right|okay|ok|absolutely|sure|exactly|uh-huh|mm-hmm)[.!,]?\s+',
        caseSensitive: false);

    for (var i = 0; i < turns.length; i++) {
      final turn = turns[i];
      if (turn.speaker == null || turn.segments.isEmpty) continue;

      final firstSeg = turn.segments[0];
      final match = affirmativePattern.firstMatch(firstSeg.text);
      if (match == null) continue;

      // Don't split if the affirmative ends with a comma.
      if (RegExp(r',\s*$').hasMatch(match[0]!)) continue;

      // Check that there's substantial content after the affirmative.
      final remainder = firstSeg.text.substring(match[0]!.length).trim();
      final restSegments = turn.segments.skip(1).toList();
      var restWords = countWords(remainder);
      for (final s in restSegments) {
        restWords += countWords(s.text);
      }
      if (restWords < 30) continue;

      // Split: keep affirmative in current turn, move rest to a flipped turn.
      final affirmativeText = match[0]!.trimRight();
      final newRestSegments = remainder.isNotEmpty
          ? [_Seg(firstSeg.start, remainder), ...restSegments]
          : restSegments;

      final affirmativeTurn = _Turn(
        turn.start,
        [_Seg(firstSeg.start, affirmativeText)],
        turn.speakerChange,
        turn.speaker,
      );
      final restTurn = _Turn(
        newRestSegments[0].start,
        newRestSegments,
        true,
        turn.speaker == 0 ? 1 : 0,
      );

      turns.removeAt(i);
      turns.insert(i, affirmativeTurn);
      turns.insert(i + 1, restTurn);
      i++; // Skip the newly inserted rest turn.
    }
  }

  List<TranscriptSegment> _mergeSentenceGroupsWithinTurn(
    List<TranscriptSegment> groups,
  ) {
    if (groups.length <= 1) return groups;

    final merged = <TranscriptSegment>[];
    var current = groups[0];
    var currentIsFirstInTurn = true;

    for (var i = 1; i < groups.length; i++) {
      final next = groups[i];
      if (_shouldMergeSentenceGroups(current, next, currentIsFirstInTurn)) {
        current = TranscriptSegment(
          start: current.start,
          text: '${current.text} ${next.text}',
          speakerChange: current.speakerChange,
          speaker: current.speaker,
        );
        continue;
      }

      merged.add(current);
      current = next;
      currentIsFirstInTurn = false;
    }

    merged.add(current);
    return merged;
  }

  bool _shouldMergeSentenceGroups(
    TranscriptSegment current,
    TranscriptSegment next,
    bool currentIsFirstInTurn,
  ) {
    final currentWords = countWords(current.text);
    final nextWords = countWords(next.text);

    if (_isShortStandaloneUtterance(current.text, currentWords) ||
        _isShortStandaloneUtterance(next.text, nextWords)) {
      return false;
    }

    if (currentIsFirstInTurn && currentWords < _FIRST_GROUP_MERGE_MIN_WORDS) {
      return false;
    }

    if (_questionEnd.hasMatch(current.text) ||
        _questionEnd.hasMatch(next.text)) {
      return false;
    }

    if (currentWords + nextWords > _TURN_MERGE_MAX_WORDS) return false;

    if (next.start - current.start > _TURN_MERGE_MAX_SPAN_SECONDS) return false;

    return true;
  }

  bool _isShortStandaloneUtterance(String text, [int? words]) {
    final w = words ?? countWords(text);
    return w > 0 &&
        w <= _SHORT_UTTERANCE_MAX_WORDS &&
        _sentenceEnd.hasMatch(text);
  }

  /// Group segments by sentence boundaries for transcripts without speaker
  /// markers.
  List<TranscriptSegment> _groupBySentence(List<_Seg> segments) {
    final groups = <TranscriptSegment>[];
    final pending = <_Seg>[];

    void pushGroup(List<_Seg> segs) {
      final text = segs.map((s) => s.text).join(' ').trim();
      if (text.isNotEmpty) {
        groups.add(TranscriptSegment(
          start: segs[0].start,
          text: text,
          speakerChange: false,
        ));
      }
    }

    void flushAll() {
      if (pending.isEmpty) return;
      pushGroup(pending);
      pending.clear();
    }

    void flushUpTo(int idx) {
      if (idx <= 0) return;
      pushGroup(pending.take(idx).toList());
      pending.removeRange(0, idx);
    }

    for (final seg in segments) {
      // YouTube emits sparse caption windows even when the sentence continues,
      // so only treat very large gaps as breaks.
      if (pending.isNotEmpty &&
          seg.start - pending.last.start > _TRANSCRIPT_GROUP_GAP_SECONDS) {
        flushAll();
      }

      pending.add(seg);

      if (_sentenceEnd.hasMatch(seg.text)) {
        flushAll();
        continue;
      }

      // Break at the best natural point once the group exceeds the max span.
      if (seg.start - pending[0].start >= _TRANSCRIPT_MAX_GROUP_SECONDS) {
        final breakIdx = _findNaturalBreak(pending);
        if (breakIdx > 0 && breakIdx < pending.length) {
          flushUpTo(breakIdx);
        } else {
          flushAll();
        }
      }
    }

    flushAll();
    return groups;
  }

  /// Find the best natural break point in a list of segments.
  int _findNaturalBreak(List<_Seg> segments) {
    if (segments.length <= 1) return -1;

    final minStart = segments[0].start + _TRANSCRIPT_MAX_GROUP_SECONDS / 2;

    // Priority 1: last segment containing a mid-text sentence boundary.
    for (var i = segments.length - 1; i >= 0; i--) {
      if (segments[i].start < minStart) break;
      final match = _midTextSentenceBoundary.firstMatch(segments[i].text);
      if (match != null) {
        final before = match[1] ?? match[3];
        final after = match[2] ?? match[4];
        final start = segments[i].start;
        segments.removeAt(i);
        segments.insert(i, _Seg(start, before!));
        segments.insert(i + 1, _Seg(start, after!));
        return i + 1;
      }
    }

    // Priority 2: largest gap (natural pause) in the eligible range.
    var bestIdx = -1;
    num bestGap = 0;

    for (var i = 1; i < segments.length; i++) {
      if (segments[i].start < minStart) continue;
      final gap = segments[i].start - segments[i - 1].start;
      if (gap >= bestGap) {
        bestGap = gap;
        bestIdx = i;
      }
    }

    return bestIdx;
  }
}

Object? _firstOrNull(Iterable<Object?> items) {
  for (final item in items) {
    return item;
  }
  return null;
}

List<TranscriptChapter> _toTranscriptChapters(List<_Chapter> chapters) =>
    chapters
        .map((c) => TranscriptChapter(title: c.title, start: c.start))
        .toList();

String _firstNonEmpty(List<String> values) {
  for (final value in values) {
    if (value.isNotEmpty) return value;
  }
  return '';
}

extension _TextExt on Node {
  /// `.textContent()` as a non-null string.
  String get tc => textContent() ?? '';
}
