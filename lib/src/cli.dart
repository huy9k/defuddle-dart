/// Command-line interface. Port of `src/cli.ts`.
///
/// CLI-only: imports `dart:io`, so this file is not web-safe by design.
/// Upstream uses commander; here `package:args` provides the same
/// `parse <source>` subcommand and option set.
library;

import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:html/parser.dart' as html_parser;

import 'fetch.dart'
    show
        botUA,
        cleanMarkdownContent,
        extractRawMarkdown,
        fetchPage,
        getInitialUA;
import 'frontmatter.dart' show buildFrontmatter;
import 'node_api.dart';
import 'types.dart';
import 'utils.dart' show countWords;
import 'version.dart' show upstreamDefuddleVersion;

/// Message thrown for expected CLI failures (mirrors `new Error(...)`).
class _CliError implements Exception {
  _CliError(this.message);

  final String message;

  @override
  String toString() => message;
}

// ANSI color helpers (avoids a chalk dependency which is ESM-only)
String _red(String s) => stdout.hasTerminal ? '\x1b[31m$s\x1b[39m' : s;
String _green(String s) => stdout.hasTerminal ? '\x1b[32m$s\x1b[39m' : s;

/// Run the CLI with [args] and return the process exit code.
Future<int> runCli(List<String> args) async {
  final parser = _createParser();

  final ArgResults results;
  try {
    results = parser.parse(args);
  } on FormatException catch (e) {
    stderr.writeln(e.message);
    stderr.writeln(parser.usage);
    return 1;
  }

  if (results['version'] == true) {
    stdout.writeln(upstreamDefuddleVersion);
    return 0;
  }

  if (results['help'] == true) {
    stdout.writeln(_usage(parser));
    return 0;
  }

  final command = results.command;
  if (command == null) {
    stdout.writeln(_usage(parser));
    return 1;
  }
  if (command.name != 'parse') {
    stderr.writeln('unknown command "${command.name}"');
    stderr.writeln(_usage(parser));
    return 1;
  }
  if (command['help'] == true) {
    stdout.writeln(_parseUsage(parser));
    return 0;
  }

  final source = command.rest.isEmpty ? null : command.rest.first;

  try {
    final output = await _parseSource(source, command);

    if (command['output'] != null) {
      final outputPath = command['output'] as String;
      await File(outputPath).writeAsString(output);
      stdout.writeln(_green('Output written to $outputPath'));
    } else {
      stdout.writeln(output);
    }
  } catch (e) {
    stderr.writeln('${_red('Error:')} ${e is _CliError ? e.message : e}');
    return 1;
  }

  return 0;
}

/// Extract formatted output for [source] (file, URL, or stdin) and [options].
Future<String> _parseSource(String? source, ArgResults options) async {
  // Handle --md alias
  final markdown = (options['markdown'] as bool) || (options['md'] as bool);
  final json = options['json'] as bool;
  final lang = options['lang'] as String?;
  final userAgent = options['user-agent'] as String?;

  final defuddleOptions = DefuddleOptions(
    debug: options['debug'] as bool,
    markdown: markdown,
    separateMarkdown: markdown || json,
    language: lang,
  );

  final usesStdin = source == null || source.isEmpty || source == '-';
  final isUrl = !usesStdin &&
      (source.startsWith('http://') || source.startsWith('https://'));

  final String html;
  String? url;

  if (usesStdin) {
    if (stdin.hasTerminal) {
      throw _CliError(
          'No input source provided. Pass a file path or URL, or pipe HTML to stdin.');
    }
    html = await stdin.transform(utf8.decoder).join();
  } else if (isUrl) {
    url = source;
    html = await fetchPage(
      source,
      userAgent ?? getInitialUA(source),
      language: lang,
    );
  } else {
    html = await File(source).readAsString();
  }

  var result = await defuddle(html, url, defuddleOptions);

  // If no content was extracted from a URL, retry with bot UA.
  // Some sites (e.g. Obsidian Publish) serve pre-rendered content to bots.
  // Skipped when the user set a UA explicitly — respect their choice.
  if (isUrl && result.wordCount == 0 && userAgent == null) {
    try {
      final botHtml = await fetchPage(source, botUA, language: lang);

      // Check for raw markdown before DOM parsing destroys whitespace
      final rawMarkdown = extractRawMarkdown(botHtml);
      final botResult = await defuddle(botHtml, url, defuddleOptions);
      if (rawMarkdown != null) {
        botResult.content = cleanMarkdownContent(rawMarkdown);
        botResult.wordCount = countWords(botResult.content);
        result = botResult;
      } else if (botResult.wordCount > 0) {
        result = botResult;
      }
    } catch (_) {
      // Bot UA may be blocked — use original result
    }
  }

  // Check if parsing produced meaningful content
  final textContent = html_parser
          .parse('<!DOCTYPE html><html><body>${result.content}</body></html>')
          .body
          ?.text
          .trim() ??
      '';
  if (textContent.isEmpty) {
    throw _CliError(
        'No content could be extracted from ${usesStdin ? 'stdin' : source}');
  }

  // Format output
  final property = options['property'] as String?;
  if (property != null) {
    final value = _propertyValue(result, property);
    if (value == null) {
      throw _CliError('Property "$property" not found in response');
    }
    return value;
  }

  if (json) {
    return const JsonEncoder.withIndent('  ').convert(_toJson(result));
  }

  return options['frontmatter'] == true
      ? buildFrontmatter(result, url) + result.content
      : result.content;
}

