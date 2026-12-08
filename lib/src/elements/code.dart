// ignore_for_file: constant_identifier_names, non_constant_identifier_names
/// Code block standardization. Faithful port of `src/elements/code.ts`.
library;

import 'package:html/dom.dart';

import '../utils.dart';
import '../utils/dom.dart';
import 'math_base.dart' show ElementRule;

// Language patterns
final List<RegExp> HIGHLIGHTER_PATTERNS = [
  RegExp(r'^language-(\w+)$'), // language-javascript
  RegExp(r'^lang-(\w+)$'), // lang-javascript
  RegExp(r'^(\w+)-code$'), // javascript-code
  RegExp(r'^code-(\w+)$'), // code-javascript
  RegExp(r'^syntax-(\w+)$'), // syntax-javascript
  RegExp(r'^code-snippet__(\w+)$'), // code-snippet__javascript
  RegExp(r'^highlight-(\w+)$'), // highlight-javascript
  RegExp(r'^(\w+)-snippet$'), // javascript-snippet

  // fallback
  RegExp(r'(?:^|\s)(?:language|lang|brush|syntax)-(\w+)(?:\s|$)',
      caseSensitive: false),
];

// Languages to detect in code blocks
const Set<String> CODE_LANGUAGES = {
  'abap',
  'actionscript',
  'ada',
  'adoc',
  'agda',
  'antlr4',
  'applescript',
  'arduino',
  'armasm',
  'asciidoc',
  'aspnet',
  'atom',
  'bash',
  'batch',
  'c',
  'clojure',
  'cmake',
  'cobol',
  'coffeescript',
  'cpp',
  'c++',
  'crystal',
  'csharp',
  'cs',
  'dart',
  'django',
  'dockerfile',
  'dotnet',
  'elixir',
  'elm',
  'erlang',
  'fortran',
  'fsharp',
  'gdscript',
  'gitignore',
  'glsl',
  'golang',
  'gradle',
  'graphql',
  'groovy',
  'haskell',
  'hs',
  'haxe',
  'hlsl',
  'html',
  'idris',
  'java',
  'javascript',
  'js',
  'jsx',
  'jsdoc',
  'json',
  'jsonp',
  'julia',
  'kotlin',
  'latex',
  'lean',
  'lean4',
  'lisp',
  'elisp',
  'livescript',
  'lua',
  'makefile',
  'markdown',
  'md',
  'markup',
  'masm',
  'mathml',
  'matlab',
  'mongodb',
  'mysql',
  'nasm',
  'nginx',
  'nim',
  'nix',
  'objc',
  'ocaml',
  'pascal',
  'perl',
  'php',
  'postgresql',
  'powershell',
  'prolog',
  'puppet',
  'python',
  'regex',
  'rss',
  'ruby',
  'rb',
  'rust',
  'scala',
  'scheme',
  'shell',
  'sh',
  'solidity',
  'sparql',
  'sql',
  'ssml',
  'svg',
  'swift',
  'tcl',
  'terraform',
  'tex',
  'toml',
  'typescript',
  'ts',
  'tsx',
  'unrealscript',
  'verilog',
  'vhdl',
  'webassembly',
  'wasm',
  'xml',
  'yaml',
  'yml',
  'zig',
};

final RegExp _trailingNewlineRe = RegExp(r'\n$');
final RegExp _allDigitsRe = RegExp(r'^\d+$');

/// True when [node] is a descendant of [ancestor] (browser `contains`).
bool _contains(Node ancestor, Node node) {
  Node? current = node;
  while (current != null) {
    if (current == ancestor) return true;
    current = current.parentNode;
  }
  return false;
}

String _stripTrailingNewline(String text) =>
    text.replaceFirst(_trailingNewlineRe, '');

String _repeat(String unit, int count) => List.filled(count, unit).join();

