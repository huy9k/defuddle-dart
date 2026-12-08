// ignore_for_file: constant_identifier_names
/// Bilibili extractor. Port of `src/extractors/bilibili.ts`.
library;

import 'package:html/dom.dart';

import '../types.dart';
import '../utils/dom.dart';
import '../utils/transcript.dart';
import 'base.dart';

const int _TRANSCRIPT_GROUP_GAP_SECONDS = 20;
const int _TRANSCRIPT_MAX_GROUP_SECONDS = 30;
final RegExp _hanChar = RegExp(r'[\u4E00-\u9FFF]');
const num _MAX_SAFE_INTEGER = 9007199254740991;

Map<Object?, Object?>? _map(Object? o) => o is Map ? o : null;
Object? _at(Object? o, String key) => o is Map ? o[key] : null;
String _s(Object? o) => o is String ? o : '';
num? _num(Object? o) => o is num ? o : null;
List<Object?> _arr(Object? o) =>
    o is List ? o.cast<Object?>() : const <Object?>[];

class _ViewApiPage {
  _ViewApiPage(
      {required this.cid, required this.page, this.part, this.duration});

  final int cid;
  final int page;
  final String? part;
  final num? duration;
}

class _ViewApiData {
  _ViewApiData({
    required this.bvid,
    required this.aid,
    required this.title,
    required this.desc,
    required this.pic,
    required this.pubdate,
    required this.ownerName,
    required this.pages,
  });

  final String bvid;
  final int aid;
  final String? title;
  final String? desc;
  final String? pic;
  final num? pubdate;
  final String? ownerName;
  final List<_ViewApiPage> pages;
}

class _SubtitleTrack {
  _SubtitleTrack({
    required this.lan,
    this.lanDoc,
    required this.subtitleUrl,
    this.id,
    this.isAiSubtitle,
  });

  final String lan;
  final String? lanDoc;
  final String subtitleUrl;
  final int? id;
  final bool? isAiSubtitle;
}

class _PlayerV2Result {
  _PlayerV2Result({required this.tracks, this.code, this.message});

  final List<_SubtitleTrack> tracks;
  final int? code;
  final String? message;
}

class _Line {
  _Line(this.start, this.end, this.text);
  final num start;
  final num end;
  final String text;
}

class _BilibiliTranscript {
  _BilibiliTranscript(
      {required this.html, required this.text, this.languageCode});

  final String html;
  final String text;
  final String? languageCode;
}

class BilibiliExtractor extends BaseExtractor {
  BilibiliExtractor(
    super.document,
    super.url, {
    super.schemaOrgData,
    super.options,
  });

  static final Map<String, _BilibiliTranscript> _transcriptCache = {};

  String? _bvid;
  bool _bvidResolved = false;

  @override
  bool canExtract() => _getBvid().isNotEmpty;

  @override
  bool canExtractAsync() => canExtract();

  @override
  bool prefersAsync() => true;

  @override
  ExtractorResult extract() => _buildResult();

  @override
  Future<ExtractorResult> extractAsync() async {
    final bvid = _getBvid();
    if (bvid.isEmpty) return _buildResult();

    final view = await _fetchViewData(bvid);
    if (view == null) return _buildResult();

    final aid = view.aid;
    final pages = view.pages;
    final pageNumber = _getPageNumber();
    final pageInfo = pages.isNotEmpty
        ? (pageNumber - 1 < pages.length ? pages[pageNumber - 1] : pages[0])
        : null;
    final cid = pageInfo?.cid;
    final preferredLang = _normalizeLanguageCode(options?.language);
    final cacheKey =
        (aid != 0 && cid != null) ? '$bvid:$cid:$preferredLang' : '';

    _BilibiliTranscript? transcript;
    if (aid != 0 && cid != null) {
      if (cacheKey.isNotEmpty && _transcriptCache.containsKey(cacheKey)) {
        transcript = _transcriptCache[cacheKey];
      } else {
        transcript = await _fetchTranscript(aid, cid, bvid);
        // Only cache successes. A failed lookup is often transient.
        if (cacheKey.isNotEmpty && transcript != null) {
          _transcriptCache[cacheKey] = transcript;
          if (_transcriptCache.length > 300) {
            _transcriptCache.remove(_transcriptCache.keys.first);
          }
        }
      }
    }

    return _buildResult(transcript, view, pageInfo, pageNumber);
  }