/// Serialize the response the way the CLI's `--json` output does.
Map<String, Object?> _toJson(DefuddleResponse r) {
  final json = <String, Object?>{
    'content': r.content,
    'title': r.title,
    'description': r.description,
    'domain': r.domain,
    'favicon': r.favicon,
    'image': r.image,
    'language': r.language,
    'metaTags': r.metaTags
        ?.map((t) => {
              'name': t.name,
              'property': t.property,
              'content': t.content,
            })
        .toList(),
    'parseTime': r.parseTime,
    'published': r.published,
    'author': r.author,
    'site': r.site,
    'schemaOrgData': r.schemaOrgData,
    'wordCount': r.wordCount,
  };
  if (r.contentMarkdown != null) json['contentMarkdown'] = r.contentMarkdown;
  if (r.variables != null) json['variables'] = r.variables;
  return json;
}

/// Read one response property as a string, or null when the name is unknown.
///
/// Mirrors upstream's `property in result` guard: a known property whose value
/// is null yields an empty string rather than "not found".
String? _propertyValue(DefuddleResponse r, String property) {
  switch (property) {
    case 'content':
      return r.content;
    case 'title':
      return r.title;
    case 'description':
      return r.description;
    case 'domain':
      return r.domain;
    case 'favicon':
      return r.favicon;
    case 'image':
      return r.image;
    case 'language':
      return r.language;
    case 'published':
      return r.published;
    case 'author':
      return r.author;
    case 'site':
      return r.site;
    case 'parseTime':
      return r.parseTime.toString();
    case 'wordCount':
      return r.wordCount.toString();
    case 'extractorType':
      return r.extractorType ?? '';
    case 'contentMarkdown':
      return r.contentMarkdown ?? '';
    case 'metaTags':
      return _stringify(r.metaTags?.map((t) => t.content).toList());
    case 'schemaOrgData':
      return r.schemaOrgData?.toString() ?? '';
    case 'variables':
      return _stringify(r.variables);
    case 'profile':
      return _stringify(r.profile);
    case 'debug':
      return r.debug == null ? '' : '${r.debug!.removals.length} removals';
    default:
      return null;
  }
}

/// Loose `toString()` for structured values (no JS `[object Object]` here).
String _stringify(Object? value) {
  if (value == null) return '';
  if (value is String) return value;
  try {
    return jsonEncode(value, toEncodable: (o) => o.toString());
  } on JsonUnsupportedObjectError {
    return value.toString();
  }
}

ArgParser _createParser() {
  final parser = ArgParser()
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Show help')
    ..addFlag('version', negatable: false, help: 'Show version');

  parser.addCommand('parse')
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Show help')
    ..addOption('output', abbr: 'o', help: 'Output file path (default: stdout)')
    ..addFlag('markdown',
        abbr: 'm', negatable: false, help: 'Convert content to markdown format')
    ..addFlag('md', negatable: false, help: 'Alias for --markdown')
    ..addFlag('json',
        abbr: 'j',
        negatable: false,
        help: 'Output as JSON with metadata and content')
    ..addFlag('frontmatter',
        abbr: 'f',
        negatable: false,
        help:
            'Prepend YAML frontmatter (title, author, source, etc.) to the output')
    ..addOption('property',
        abbr: 'p',
        help: 'Extract a specific property (e.g., title, description, domain)')
    ..addFlag('debug', negatable: false, help: 'Enable debug mode')
    ..addOption('lang',
        abbr: 'l', help: 'Preferred language (BCP 47, e.g. en, fr, ja)')
    ..addOption('user-agent',
        abbr: 'u',
        help:
            'Custom User-Agent header for HTTP requests (helps with 403/FORBIDDEN responses)');

  return parser;
}

/// Top-level help text. `parse` documents its own positional argument.
String _usage(ArgParser parser) => 'Extract article content from web pages\n\n'
    'Usage: defuddle parse [source] [options]\n\n'
    '${parser.usage}';

/// Usage line for `parse`, naming the positional argument args cannot declare.
String _parseUsage(ArgParser parser) =>
    'Usage: defuddle parse [source] [options]\n\n'
    'Parse HTML content from a file, URL, or stdin.\n\n'
    '${parser.commands['parse']!.usage}';
