/// Page fetching and HTML decoding. Port of `src/fetch.ts`.
///
/// Divergence from upstream: the Node `http`/`tls` CONNECT proxy path is not
/// portable to Dart/Web, so proxy env vars are ignored here. Everything else
/// (UA selection, size limits, charset sniffing, raw-markdown extraction)
/// matches the original.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'types.dart';
import 'utils/code_fences.dart';

const int maxSize = 5 * 1024 * 1024; // 5MB

/// Default network timeout in milliseconds.
const int fetchTimeout = 10000; // 10s

const String defaultUA =
    'Mozilla/5.0 (compatible; Defuddle/1.0; +https://defuddle.md)';
const String botUA = '$defaultUA bot';

/// Domains that serve better content to bot user agents.
const List<String> botUaDomains = ['github.com'];

/// Pick the initial user agent for a target URL.
String getInitialUA(String targetUrl) {
  try {
    final hostname = Uri.parse(targetUrl).host;
    if (botUaDomains.any((d) => hostname == d || hostname.endsWith('.$d'))) {
      return botUA;
    }
  } catch (_) {}
  return defaultUA;
}

/// Default fetch implementation used by extractors and the CLI.
Future<FetchResponse> defaultFetch(String url, [FetchInit? init]) async {
  final client = http.Client();
  try {
    final request = http.Request(init?.method ?? 'GET', Uri.parse(url));
    init?.headers?.forEach((k, v) => request.headers[k] = v);
    if (init?.body != null) request.body = init!.body!;
    final streamed = await client
        .send(request)
        .timeout(const Duration(milliseconds: fetchTimeout));
    final response = await http.Response.fromStream(streamed);
    return FetchResponse(
      status: response.statusCode,
      body: utf8.decode(response.bodyBytes, allowMalformed: true),
      headers: response.headers,
    );
  } finally {
    client.close();
  }
}

/// Fetch a page as decoded HTML.
Future<String> fetchPage(
  String targetUrl,
  String userAgent, {
  String? language,
}) async {
  final headers = <String, String>{
    'User-Agent': userAgent,
    'Accept': 'text/html,application/xhtml+xml',
  };
  if (language != null) headers['Accept-Language'] = language;

  final client = http.Client();
  try {
    final request = http.Request('GET', Uri.parse(targetUrl))
      ..followRedirects = true
      ..headers.addAll(headers);
    final streamed = await client
        .send(request)
        .timeout(const Duration(milliseconds: fetchTimeout));
    final response = await http.Response.fromStream(streamed);

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
          'Failed to fetch: ${response.statusCode} ${response.reasonPhrase ?? ''}');
    }

    final contentType = response.headers['content-type'] ?? '';
    if (!contentType.contains('text/html') &&
        !contentType.contains('application/xhtml+xml')) {
      throw Exception('Not an HTML page (content-type: $contentType)');
    }
    final contentLength = response.headers['content-length'];
    if (contentLength != null) {
      final bytes = int.tryParse(contentLength);
      if (bytes != null && bytes > maxSize) {
        throw Exception(
            'Page too large (${(bytes / 1024 / 1024).round()}MB, max 5MB)');
      }
    }
    if (response.bodyBytes.length > maxSize) {
      throw Exception(
          'Page too large (${(response.bodyBytes.length / 1024 / 1024).round()}MB, max 5MB)');
    }
    return decodeHtml(response.bodyBytes, contentType);
  } finally {
    client.close();
  }
}

// Windows-1252 bytes 0x80-0x9F that differ from ISO-8859-1/Unicode.
const Map<int, int> _win1252 = {
  0x80: 0x20AC,
  0x82: 0x201A,
  0x83: 0x0192,
  0x84: 0x201E,
  0x85: 0x2026,
  0x86: 0x2020,
  0x87: 0x2021,
  0x88: 0x02C6,
  0x89: 0x2030,
  0x8A: 0x0160,
  0x8B: 0x2039,
  0x8C: 0x0152,
  0x8E: 0x017D,
  0x91: 0x2018,
  0x92: 0x2019,
  0x93: 0x201C,
  0x94: 0x201D,
  0x95: 0x2022,
  0x96: 0x2013,
  0x97: 0x2014,
  0x98: 0x02DC,
  0x99: 0x2122,
  0x9A: 0x0161,
  0x9B: 0x203A,
  0x9C: 0x0153,
  0x9E: 0x017E,
  0x9F: 0x0178,
};

