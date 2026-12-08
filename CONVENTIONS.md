# Porting conventions (Dart)

This package is a **faithful port of defuddle `0.19.13`** (see
`lib/src/version.dart`). Keep file names and structure identical to upstream
`src/`, swapping only what Dart forces:

- `foo-bar.ts` → `foo_bar.dart`
- `math.core.ts` → `math_core.dart`
- `_base.ts` → `base.dart` (a leading `_` is library-private in Dart)
- `index.ts` / `index.full.ts` / `node.ts` → `lib/defuddle.dart` / `lib/full.dart` / `lib/node.dart`

Keep exported constant names in `UPPER_SNAKE_CASE` (add
`// ignore_for_file: constant_identifier_names` at the top) so they map 1:1 to
the TypeScript source. Keep class and function names identical.

## DOM layer

`package:html` has no browser DOM. Import the compatibility layer:

```dart
import 'package:html/dom.dart';
import '../utils/dom.dart';
```

Available (extensions / helpers in `utils/dom.dart`):

| TypeScript | Dart equivalent |
|---|---|
| `el.tagName` | `el.tagName` (uppercase) |
| `el.textContent` | `el.textContent` |
| `el.innerHTML` / `outerHTML` | `el.innerHTML` / `el.outerHTML` |
| `el.getAttribute/setAttribute/hasAttribute/removeAttribute` | same names |
| `el.classList` | `el.classList` (alias of `classes`) |
| `el.parentElement`, `previousSibling`, `nextSibling`, `firstElementChild` | same |
| `el.appendChild(n)`, `removeChild(n)`, `replaceChildren()` | same |
| `el.cloneNode(deep)` | `el.cloneNode(deep)` |
| `el.remove()` | `el.remove()` (native) |
| `el.querySelector/querySelectorAll(sel)` | use `selectOne(root, sel)` / `selectAll(root, sel)` whenever the selector may include `:has`, `:scope`, or `[attr="x" i]` |
| `el.matches(sel)` | `matchesSafe(el, sel)` |
| `el.closest(sel)` | `closestElementOf(el, sel)` |
| `document.createElement(tag)` | `doc.createElement(tag)` |
| `document.createTextNode(t)` | `Text(t)` |
| `document.createDocumentFragment()` | `DocumentFragment()` |
| `Array.from(nodeList)` | `selectAll(...)` already returns `List<Element>` |
| `el.attributes` (list of Attr) | `el.attributes` is `LinkedHashMap<Object,String>`; iterate `el.attributes.entries` |

## Language mapping

- `any` → `Object?` (cast when reading); avoid `dynamic` calls (`avoid_dynamic_calls` is on).
- `new URL(u)` → `Uri.parse(u)`; resolve with `base.resolve(u)`.
- `decodeURIComponent` → `Uri.decodeComponent`.
- `Date.now()` → `DateTime.now().millisecondsSinceEpoch`.
- JS regex `/x/g` → `RegExp('x')`; `.test` → `hasMatch`; `.exec` loop → `allMatches`; `.replace(/a/g, b)` → `replaceAll`.
- JS `\p{L}` requires `RegExp(..., unicode: true)`.
- `console.warn/error` → `print`; never introduce new `console.log` remnants.
- `Set`/`Map`/list literals work the same.

## Rules

- Do not change behavior. Port faithfully, including comments that explain *why*.
- Do not hand-edit `lib/src/constants.dart` selector meaning; only adapt syntax.
- No new abstractions unless the TypeScript had them.
- Keep functions typed. Add the short docstring style used upstream.