  String _getBvid() {
    if (_bvidResolved) return _bvid ?? '';
    try {
      final match =
          RegExp(r'/video/(BV[0-9A-Za-z]+)/?').firstMatch(Uri.parse(url).path);
      _bvid = match?[1] ?? '';
    } catch (_) {
      _bvid = '';
    }
    _bvidResolved = true;
    return _bvid ?? '';
  }

  int _getPageNumber() {
    try {
      final raw = Uri.parse(url).queryParameters['p'] ?? '1';
      final p = int.tryParse(raw) ?? 1;
      return p > 0 ? p : 1;
    } catch (_) {
      return 1;
    }
  }

  String _formatDescription(String desc) {
    final safe = escapeHtml(desc).replaceAll('\n', '<br>');
    return safe.isNotEmpty ? '<p>$safe</p>' : '';
  }

  String _buildEmbedHtml(String bvid, int pageNumber) {
    final src =
        'https://player.bilibili.com/player.html?bvid=${Uri.encodeComponent(bvid)}&page=$pageNumber&high_quality=1&danmaku=0';
    return '<iframe width="560" height="315" src="$src" title="Bilibili video player" frameborder="0" allowfullscreen></iframe>';
  }

  ExtractorResult _buildResult([
    _BilibiliTranscript? transcript,
    _ViewApiData? view,
    _ViewApiPage? pageInfo,
    int? pageNumber,
  ]) {
    final bvid = _getBvid();
    final title = _firstNonEmpty([view?.title ?? '', _documentTitle()]);
    final author = view?.ownerName ?? '';
    final desc = view?.desc ?? '';
    final description =
        desc.length > 200 ? desc.substring(0, 200).trim() : desc.trim();
    final image = view?.pic ?? '';
    final pubdate = view?.pubdate;
    final published = pubdate != null
        ? DateTime.fromMillisecondsSinceEpoch((pubdate * 1000).toInt(),
                isUtc: true)
            .toIso8601String()
        : '';

    var contentHtml = '';
    if (bvid.isNotEmpty) {
      contentHtml += _buildEmbedHtml(bvid, pageNumber ?? _getPageNumber());
    }
    if (desc.isNotEmpty) {
      contentHtml += _formatDescription(desc);
    }
    if (transcript != null && transcript.html.isNotEmpty) {
      contentHtml += transcript.html;
    }

    final variables = <String, String>{
      'title': title,
      'author': author,
      'site': 'Bilibili',
      'image': image,
      'published': published,
      'description': description,
    };

    final part = pageInfo?.part;
    if (part != null && part.isNotEmpty) variables['part'] = part;

    if (transcript != null && transcript.text.isNotEmpty) {
      variables['transcript'] = transcript.text;
    }
    final languageCode = transcript?.languageCode;
    if (languageCode != null && languageCode.isNotEmpty) {
      variables['language'] = languageCode;
    }

    final extractedContent = <String, String>{'videoId': bvid};
    final cid = pageInfo?.cid;
    if (cid != null) extractedContent['cid'] = '$cid';

    return ExtractorResult(
      content: contentHtml,
      contentHtml: contentHtml,
      extractedContent: extractedContent,
      variables: variables,
    );
  }

  String _documentTitle() {
    final title = document.querySelector('title');
    return title?.tc ?? '';
  }

  String _normalizeLanguageCode(String? code) =>
      (code ?? '').trim().replaceAll('_', '-').toLowerCase();

