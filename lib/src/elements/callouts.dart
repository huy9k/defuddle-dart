/// Callout standardization. Faithful port of `src/elements/callouts.ts`.
library;

import 'package:html/dom.dart';

import '../utils/dom.dart';

final RegExp _displayNoneRe =
    RegExp(r'display\s*:\s*none\s*;?', caseSensitive: false);

/// The document [node] belongs to (the browser `ownerDocument`).
Document? _ownerDocument(Node node) {
  Node current = node;
  while (true) {
    if (current is Document) return current;
    final parent = current.parentNode;
    if (parent == null) return null;
    current = parent;
  }
}

String _capitalize(String type) =>
    type.isEmpty ? '' : type[0].toUpperCase() + type.substring(1);

/// Create a standardized callout element.
Element createCallout(
    Document doc, String type, String title, Element contentSource) {
  final callout = doc.createElement('div');
  callout.setAttribute('data-callout', type);
  callout.className = 'callout';

  // Title
  final titleDiv = doc.createElement('div');
  titleDiv.className = 'callout-title';
  final titleInner = doc.createElement('div');
  titleInner.className = 'callout-title-inner';
  titleInner.text = title;
  titleDiv.appendChild(titleInner);
  callout.appendChild(titleDiv);

  // Content
  final contentDiv = doc.createElement('div');
  contentDiv.className = 'callout-content';
  transferContent(contentSource, contentDiv);
  callout.appendChild(contentDiv);

  return callout;
}

/// Standardize callout elements from various sources.
/// Runs early in the pipeline (before selector removal) so `.alert`
/// and similar classes don't get stripped.
void standardizeCallouts(Element element) {
  // A detached element has no `ownerDocument` in package:html; creating nodes
  // does not require an attached document, so fall back to a fresh one.
  final doc = _ownerDocument(element) ?? Document();

  // Obsidian callouts — already use data-callout and
  // .callout-content, but collapsed ones need to be expanded so
  // removeHiddenElements doesn't strip their content.
  // Preserve fold state via data-callout-fold (already set by Obsidian)
  // and transfer is-collapsible/is-collapsed to the standardized element.
  final obsidianCollapsed =
      selectAll(element, '.callout.is-collapsed, .callout.is-collapsible');
  for (final el in obsidianCollapsed) {
    final isCollapsed = el.classes.contains('is-collapsed');
    el.classes.remove('is-collapsed');
    el.classes.remove('is-collapsible');

    // Ensure data-callout-fold is set for the markdown converter
    if (!el.hasAttribute('data-callout-fold')) {
      el.setAttribute('data-callout-fold', isCollapsed ? '-' : '+');
    }

    final fold = selectOne(el, '.callout-fold');
    if (fold != null) fold.remove();

    // The browser may have applied inline display:none to .callout-content
    // while the callout was collapsed — remove it so the content survives
    // the removeHiddenElements step.
    final content = selectOne(el, '.callout-content');
    if (content != null) {
      final style = content.getAttribute('style');
      if (style != null) {
        final cleaned = style.replaceAll(_displayNoneRe, '').trim();
        if (cleaned.isNotEmpty) {
          content.setAttribute('style', cleaned);
        } else {
          content.removeAttribute('style');
        }
      }
    }
  }

  // GitHub markdown alerts (div.markdown-alert)
  final githubAlerts = selectAll(element, '.markdown-alert');
  for (final el in githubAlerts) {
    final typeClass = el.classes
        .where((c) => c.startsWith('markdown-alert-') && c != 'markdown-alert')
        .firstOrNull;
    final type = typeClass != null
        ? typeClass.replaceFirst('markdown-alert-', '')
        : 'note';
    final title = _capitalize(type);

    // Remove the icon/title element before transferring content
    final titleEl = selectOne(el, '.markdown-alert-title');
    if (titleEl != null) {
      titleEl.remove();
    }

    el.replaceWith(createCallout(doc, type, title, el));
  }

  // Callout asides (aside.callout-*)
  final calloutAsides = selectAll(element, 'aside[class*="callout"]');
  for (final el in calloutAsides) {
    final typeClass =
        el.classes.where((c) => c.startsWith('callout-')).firstOrNull;
    final type =
        typeClass != null ? typeClass.replaceFirst('callout-', '') : 'note';
    final title = _capitalize(type);

    final contentEl = selectOne(el, '.callout-content');
    el.replaceWith(createCallout(doc, type, title, contentEl ?? el));
  }

  // Hugo/Docsy admonitions (div.admonition)
  const admonitionTypes = {
    'info',
    'warning',
    'note',
    'tip',
    'danger',
    'caution',
    'important',
    'abstract',
    'success',
    'question',
    'failure',
    'bug',
    'example',
    'quote',
  };
  final admonitions = selectAll(element, '.admonition');
  for (final el in admonitions) {
    // Skip if already processed as a callout
    if (el.getAttribute('data-callout') != null) continue;

    // Type from class: info, warning, note, tip, danger, etc.
    final type =
        el.classes.where(admonitionTypes.contains).firstOrNull ?? 'note';

    // Title from .admonition-title
    final titleEl = selectOne(el, '.admonition-title');
    final title = titleEl != null && titleEl.text.trim().isNotEmpty
        ? titleEl.text.trim()
        : _capitalize(type);
    if (titleEl != null) {
      titleEl.remove();
    }

    // Content from .admonition-content or .details-content, fall back to the element itself
    final contentEl = selectOne(el, '.admonition-content') ??
        selectOne(el, '.details-content') ??
        el;

    el.replaceWith(createCallout(doc, type, title, contentEl));
  }

  // Bootstrap alerts (div.alert.alert-*)
  final bootstrapAlerts = selectAll(element, '.alert[class*="alert-"]');
  for (final el in bootstrapAlerts) {
    final typeClass = el.classes
        .where((c) => c.startsWith('alert-') && c != 'alert-dismissible')
        .firstOrNull;
    final type =
        typeClass != null ? typeClass.replaceFirst('alert-', '') : 'note';

    // Extract title from .alert-heading or .alert-title, fall back to type
    final titleEl = selectOne(el, '.alert-heading, .alert-title');
    final title = titleEl != null && titleEl.text.trim().isNotEmpty
        ? titleEl.text.trim()
        : _capitalize(type);
    if (titleEl != null) {
      titleEl.remove();
    }

    el.replaceWith(createCallout(doc, type, title, el));
  }
}
