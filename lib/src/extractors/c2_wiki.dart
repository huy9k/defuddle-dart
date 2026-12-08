/// C2 Wiki extractor. Port of `src/extractors/c2-wiki.ts`.
library;

import 'package:html/dom.dart';

import '../types.dart';
import '../utils/dom.dart';
import 'base.dart';

const String C2_API = 'https://c2.com/wiki/remodel/pages/';

class C2WikiExtractor extends BaseExtractor {
  C2WikiExtractor(
    Document document,
    String url, {
    Object? schemaOrgData,
    ExtractorOptions? options,
  }) : super(document, url, schemaOrgData: schemaOrgData, options: options);

  String? _pageTitle;
  bool _pageTitleResolved = false;

  @override
  bool canExtract() => false;

  @override
  bool canExtractAsync() => _getPageTitle() != null;

  @override
  bool prefersAsync() => true;

  @override
  ExtractorResult extract() => ExtractorResult(content: '', contentHtml: '');

  @override
  Future<ExtractorResult> extractAsync() async {
    final title = _getPageTitle();
    if (title == null) return ExtractorResult(content: '', contentHtml: '');

    final response = await fetch(C2_API + title);
    final json = response.json();
    if (json is! Map) return ExtractorResult(content: '', contentHtml: '');
    final text = json['text'];
    if (text == null || text == false) {
      return ExtractorResult(content: '', contentHtml: '');
    }

    final words = title.replaceAllMapped(
        RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}');
    final contentHtml = _renderPage(json);

    final variables = <String, String>{
      'title': words,
      'site': 'C2 Wiki',
    };
    final date = json['date'];
    if (date != null && date != false) {
      variables['published'] = date.toString();
    }

    return ExtractorResult(
      content: contentHtml,
      contentHtml: contentHtml,
      variables: variables,
    );
  }

  String? _getPageTitle() {
    if (_pageTitleResolved) return _pageTitle;
    _pageTitleResolved = true;
    try {
      final uri = Uri.parse(url);
      final search = uri.hasQuery ? '?${uri.query}' : '';
      final match = RegExp(r'[?&]([A-Za-z]\w*)').firstMatch(search);
      _pageTitle = match?[1] ?? 'WelcomeVisitors';
    } catch (_) {
      _pageTitle = null;
    }
    return _pageTitle;
  }

  String _renderPage(Map<dynamic, dynamic> json) {
    final body = _markup(json['text'] as String? ?? '');
    final date = json['date'];
    final footer = (date != null && date != false)
        ? '<hr><p>Last edit ${escapeHtml(date.toString())}</p>'
        : '';
    return '$body$footer';
  }

  String _markup(String text) {
    final lines = text.replaceAll(RegExp(r'\\\n'), ' ').split(RegExp(r'\r?\n'));
    final parts = <String>[];
    var openTags = <String>[];

    for (final line in lines) {
      // Escape source before generated wiki markup is added.
      final result = _applyBullets(escapeHtml(line), openTags);
      parts.add(_applyInline(result.html));
      openTags = result.openTags;
    }

    while (openTags.isNotEmpty) {
      parts.add('</${openTags.removeLast()}>');
    }

    return parts.join('\n');
  }

  ({String html, List<String> openTags}) _applyBullets(
    String text,
    List<String> openTags,
  ) {
    final newOpenTags = [...openTags];
    var prefix = '';

    void closeToDepth(int depth, [String? tag]) {
      while (newOpenTags.length > depth) {
        prefix += '</${newOpenTags.removeLast()}>';
      }
      if (tag != null && newOpenTags.length < depth) {
        while (newOpenTags.length < depth) {
          prefix += '<$tag>';
          newOpenTags.add(tag);
        }
      } else if (tag != null &&
          newOpenTags.length == depth &&
          newOpenTags[depth - 1] != tag) {
        prefix += '</${newOpenTags.removeLast()}><$tag>';
        newOpenTags.add(tag);
      }
    }

    if (RegExp(r'^\s*$').hasMatch(text)) {
      final inList =
          newOpenTags.any((t) => t == 'ul' || t == 'ol' || t == 'dl');
      if (inList) return (html: '', openTags: newOpenTags);
      closeToDepth(0);
      return (html: '${prefix}<p></p>', openTags: newOpenTags);
    }

    if (RegExp(r'^-----*').hasMatch(text)) {
      closeToDepth(0);
      return (html: '${prefix}<hr>', openTags: newOpenTags);
    }

    final dlMatch = RegExp(r'^(\t+)(.+):\t').firstMatch(text);
    if (dlMatch != null) {
      closeToDepth(dlMatch[1]!.length, 'dl');
      return (
        html: '${prefix}<dt>${dlMatch[2]}<dd>'
            '${text.substring(dlMatch[0]!.length)}',
        openTags: newOpenTags,
      );
    }

    final tabUlMatch = RegExp(r'^(\t+)\*').firstMatch(text);
    if (tabUlMatch != null) {
      closeToDepth(tabUlMatch[1]!.length, 'ul');
      return (
        html: '${prefix}<li>${text.substring(tabUlMatch[0]!.length)}',
        openTags: newOpenTags,
      );
    }

    final starUlMatch = RegExp(r'^(\*+)').firstMatch(text);
    if (starUlMatch != null) {
      closeToDepth(starUlMatch[1]!.length, 'ul');
      return (
        html: '${prefix}<li>${text.substring(starUlMatch[0]!.length)}',
        openTags: newOpenTags,
      );
    }

    final olMatch = RegExp(r'^(\t+)\d+\.?').firstMatch(text);
    if (olMatch != null) {
      closeToDepth(olMatch[1]!.length, 'ol');
      return (
        html: '${prefix}<li>${text.substring(olMatch[0]!.length)}',
        openTags: newOpenTags,
      );
    }

    if (RegExp(r'^\s').hasMatch(text)) {
      closeToDepth(1, 'pre');
      return (html: '$prefix$text', openTags: newOpenTags);
    }

    closeToDepth(0);
    return (html: '$prefix$text', openTags: newOpenTags);
  }

  String _applyInline(String text) {
    return text
        .replaceAllMapped(
            RegExp(r"'''(.*?)'''"), (m) => '<strong>${m[1]}</strong>')
        .replaceAllMapped(RegExp(r"''(.*?)''"), (m) => '<em>${m[1]}</em>')
        .replaceAllMapped(
      RegExp(
        r'''\b(https?|ftp|mailto|file|telnet|news):(?:(?!&(?:lt|gt|quot);)[^\s<>[\]"'()])*(?:(?!&(?:lt|gt|quot);)[^\s<>[\]"'(),.?])''',
      ),
      (match) {
        final linkUrl = match[0]!;
        // Already escaped before inline processing; avoid double-escaping &.
        if (isDangerousUrl(linkUrl)) return linkUrl;
        if (RegExp(r'\.(gif|jpg|jpeg|png)$', caseSensitive: false)
            .hasMatch(linkUrl)) {
          return '<img src="${escapeAttr(linkUrl)}">';
        }
        return '<a href="${escapeAttr(linkUrl)}" rel="nofollow" target="_blank">$linkUrl</a>';
      },
    );
  }
}

String escapeAttr(String text) =>
    text.replaceAll('"', '&quot;').replaceAll("'", '&#39;');
