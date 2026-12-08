/// BBCode data extractor. Port of `src/extractors/bbcode-data.ts`.
library;

import 'dart:convert';

import 'package:html/dom.dart';

import '../types.dart';
import '../utils/bbcode.dart';
import '../utils/dom.dart';
import 'base.dart';

class BbcodeDataExtractor extends BaseExtractor {
  BbcodeDataExtractor(
    Document document,
    String url, {
    Object? schemaOrgData,
    ExtractorOptions? options,
  }) : super(document, url, schemaOrgData: schemaOrgData, options: options);

  Object? _eventData;
  bool _eventDataResolved = false;

  @override
  bool canExtract() {
    final event = _getEventData();
    final body = event?['announcement_body'];
    if (body is! Map) return false;
    final bodyText = body['body'];
    return bodyText != null && bodyText != '' && bodyText != false;
  }

  @override
  ExtractorResult extract() {
    final event = _getEventData();
    final body = event?['announcement_body'];
    final bodyMap =
        body is Map ? body.cast<String, Object?>() : <String, Object?>{};
    final contentHtml = bbcodeToHtml(bodyMap['body'] as String? ?? '');
    final title = (bodyMap['headline'] as String?) ??
        (event?['event_name'] as String?) ??
        '';
    final posttime = bodyMap['posttime'];
    final published = posttime is num
        ? DateTime.fromMillisecondsSinceEpoch(
            (posttime * 1000).toInt(),
            isUtc: true,
          ).toIso8601String()
        : '';
    final author = _getGroupName();

    return ExtractorResult(
      content: contentHtml,
      contentHtml: contentHtml,
      extractedContent: <String, String>{},
      variables: {
        'title': title,
        'author': author,
        'published': published,
      },
    );
  }

  Map<String, Object?>? _getEventData() {
    if (!_eventDataResolved) {
      _eventDataResolved = true;
      _eventData = _parseConfigAttr('data-partnereventstore');
    }
    final value = _eventData;
    return value is Map ? value.cast<String, Object?>() : null;
  }

  String _getGroupName() {
    final data = _parseConfigAttr('data-groupvanityinfo');
    if (data is Map) {
      final name = data['group_name'];
      if (name is String) return name;
    }
    return '';
  }

  Object? _parseConfigAttr(String attr) {
    final config = document.querySelector('#application_config');
    final raw = config?.getAttribute(attr);
    if (raw == null || raw.isEmpty) return null;

    try {
      final parsed = jsonDecode(raw);
      return parsed is List
          ? (parsed.isNotEmpty ? parsed.first : null)
          : parsed;
    } catch (_) {
      return null;
    }
  }
}