  _SubtitleTrack? _pickSubtitleTrack(
    List<_SubtitleTrack> tracks,
    String? preferredLang,
  ) {
    if (tracks.isEmpty) return null;

    final pref = _normalizeLanguageCode(preferredLang);
    final prefBase = pref.isNotEmpty ? pref.split('-')[0] : '';

    String stableUrlKey(String? u) {
      final input = (u ?? '').trim();
      if (input.isEmpty) return '';
      try {
        final normalized = input.startsWith('//') ? 'https:$input' : input;
        final parsed = Uri.parse(normalized);
        return '${parsed.host.toLowerCase()}${parsed.path}';
      } catch (_) {
        return input.split('?')[0].split('#')[0];
      }
    }

    String normalizeDoc(String? doc) => (doc ?? '').trim().toLowerCase();
    bool isLikelyAiDoc(String? doc) {
      final d = normalizeDoc(doc);
      return d.contains('ai') || d.contains('auto') || d.contains('自动');
    }

    int langPriority(String code) {
      // Stable language preference when no explicit language provided.
      if (code == 'zh-cn' || code == 'zh-hans') return 0;
      if (code == 'zh') return 1;
      if (code.startsWith('zh-')) return 2;
      if (code == 'en' || code.startsWith('en-')) return 3;
      return 4;
    }

    final ranked = <({
      _SubtitleTrack t,
      int prefScore,
      int aiScore,
      int lp,
      num id,
      String doc,
      String urlKey,
      int index,
    })>[];

    for (var index = 0; index < tracks.length; index++) {
      final t = tracks[index];
      final code = _normalizeLanguageCode(t.lan);
      var prefScore = 3;
      if (pref.isNotEmpty) {
        if (code == pref) {
          prefScore = 0;
        } else if (prefBase.isNotEmpty && code == prefBase) {
          prefScore = 1;
        } else if (prefBase.isNotEmpty && code.split('-')[0] == prefBase) {
          prefScore = 2;
        }
      }

      final aiScore =
          (t.isAiSubtitle == true || isLikelyAiDoc(t.lanDoc)) ? 1 : 0;
      ranked.add((
        t: t,
        prefScore: prefScore,
        aiScore: aiScore,
        lp: langPriority(code),
        id: t.id ?? _MAX_SAFE_INTEGER,
        doc: normalizeDoc(t.lanDoc),
        urlKey: stableUrlKey(t.subtitleUrl),
        index: index,
      ));
    }

    ranked.sort((a, b) {
      if (a.prefScore != b.prefScore) return a.prefScore - b.prefScore;
      if (a.aiScore != b.aiScore) return a.aiScore - b.aiScore;
      if (a.lp != b.lp) return a.lp - b.lp;
      if (a.id != b.id) return a.id.compareTo(b.id);
      if (a.doc != b.doc) return a.doc.compareTo(b.doc);
      if (a.urlKey != b.urlKey) return a.urlKey.compareTo(b.urlKey);
      return a.index - b.index;
    });

    return ranked.isEmpty ? null : ranked[0].t;
  }

  Future<_ViewApiData?> _fetchViewData(String bvid) async {
    try {
      final url =
          'https://api.bilibili.com/x/web-interface/view?bvid=${Uri.encodeComponent(bvid)}';
      final response = await fetch(
        url,
        FetchInit(headers: {'Accept': 'application/json'}),
      );
      if (!response.ok) return null;
      final json = response.json();
      if (_at(json, 'code') != 0) return null;
      return _parseViewData(_at(json, 'data'));
    } catch (_) {
      return null;
    }
  }

  _ViewApiData? _parseViewData(Object? json) {
    if (json is! Map) return null;
    final owner = _map(_at(json, 'owner'));
    final pages = _arr(_at(json, 'pages'))
        .map((p) => _ViewApiPage(
              cid: (_num(_at(p, 'cid')) ?? 0).toInt(),
              page: (_num(_at(p, 'page')) ?? 0).toInt(),
              part: _at(p, 'part') is String ? _at(p, 'part') as String : null,
              duration: _num(_at(p, 'duration')),
            ))
        .toList();

    return _ViewApiData(
      bvid: _s(_at(json, 'bvid')),
      aid: (_num(_at(json, 'aid')) ?? 0).toInt(),
      title: _at(json, 'title') is String ? _at(json, 'title') as String : null,
      desc: _at(json, 'desc') is String ? _at(json, 'desc') as String : null,
      pic: _at(json, 'pic') is String ? _at(json, 'pic') as String : null,
      pubdate: _num(_at(json, 'pubdate')),
      ownerName:
          _at(owner, 'name') is String ? _at(owner, 'name') as String : null,
      pages: pages,
    );
  }