String _decodeWindows1252(Uint8List bytes) {
  final buffer = StringBuffer();
  for (final b in bytes) {
    buffer.writeCharCode(_win1252[b] ?? b);
  }
  return buffer.toString();
}

String _detectCharset(String contentType, Uint8List bytes) {
  final headerMatch =
      RegExp(r'''charset=["']?([^\s;,"']+)''', caseSensitive: false)
          .firstMatch(contentType);
  if (headerMatch != null) return headerMatch[1]!.toLowerCase();

  final head = latin1.decode(
      bytes.sublist(0, bytes.length < 1024 ? bytes.length : 1024),
      allowInvalid: true);
  final metaCharset =
      RegExp(r'''<meta[^>]+charset=["']?([^\s"';>]+)''', caseSensitive: false)
          .firstMatch(head);
  if (metaCharset != null) return metaCharset[1]!.toLowerCase();

  final metaHttpEquiv = RegExp(
          r'''<meta[^>]+content=["'][^"']*charset=([^\s"';]+)''',
          caseSensitive: false)
      .firstMatch(head);
  if (metaHttpEquiv != null) return metaHttpEquiv[1]!.toLowerCase();

  final limit = bytes.length < 8192 ? bytes.length : 8192;
  for (var i = 0; i < limit; i++) {
    final b = bytes[i];
    if (b >= 0x80 && b <= 0x9F) return 'windows-1252';
    if (b >= 0xC0 && b <= 0xF7) {
      final seqLen = b < 0xE0 ? 2 : (b < 0xF0 ? 3 : 4);
      var valid = true;
      for (var j = 1; j < seqLen && i + j < bytes.length; j++) {
        if ((bytes[i + j] & 0xC0) != 0x80) {
          valid = false;
          break;
        }
      }
      if (valid) {
        i += seqLen - 1;
        continue;
      }
      return 'windows-1252';
    }
  }
  return 'utf-8';
}

/// Decode page bytes honoring a detected charset.
String decodeHtml(Uint8List bytes, String contentType) {
  final charset = _detectCharset(contentType, bytes);
  if (charset == 'windows-1252' ||
      charset == 'iso-8859-1' ||
      charset == 'latin1') {
    return _decodeWindows1252(bytes);
  }
  return utf8.decode(bytes, allowMalformed: true);
}

/// Extract raw markdown from HTML before DOM parsing.
String? extractRawMarkdown(String html) {
  final bodyMatch =
      RegExp(r'<body[^>]*>([\s\S]*?)<\/body>', caseSensitive: false)
          .firstMatch(html);
  if (bodyMatch == null) return null;

  final textContent = bodyMatch[1]!
      .replaceAll(
          RegExp(r'<(script|style|noscript)[^>]*>[\s\S]*?<\/\1>',
              caseSensitive: false),
          '')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .trim();
  if (textContent.isEmpty || !_isMarkdownContent(textContent)) return null;
  return textContent;
}

bool _isMarkdownContent(String content) {
  var signals = 0;
  if (RegExp(r'^#{1,6}\s+\S', multiLine: true).hasMatch(content)) signals++;
  if (RegExp(r'\*\*[^*\n]+\*\*', multiLine: true).hasMatch(content)) signals++;
  if (RegExp(r'\[[^\]]+\]\([^)]+\)', multiLine: true).hasMatch(content)) {
    signals++;
  }
  if (RegExp(r'^\s*[-*+]\s+\S', multiLine: true).hasMatch(content)) signals++;
  if (RegExp(r'^\s*\d+\.\s+\S', multiLine: true).hasMatch(content)) signals++;
  if (RegExp(r'^>\s+\S', multiLine: true).hasMatch(content)) signals++;
  if (content.contains('```')) signals++;
  return signals >= 2;
}

/// Decode entities and strip a leading title heading from raw markdown.
String cleanMarkdownContent(String content) {
  var markdown = content
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .trim();

  final titleMatch = RegExp(r'^# .+\n+').firstMatch(markdown);
  if (titleMatch != null) {
    markdown = markdown.substring(titleMatch[0]!.length);
  }

  markdown = transformOutsideCodeFences(
    markdown,
    (text) => text.replaceAll(RegExp(r'\n{3,}'), '\n\n'),
  );

  return markdown.trim();
}