// Convert code blocks with different syntax highlighters and line numbers
// to a standard <pre> and <code> element with a language attribute
final List<ElementRule> codeBlockRules = [
  (
    selector: [
      // Basic code blocks
      'pre',

      // Common syntax highlighter containers
      'div[class*="prismjs"]',
      '.syntaxhighlighter',
      '.highlight',
      '.highlight-source',
      '.wp-block-syntaxhighlighter-code',
      '.wp-block-code',
      'div[class*="language-"]',

      // JetBrains Writerside documentation code blocks
      '.code-block[data-lang]',

      // Verso/Lean docs style highlighted code blocks
      'code.hl.block',
    ].join(', '),
    element: 'pre',
    fastCheck: null,
    transform: (el, doc) {
      // Remove UI buttons (copy, fullscreen, etc.) added by sites
      // like Discourse, GitHub, etc. These survive normal button
      // removal because elements inside <pre>/<code> are protected.
      for (final btn
          in selectAll(el, 'button, [class*="codeblock-button"]').toList()) {
        btn.remove();
      }

      // Runs after button removal so header text is just labels, not "bash Copy".
      for (final elem in selectAll(el,
              '[class*="header"], [class*="toolbar"], [class*="titlebar"], [class*="title-bar"]')
          .toList()) {
        final tag = elem.tagName;
        if (tag != 'DIV' && tag != 'SPAN') continue;
        final lineAncestor = closestElementOf(elem, '[data-line], .line');
        if (lineAncestor != null && _contains(el, lineAncestor)) continue;
        if (selectOne(elem, '[data-line], .line, pre') != null) continue;
        final text = elem.text.trim();
        if (countWords(text) <= 5) {
          elem.remove();
        }
      }

      String getCodeLanguage(Element element) {
        // Check data-lang attribute first
        final dataLang = element.getAttribute('data-lang') ??
            element.getAttribute('data-language') ??
            element.getAttribute('language');
        if (dataLang != null && dataLang.isNotEmpty) {
          return dataLang.toLowerCase();
        }

        // Check class names for patterns and supported languages
        final classNames = element.classes.toList();

        // Check for syntax highlighter specific format
        if (element.classes.contains('syntaxhighlighter')) {
          final langClass = classNames
              .where((c) => c != 'syntaxhighlighter' && c != 'nogutter')
              .firstOrNull;
          if (langClass != null &&
              CODE_LANGUAGES.contains(langClass.toLowerCase())) {
            return langClass.toLowerCase();
          }
        }

        // Check patterns
        for (final className in classNames) {
          for (final pattern in HIGHLIGHTER_PATTERNS) {
            final match = pattern.firstMatch(className.toLowerCase());
            if (match != null &&
                match[1] != null &&
                CODE_LANGUAGES.contains(match[1]!.toLowerCase())) {
              return match[1]!.toLowerCase();
            }
          }
        }

        // If all else fails, check for bare language names
        for (final className in classNames) {
          if (CODE_LANGUAGES.contains(className.toLowerCase())) {
            return className.toLowerCase();
          }
        }

        return '';
      }

      // Try to get the language from the element and its ancestors.
      // Only search inside the element itself (not ancestors) to avoid
      // picking up language from already-processed sibling code blocks.
      var language = '';
      Element? currentElement = el;

      while (currentElement != null && language.isEmpty) {
        language = getCodeLanguage(currentElement);

        if (language.isEmpty && currentElement == el) {
          // Prefer a code element that already has language attributes;
          // fall back to the first code element if none found.
          // (In table-based layouts like Hugo/Chroma, the first <code>
          // is the line-number column and has no language attribute.)
          final codeEl = selectOne(currentElement,
                  'code[data-lang], code[class*="language-"]') ??
              selectOne(currentElement, 'code');
          if (codeEl != null) {
            language = getCodeLanguage(codeEl);
          }
        }

        currentElement = currentElement.parentElement;
      }

      // Detect CodeMirror-based code blocks (e.g. ChatGPT's runnable code blocks).
      // The language is only in the header text, not in class/data attributes.
      final cmContent = selectOne(el, '.cm-content');
      if (cmContent != null && language.isEmpty) {
        final allDivs = selectAll(el, 'div');
        for (final div in allDivs) {
          if (_contains(div, cmContent)) {
            continue; // skip code area and its ancestors
          }
          final text = div.text.trim().toLowerCase();
          if (text.isNotEmpty && CODE_LANGUAGES.contains(text)) {
            language = text;
            break;
          }
        }
      }

      // Extract content from WordPress syntax highlighter
      String extractWordPressContent(Element element) {
        // Handle WordPress syntax highlighter table format
        final codeContainer =
            selectOne(element, '.syntaxhighlighter table .code .container');
        if (codeContainer != null) {
          return codeContainer.children.map((line) {
            final codeParts = line.querySelectorAll('code').map((code) {
              var text = code.text;
              if (code.classes.contains('spaces')) {
                text = _repeat(' ', text.length);
              }
              return text;
            }).join('');
            return codeParts.isNotEmpty ? codeParts : line.text;
          }).join('\n');
        }

        // Handle WordPress syntax highlighter non-table format
        final codeLines = selectAll(element, '.code .line');
        if (codeLines.isNotEmpty) {
          return codeLines.map((line) {
            final codeParts =
                line.querySelectorAll('code').map((code) => code.text).join('');
            return codeParts.isNotEmpty ? codeParts : line.text;
          }).join('\n');
        }

        return '';
      }

      // Cache descendant checks so whitespace between table rows does not
      // trigger a full parent subtree scan for every row.
      final parentHasLines = <Element, bool>{};

      // Recursively extract text content while preserving structure
      String extractStructuredText(Node element) {
        if (element is Text) {
          final text = element.text;
          final parent = element.parentElement;
          // Skip whitespace-only text nodes between line spans
          // (e.g. rehype-pretty-code / Shiki), since line handling
          // already appends a newline per line.
          if (text.trim().isEmpty && parent != null) {
            var hasLines = parentHasLines[parent];
            if (hasLines == null) {
              hasLines = selectOne(parent, '[data-line], .line') != null;
              parentHasLines[parent] = hasLines;
            }
            if (hasLines) return '';
          }
          return text;
        }

        var text = '';
        if (element is Element) {
          // Verso hover tooltips duplicate inferred types/messages;
          // keep the visible code token stream only.
          if (matchesSafe(element, '.hover-info, .hover-container')) {
            return '';
          }

          // Skip UI chrome injected into <code> elements (e.g. rehype-pretty-copy
          // buttons, injected <style> tags).
          if (element.tagName == 'BUTTON' || element.tagName == 'STYLE') {
            return '';
          }

          // Handle explicit line breaks.
          // Skip <br> that immediately follows a line-based span (e.g. Hexo/Highlight.js
          // `<span class="line">CODE</span><br>`) — the line span already appended '\n'.
          if (element.tagName == 'BR') {
            final prev = element.previousElementSibling;
            if (prev != null &&
                matchesSafe(
                    prev,
                    'div[class*="line"], span[class*="line"], .ec-line, '
                    '[data-line-number], [data-line]')) {
              return '';
            }
            return '\n';
          }

          // Hugo/Chroma line-number spans (<span class="lnt">1\n</span>) live in a
          // separate table column from the code; skip them entirely.
          if (matchesSafe(element, 'span.lnt')) {
            return '';
          }

          // Pygments inline line number spans (<span class="lineno">1</span>)
          // are interspersed directly in the code content; skip them.
          if (matchesSafe(element, 'span.lineno')) {
            return '';
          }

          // react-syntax-highlighter inline line number spans are interspersed
          // directly in the code content; skip them.
          if (matchesSafe(element, '.react-syntax-highlighter-line-number')) {
            return '';
          }

          // Rouge (Jekyll) line-number gutter lives in a separate table cell;
          // skip it so only the code column is extracted.
          if (matchesSafe(element, '.rouge-gutter')) {
            return '';
          }

          // Two-child div/span where the first child is all-digits (line number gutter).
          // Some code viewers render each line as a row with a numeric gutter in
          // the first child and the actual code in the second (e.g. flex-row layout,
          // or Chroma inline line numbers: <span style="display:flex"><span>N</span><span>code</span></span>).
          // Without this, extractStructuredText concatenates them as "1AGENTS.md".
          if ((element.tagName == 'DIV' || element.tagName == 'SPAN') &&
              element.children.length == 2) {
            final gutter = element.children[0].text.trim();
            if (_allDigitsRe.hasMatch(gutter)) {
              return '${_stripTrailingNewline(extractStructuredText(element.children[1]))}\n';
            }
          }

          // Handle common line-based code formats
          // This covers various syntax highlighter implementations that use
          // divs or spans to represent individual lines
          if (matchesSafe(
              element,
              'div[class*="line"], span[class*="line"], .ec-line, '
              '[data-line-number], [data-line]')) {
            // Try to find the actual code content in common structures:
            // 1. A dedicated code container
            final codeContainer = selectOne(
                element,
                '.code:not(.token), .content:not(.token), '
                '[class*="code-"], [class*="content-"]');
            if (codeContainer != null) {
              return '${_stripTrailingNewline(codeContainer.text)}\n';
            }

            // 2. Line number is in a separate element
            final lineNumber = selectOne(element,
                '.line-number, .gutter, [class*="line-number"], [class*="gutter"]');
            if (lineNumber != null) {
              final withoutLineNum = element.nodes
                  .where((node) => !_contains(lineNumber, node))
                  .map(extractStructuredText)
                  .join('');
              return '${_stripTrailingNewline(withoutLineNum)}\n';
            }

            // 3. Fallback to the entire line content
            return '${_stripTrailingNewline(element.text)}\n';
          }

          for (final child in element.nodes.toList()) {
            text += extractStructuredText(child);
          }
        }
        return text;
      }

      // Extract content based on element type
      var codeContent = '';
      if (matchesSafe(
          el, '.syntaxhighlighter, .wp-block-syntaxhighlighter-code')) {
        codeContent = extractWordPressContent(el);
      }

      // If no content extracted from WordPress format, use structured text extraction.
      // For CodeMirror blocks (e.g. ChatGPT runnable snippets), only extract from
      // .cm-content to avoid mixing in UI chrome (header, copy/run buttons).
      if (codeContent.isEmpty && cmContent != null) {
        codeContent = extractStructuredText(cmContent);
      } else if (codeContent.isEmpty) {
        // If the matched element is a wrapper (not pre/code) that contains a <pre>,
        // extract from the code <pre> to avoid HTML template whitespace leaking in
        // from wrapper elements (e.g. .highlight wrapping a table with line numbers).
        var extractTarget = el;
        if (el.tagName != 'PRE' && el.tagName != 'CODE') {
          // Find the <pre> with actual code content (has language-annotated <code>,
          // or contains .line spans). Avoids picking the line-number <pre> in
          // table-based layouts (Chroma, Rouge, etc.).
          final pres = selectAll(el, 'pre');
          Element? codePre;
          for (final p in pres) {
            if (selectOne(p,
                    'code[data-lang], code[class*="language-"], .line, [data-line]') !=
                null) {
              codePre = p;
              break;
            }
          }
          if (codePre == null) {
            for (final p in pres) {
              if (selectOne(p, 'span[class]') != null &&
                  !p.classes.contains('lineno')) {
                codePre = p;
                break;
              }
            }
          }
          if (codePre != null) {
            extractTarget = codePre;
          }
        }
        codeContent = extractStructuredText(extractTarget);
      }

      // Clean up the content
      final isVersoLeanBlock = matchesSafe(el, 'code.hl.block');
      if (isVersoLeanBlock) {
        // Preserve trailing newlines for Verso blocks so section gaps survive merging.
        codeContent = codeContent
            .replaceAll(RegExp(r'^[ \t]+|[ \t]+$'),
                '') // Trim spaces/tabs at boundaries only
            .replaceAll('\t', '    ') // Convert tabs to spaces
            .replaceAll('\u00a0', ' ') // Replace non-breaking spaces
            .replaceFirst(
                RegExp(r'^\n+'), ''); // Remove extra newlines at start
      } else {
        codeContent = codeContent
            .replaceAll('\t', '    ') // Convert tabs to spaces
            .replaceAll('\u00a0', ' '); // Replace non-breaking spaces

        // Dedent: remove common leading whitespace (e.g. HTML template indentation
        // in non-pre containers like JetBrains Writerside <div class="code-block">).
        // Runs before trimming so the first line's indent is still present.
        final lines = codeContent.split('\n');
        var minIndent = -1;
        for (final line in lines) {
          final firstChar = line.indexOf(RegExp(r'\S'));
          if (firstChar > -1) {
            minIndent = minIndent == -1
                ? firstChar
                : (firstChar < minIndent ? firstChar : minIndent);
          }
        }
        if (minIndent > 0) {
          codeContent = lines
              .map((line) =>
                  line.length > minIndent ? line.substring(minIndent) : '')
              .join('\n');
        }

        codeContent = codeContent
            .replaceAll(RegExp(r'^\s+|\s+$'), '') // Trim start/end whitespace
            .replaceAll(
                RegExp(r'\n{3,}'), '\n\n') // Normalize multiple newlines
            .replaceFirst(RegExp(r'^\n+'), '') // Remove extra newlines at start
            .replaceFirst(RegExp(r'\n+$'), ''); // Remove extra newlines at end
      }

      // Remove code block header/toolbar siblings (e.g. filename labels, copy buttons)
      // before replacing, so they don't leak into content when wrappers are flattened.
      // Only remove non-semantic divs/spans, not headings, paragraphs, etc.
      // Check a few levels up since pre may be nested inside wrapper divs.
      Element? ancestor = el;
      for (var i = 0; i < 3 && ancestor != null; i++) {
        final container = ancestor.parentElement;
        if (container == null || container.tagName == 'BODY') break;

        // Stop if the container has many children — it's the main
        // content area, not a tight code block wrapper.
        if (container.children.length > 5) break;

        // Don't clean up siblings inside callouts — those are callout
        // structure (title, content), not code block chrome.
        if (closestElementOf(container, '[data-callout]') != null) break;

        for (final sib in container.children.toList()) {
          if (_contains(sib, el)) continue;
          final sibTag = sib.tagName;
          if (sibTag != 'DIV' && sibTag != 'SPAN') continue;
          final sibText = sib.text.trim();
          final sibWords = countWords(sibText);
          if (sibWords <= 5 &&
              selectOne(
                      sib,
                      'pre, code, img, svg, table, h1, h2, h3, h4, h5, h6, p, '
                      'blockquote, ul, ol, hr') ==
                  null) {
            sib.remove();
          }
        }
        ancestor = container;
      }

      // Create new pre element
      final newPre = doc.createElement('pre');
      if (matchesSafe(el, 'code.hl.block, pre.hl.lean.lean-output')) {
        newPre.setAttribute('data-verso-code', 'true');
      }

      // Create code element
      final code = doc.createElement('code');
      if (language.isNotEmpty) {
        code.setAttribute('data-lang', language);
        code.setAttribute('class', 'language-$language');
      }
      code.text = codeContent;

      newPre.appendChild(code);
      return newPre;
    },
  ),
];