  List<_SubtitleTrack> _parseSubtitleTracks(Object? json) {
    final candidates = [
      _at(_at(_at(json, 'data'), 'subtitle'), 'subtitles'),
      _at(_at(_at(json, 'data'), 'subtitle'), 'list'),
      _at(_at(_at(json, 'data'), 'subtitle'), 'tracks'),
    ];
    for (final cand in candidates) {
      if (cand is! List) continue;
      return cand
          .map((t) => _SubtitleTrack(
                lan: _s(_at(t, 'lan') ?? _at(t, 'lang') ?? _at(t, 'language')),
                lanDoc: _at(t, 'lan_doc') is String
                    ? _at(t, 'lan_doc') as String
                    : null,
                subtitleUrl: _s(_at(t, 'subtitle_url') ??
                    _at(t, 'subtitleUrl') ??
                    _at(t, 'url')),
                id: _num(_at(t, 'id'))?.toInt() ??
                    _num(_at(t, 'subtitle_id'))?.toInt(),
                isAiSubtitle: _at(t, 'is_ai_subtitle') is bool
                    ? _at(t, 'is_ai_subtitle') as bool
                    : (_num(_at(t, 'ai_type')) != null
                        ? (_num(_at(t, 'ai_type'))! > 0)
                        : null),
              ))
          .where((t) => t.lan.isNotEmpty && t.subtitleUrl.isNotEmpty)
          .toList();
    }
    return [];
  }

  Future<_PlayerV2Result> _fetchPlayerV2(String url) async {
    final response = await fetch(
      url,
      FetchInit(headers: {'Accept': 'application/json'}),
    );
    if (!response.ok) {
      return _PlayerV2Result(tracks: [], code: response.status);
    }
    final json = response.json();
    final code = _num(_at(json, 'code'))?.toInt();
    final message =
        _at(json, 'message') is String ? _at(json, 'message') as String : null;
    if (code != 0) {
      return _PlayerV2Result(tracks: [], code: code, message: message);
    }
    return _PlayerV2Result(
      tracks: _parseSubtitleTracks(json),
      code: code,
      message: message,
    );
  }

  Future<_BilibiliTranscript?> _fetchTranscript(
    int aid,
    int cid,
    String bvid,
  ) async {
    try {
      // Deterministic API order to minimize drift:
      // 1) wbi/v2 (most complete), 2) v2 with bvid+cid, 3) v2 with aid+cid.
      final urlWbi =
          'https://api.bilibili.com/x/player/wbi/v2?bvid=${Uri.encodeComponent(bvid)}&aid=${Uri.encodeComponent('$aid')}&cid=${Uri.encodeComponent('$cid')}';
      final urlBvid =
          'https://api.bilibili.com/x/player/v2?bvid=${Uri.encodeComponent(bvid)}&cid=${Uri.encodeComponent('$cid')}';
      final urlAid =
          'https://api.bilibili.com/x/player/v2?aid=${Uri.encodeComponent('$aid')}&cid=${Uri.encodeComponent('$cid')}';

      var tracks = <_SubtitleTrack>[];
      final first = await _fetchPlayerV2(urlWbi);
      tracks = first.tracks;

      if (tracks.isEmpty) {
        final second = await _fetchPlayerV2(urlBvid);
        tracks = second.tracks;
        if (tracks.isEmpty) {
          final third = await _fetchPlayerV2(urlAid);
          tracks = third.tracks;
        }
      }

      if (tracks.isEmpty) return null;

      final picked = _pickSubtitleTrack(tracks, options?.language);
      if (picked == null || picked.subtitleUrl.isEmpty) return null;

      final subtitleUrl = _normalizeSubtitleUrl(picked.subtitleUrl);
      if (subtitleUrl == null) return null;
      if (!_isAllowedSubtitleHost(subtitleUrl)) return null;

      // Do not set User-Agent on these requests: it triggers a CORS preflight
      // that the subtitle CDN rejects with 405.
      final subtitleResponse = await fetch(
        subtitleUrl.toString(),
        FetchInit(headers: {'Accept': 'application/json'}),
      );
      if (!subtitleResponse.ok) return null;
      final subtitleJson = subtitleResponse.json();
      final transcript = _parseSubtitleJson(subtitleJson);
      if (transcript == null) return null;
      return _BilibiliTranscript(
        html: transcript.html,
        text: transcript.text,
        languageCode: picked.lan,
      );
    } catch (_) {
      return null;
    }
  }

  Uri? _normalizeSubtitleUrl(String url) {
    try {
      final trimmed = url.trim();
      if (trimmed.isEmpty) return null;
      // bilibili often returns protocol-relative URLs: //i0.hdslb.com/...
      final normalized = trimmed.startsWith('//') ? 'https:$trimmed' : trimmed;
      final parsed = Uri.parse(normalized);
      if (parsed.scheme != 'https') return null;
      return parsed;
    } catch (_) {
      return null;
    }
  }

  bool _isAllowedSubtitleHost(Uri url) {
    final host = url.host.toLowerCase();
    return host.endsWith('.hdslb.com') || host.endsWith('.bilibili.com');
  }

  _BilibiliTranscript? _parseSubtitleJson(Object? json) {
    final body = _at(json, 'body');
    final lines = body is List ? body.cast<Object?>() : <Object?>[];
    final cleaned = lines
        .map((l) {
          final from = _num(_at(l, 'from'));
          final to = _num(_at(l, 'to'));
          return _Line(
            from ?? double.nan,
            to ?? from ?? double.nan,
            _s(_at(l, 'content')).trim(),
          );
        })
        .where((l) => !l.start.isNaN && l.text.isNotEmpty)
        .toList()
      ..sort((a, b) => a.start.compareTo(b.start));

    if (cleaned.isEmpty) return null;

    final segments = _groupSubtitleLines(cleaned);
    final built = buildTranscript('bilibili', segments);
    return _BilibiliTranscript(html: built.html, text: built.text);
  }

  List<TranscriptSegment> _groupSubtitleLines(List<_Line> lines) {
    final groups = <TranscriptSegment>[];
    var currentStart = lines[0].start;
    var currentEnd = lines[0].end;
    var currentText = lines[0].text;

    void flush() {
      final normalized = currentText.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (normalized.isEmpty) return;
      groups.add(TranscriptSegment(
        start: currentStart < 0 ? 0 : currentStart.floor(),
        text: normalized,
        speakerChange: groups.isNotEmpty,
      ));
    }

    for (var i = 1; i < lines.length; i++) {
      final line = lines[i];
      final gap = line.start - currentEnd;
      final span =
          (line.end > line.start ? line.end : line.start) - currentStart;
      final shouldSplit = gap > _TRANSCRIPT_GROUP_GAP_SECONDS ||
          span > _TRANSCRIPT_MAX_GROUP_SECONDS;

      if (shouldSplit) {
        flush();
        currentStart = line.start;
        currentEnd = line.end;
        currentText = line.text;
        continue;
      }

      currentText = _concatTranscriptText(currentText, line.text);
      if (line.end > currentEnd) currentEnd = line.end;
    }

    flush();
    return groups;
  }

  String _concatTranscriptText(String prev, String next) {
    final a = prev.trimRight();
    final b = next.trimLeft();
    if (a.isEmpty) return b;
    if (b.isEmpty) return a;

    final aLast = a[a.length - 1];
    final bFirst = b[0];
    final aHan = _hanChar.hasMatch(aLast);
    final bHan = _hanChar.hasMatch(bFirst);
    if (aHan && bHan) return a + b;

    final aAlnum = RegExp(r'[A-Za-z0-9]$').hasMatch(a);
    final bAlnum = RegExp(r'^[A-Za-z0-9]').hasMatch(b);
    if (aAlnum && bAlnum) return '$a $b';

    return '$a $b';
  }
}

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
