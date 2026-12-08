// Dart port of `mathml-to-latex@1.8.0` by Alexandre Nunes.
//
// Licensed under the MIT License. See
// tool/_reference/mathml-to-latex.LICENSE.md for the full text.
//
// This is a faithful translation of the upstream JavaScript converter: the same
// normalization passes (`FenceNormalizer`, `TableAnnotator`), the same converter
// classes dispatched by tag name, and the same Unicode→LaTeX lookup tables. The
// only substitution is the XML parser: `@xmldom/xmldom` is replaced by
// `package:html`, which parses MathML as ordinary HTML elements. Elements are
// matched by `localName`, so namespace differences are irrelevant.

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// Converts a MathML string to its LaTeX representation, trimmed.
///
/// Behaves like `MathMLToLaTeX.convert(mathml).trim()` from `mathml-to-latex`.
String convertMathMLToLatex(String mathml) {
  final elements = _makeToMathElementsConverter().convert(mathml);
  return elements.map(_convertTreeToLatex).join('').trim();
}

// ---- allMathOperatorsByChar ----

final Map<String, String> _allMathOperatorsByChar = {
  "_": "\\underline",
  "&#x23E1;": "\\underbrace",
  "&#x23E0;": "\\overbrace",
  "&#x23DF;": "\\underbrace",
  "&#x23DE;": "\\overbrace",
  "&#x23DD;": "\\underbrace",
  "&#x23DC;": "\\overbrace",
  "&#x23B5;": "\\underbrace",
  "&#x23B4;": "\\overbrace",
  "&#x20DC;": "\\square",
  "&#x20DB;": "\\square",
  "&#x2064;": "",
  "&#x2057;": "''''",
  "&#x203E;": "\\bar",
  "&#x2037;": "```",
  "&#x2036;": "``",
  "&#x2035;": "`",
  "&#x2034;": "'''",
  "&#x2033;": "''",
  "&#x201F;": "``",
  "&#x201E;": ",,",
  "&#x201B;": "`",
  "&#x201A;": ",",
  "&#x302;": "\\hat",
  "&#x2F7;": "\\sim",
  "&#x2DD;": "\\sim",
  "&#x2DC;": "\\sim",
  "&#x2DA;": "\\circ",
  "&#x2D9;": "\\cdot",
  "&#x2D8;": "",
  "&#x2CD;": "\\_",
  "&#x2CB;": "ˋ",
  "&#x2CA;": "ˊ",
  "&#x2C9;": "ˉ",
  "&#x2C7;": "",
  "&#x2C6;": "\\hat",
  "&#xBA;": "o",
  "&#xB9;": "1",
  "&#xB8;": "¸",
  "&#xB4;": "´",
  "&#xB3;": "3",
  "&#xB2;": "2",
  "&#xB0;": "\\circ",
  "&#xAF;": "\\bar",
  "&#xAA;": "a",
  "&#xA8;": "\\cdot\\cdot",
  "~": "\\sim",
  "`": "`",
  "^": "\\hat",
  "--": "--",
  "++": "++",
  "&amp;": "\\&",
  "&#x2061;": "",
  "&#x221C;": "\\sqrt[4]{}",
  "&#x221B;": "\\sqrt[3]{}",
  "&#x221A;": "\\sqrt{}",
  "&#x2146;": "d",
  "&#x2145;": "\\mathbb{D}",
  "?": "?",
  "@": "@",
  "//": "//",
  "!!": "!!",
  "!": "!",
  "&#x266F;": "\\#",
  "&#x266E;": "",
  "&#x266D;": "",
  "&#x2032;": "'",
  "&lt;>": "<>",
  "**": "\\star\\star",
  "&#x2207;": "\\nabla",
  "&#x2202;": "\\partial",
  "&#x2299;": "\\bigodot",
  "&#xAC;": "\\neg",
  "&#x2222;": "\\measuredangle",
  "&#x2221;": "\\measuredangle",
  "&#x2220;": "\\angle",
  "&#xF7;": "\\div",
  "/": "/",
  "&#x2216;": "\\backslash",
  "\\": "\\backslash",
  "%": "\\%",
  "&#x2297;": "\\bigotimes",
  "&#xB7;": "\\cdot",
  "&#x2A3F;": "\\coprod",
  "&#x2A2F;": "\\times",
  "&#x22C5;": "\\cdot",
  "&#x22A1;": "\\boxdot",
  "&#x22A0;": "\\boxtimes",
  "&#x2062;": "",
  "&#x2043;": "-",
  "&#x2022;": "\\cdot",
  "&#xD7;": "\\times",
  ".": ".",
  "*": "\\star",
  "&#x222A;": "\\cup",
  "&#x2229;": "\\cap",
  "&#x2210;": "\\coprod",
  "&#x220F;": "\\prod",
  "&#x2240;": "",
  "&#x2AFF;": "",
  "&#x2AFC;": "\\mid\\mid\\mid",
  "&#x2A09;": "\\times",
  "&#x2A08;": "",
  "&#x2A07;": "",
  "&#x2A06;": "\\sqcup",
  "&#x2A05;": "\\sqcap",
  "&#x2A02;": "\\otimes",
  "&#x2A00;": "\\odot",
  "&#x22C2;": "\\cap",
  "&#x22C1;": "\\vee",
  "&#x22C0;": "\\wedge",
  "&#x2A04;": "\\uplus",
  "&#x2A03;": "\\cup",
  "&#x22C3;": "\\cup",
  "&#x2A1C;": "\\underline{\\int}",
  "&#x2A1B;": "\\overline{\\int}",
  "&#x2A1A;": "\\int",
  "&#x2A19;": "\\int",
  "&#x2A18;": "\\int",
  "&#x2A17;": "\\int",
  "&#x2A16;": "\\oint",
  "&#x2A15;": "\\oint",
  "&#x2A14;": "\\int",
  "&#x2A13;": "\\int",
  "&#x2A12;": "\\int",
  "&#x2A11;": "\\int",
  "&#x2A10;": "\\int",
  "&#x2A0F;": "\\bcancel{\\int}",
  "&#x2A0E;": "",
  "&#x2A0D;": "\\hcancel{\\int}",
  "&#x2A0C;": "\\iiiint",
  "&#x2233;": "\\oint",
  "&#x2232;": "\\oint",
  "&#x2231;": "\\int",
  "&#x2230;": "\\oiint",
  "&#x222F;": "\\oiint",
  "&#x222E;": "\\oint",
  "&#x222B;": "\\int",
  "&#x2A01;": "\\oplus",
  "&#x2298;": "\\oslash",
  "&#x2296;": "\\ominus",
  "&#x2295;": "\\oplus",
  "&#x222D;": "\\iiint",
  "&#x222C;": "\\iint",
  "&#x2A0B;": "",
  "&#x2A0A;": "",
  "&#x2211;": "\\sum",
  "&#x229F;": "\\boxminus",
  "&#x229E;": "\\boxplus",
  "&#x2214;": "\\dot{+}",
  "&#x2213;": "+-",
  "&#x2212;": "-",
  "&#xB1;": "\\pm",
  "-": "-",
  "+": "+",
  "&#x2B46;": "\\Rrightarrow",
  "&#x2B45;": "\\Lleftarrow",
  "&#x29F4;": ":\\rightarrow",
  "&#x29EF;": "",
  "&#x29DF;": "\\bullet-\\bullet",
  "&#x299F;": "\\angle",
  "&#x299E;": "\\measuredangle",
  "&#x299D;": "\\measuredangle",
  "&#x299C;": "\\perp",
  "&#x299B;": "\\measuredangle",
  "&#x299A;": "",
  "&#x2999;": "\\vdots",
  "&#x297F;": "",
  "&#x297E;": "",
  "&#x297D;": "\\prec",
  "&#x297C;": "\\succ",
  "&#x297B;": "\\underset{\\rightarrow}{\\supset}",
  "&#x297A;": "",
  "&#x2979;": "\\underset{\\rightarrow}{\\subset}",
  "&#x2978;": "\\underset{\\rightarrow}{>}",
  "&#x2977;": "",
  "&#x2976;": "\\underset{\\leftarrow}{<}",
  "&#x2975;": "\\underset{\\approx}{\\rightarrow}",
  "&#x2974;": "\\underset{\\sim}{\\rightarrow}",
  "&#x2973;": "\\underset{\\sim}{\\leftarrow}",
  "&#x2972;": "\\overset{\\sim}{\\rightarrow}",
  "&#x2971;": "\\overset{=}{\\rightarrow}",
  "&#x2970;": "",
  "&#x296F;": "",
  "&#x296E;": "",
  "&#x296D;": "\\overline{\\rightharpoondown}",
  "&#x296C;": "\\underline{\\rightharpoonup}",
  "&#x296B;": "\\overline{\\leftharpoondown}",
  "&#x296A;": "\\underline{\\leftharpoonup}",
  "&#x2969;": "\\rightleftharpoons",
  "&#x2968;": "\\rightleftharpoons",
  "&#x2967;": "\\rightleftharpoons",
  "&#x2966;": "\\rightleftharpoons",
  "&#x2965;": "\\Downarrow",
  "&#x2964;": "\\Rightarrow",
  "&#x2963;": "\\Uparrow",
  "&#x2962;": "\\Leftarrow",
  "&#x2961;": "\\downarrow",
  "&#x2960;": "\\uparrow",
  "&#x295F;": "\\rightarrow",
  "&#x295E;": "\\leftarrow",
  "&#x295D;": "\\downarrow",
  "&#x295C;": "\\uparrow",
  "&#x295B;": "\\rightarrow",
  "&#x295A;": "\\leftarrow",
  "&#x2959;": "\\downarrow",
  "&#x2958;": "\\uparrow",
  "&#x2957;": "\\rightarrow",
  "&#x2956;": "\\leftarrow",
  "&#x2955;": "\\downarrow",
  "&#x2954;": "\\uparrow",
  "&#x2953;": "\\rightarrow",
  "&#x2952;": "\\leftarrow",
  "&#x2951;": "\\updownarrow",
  "&#x2950;": "\\leftrightarrow",
  "&#x294F;": "\\updownarrow",
  "&#x294E;": "\\leftrightarrow",
  "&#x294D;": "\\updownarrow",
  "&#x294C;": "\\updownarrow",
  "&#x294B;": "\\leftrightarrow",
  "&#x294A;": "\\leftrightarrow",
  "&#x2949;": "",
  "&#x2948;": "\\leftrightarrow",
  "&#x2947;": "\\nrightarrow",
  "&#x2946;": "",
  "&#x2945;": "",
  "&#x2944;": "\\rightleftarrows",
  "&#x2943;": "\\leftrightarrows",
  "&#x2942;": "\\rightleftarrows",
  "&#x2941;": "\\circlearrowright",
  "&#x2940;": "\\circlearrowleft",
  "&#x293F;": "\\rightarrow",
  "&#x293E;": "\\leftarrow",
  "&#x293D;": "",
  "&#x293C;": "",
  "&#x293B;": "",
  "&#x293A;": "",
  "&#x2939;": "",
  "&#x2938;": "",
  "&#x2937;": "\\Rsh",
  "&#x2936;": "\\Lsh",
  "&#x2935;": "\\downarrow",
  "&#x2934;": "\\uparrow",
  "&#x2933;": "\\leadsto",
  "&#x2932;": "",
  "&#x2931;": "",
  "&#x2930;": "",
  "&#x292F;": "",
  "&#x292E;": "",
  "&#x292D;": "",
  "&#x292C;": "\\times",
  "&#x292B;": "\\times",
  "&#x292A;": "",
  "&#x2929;": "",
  "&#x2928;": "",
  "&#x2927;": "",
  "&#x2926;": "",
  "&#x2925;": "",
  "&#x2924;": "",
  "&#x2923;": "",
  "&#x2922;": "",
  "&#x2921;": "",
  "&#x2920;": "\\mapsto\\cdot",
  "&#x291F;": "\\cdot\\leftarrow",
  "&#x291E;": "\\rightarrow\\cdot",
  "&#x291D;": "\\leftarrow",
  "&#x291C;": "\\rightarrow",
  "&#x291B;": "\\leftarrow",
  "&#x291A;": "\\rightarrow",
  "&#x2919;": "\\leftarrow",
  "&#x2918;": "\\rightarrow",
  "&#x2917;": "\\rightarrow",
  "&#x2916;": "\\rightarrow",
  "&#x2915;": "\\rightarrow",
  "&#x2914;": "\\rightarrow",
  "&#x2913;": "\\downarrow",
  "&#x2912;": "\\uparrow",
  "&#x2911;": "\\rightarrow",
  "&#x2910;": "\\rightarrow",
  "&#x290F;": "\\rightarrow",
  "&#x290E;": "\\leftarrow",
  "&#x290D;": "\\rightarrow",
  "&#x290C;": "\\leftarrow",
  "&#x290B;": "\\Downarrow",
  "&#x290A;": "\\Uparrow",
  "&#x2909;": "\\uparrow",
  "&#x2908;": "\\downarrow",
  "&#x2907;": "\\Rightarrow",
  "&#x2906;": "\\Leftarrow",
  "&#x2905;": "\\mapsto",
  "&#x2904;": "\\nLeftrightarrow",
  "&#x2903;": "\\nRightarrow",
  "&#x2902;": "\\nLeftarrow",
  "&#x2901;": "\\rightsquigarrow",
  "&#x2900;": "\\rightsquigarrow",
  "&#x27FF;": "\\rightsquigarrow",
  "&#x27FE;": "\\Rightarrow",
  "&#x27FD;": "\\Leftarrow",
  "&#x27FC;": "\\mapsto",
  "&#x27FB;": "\\leftarrow",
  "&#x27FA;": "\\Longleftrightarrow",
  "&#x27F9;": "\\Longrightarrow",
  "&#x27F8;": "\\Longleftarrow",
  "&#x27F7;": "\\leftrightarrow",
  "&#x27F6;": "\\rightarrow",
  "&#x27F5;": "\\leftarrow",
  "&#x27F1;": "\\Downarrow",
  "&#x27F0;": "\\Uparrow",
  "&#x22B8;": "\\rightarrow",
  "&#x21FF;": "\\leftrightarrow",
  "&#x21FE;": "\\rightarrow",
  "&#x21FD;": "\\leftarrow",
  "&#x21FC;": "\\nleftrightarrow",
  "&#x21FB;": "\\nrightarrow",
  "&#x21FA;": "\\nleftarrow",
  "&#x21F9;": "\\nleftrightarrow",
  "&#x21F8;": "\\nrightarrow",
  "&#x21F7;": "\\nleftarrow",
  "&#x21F6;": "\\Rrightarrow",
  "&#x21F5;": "",
  "&#x21F4;": "\\rightarrow",
  "&#x21F3;": "\\Updownarrow",
  "&#x21F2;": "\\searrow",
  "&#x21F1;": "\\nwarrow",
  "&#x21F0;": "\\Leftarrow",
  "&#x21EF;": "\\Uparrow",
  "&#x21EE;": "\\Uparrow",
  "&#x21ED;": "\\Uparrow",
  "&#x21EC;": "\\Uparrow",
  "&#x21EB;": "\\Uparrow",
  "&#x21EA;": "\\Uparrow",
  "&#x21E9;": "\\Downarrow",
  "&#x21E8;": "\\Rightarrow",
  "&#x21E7;": "\\Uparrow",
  "&#x21E6;": "\\Leftarrow",
  "&#x21E5;": "\\rightarrow",
  "&#x21E4;": "\\leftarrow",
  "&#x21E3;": "\\downarrow",
  "&#x21E2;": "\\rightarrow",
  "&#x21E1;": "\\uparrow",
  "&#x21E0;": "\\leftarrow",
  "&#x21DF;": "\\downarrow",
  "&#x21DE;": "\\uparrow",
  "&#x21DD;": "\\rightsquigarrow",
  "&#x21DC;": "\\leftarrow",
  "&#x21DB;": "\\Rrightarrow",
  "&#x21DA;": "\\Lleftarrow",
  "&#x21D9;": "\\swarrow",
  "&#x21D8;": "\\searrow",
  "&#x21D7;": "\\nearrow",
  "&#x21D6;": "\\nwarrow",
  "&#x21D5;": "\\Updownarrow",
  "&#x21D4;": "\\Leftrightarrow",
  "&#x21D3;": "\\Downarrow",
  "&#x21D2;": "\\Rightarrow",
  "&#x21D1;": "\\Uparrow",
  "&#x21D0;": "\\Leftarrow",
  "&#x21CF;": "\\nRightarrow",
  "&#x21CE;": "\\nLeftrightarrow",
  "&#x21CD;": "\\nLeftarrow",
  "&#x21CC;": "\\rightleftharpoons",
  "&#x21CB;": "\\leftrightharpoons",
  "&#x21CA;": "\\downdownarrows",
  "&#x21C9;": "\\rightrightarrows",
  "&#x21C8;": "\\upuparrows",
  "&#x21C7;": "\\leftleftarrows",
  "&#x21C6;": "\\leftrightarrows",
  "&#x21C5;": "",
  "&#x21C4;": "\\rightleftarrows",
  "&#x21C3;": "\\downharpoonleft",
  "&#x21C2;": "\\downharpoonright",
  "&#x21C1;": "\\rightharpoondown",
  "&#x21C0;": "\\rightharpoonup",
  "&#x21BF;": "\\upharpoonleft",
  "&#x21BE;": "\\upharpoonright",
  "&#x21BD;": "\\leftharpoondown",
  "&#x21BC;": "\\leftharpoonup",
  "&#x21BB;": "\\circlearrowright",
  "&#x21BA;": "\\circlearrowleft",
  "&#x21B9;": "\\leftrightarrows",
  "&#x21B8;": "\\overline{\\nwarrow}",
  "&#x21B7;": "\\curvearrowright",
  "&#x21B6;": "\\curvearrowleft",
  "&#x21B5;": "\\swarrow",
  "&#x21B4;": "\\searrow",
  "&#x21B3;": "\\Rsh",
  "&#x21B2;": "\\Lsh",
  "&#x21B1;": "\\Rsh",
  "&#x21B0;": "\\Lsh",
  "&#x21AF;": "\\swarrow",
  "&#x21AE;": "",
  "&#x21AD;": "\\leftrightsquigarrow",
  "&#x21AC;": "\\looparrowright",
  "&#x21AB;": "\\looparrowleft",
  "&#x21AA;": "\\hookrightarrow",
  "&#x21A9;": "\\hookleftarrow",
  "&#x21A8;": "\\underline{\\updownarrow}",
  "&#x21A7;": "\\downarrow",
  "&#x21A6;": "\\rightarrowtail",
  "&#x21A5;": "\\uparrow",
  "&#x21A4;": "\\leftarrowtail",
  "&#x21A3;": "\\rightarrowtail",
  "&#x21A2;": "\\leftarrowtail",
  "&#x21A1;": "\\downarrow",
  "&#x21A0;": "\\twoheadrightarrow",
  "&#x219F;": "\\uparrow",
  "&#x219E;": "\\twoheadleftarrow",
  "&#x219D;": "\\nearrow",
  "&#x219C;": "\\nwarrow",
  "&#x219B;": "",
  "&#x219A;": "",
  "&#x2199;": "\\swarrow",
  "&#x2198;": "\\searrow",
  "&#x2197;": "\\nearrow",
  "&#x2196;": "\\nwarrow",
  "&#x2195;": "\\updownarrow",
  "&#x2194;": "\\leftrightarrow",
  "&#x2193;": "\\downarrow",
  "&#x2192;": "\\rightarrow",
  "&#x2191;": "\\uparrow",
  "&#x2190;": "\\leftarrow",
  "|||": "\\left|||\\right.",
  "||": "\\left\\|\\right.",
  "|": "\\left|\\right.",
  "&#x2AFE;": "",
  "&#x2AFD;": "//",
  "&#x2AFB;": "///",
  "&#x2AFA;": "",
  "&#x2AF9;": "",
  "&#x2AF8;": "",
  "&#x2AF7;": "",
  "&#x2AF6;": "\\vdots",
  "&#x2AF5;": "",
  "&#x2AF4;": "",
  "&#x2AF3;": "",
  "&#x2AF2;": "\\nparallel",
  "&#x2AF1;": "",
  "&#x2AF0;": "",
  "&#x2AEF;": "",
  "&#x2AEE;": "\\bcancel{\\mid}",
  "&#x2AED;": "",
  "&#x2AEC;": "",
  "&#x2AEB;": "",
  "&#x2AEA;": "",
  "&#x2AE9;": "",
  "&#x2AE8;": "\\underline{\\perp}",
  "&#x2AE7;": "\\overline{\\top}",
  "&#x2AE6;": "",
  "&#x2AE5;": "",
  "&#x2AE4;": "",
  "&#x2AE3;": "",
  "&#x2AE2;": "",
  "&#x2AE1;": "",
  "&#x2AE0;": "\\perp",
  "&#x2ADF;": "\\top",
  "&#x2ADE;": "\\dashv",
  "&#x2ADD;&#x338;": "",
  "&#x2ADD;": "",
  "&#x2ADB;": "\\pitchfork",
  "&#x2ADA;": "",
  "&#x2AD9;": "",
  "&#x2AD8;": "",
  "&#x2AD7;": "",
  "&#x2AD6;": "",
  "&#x2AD5;": "",
  "&#x2AD4;": "",
  "&#x2AD3;": "",
  "&#x2AD2;": "",
  "&#x2AD1;": "",
  "&#x2AD0;": "",
  "&#x2ACF;": "",
  "&#x2ACE;": "",
  "&#x2ACD;": "",
  "&#x2ACC;": "\\underset{\\neq}{\\supset}",
  "&#x2ACB;": "\\underset{\\neq}{\\subset}",
  "&#x2ACA;": "\\underset{\\approx}{\\supset}",
  "&#x2AC9;": "\\underset{\\approx}{\\subset}",
  "&#x2AC8;": "\\underset{\\sim}{\\supset}",
  "&#x2AC7;": "\\underset{\\sim}{\\subset}",
  "&#x2AC6;": "\\supseteqq",
  "&#x2AC5;": "\\subseteqq",
  "&#x2AC4;": "\\dot{\\supseteq}",
  "&#x2AC3;": "\\dot{\\subseteq}",
  "&#x2AC2;": "\\underset{\\times}{\\supset}",
  "&#x2AC1;": "\\underset{\\times}{\\subset}",
  "&#x2AC0;": "\\underset{+}{\\supset}",
  "&#x2ABF;": "\\underset{+}{\\subset}",
  "&#x2ABE;": "",
  "&#x2ABD;": "",
  "&#x2ABC;": "\\gg ",
  "&#x2ABB;": "\\ll",
  "&#x2ABA;": "\\underset{\\cancel{\\approx}}{\\succ}",
  "&#x2AB9;": "\\underset{\\cancel{\\approx}}{\\prec}",
  "&#x2AB8;": "\\underset{\\approx}{\\succ}",
  "&#x2AB7;": "\\underset{\\approx}{\\prec}",
  "&#x2AB6;": "\\underset{\\cancel{=}}{\\succ}",
  "&#x2AB5;": "\\underset{\\cancel{=}}{\\prec}",
  "&#x2AB4;": "\\underset{=}{\\succ}",
  "&#x2AB3;": "\\underset{=}{\\prec}",
  "&#x2AB2;": "",
  "&#x2AB1;": "",
  "&#x2AAE;": "",
  "&#x2AAD;": "\\underline{\\hcancel{>}}",
  "&#x2AAC;": "\\underline{\\hcancel{>}}",
  "&#x2AAB;": "\\hcancel{>}",
  "&#x2AAA;": "\\hcancel{<}",
  "&#x2AA9;": "",
  "&#x2AA8;": "",
  "&#x2AA7;": "\\vartriangleright",
  "&#x2AA6;": "\\vartriangleleft",
  "&#x2AA5;": "><",
  "&#x2AA4;": "><",
  "&#x2AA3;": "\\underline{\\ll}",
  "&#x2AA2;&#x338;": "\\cancel{\\gg}",
  "&#x2AA2;": "\\gg",
  "&#x2AA1;&#x338;": "\\cancel{\\ll}",
  "&#x2AA1;": "\\ll",
  "&#x2AA0;": "\\overset{\\sim}{\\geqq}",
  "&#x2A9F;": "\\overset{\\sim}{\\leqq}",
  "&#x2A9E;": "\\overset{\\sim}{>}",
  "&#x2A9D;": "\\overset{\\sim}{<}",
  "&#x2A9C;": "",
  "&#x2A9B;": "",
  "&#x2A9A;": "\\overset{=}{>}",
  "&#x2A99;": "\\overset{=}{<}",
  "&#x2A98;": "",
  "&#x2A97;": "",
  "&#x2A96;": "",
  "&#x2A95;": "",
  "&#x2A94;": "",
  "&#x2A93;": "",
  "&#x2A92;": "\\underset{=}{\\gtrless}",
  "&#x2A91;": "\\underset{=}{\\lessgtr}",
  "&#x2A90;": "\\underset{<}{\\gtrsim}",
  "&#x2A8F;": "\\underset{>}{\\lesssim}",
  "&#x2A8E;": "\\underset{\\simeq}{>}",
  "&#x2A8D;": "\\underset{\\simeq}{<}",
  "&#x2A8C;": "\\gtreqqless",
  "&#x2A8B;": "\\lesseqqgtr",
  "&#x2A8A;": "\\underset{\\cancel{\\approx}}{>}",
  "&#x2A89;": "\\underset{\\approx}{<}",
  "&#x2A86;": "\\underset{\\approx}{>}",
  "&#x2A85;": "\\underset{\\approx}{<}",
  "&#x2A84;": "",
  "&#x2A83;": "",
  "&#x2A82;": "",
  "&#x2A81;": "",
  "&#x2A80;": "",
  "&#x2A7F;": "",
  "&#x2A7E;&#x338;": "\\bcancel{\\geq}",
  "&#x2A7E;": "\\geq",
  "&#x2A7D;&#x338;": "\\bcancel{\\leq}",
  "&#x2A7D;": "\\leq",
  "&#x2A7C;": "",
  "&#x2A7B;": "",
  "&#x2A7A;": "",
  "&#x2A79;": "",
  "&#x2A78;": "\\overset{\\dots}{\\equiv}",
  "&#x2A77;": "",
  "&#x2A76;": "===",
  "&#x2A75;": "==",
  "&#x2A74;": "::=",
  "&#x2A73;": "",
  "&#x2A72;": "\\underset{=}{+}",
  "&#x2A71;": "\\overset{=}{+}",
  "&#x2A70;": "\\overset{\\approx}{=}",
  "&#x2A6F;": "\\overset{\\wedge}{=}",
  "&#x2A6E;": "\\overset{*}{=}",
  "&#x2A6D;": "\\dot{\\approx}",
  "&#x2A6C;": "",
  "&#x2A6B;": "",
  "&#x2A6A;": "\\dot{\\sim}",
  "&#x2A69;": "",
  "&#x2A68;": "",
  "&#x2A67;": "\\dot{\\equiv}",
  "&#x2A66;": "\\underset{\\cdot}{=}",
  "&#x2A65;": "",
  "&#x2A64;": "",
  "&#x2A63;": "\\underset{=}{\\vee}",
  "&#x2A62;": "\\overset{=}{\\vee}",
  "&#x2A61;": "ul(vv)",
  "&#x2A60;": "\\underset{=}{\\wedge}",
  "&#x2A5F;": "\\underline{\\wedge}",
  "&#x2A5E;": "\\overset{=}{\\wedge}",
  "&#x2A5D;": "\\hcancel{\\vee}",
  "&#x2A5C;": "\\hcancel{\\wedge}",
  "&#x2A5B;": "",
  "&#x2A5A;": "",
  "&#x2A59;": "",
  "&#x2A58;": "\\vee",
  "&#x2A57;": "\\wedge",
  "&#x2A56;": "",
  "&#x2A55;": "",
  "&#x2A54;": "",
  "&#x2A53;": "",
  "&#x2A52;": "\\dot{\\vee}",
  "&#x2A51;": "\\dot{\\wedge}",
  "&#x2A50;": "",
  "&#x2A4F;": "",
  "&#x2A4E;": "",
  "&#x2A4D;": "\\overline{\\cap}",
  "&#x2A4C;": "\\overline{\\cup}",
  "&#x2A4B;": "",
  "&#x2A4A;": "",
  "&#x2A49;": "",
  "&#x2A48;": "",
  "&#x2A47;": "",
  "&#x2A46;": "",
  "&#x2A45;": "",
  "&#x2A44;": "",
  "&#x2A43;": "\\overline{\\cap}",
  "&#x2A42;": "\\overline{\\cup}",
  "&#x2A41;": "",
  "&#x2A40;": "",
  "&#x2A3E;": "",
  "&#x2A3D;": "\\llcorner",
  "&#x2A3C;": "\\lrcorner",
  "&#x2A3B;": "",
  "&#x2A3A;": "",
  "&#x2A39;": "",
  "&#x2A38;": "",
  "&#x2A37;": "",
  "&#x2A36;": "\\hat{\\otimes}",
  "&#x2A35;": "",
  "&#x2A34;": "",
  "&#x2A33;": "",
  "&#x2A32;": "\\underline{\\times}",
  "&#x2A31;": "\\underline{\\times}",
  "&#x2A30;": "\\dot{\\times}",
  "&#x2A2E;": "",
  "&#x2A2D;": "",
  "&#x2A2C;": "",
  "&#x2A2B;": "",
  "&#x2A2A;": "",
  "&#x2A29;": "",
  "&#x2A28;": "",
  "&#x2A27;": "",
  "&#x2A26;": "\\underset{\\sim}{+}",
  "&#x2A25;": "\\underset{\\circ}{+}",
  "&#x2A24;": "\\overset{\\sim}{+}",
  "&#x2A23;": "\\hat{+}",
  "&#x2A22;": "\\dot{+}",
  "&#x2A21;": "\\upharpoonright",
  "&#x2A20;": ">>",
  "&#x2A1F;": "",
  "&#x2A1E;": "\\triangleleft",
  "&#x2A1D;": "\\bowtie",
  "&#x29FF;": "",
  "&#x29FE;": "+",
  "&#x29FB;": "\\hcancel{|||}",
  "&#x29FA;": "\\hcancel{||}",
  "&#x29F9;": "\\backslash",
  "&#x29F8;": "/",
  "&#x29F7;": "hcancel{\backslash}",
  "&#x29F6;": "",
  "&#x29F5;": "\\backslash",
  "&#x29F2;": "\\Phi",
  "&#x29F1;": "",
  "&#x29F0;": "",
  "&#x29EE;": "",
  "&#x29ED;": "",
  "&#x29EC;": "",
  "&#x29EB;": "\\lozenge",
  "&#x29EA;": "",
  "&#x29E9;": "",
  "&#x29E8;": "",
  "&#x29E7;": "\\ddagger",
  "&#x29E2;": "\\sqcup\\sqcup",
  "&#x29E1;": "",
  "&#x29E0;": "\\square",
  "&#x29DE;": "",
  "&#x29DD;": "",
  "&#x29DC;": "",
  "&#x29DB;": "\\{\\{",
  "&#x29D9;": "\\{",
  "&#x29D8;": "\\}",
  "&#x29D7;": "",
  "&#x29D6;": "",
  "&#x29D5;": "\\bowtie",
  "&#x29D4;": "\\bowtie",
  "&#x29D3;": "\\bowtie",
  "&#x29D2;": "\\bowtie",
  "&#x29D1;": "\\bowtie",
  "&#x29D0;&#x338;": "| \\not\\triangleright",
  "&#x29D0;": "| \\triangleright",
  "&#x29CF;&#x338;": "\\not\\triangleleft |",
  "&#x29CF;": "\\triangleleft |",
  "&#x29CE;": "",
  "&#x29CD;": "\\triangle",
  "&#x29CC;": "",
  "&#x29CB;": "\\underline{\\triangle}",
  "&#x29CA;": "\\dot{\\triangle}",
  "&#x29C9;": "",
  "&#x29C8;": "\\boxed{\\circ}",
  "&#x29C7;": "\\boxed{\\circ}",
  "&#x29C6;": "\\boxed{\\rightarrow}",
  "&#x29C5;": "\\bcancel{\\square}",
  "&#x29C4;": "\\cancel{\\square}",
  "&#x29C3;": "\\odot",
  "&#x29C2;": "\\odot",
  "&#x29BF;": "\\odot",
  "&#x29BE;": "\\odot",
  "&#x29BD;": "\\varnothing",
  "&#x29BC;": "\\oplus",
  "&#x29BB;": "\\otimes",
  "&#x29BA;": "",
  "&#x29B9;": "\\varnothing",
  "&#x29B8;": "\\varnothing",
  "&#x29B7;": "\\ominus",
  "&#x29B6;": "\\ominus",
  "&#x29B5;": "\\ominus",
  "&#x29B4;": "\\vec{\\varnothing}",
  "&#x29B3;": "\\vec{\\varnothing}",
  "&#x29B2;": "\\dot{\\varnothing}",
  "&#x29B1;": "\\overline{\\varnothing}",
  "&#x29B0;": "\\varnothing",
  "&#x29AF;": "",
  "&#x29AE;": "",
  "&#x29AD;": "",
  "&#x29AC;": "",
  "&#x29AB;": "",
  "&#x29AA;": "",
  "&#x29A9;": "",
  "&#x29A8;": "",
  "&#x29A7;": "",
  "&#x29A6;": "",
  "&#x29A5;": "",
  "&#x29A4;": "",
  "&#x29A3;": "",
  "&#x29A2;": "",
  "&#x29A1;": "\\not\\lor",
  "&#x29A0;": "\\bcancel{>}",
  "&#x2982;": ":",
  "&#x2981;": "\\circ",
  "&#x2758;": "|",
  "&#x25B2;": "\\bigtriangleup",
  "&#x22FF;": "\\Epsilon",
  "&#x22FE;": "\\overline{\\ni}",
  "&#x22FD;": "\\overline{\\ni}",
  "&#x22FC;": "\\in",
  "&#x22FB;": "\\in",
  "&#x22FA;": "\\in",
  "&#x22F9;": "\\underline{\\in}",
  "&#x22F8;": "\\underline{\\in}",
  "&#x22F7;": "\\overline{\\in}",
  "&#x22F6;": "\\overline{\\in}",
  "&#x22F5;": "\\dot{\\in}",
  "&#x22F4;": "\\in",
  "&#x22F3;": "\\in",
  "&#x22F2;": "\\in",
  "&#x22F0;": "\\ddots",
  "&#x22E9;": "\\underset{\\sim}{\\succ}",
  "&#x22E8;": "\\underset{\\sim}{\\prec}",
  "&#x22E7;": "\\underset{\\not\\sim}{>}",
  "&#x22E6;": "\\underset{\\not\\sim}{<}",
  "&#x22E5;": "\\not\\sqsupseteq",
  "&#x22E4;": "\\not\\sqsubseteq",
  "&#x22E3;": "\\not\\sqsupseteq",
  "&#x22E2;": "\\not\\sqsubseteq",
  "&#x22E1;": "\\nsucc",
  "&#x22E0;": "\\nprec",
  "&#x22DF;": "\\succ",
  "&#x22DE;": "\\prec",
  "&#x22DD;": "\\overline{>}",
  "&#x22DC;": "\\overline{<}",
  "&#x22DB;": "\\underset{>}{\\leq}",
  "&#x22DA;": "\\underset{<}{\\geq}",
  "&#x22D5;": "\\#",
  "&#x22D3;": "\\cup",
  "&#x22D2;": "\\cap",
  "&#x22D1;": "\\supset",
  "&#x22D0;": "\\subset",
  "&#x22CF;": "\\wedge",
  "&#x22CE;": "\\vee",
  "&#x22CD;": "\\simeq",
  "&#x22C8;": "\\bowtie",
  "&#x22C7;": "\\ast",
  "&#x22C6;": "\\star",
  "&#x22C4;": "\\diamond",
  "&#x22BF;": "\\triangle",
  "&#x22BE;": "\\measuredangle",
  "&#x22BD;": "\\overline{\\lor}",
  "&#x22BC;": "\\overline{\\land}",
  "&#x22BB;": "\\underline{\\lor}",
  "&#x22BA;": "\\top",
  "&#x22B9;": "",
  "&#x22B7;": "\\circ\\multimap",
  "&#x22B6;": "\\circ\\multimap",
  "&#x22B3;": "\\triangleright",
  "&#x22B2;": "\\triangleleft",
  "&#x22B1;": "\\succ",
  "&#x22B0;": "\\prec",
  "&#x22AB;": "|\\models",
  "&#x22AA;": "|\\models",
  "&#x22A7;": "\\models",
  "&#x22A6;": "\\vdash",
  "&#x229D;": "\\ominus",
  "&#x229C;": "\\ominus",
  "&#x229B;": "\\odot",
  "&#x229A;": "\\odot",
  "&#x2294;": "\\sqcup",
  "&#x2293;": "\\sqcap",
  "&#x2292;": "\\sqsupseteq",
  "&#x2291;": "\\sqsubseteq",
  "&#x2290;&#x338;": "\\not\\sqsupset",
  "&#x2290;": "\\sqsupset",
  "&#x228F;&#x338;": "\\not\\sqsubset",
  "&#x228F;": "\\sqsubset",
  "&#x228E;": "\\cup",
  "&#x228D;": "\\cup",
  "&#x228C;": "\\cup",
  "&#x227F;&#x338;": "\\not\\succsim",
  "&#x227F;": "\\succsim",
  "&#x227E;": "\\precsim",
  "&#x2279;": "\\not\\overset{>}{<}",
  "&#x2278;": "\\not\\overset{>}{<}",
  "&#x2277;": "\\overset{>}{<}",
  "&#x2276;": "\\overset{<}{>}",
  "&#x2275;": "\\not\\geg",
  "&#x2274;": "\\not\\leq",
  "&#x2273;": "\\geg",
  "&#x2272;": "\\leq",
  "&#x226C;": "",
  "&#x2267;": "\\geg",
  "&#x2266;&#x338;": "\\not\\leq",
  "&#x2266;": "\\leq",
  "&#x2263;": "\\overset{=}{=} ",
  "&#x225E;": "\\overset{m}{=} ",
  "&#x225D;": "\\overset{def}{=}",
  "&#x2258;": "=",
  "&#x2256;": "=",
  "&#x2255;": "=:",
  "&#x2253;": "\\doteq",
  "&#x2252;": "\\doteq",
  "&#x2251;": "\\doteq",
  "&#x2250;": "\\doteq",
  "&#x224F;&#x338;": "",
  "&#x224F;": "",
  "&#x224E;&#x338;": "",
  "&#x224E;": "",
  "&#x224C;": "\\approx",
  "&#x224B;": "\\approx",
  "&#x224A;": "\\approx",
  "&#x2242;&#x338;": "\\neq",
  "&#x2242;": "=",
  "&#x223F;": "\\sim",
  "&#x223E;": "\\infty",
  "&#x223D;&#x331;": "\\sim",
  "&#x223D;": "\\sim",
  "&#x223B;": "\\sim",
  "&#x223A;": ":-:",
  "&#x2239;": "-:",
  "&#x2238;": "\\bot",
  "&#x2237;": "::",
  "&#x2236;": ":",
  "&#x2223;": "|",
  "&#x221F;": "\\llcorner",
  "&#x2219;": "\\cdot",
  "&#x2218;": "\\circ",
  "&#x2217;": "*",
  "&#x2215;": "/",
  "&#x220E;": "\\square",
  "&#x220D;": "\\ni",
  "&#x220A;": "\\in",
  "&#x2206;": "\\Delta",
  "&#x2044;": "/",
  "&#x2AB0;&#x338;": "\\nsucceq",
  "&#x2AB0;": "\\succeq",
  "&#x2AAF;&#x338;": "\\npreceq",
  "&#x2AAF;": "\\preceq",
  "&#x2A88;": "\\ngeqslant",
  "&#x2A87;": "\\nleqslant",
  "&#x29F3;": "\\Phi",
  "&#x29E6;": "\\models",
  "&#x29E5;": "\\not\\equiv",
  "&#x29E4;": "\\approx\\neq",
  "&#x29E3;": "\\neq",
  "&#x29C1;": "\\circle",
  "&#x29C0;": "\\circle",
  "&#x25E6;": "\\circle",
  "&#x25D7;": "\\circle",
  "&#x25D6;": "\\circle",
  "&#x25CF;": "\\circle",
  "&#x25CE;": "\\circledcirc",
  "&#x25CD;": "\\circledcirc",
  "&#x25CC;": "\\circledcirc",
  "&#x25C9;": "\\circledcirc",
  "&#x25C8;": "\\diamond",
  "&#x25C7;": "\\diamond",
  "&#x25C6;": "\\diamond",
  "&#x25C5;": "\\triangleleft",
  "&#x25C4;": "\\triangleleft",
  "&#x25C3;": "\\triangleleft",
  "&#x25C2;": "\\triangleleft",
  "&#x25C1;": "\\triangleleft",
  "&#x25C0;": "\\triangleleft",
  "&#x25BF;": "\\triangledown",
  "&#x25BE;": "\\triangledown",
  "&#x25BD;": "\\triangledown",
  "&#x25BC;": "\\triangledown",
  "&#x25B9;": "\\triangleright",
  "&#x25B8;": "\\triangleright",
  "&#x25B7;": "\\triangleright",
  "&#x25B6;": "\\triangleright",
  "&#x25B5;": "\\triangle",
  "&#x25B4;": "\\triangle",
  "&#x25B3;": "\\triangle",
  "&#x25B1;": "\\square",
  "&#x25B0;": "\\square",
  "&#x25AF;": "\\square",
  "&#x25AE;": "\\square",
  "&#x25AD;": "\\square",
  "&#x25AB;": "\\square",
  "&#x25AA;": "\\square",
  "&#x25A1;": "\\square",
  "&#x25A0;": "\\square",
  "&#x22ED;": "\\not\\triangleright",
  "&#x22EC;": "\\not\\triangleleft",
  "&#x22EB;": "\\not\\triangleright",
  "&#x22EA;": "\\not\\triangleleft",
  "&#x22D9;": "\\ggg",
  "&#x22D8;": "\\lll",
  "&#x22D7;": "*>",
  "&#x22D6;": "<*",
  "&#x22D4;": "\\pitchfork",
  "&#x22CC;": "",
  "&#x22CB;": "",
  "&#x22CA;": "\\rtimes",
  "&#x22C9;": "\\ltimes",
  "&#x22B5;": "\\triangleright",
  "&#x22B4;": "",
  "&#x22A5;": "\\bot",
  "&#x2281;": "\\nsucc",
  "&#x2280;": "\\preceq",
  "&#x227D;": "\\succeq",
  "&#x227C;": "\\preceq",
  "&#x227B;": "\\succ",
  "&#x227A;": "\\prec",
  "&#x2271;": "\\geq/",
  "&#x2270;": "\\leq/",
  "&#x226D;": "\\neq",
  "&#x226B;&#x338;": "\\not\\gg",
  "&#x226B;": "\\gg",
  "&#x226A;&#x338;": "\\not\\ll",
  "&#x226A;": "\\ll",
  "&#x2269;": "\\ngeqslant",
  "&#x2268;": "\\nleqslant",
  "&#x2261;": "\\equiv",
  "&#x225F;": "\\doteq",
  "&#x225C;": "\\triangleq",
  "&#x225B;": "\\doteq",
  "&#x225A;": "\\triangleq",
  "&#x2259;": "\\triangleq",
  "&#x2257;": "\\doteq",
  "&#x2254;": ":=",
  "&#x224D;": "\\asymp",
  "&#x2247;": "\\ncong",
  "&#x2246;": "\\ncong",
  "&#x2245;": "\\cong",
  "&#x2244;": "\\not\\simeq",
  "&#x2243;": "\\simeq",
  "&#x2241;": "\\not\\sim",
  "&#x2226;": "\\not\\parallel",
  "&#x2225;": "\\parallel",
  "&#x2224;": "\\not|",
  "&#x221D;": "\\propto",
  "==": "==",
  "=": "=",
  ":=": ":=",
  "/=": "=",
  "-=": "-=",
  "+=": "+=",
  "*=": "*=",
  "!=": "!=",
  "&#x2260;": "\\neq",
  "&#x2262;": "\\equiv /",
  "&#x2249;": "\\approx /",
  "&#x223C;": "sim",
  "&#x2248;": "\\approx",
  "&#x226E;": "</",
  "&lt;": "<",
  "&#x226F;": ">/",
  ">=": ">=",
  ">": ">",
  "&#x2265;": "\\geq",
  "&#x2264;": "\\leq",
  "&lt;=": "<=",
  "&#x228B;": "\\supsetneq",
  "&#x228A;": "\\subsetneq",
  "&#x2289;": "\\nsupseteq",
  "&#x2288;": "\\nsubseteq",
  "&#x2287;": "\\supseteq",
  "&#x2286;": "\\subseteq",
  "&#x2285;": "\\not\\supset",
  "&#x2284;": "\\not\\subset",
  "&#x2283;&#x20D2;": "\\supset |",
  "&#x2283;": "\\supset",
  "&#x2282;&#x20D2;": "\\subset |",
  "&#x2282;": "\\subset",
  "&#x220C;": "\\not\\in",
  "&#x2209;": "\\notin",
  "&#x2208;": "\\in",
  "&#x2201;": "C",
  "&#x2204;": "\\nexists",
  "&#x2203;": "\\exists",
  "&#x2200;": "\\forall",
  "&#x2227;": "\\land",
  "&amp;&amp;": "\\&\\&",
  "&#x2228;": "\\lor",
  "&#x22AF;": "\\cancel{\\vDash}",
  "&#x22AE;": "\\cancel{\\Vdash}",
  "&#x22AD;": "\\nvDash",
  "&#x22AC;": "\\nvDash",
  "&#x22A9;": "\\Vdash",
  "&#x22A8;": "\\vDash",
  "&#x22A4;": "\\top",
  "&#x22A3;": "\\dashv",
  "&#x22A2;": "\\vdash",
  "&#x220B;": "\\ni",
  "&#x22F1;": "\\ddots",
  "&#x22EF;": "\\hdots",
  "&#x22EE;": "\\vdots",
  "&#x2026;": "\\hdots",
  "&#x3F6;": "\\ni",
  ":": ":",
  "...": "\\cdots",
  "..": "..",
  "->": "->",
  "&#x2235;": "\\because",
  "&#x2234;": "\\therefore ",
  "&#x2063;": "",
  ",": ",",
  ";": ";",
  "&#x29FD;": "\\}",
  "&#x29FC;": "\\{",
  "&#x2998;": "\\]",
  "&#x2997;": "\\[",
  "&#x2996;": "\\ll",
  "&#x2995;": "\\gg",
  "&#x2994;": "\\gg",
  "&#x2993;": "\\ll",
  "&#x2992;": "\\gg",
  "&#x2991;": "\\ll",
  "&#x2990;": "\\]",
  "&#x298F;": "\\]",
  "&#x298E;": "\\]",
  "&#x298D;": "\\[",
  "&#x298C;": "\\[",
  "&#x298B;": "\\]",
  "&#x298A;": "\\triangleright",
  "&#x2989;": "\\triangleleft",
  "&#x2988;": "|\\)",
  "&#x2987;": "\\(|",
  "&#x2986;": "|\\)",
  "&#x2985;": "\\(\\(",
  "&#x2984;": "|\\}",
  "&#x2983;": "\\{|",
  "&#x2980;": "\\||",
  "&#x27EF;": "\\left. \\right]",
  "&#x27EE;": "\\left[ \\right.",
  "&#x27ED;": "\\left. \\right]]",
  "&#x27EC;": "\\left[[ \\right.",
  "&#x27EB;": "\\gg",
  "&#x27EA;": "\\ll",
  "&#x27E9;": "\\rangle",
  "&#x27E8;": "\\langle",
  "&#x27E7;": "\\left. \\right]]",
  "&#x27E6;": "\\left[[ \\right.",
  "&#x2773;": "\\left.\\right)",
  "&#x2772;": "\\left(\\right.",
  "&#x232A;": "\\rangle",
  "&#x2329;": "\\langle",
  "&#x230B;": "\\rfloor",
  "&#x230A;": "\\lfloor",
  "&#x2309;": "\\rceil",
  "&#x2308;": "\\lceil",
  "&#x2016;": "\\parallel",
  "}": "\\left.\\right\\}",
  "{": "\\left\\{\\right.",
  "]": "\\left]\\right.",
  "[": "\\left[\\right.",
  ")": "\\left.\\right)",
  "(": "\\left(\\right.",
  "&#x201D;": "\"",
  "&#x201C;": "``",
  "&#x2019;": "'",
  "&#x2018;": "`",
  "%CE%B1": "\\alpha",
  "%CE%B2": "\\beta",
  "%CE%B3": "\\gamma",
  "%CE%93": "\\Gamma",
  "%CE%B4": "\\delta",
  "%CE%94": "\\Delta",
  "%CF%B5": "\\epsilon",
  "%CE%B6": "\\zeta",
  "%CE%B7": "\\eta",
  "%CE%B8": "\\theta",
  "%CE%98": "\\Theta",
  "%CE%B9": "\\iota",
  "%CE%BA": "\\kappa",
  "%CE%BB": "\\lambda",
  "%CE%BC": "\\mu",
  "%CE%BD": "\\nu",
  "%CE%BF": "\\omicron",
  "%CF%80": "\\pi",
  "%CE%A0": "\\Pi",
  "%CF%81": "\\pho",
  "%CF%83": "\\sigma",
  "%CE%A3": "\\Sigma",
  "%CF%84": "\\tau",
  "%CF%85": "\\upsilon",
  "%CE%A5": "\\Upsilon",
  "%CF%95": "\\phi",
  "%CE%A6": "\\Phi",
  "%CF%87": "\\chi",
  "%CF%88": "\\psi",
  "%CE%A8": "\\Psi",
  "%CF%89": "\\omega",
  "%CE%A9": "\\Omega",
};

// ---- allMathOperatorsByGlyph ----

final Map<String, String> _allMathOperatorsByGlyph = {
  "_": "\\underline",
  "⏡": "\\underbrace",
  "⏠": "\\overbrace",
  "⏟": "\\underbrace",
  "⏞": "\\overbrace",
  "⏝": "\\underbrace",
  "⏜": "\\overbrace",
  "⎵": "\\underbrace",
  "⎴": "\\overbrace",
  "⃜": "\\square",
  "⃛": "\\square",
  "⁤": "",
  "⁗": "''''",
  "‾": "\\overline",
  "‷": "```",
  "‶": "``",
  "‵": "`",
  "‴": "'''",
  "″": "''",
  "‟": "``",
  "„": ",,",
  "‛": "`",
  "‚": ",",
  "^": "\\hat",
  "˷": "\\sim",
  "˝": "\\sim",
  "˜": "\\sim",
  "˚": "\\circ",
  "˙": "\\cdot",
  "˘": " ",
  "ˍ": "\\_",
  "ˋ": "ˋ",
  "ˊ": "ˊ",
  "ˉ": "ˉ",
  "ˇ": "",
  "ˆ": "\\hat",
  "º": "o",
  "¹": "1",
  "¸": ",",
  "´": "´",
  "³": "3",
  "²": "2",
  "°": "\\circ",
  "¯": "\\bar",
  "ª": "a",
  "↛": "\\nrightarrow",
  "¨": "\\cdot\\cdot",
  "~": "\\sim",
  "`": "`",
  "--": "--",
  "++": "++",
  "&": "\\&",
  "∜": "\\sqrt[4]{}",
  "∛": "\\sqrt[3]{}",
  "√": "\\sqrt{}",
  "ⅆ": "d",
  "ⅅ": "\\mathbb{D}",
  "?": "?",
  "@": "@",
  "//": "//",
  "!!": "!!",
  "!": "!",
  "♯": "\\#",
  "♮": "",
  "♭": "",
  "′": "'",
  "<>": "<>",
  "**": "\\star\\star",
  "∇": "\\nabla",
  "∂": "\\partial",
  "⊙": "\\bigodot",
  "¬": "\\neg",
  "∢": "\\measuredangle",
  "∡": "\\measuredangle",
  "∠": "\\angle",
  "÷": "\\div",
  "/": "/",
  "∖": "\\backslash",
  "\\": "\\backslash",
  "%": "\\%",
  "⊗": "\\bigotimes",
  "·": "\\cdot",
  "⨿": "\\coprod",
  "⨯": "\\times",
  "⋅": "\\cdot",
  "⊡": "\\boxdot",
  "⊠": "\\boxtimes",
  "⁢": "",
  "⁡": "",
  "⁃": "-",
  "•": "\\cdot",
  ".": ".",
  "*": "\\star",
  "∪": "\\cup",
  "∩": "\\cap",
  "∐": "\\coprod",
  "∏": "\\prod",
  "≀": "",
  "⫿": "",
  "⫼": "\\mid\\mid\\mid",
  "⨉": "\\times",
  "⨈": "",
  "⨇": "",
  "⨆": "\\sqcup",
  "⨅": "\\sqcap",
  "⨂": "\\otimes",
  "⨀": "\\odot",
  "⋂": "\\cap",
  "⋁": "\\vee",
  "⋀": "\\wedge",
  "⨄": "\\uplus",
  "⨃": "\\cup",
  "⋃": "\\cup",
  "⨜": "\\underline{\\int}",
  "⨛": "\\overline{\\int}",
  "⨚": "\\int",
  "⨙": "\\int",
  "⨘": "\\int",
  "⨗": "\\int",
  "⨖": "\\oint",
  "⨕": "\\oint",
  "⨔": "\\int",
  "⨓": "\\int",
  "⨒": "\\int",
  "⨑": "\\int",
  "⨐": "\\int",
  "⨏": "\\bcancel{\\int}",
  "⨎": "",
  "⨍": "\\hcancel{\\int}",
  "⨌": "\\iiiint",
  "∳": "\\oint",
  "∲": "\\oint",
  "∱": "\\int",
  "∰": "\\oiint",
  "∯": "\\oiint",
  "∮": "\\oint",
  "∫": "\\int",
  "⨁": "\\oplus",
  "⊘": "\\oslash",
  "⊖": "\\ominus",
  "⊕": "\\oplus",
  "∭": "\\iiint",
  "∬": "\\iint",
  "⨋": "",
  "⨊": "",
  "∑": "\\sum",
  "⊟": "\\boxminus",
  "⊞": "\\boxplus",
  "∔": "\\dot{+}",
  "∓": "+-",
  "−": "-",
  "±": "\\pm",
  "-": "-",
  "+": "+",
  "⭆": "\\Rrightarrow",
  "⭅": "\\Lleftarrow",
  "⧴": ":\\rightarrow",
  "⧯": "",
  "⧟": "\\bullet-\\bullet",
  "⦟": "\\angle",
  "⦞": "\\measuredangle",
  "⦝": "\\measuredangle",
  "⦜": "\\perp",
  "⦛": "\\measuredangle",
  "⦚": "",
  "⦙": "\\vdots",
  "⥿": "",
  "⥾": "",
  "⥽": "\\prec",
  "⥼": "\\succ",
  "⥻": "\\underset{\\rightarrow}{\\supset}",
  "⥺": "",
  "⥹": "\\underset{\\rightarrow}{\\subset}",
  "⥸": "\\underset{\\rightarrow}{>}",
  "⥷": "",
  "⥶": "\\underset{\\leftarrow}{<}",
  "⥵": "\\underset{\\approx}{\\rightarrow}",
  "⥴": "\\underset{\\sim}{\\rightarrow}",
  "⥳": "\\underset{\\sim}{\\leftarrow}",
  "⥲": "\\overset{\\sim}{\\rightarrow}",
  "⥱": "\\overset{=}{\\rightarrow}",
  "⥰": "",
  "⥯": "",
  "⥮": "",
  "⥭": "\\overline{\\rightharpoondown}",
  "⥬": "\\underline{\\rightharpoonup}",
  "⥫": "\\overline{\\leftharpoondown}",
  "⥪": "\\underline{\\leftharpoonup}",
  "⥩": "\\rightleftharpoons",
  "⥨": "\\rightleftharpoons",
  "⥧": "\\rightleftharpoons",
  "⥦": "\\rightleftharpoons",
  "⥥": "\\Downarrow",
  "⥤": "\\Rightarrow",
  "⥣": "\\Uparrow",
  "⥢": "\\Leftarrow",
  "⥡": "\\downarrow",
  "⥠": "\\uparrow",
  "⥟": "\\rightarrow",
  "⥞": "\\leftarrow",
  "⥝": "\\downarrow",
  "⥜": "\\uparrow",
  "⥛": "\\rightarrow",
  "⥚": "\\leftarrow",
  "⥙": "\\downarrow",
  "⥘": "\\uparrow",
  "⥗": "\\rightarrow",
  "⥖": "\\leftarrow",
  "⥕": "\\downarrow",
  "⥔": "\\uparrow",
  "⥓": "\\rightarrow",
  "⥒": "\\leftarrow",
  "⥑": "\\updownarrow",
  "⥐": "\\leftrightarrow",
  "⥏": "\\updownarrow",
  "⥎": "\\leftrightarrow",
  "⥍": "\\updownarrow",
  "⥌": "\\updownarrow",
  "⥋": "\\leftrightarrow",
  "⥊": "\\leftrightarrow",
  "⥉": "",
  "⥈": "\\leftrightarrow",
  "⥇": "\\nrightarrow",
  "⥆": "",
  "⥅": "",
  "⥄": "\\rightleftarrows",
  "⥃": "\\leftrightarrows",
  "⥂": "\\rightleftarrows",
  "⥁": "\\circlearrowright",
  "⥀": "\\circlearrowleft",
  "⤿": "\\rightarrow",
  "⤾": "\\leftarrow",
  "⤽": "\\leftarrow",
  "⤼": "\\rightarrow",
  "⤻": "\\rightarrow",
  "⤺": "\\leftarrow",
  "⤹": "\\downarrow",
  "⤸": "\\downarrow",
  "⤷": "\\Rsh",
  "⤶": "\\Lsh",
  "⤵": "\\downarrow",
  "⤴": "\\uparrow",
  "⤳": "\\rightarrow",
  "⤲": "\\leftarrow",
  "⤱": " ",
  "⤰": " ",
  "⤯": " ",
  "⤮": " ",
  "⤭": " ",
  "⤬": "\\times",
  "⤫": "\\times",
  "⤪": " ",
  "⤩": " ",
  "⤨": " ",
  "⤧": " ",
  "⤦": " ",
  "⤥": " ",
  "⤤": " ",
  "⤣": " ",
  "⤢": " ",
  "⤡": " ",
  "⤠": "\\mapsto\\cdot",
  "⤟": "\\cdot\\leftarrow",
  "⤞": "\\rightarrow\\cdot",
  "⤝": "\\leftarrow",
  "⤜": "\\rightarrow",
  "⤛": "\\leftarrow",
  "⤚": "\\rightarrow",
  "⤙": "\\leftarrow",
  "⤘": "\\rightarrow",
  "⤗": "\\rightarrow",
  "⤖": "\\rightarrow",
  "⤕": "\\rightarrow",
  "⤔": "\\rightarrow",
  "⤓": "\\downarrow",
  "⤒": "\\uparrow",
  "⤑": "\\rightarrow",
  "⤐": "\\rightarrow",
  "⤏": "\\rightarrow",
  "⤎": "\\leftarrow",
  "⤍": "\\rightarrow",
  "⤌": "\\leftarrow",
  "⤋": "\\Downarrow",
  "⤊": "\\Uparrow",
  "⤉": "\\uparrow",
  "⤈": "\\downarrow",
  "⤇": "\\Rightarrow",
  "⤆": "\\Leftarrow",
  "⤅": "\\mapsto",
  "⤄": "\\nLeftrightarrow",
  "⤃": "\\nRightarrow",
  "⤂": "\\nLeftarrow",
  "⤁": "\\rightsquigarrow",
  "⤀": "\\rightsquigarrow",
  "⟿": "\\rightsquigarrow",
  "⟾": "\\Rightarrow",
  "⟽": "\\Leftarrow",
  "⟼": "\\mapsto",
  "⟻": "\\leftarrow",
  "⟺": "\\Longleftrightarrow",
  "⟹": "\\Longrightarrow",
  "⟸": "\\Longleftarrow",
  "⟷": "\\leftrightarrow",
  "⟶": "\\rightarrow",
  "⟵": "\\leftarrow",
  "⟱": "\\Downarrow",
  "⟰": "\\Uparrow",
  "⊸": "\\rightarrow",
  "⇿": "\\leftrightarrow",
  "⇾": "\\rightarrow",
  "⇽": "\\leftarrow",
  "⇼": "\\nleftrightarrow",
  "⇻": "\\nrightarrow",
  "⇺": "\\nleftarrow",
  "⇹": "\\nleftrightarrow",
  "⇸": "\\nrightarrow",
  "⇷": "\\nleftarrow",
  "⇶": "\\Rrightarrow",
  "⇵": "",
  "⇴": "\\rightarrow",
  "⇳": "\\Updownarrow",
  "⇲": "\\searrow",
  "⇱": "\\nwarrow",
  "⇰": "\\Leftarrow",
  "⇯": "\\Uparrow",
  "⇮": "\\Uparrow",
  "⇭": "\\Uparrow",
  "⇬": "\\Uparrow",
  "⇫": "\\Uparrow",
  "⇪": "\\Uparrow",
  "⇩": "\\Downarrow",
  "⇨": "\\Rightarrow",
  "⇧": "\\Uparrow",
  "⇦": "\\Leftarrow",
  "⇥": "\\rightarrow",
  "⇤": "\\leftarrow",
  "⇣": "\\downarrow",
  "⇢": "\\rightarrow",
  "⇡": "\\uparrow",
  "⇠": "\\leftarrow",
  "⇟": "\\downarrow",
  "⇞": "\\uparrow",
  "⇝": "\\rightsquigarrow",
  "⇜": "\\leftarrow",
  "⇛": "\\Rrightarrow",
  "⇚": "\\Lleftarrow",
  "⇙": "\\swarrow",
  "⇘": "\\searrow",
  "⇗": "\\nearrow",
  "⇖": "\\nwarrow",
  "⇕": "\\Updownarrow",
  "⇔": "\\Leftrightarrow",
  "⇓": "\\Downarrow",
  "⇒": "\\Rightarrow",
  "⇑": "\\Uparrow",
  "⇐": "\\Leftarrow",
  "⇏": "\\nRightarrow",
  "⇎": "\\nLeftrightarrow",
  "⇍": "\\nLeftarrow",
  "⇌": "\\rightleftharpoons",
  "⇋": "\\leftrightharpoons",
  "⇊": "\\downdownarrows",
  "⇉": "\\rightrightarrows",
  "⇈": "\\upuparrows",
  "⇇": "\\leftleftarrows",
  "⇆": "\\leftrightarrows",
  "⇅": "",
  "⇄": "\\rightleftarrows",
  "⇃": "\\downharpoonleft",
  "⇂": "\\downharpoonright",
  "⇁": "\\rightharpoondown",
  "⇀": "\\rightharpoonup",
  "↿": "\\upharpoonleft",
  "↾": "\\upharpoonright",
  "↽": "\\leftharpoondown",
  "↼": "\\leftharpoonup",
  "↻": "\\circlearrowright",
  "↺": "\\circlearrowleft",
  "↹": "\\leftrightarrows",
  "↸": "\\overline{\\nwarrow}",
  "↷": "\\curvearrowright",
  "↶": "\\curvearrowleft",
  "↵": "\\swarrow",
  "↴": "\\searrow",
  "↳": "\\Rsh",
  "↲": "\\Lsh",
  "↱": "\\Rsh",
  "↰": "\\Lsh",
  "↯": "\\swarrow",
  "↮": "",
  "↭": "\\leftrightsquigarrow",
  "↬": "\\looparrowright",
  "↫": "\\looparrowleft",
  "↪": "\\hookrightarrow",
  "↩": "\\hookleftarrow",
  "↨": "\\underline{\\updownarrow}",
  "↧": "\\downarrow",
  "↦": "\\mapsto",
  "↥": "\\uparrow",
  "↤": "\\leftarrowtail",
  "↣": "\\rightarrowtail",
  "↢": "\\leftarrowtail",
  "↡": "\\downarrow",
  "↠": "\\twoheadrightarrow",
  "↟": "\\uparrow",
  "↞": "\\twoheadleftarrow",
  "↝": "\\nearrow",
  "↜": "\\nwarrow",
  "↚": "",
  "↙": "\\swarrow",
  "↘": "\\searrow",
  "↗": "\\nearrow",
  "↖": "\\nwarrow",
  "↕": "\\updownarrow",
  "↔": "\\leftrightarrow",
  "↓": "\\downarrow",
  "→": "\\rightarrow",
  "↑": "\\uparrow",
  "←": "\\leftarrow",
  "|||": "\\left|||\\right.",
  "||": "\\left\\|\\right.",
  "|": "\\mid",
  "⫾": "",
  "⫽": "//",
  "⫻": "///",
  "⫺": "",
  "⫹": "",
  "⫸": "",
  "⫷": "",
  "⫶": "\\vdots",
  "⫵": "",
  "⫴": "",
  "⫳": "",
  "⫲": "\\nparallel",
  "⫱": "",
  "⫰": "",
  "⫯": "",
  "⫮": "\\bcancel{\\mid}",
  "⫭": "",
  "⫬": "",
  "⫫": "",
  "⫪": "",
  "⫩": "",
  "⫨": "\\underline{\\perp}",
  "⫧": "\\overline{\\top}",
  "⫦": "",
  "⫥": "",
  "⫤": "",
  "⫣": "",
  "⫢": "",
  "⫡": "",
  "⫠": "\\perp",
  "⫟": "\\top",
  "⫞": "\\dashv",
  "⫝̸": "",
  "⫝": "",
  "⫛": "\\pitchfork",
  "⫚": "",
  "⫙": "",
  "⫘": "",
  "⫗": "",
  "⫖": "",
  "⫕": "",
  "⫔": "",
  "⫓": "",
  "⫒": "",
  "⫑": "",
  "⫐": "",
  "⫏": "",
  "⫎": "",
  "⫍": "",
  "⫌": "\\underset{\\neq}{\\supset}",
  "⫋": "\\underset{\\neq}{\\subset}",
  "⫊": "\\underset{\\approx}{\\supset}",
  "⫉": "\\underset{\\approx}{\\subset}",
  "⫈": "\\underset{\\sim}{\\supset}",
  "⫇": "\\underset{\\sim}{\\subset}",
  "⫆": "\\supseteqq",
  "⫅": "\\subseteqq",
  "⫄": "\\dot{\\supseteq}",
  "⫃": "\\dot{\\subseteq}",
  "⫂": "\\underset{\\times}{\\supset}",
  "⫁": "\\underset{\\times}{\\subset}",
  "⫀": "\\underset{+}{\\supset}",
  "⪿": "\\underset{+}{\\subset}",
  "⪾": "",
  "⪽": "",
  "⪼": "\\gg ",
  "⪻": "\\ll",
  "⪺": "\\underset{\\cancel{\\approx}}{\\succ}",
  "⪹": "\\underset{\\cancel{\\approx}}{\\prec}",
  "⪸": "\\underset{\\approx}{\\succ}",
  "⪷": "\\underset{\\approx}{\\prec}",
  "⪶": "\\underset{\\cancel{=}}{\\succ}",
  "⪵": "\\underset{\\cancel{=}}{\\prec}",
  "⪴": "\\underset{=}{\\succ}",
  "⪳": "\\underset{=}{\\prec}",
  "⪲": "",
  "⪱": "",
  "⪮": "",
  "⪭": "\\underline{\\hcancel{>}}",
  "⪬": "\\underline{\\hcancel{>}}",
  "⪫": "\\hcancel{>}",
  "⪪": "\\hcancel{<}",
  "⪩": "",
  "⪨": "",
  "⪧": "\\vartriangleright",
  "⪦": "\\vartriangleleft",
  "⪥": "><",
  "⪤": "><",
  "⪣": "\\underline{\\ll}",
  "⪢̸": "\\cancel{\\gg}",
  "⪢": "\\gg",
  "⪡̸": "\\cancel{\\ll}",
  "⪡": "\\ll",
  "⪠": "\\overset{\\sim}{\\geqq}",
  "⪟": "\\overset{\\sim}{\\leqq}",
  "⪞": "\\overset{\\sim}{>}",
  "⪝": "\\overset{\\sim}{<}",
  "⪜": "",
  "⪛": "",
  "⪚": "\\overset{=}{>}",
  "⪙": "\\overset{=}{<}",
  "⪘": "",
  "⪗": "",
  "⪖": "",
  "⪕": "",
  "⪔": "",
  "⪓": "",
  "⪒": "\\underset{=}{\\gtrless}",
  "⪑": "\\underset{=}{\\lessgtr}",
  "⪐": "\\underset{<}{\\gtrsim}",
  "⪏": "\\underset{>}{\\lesssim}",
  "⪎": "\\underset{\\simeq}{>}",
  "⪍": "\\underset{\\simeq}{<}",
  "⪌": "\\gtreqqless",
  "⪋": "\\lesseqqgtr",
  "⪊": "\\underset{\\cancel{\\approx}}{>}",
  "⪉": "\\underset{\\approx}{<}",
  "⪆": "\\underset{\\approx}{>}",
  "⪅": "\\underset{\\approx}{<}",
  "⪄": "",
  "⪃": "",
  "⪂": "",
  "⪁": "",
  "⪀": "",
  "⩿": "",
  "⩾̸": "\\bcancel{\\geq}",
  "⩾": "\\geq",
  "⩽̸": "\\bcancel{\\leq}",
  "⩽": "\\leq",
  "⩼": "",
  "⩻": "",
  "⩺": "",
  "⩹": "",
  "⩸": "\\overset{\\dots}{\\equiv}",
  "⩷": "",
  "⩶": "===",
  "⩵": "==",
  "⩴": "::=",
  "⩳": "",
  "⩲": "\\underset{=}{+}",
  "⩱": "\\overset{=}{+}",
  "⩰": "\\overset{\\approx}{=}",
  "⩯": "\\overset{\\wedge}{=}",
  "⩮": "\\overset{*}{=}",
  "⩭": "\\dot{\\approx}",
  "⩬": "",
  "⩫": "",
  "⩪": "\\dot{\\sim}",
  "⩩": "",
  "⩨": "",
  "⩧": "\\dot{\\equiv}",
  "⩦": "\\underset{\\cdot}{=}",
  "⩥": "",
  "⩤": "",
  "⩣": "\\underset{=}{\\vee}",
  "⩢": "\\overset{=}{\\vee}",
  "⩡": "ul(vv)",
  "⩠": "\\underset{=}{\\wedge}",
  "⩟": "\\underline{\\wedge}",
  "⩞": "\\overset{=}{\\wedge}",
  "⩝": "\\hcancel{\\vee}",
  "⩜": "\\hcancel{\\wedge}",
  "⩛": "",
  "⩚": "",
  "⩙": "",
  "⩘": "\\vee",
  "⩗": "\\wedge",
  "⩖": "",
  "⩕": "",
  "⩔": "",
  "⩓": "",
  "⩒": "\\dot{\\vee}",
  "⩑": "\\dot{\\wedge}",
  "⩐": "",
  "⩏": "",
  "⩎": "",
  "⩍": "\\overline{\\cap}",
  "⩌": "\\overline{\\cup}",
  "⩋": "",
  "⩊": "",
  "⩉": "",
  "⩈": "",
  "⩇": "",
  "⩆": "",
  "⩅": "",
  "⩄": "",
  "⩃": "\\overline{\\cap}",
  "⩂": "\\overline{\\cup}",
  "⩁": "",
  "⩀": "",
  "⨾": "",
  "⨽": "\\llcorner",
  "⨼": "\\lrcorner",
  "⨻": "",
  "⨺": "",
  "⨹": "",
  "⨸": "",
  "⨷": "",
  "⨶": "\\hat{\\otimes}",
  "⨵": "",
  "⨴": "",
  "⨳": "",
  "⨲": "\\underline{\\times}",
  "⨱": "\\underline{\\times}",
  "⨰": "\\dot{\\times}",
  "⨮": "\\bigodot",
  "⨭": "\\bigodot",
  "⨬": "",
  "⨫": "",
  "⨪": "",
  "⨩": "",
  "⨨": "",
  "⨧": "",
  "◻": "\\Box",
  "⨦": "\\underset{\\sim}{+}",
  "⨥": "\\underset{\\circ}{+}",
  "⨤": "\\overset{\\sim}{+}",
  "⨣": "\\hat{+}",
  "⨢": "\\dot{+}",
  "⨡": "\\upharpoonright",
  "⨠": ">>",
  "⨟": "",
  "⨞": "\\triangleleft",
  "⨝": "\\bowtie",
  "⧿": "",
  "⧾": "+",
  "⧻": "\\hcancel{|||}",
  "⧺": "\\hcancel{||}",
  "⧹": "\\backslash",
  "⧸": "/",
  "⧷": "hcancel{\backslash}",
  "⧶": "",
  "⧵": "\\backslash",
  "⧲": "\\Phi",
  "⧱": "",
  "⧰": "",
  "⧮": "",
  "⧭": "",
  "⧬": "",
  "⧫": "\\lozenge",
  "⧪": "",
  "⧩": "",
  "⧨": "",
  "⧧": "\\ddagger",
  "⧢": "\\sqcup\\sqcup",
  "⧡": "",
  "⧠": "\\square",
  "⧞": "",
  "⧝": "",
  "⧜": "",
  "⧛": "\\{\\{",
  "⧙": "\\{",
  "⧘": "\\}",
  "⧗": "",
  "⧖": "",
  "⧕": "\\bowtie",
  "⧔": "\\bowtie",
  "⧓": "\\bowtie",
  "⧒": "\\bowtie",
  "⧑": "\\bowtie",
  "⧐̸": "| \\not\\triangleright",
  "⧐": "| \\triangleright",
  "⧏̸": "\\not\\triangleleft |",
  "⧏": "\\triangleleft |",
  "⧎": "",
  "⧍": "\\triangle",
  "⧌": "",
  "⧋": "\\underline{\\triangle}",
  "⧊": "\\dot{\\triangle}",
  "⧉": "",
  "⧈": "\\boxed{\\circ}",
  "⧇": "\\boxed{\\circ}",
  "⧆": "\\boxed{\\rightarrow}",
  "⧅": "\\bcancel{\\square}",
  "⧄": "\\cancel{\\square}",
  "⧃": "\\odot",
  "⧂": "\\odot",
  "⦿": "\\odot",
  "⦾": "\\odot",
  "⦽": "\\varnothing",
  "⦼": "\\oplus",
  "⦻": "\\otimes",
  "⦺": "",
  "⦹": "\\varnothing",
  "⦸": "\\varnothing",
  "⦷": "\\ominus",
  "⦶": "\\ominus",
  "⦵": "\\ominus",
  "⦴": "\\vec{\\varnothing}",
  "⦳": "\\vec{\\varnothing}",
  "⦲": "\\dot{\\varnothing}",
  "⦱": "\\overline{\\varnothing}",
  "⦰": "\\varnothing",
  "⦯": "\\measuredangle",
  "⦮": "\\measuredangle",
  "⦭": "\\measuredangle",
  "⦬": "\\measuredangle",
  "⦫": "\\measuredangle",
  "⦪": "\\measuredangle",
  "⦩": "\\measuredangle",
  "⦨": "\\measuredangle",
  "⦧": "",
  "⦦": "",
  "⦥": "",
  "⦤": "",
  "⦣": "\\ulcorner",
  "⦢": "\\measuredangle",
  "⦡": "\\not\\lor",
  "⦠": "\\bcancel{>}",
  "⦂": ":",
  "⦁": "\\cdot",
  "❘": "\\mid",
  "▲": "\\bigtriangleup",
  "⋿": "\\Epsilon",
  "⋾": "\\overline{\\ni}",
  "⋽": "\\overline{\\ni}",
  "⋼": "\\in",
  "⋻": "\\in",
  "⋺": "\\in",
  "⋹": "\\underline{\\in}",
  "⋸": "\\underline{\\in}",
  "⋷": "\\overline{\\in}",
  "⋶": "\\overline{\\in}",
  "⋵": "\\dot{\\in}",
  "⋴": "\\in",
  "⋳": "\\in",
  "⋲": "\\in",
  "⋰": "\\ddots",
  "։": ":",
  "⋩": "\\underset{\\sim}{\\succ}",
  "⋨": "\\underset{\\sim}{\\prec}",
  "⋧": "\\underset{\\not\\sim}{>}",
  "⋦": "\\underset{\\not\\sim}{<}",
  "⋥": "\\not\\sqsupseteq",
  "⋤": "\\not\\sqsubseteq",
  "⋣": "\\not\\sqsupseteq",
  "⋢": "\\not\\sqsubseteq",
  "⋡": "\\nsucc",
  "⋠": "\\nprec",
  "⋟": "\\succ",
  "⋞": "\\prec",
  "⋝": "\\overline{>}",
  "⋜": "\\overline{<}",
  "⋛": "\\underset{>}{\\leq}",
  "⋚": "\\underset{<}{\\geq}",
  "⋕": "\\#",
  "⋓": "\\cup",
  "⋒": "\\cap",
  "⋑": "\\supset",
  "⋐": "\\subset",
  "⋏": "\\wedge",
  "⋎": "\\vee",
  "⋍": "\\simeq",
  "⋈": "\\Join",
  "⋇": "\\ast",
  "⋆": "\\star",
  "⋄": "\\diamond",
  "⊿": "\\triangle",
  "⊾": "\\measuredangle",
  "⊽": "\\overline{\\lor}",
  "⊼": "\\overline{\\land}",
  "⊻": "\\underline{\\lor}",
  "⊺": "\\top",
  "土": "\\pm",
  "十": "+",
  "⊹": "",
  "⊷": "\\circ\\multimap",
  "⊶": "\\circ\\multimap",
  "⊳": "\\triangleright",
  "⊲": "\\triangleleft",
  "⊱": "\\succ",
  "⊰": "\\prec",
  "⊫": "|\\models",
  "⊪": "|\\models",
  "⊧": "\\models",
  "⊦": "\\vdash",
  "⊝": "\\ominus",
  "⊜": "\\ominus",
  "⊛": "\\odot",
  "⊚": "\\odot",
  "⊔": "\\sqcup",
  "⊓": "\\sqcap",
  "⊒": "\\sqsupseteq",
  "⊑": "\\sqsubseteq",
  "⊐̸": "\\not\\sqsupset",
  "⊐": "\\sqsupset",
  "⊏̸": "\\not\\sqsubset",
  "⊏": "\\sqsubset",
  "⊎": "\\cup",
  "⊍": "\\cup",
  "⊌": "\\cup",
  "≿̸": "\\not\\succsim",
  "≿": "\\succsim",
  "≾": "\\precsim",
  "≹": "\\not\\overset{>}{<}",
  "≸": "\\not\\overset{>}{<}",
  "≷": "\\overset{>}{<}",
  "≶": "\\overset{<}{>}",
  "≵": "\\not\\geg",
  "≴": "\\not\\leq",
  "≳": "\\geg",
  "≲": "\\leq",
  "≬": "",
  "≧": "\\geqq",
  "≦̸": "\\not\\leq",
  "≦": "\\leq",
  "≣": "\\overset{=}{=} ",
  "≞": "\\overset{m}{=} ",
  "≝": "\\overset{def}{=}",
  "≘": "=",
  "≖": "=",
  "≕": "=:",
  "≓": "\\doteq",
  "≒": "\\doteq",
  "≑": "\\doteq",
  "≐": "\\doteq",
  "≏̸": "",
  "≏": "",
  "≎̸": "",
  "≎": "",
  "≌": "\\approx",
  "≋": "\\approx",
  "≊": "\\approx",
  "≂̸": "\\neq",
  "≂": "=",
  "∿": "\\sim",
  "∾": "\\infty",
  "∽̱": "\\sim",
  "∽": "\\sim",
  "∻": "\\sim",
  "∺": ":-:",
  "∹": "-:",
  "∸": "\\bot",
  "∷": "::",
  "∶": ":",
  "∣": "\\mid",
  "∟": "\\llcorner",
  "∘": "\\circ",
  "∗": "*",
  "∕": "/",
  "∎": "\\square",
  "∍": "\\ni",
  "∊": "\\in",
  "∆": "\\Delta",
  "⁄": "/",
  "⪰̸": "\\nsucceq",
  "⪰": "\\succeq",
  "⪯̸": "\\npreceq",
  "⪯": "\\preceq",
  "⪈": "\\ngeqslant",
  "⪇": "\\nleqslant",
  "⧳": "\\Phi",
  "⧦": "\\models",
  "⧥": "\\not\\equiv",
  "⧤": "\\approx\\neq",
  "⧣": "\\neq",
  "⧁": "\\circle",
  "⧀": "\\circle",
  "◦": "\\circle",
  "◗": "\\circle",
  "◖": "\\circle",
  "●": "\\circle",
  "◎": "\\circledcirc",
  "◍": "\\circledcirc",
  "◌": "\\circledcirc",
  "◉": "\\circledcirc",
  "◈": "\\diamond",
  "◇": "\\diamond",
  "◆": "\\diamond",
  "◅": "\\triangleleft",
  "◄": "\\triangleleft",
  "◃": "\\triangleleft",
  "◂": "\\triangleleft",
  "◁": "\\triangleleft",
  "◀": "\\triangleleft",
  "▿": "\\triangledown",
  "▾": "\\triangledown",
  "▽": "\\triangledown",
  "▼": "\\triangledown",
  "▹": "\\triangleright",
  "▸": "\\triangleright",
  "▷": "\\triangleright",
  "▶": "\\triangleright",
  "▵": "\\triangle",
  "▴": "\\triangle",
  "△": "\\triangle",
  "▱": "\\square",
  "▰": "\\blacksquare",
  "▯": "\\square",
  "▮": "\\blacksquare",
  "▭": "\\square",
  "▫": "\\square",
  "▪": "\\square",
  "□": "\\square",
  "■": "\\blacksquare",
  "⋭": "\\not\\triangleright",
  "⋬": "\\not\\triangleleft",
  "⋫": "\\not\\triangleright",
  "⋪": "\\not\\triangleleft",
  "⋙": "\\ggg",
  "⋘": "\\lll",
  "⋗": "*>",
  "⋖": "<*",
  "⋔": "\\pitchfork",
  "⋌": "",
  "⋋": "\\bowtie",
  "⋊": "\\ltimes",
  "⋉": "\\rtimes",
  "⊵": "\\triangleright",
  "\\triangleleft": "",
  "⊥": "\\bot",
  "⊁": "\\nsucc",
  "⊀": "\\preceq",
  "≽": "\\succeq",
  "≼": "\\preceq",
  "≻": "\\succ",
  "≺": "\\prec",
  "≱": "\\geq/",
  "≰": "\\leq/",
  "≭": "\\neq",
  "≫̸": "\\not\\gg",
  "≫": "\\gg",
  "≪̸": "\\not\\ll",
  "≪": "\\ll",
  "≩": "\\ngeqslant",
  "≨": "\\nleqslant",
  "≡": "\\equiv",
  "≟": "\\doteq",
  "≜": "\\triangleq",
  "≛": "\\doteq",
  "≚": "\\triangleq",
  "≙": "\\triangleq",
  "≗": "\\doteq",
  "≔": ":=",
  "≍": "\\asymp",
  "≇": "\\ncong",
  "≆": "\\ncong",
  "≅": "\\cong",
  "≄": "\\not\\simeq",
  "≃": "\\simeq",
  "≁": "\\not\\sim",
  "∦": "\\not\\parallel",
  "∥": "\\parallel",
  "∤": "\\not|",
  "∝": "\\propto",
  "==": "==",
  "=": "=",
  ":=": ":=",
  "/=": "=",
  "-=": "-=",
  "+=": "+=",
  "*=": "*=",
  "!=": "!=",
  "≠": "\\neq",
  "≢": "\\equiv /",
  "≉": "\\approx /",
  "∼": "\\sim",
  "≈": "\\approx",
  "≮": "</",
  "<": "<",
  "≯": ">/",
  ">=": ">=",
  ">": ">",
  "≥": "\\geq",
  "≤": "\\leq",
  "<=": "<=",
  "⊋": "\\supsetneq",
  "⊊": "\\subsetneq",
  "⊉": "\\nsupseteq",
  "⊈": "\\nsubseteq",
  "⊇": "\\supseteq",
  "⊆": "\\subseteq",
  "⊅": "\\not\\supset",
  "⊄": "\\not\\subset",
  "⊃⃒": "\\supset |",
  "⊃": "\\supset",
  "⊂⃒": "\\subset |",
  "⊂": "\\subset",
  "∌": "\\not\\in",
  "∉": "\\notin",
  "∈": "\\in",
  "∁": "C",
  "∄": "\\nexists",
  "∃": "\\exists",
  "∀": "\\forall",
  "∧": "\\land",
  "&&": "\\&\\&",
  "∨": "\\lor",
  "⊯": "\\cancel{\\vDash}",
  "⊮": "\\cancel{\\Vdash}",
  "⊭": "\\nvDash",
  "⊬": "\\nvDash",
  "⊩": "\\Vdash",
  "⊨": "\\vDash",
  "⊤": "\\top",
  "⊣": "\\dashv",
  "⊢": "\\vdash",
  "∋": "\\ni",
  "⋱": "\\ddots",
  "⋯": "\\hdots",
  "⋮": "\\vdots",
  "϶": "\\ni",
  ":": ":",
  "...": "\\cdots",
  "..": "..",
  "->": "->",
  "∵": "\\because",
  "∴": "\\therefore ",
  "⁣": "",
  ",": ",",
  ";": ";",
  "⧽": "\\}",
  "⧼": "\\{",
  "⦘": "\\]",
  "⦗": "\\[",
  "⦖": "\\ll",
  "⦕": "\\gg",
  "⦔": "\\gg",
  "⦓": "\\ll",
  "⦒": "\\gg",
  "⦑": "\\ll",
  "⦐": "\\]",
  "⦏": "\\]",
  "⦎": "\\]",
  "⦍": "\\[",
  "⦌": "\\[",
  "⦋": "\\]",
  "⦊": "\\triangleright",
  "⦉": "\\triangleleft",
  "⦈": "|\\)",
  "⦇": "\\(|",
  "⦆": "|\\)",
  "⦅": "\\(\\(",
  "⦄": "|\\}",
  "⦃": "\\{|",
  "⦀": "\\||",
  "⟯": "\\left. \\right]",
  "⟮": "\\left[ \\right.",
  "⟭": "\\left. \\right]]",
  "⟬": "\\left[[ \\right.",
  "⟫": "\\gg",
  "⟪": "\\ll",
  "⟧": "\\)|",
  "⟦": "\\(|",
  "❳": "\\left.\\right)",
  "❲": "\\left(\\right.",
  "〉": "\\rangle",
  "〈": "\\langle",
  "⌋": "\\rfloor",
  "⌊": "\\lfloor",
  "⌉": "\\rceil",
  "⌈": "\\lceil",
  "‖": "\\parallel",
  "}": "\\left.\\right\\}",
  "{": "\\left\\{\\right.",
  "]": "\\left]\\right.",
  "[": "\\left[\\right.",
  ")": "\\left.\\right)",
  "(": "\\left(\\right.",
  "”": "\\\"",
  "“": "\\text{``}",
  "’": "'",
  "‘": "`",
  "α": "\\alpha",
  "β": "\\beta",
  "γ": "\\gamma",
  "Γ": "\\Gamma",
  "δ": "\\delta",
  "Δ": "\\Delta",
  "ϵ": "\\epsilon",
  "ζ": "\\zeta",
  "η": "\\eta",
  "θ": "\\theta",
  "Θ": "\\Theta",
  "ι": "\\iota",
  "κ": "\\kappa",
  "λ": "\\lambda",
  "ν": "\\nu",
  "ο": "\\omicron",
  "π": "\\pi",
  "Π": "\\Pi",
  "ρ": "\\rho",
  "σ": "\\sigma",
  "Σ": "\\Sigma",
  "τ": "\\tau",
  "υ": "\\upsilon",
  "Υ": "\\Upsilon",
  "ϕ": "\\phi",
  "Φ": "\\Phi",
  "χ": "\\chi",
  "ψ": "\\psi",
  "Ψ": "\\Psi",
  "ω": "\\omega",
  "Ω": "\\Omega",
  "Ω": "\\Omega",
  "∅": "\\emptyset",
  "⟲": "\\circlearrowleft",
  "⟳": "\\circlearrowright",
  "×": "\\times",
  "½": "\\dfrac{1}{2}",
  "μ": "\\mu",
  "Ө": "\\theta",
  "✓": "\\checkmark",
  "⟩": "\\rangle",
  "⟨": "\\langle",
  "¼": "\\dfrac{1}{4}",
  "…": "\\ldots",
  "ℏ": "\\hbar",
  "ℜ": "\\mathfrak{R}",
  "Ѳ": "\\theta",
  "Ø": "\\emptyset",
  "ϱ": "\\varrho",
  "ф": "\\phi",
  "ℇ": "\\varepsilon",
  "T": "T",
  "∙": "\\cdot",
  "Ρ": "P",
  "∞": "\\infty",
  "ᐁ": "\\nabla",
  "ƞ": "\\eta",
  "⁺": "^{+}",
  "⁻": "^{-}",
  "⁼": "^{=}",
  "⁽": "^{(}",
  "⁾": "^{)}",
  "〗": "\\)|",
  "〖": "\\langle",
  ";": ";",
  "൦": "\\circ",
  "┴": "\\perp",
  "✕": "\\times",
  "⎻": "-",
  "»": "\\gg",
  "⬆": "\\uparrow",
  "⬇": "\\downarrow",
  "⬅": "\\leftarrow",
  "➡": "\\rightarrow",
  "⎼": "-",
  "⎜": "\\mid",
  "⎥": "\\mid",
  "ħ": "\\hbar",
  "⮕": "\\rightarrow",
  "・": "\\cdot",
  "¦": "\\mid",
  "£": "\\pounds",
  "¥": "\\yen",
  "✗": "\\times",
  "✔": "\\checkmark",
  "ⁿ": "^{n}",
  "«": "\\ll",
  "เ": "\\prime",
  "†": "\\dagger",
  "│": "\\mid",
  "\$": "\\\$",
  "#": "\\#",
  "℃": "\\text{\\textdegree C}",
  "℉": "\\text{\\textdegree F}",
  "█": "\\blacksquare",
  "℧": "\\mho",
  "ⅇ": "\\text{e}",
  "ɼ": "r",
  "‡": "\\ddagger",
  "ἱ": "i",
  "ϒ": "\\Upsilon",
  "𝛿": "\\delta",
  "˳": "\\cdot",
  "ѳ": "\\theta",
  "𝜙": "\\phi",
  "П": "\\prod",
  "о": "o",
  "ђ": "\\hbar",
  "Ʌ": "\\Lambda",
  "।": "\\mid",
  "€": "\\euro",
  "ῡ": "\\bar{u}",
  "φ": "\\varphi",
  "ȼ": "c",
  "𝞮": "\\epsilon",
  "Χ": "\\mathsf{X}",
  "ₙ": "_{n}",
};

// ---- allMathSymbolsByChar ----

final Map<String, String> _allMathSymbolsByChar = {
  "&#xA0;": "\\textrm{ }",
  "&#x2203;": "\\exists",
  "&#x2200;": "\\forall",
  "&#x21D4;": "\\iff",
  "&#x21D2;": "=>",
  "&#xAC;": "\\neg",
  "&#x2124;": "\\mathbb{Z}",
  "&#x211D;": "\\mathbb{R}",
  "&#x211A;": "\\mathbb{Q}",
  "&#x2115;": "\\mathbb{N}",
  "&#x2102;": "CC",
  "&#x25A1;": "\\square",
  "&#x22C4;": "\\diamond",
  "&#x25B3;": "\\triangle",
  "&#x2322;": "\\frown",
  "&#x2220;": "\\angle",
  "&#x22F1;": "\\ddots",
  "&#x22EE;": "\\vdots",
  "&#x2235;": "\\because",
  "&#x2234;": "\\therefore",
  "&#x2135;": "\\aleph",
  "&#x2205;": "\\oslash",
  "&#xB1;": "\\pm",
  "&#x2207;": "\\nabla",
  "&#x2202;": "\\partial",
  "&#x222E;": "\\oint",
  "&#x222B;": "\\int",
  "&#x22C3;": "\\cup",
  "&#x222A;": "\\cup",
  "&#x22C2;": "\\cap",
  "&#x2229;": "\\cap",
  "&#x22C1;": "\\vee",
  "&#x2228;": "\\vee",
  "&#x22C0;": "\\wedge",
  "&#x2227;": "\\wedge",
  "&#x220F;": "\\prod",
  "&#x2211;": "\\sum",
  "&#x2299;": "\\bigodot",
  "&#x2297;": "\\bigoplus",
  "&#x2295;": "o+",
  "&#x2218;": "@",
  "&#x22C8;": "\\bowtie",
  "&#x22CA;": "\\rtimes",
  "&#x22C9;": "\\ltimes",
  "&#xF7;": "\\div",
  "&#xD7;": "\\times",
  "\\": "\\backslash",
  "&#x22C6;": "\\star",
  "&#x2217;": "\\star",
  "&#x22C5;": "\\cdot",
  "&#x3A9;": "\\Omega",
  "&#x3C9;": "\\omega",
  "&#x3A8;": "\\Psi",
  "&#x3C8;": "\\psi",
  "&#x3C7;": "\\chi",
  "&#x3C6;": "\\varphi",
  "&#x3A6;": "\\Phi",
  "&#x3D5;": "\\phi",
  "&#x3C5;": "\\upsilon",
  "&#x3C4;": "\\tau",
  "&#x3A3;": "\\Sigma",
  "&#x3C3;": "\\sigma",
  "&#x3C1;": "\\rho",
  "&#x3A0;": "\\Pi",
  "&#x3C0;": "\\pi",
  "&#x39E;": "\\Xi",
  "&#x3BE;": "\\xi",
  "&#x3BD;": "\\nu",
  "&#x3BC;": "\\mu",
  "&#x39B;": "\\Lambda",
  "&#x3BB;": "\\lambda",
  "&#x3BA;": "\\kappa",
  "&#x3B9;": "\\iota",
  "&#x3D1;": "\\vartheta",
  "&#x398;": "\\Theta",
  "&#x3B8;": "\\theta",
  "&#x3B7;": "\\eta",
  "&#x3B6;": "\\zeta",
  "&#x25B;": "\\varepsilon",
  "&#x3B5;": "\\epsilon",
  "&#x394;": "\\Delta",
  "&#x3B4;": "\\delta",
  "&#x393;": "\\Gamma",
  "&#x3B3;": "\\gamma",
  "&#x3B2;": "\\beta",
  "&#x3B1;": "\\alpha",
  "&#x221E;": "\\infty",
  "\u202C": "\\text{\\textdir TRT}",
  "\u200E": "\\text{\\textdir LTR}",
};

// ---- allMathSymbolsByGlyph ----

final Map<String, String> _allMathSymbolsByGlyph = {
  " ": "\\textrm{ }",
  "⁡": "",
  "⁢": "",
  "⁣": "",
  "⁤": "",
  "∃": "\\exists",
  "∀": "\\forall",
  "⇔": "\\iff",
  "⇒": "\\Rightarrow",
  "¬": "\\neg",
  "□": "\\square",
  "⋄": "\\diamond",
  "△": "\\triangle",
  "⌢": "\\frown",
  "∠": "\\angle",
  "⋱": "\\ddots",
  "⋮": "\\vdots",
  "∵": "\\because",
  "∴": "\\therefore",
  "ℵ": "\\aleph",
  "∅": "\\emptyset",
  "±": "\\pm",
  "∇": "\\nabla",
  "∂": "\\partial",
  "∮": "\\oint",
  "∫": "\\int",
  "⋃": "\\cup",
  "∪": "\\cup",
  "⋂": "\\cap",
  "∩": "\\cap",
  "⋁": "\\vee",
  "∨": "\\vee",
  "⋀": "\\wedge",
  "∧": "\\wedge",
  "∏": "\\prod",
  "∑": "\\sum",
  "⊙": "\\bigodot",
  "⊗": "\\bigoplus",
  "⊕": "o+",
  "∘": "@",
  "⋈": "\\bowtie",
  "⋊": "\\rtimes",
  "⋉": "\\ltimes",
  "÷": "\\div",
  "×": "\\times",
  "\\": "\\backslash",
  "⋆": "\\star",
  "∗": "\\star",
  "⋅": "\\cdot",
  "Ω": "\\Omega",
  "ω": "\\omega",
  "Ψ": "\\Psi",
  "ψ": "\\psi",
  "χ": "\\chi",
  "φ": "\\varphi",
  "Φ": "\\Phi",
  "ϕ": "\\phi",
  "υ": "\\upsilon",
  "τ": "\\tau",
  "Σ": "\\Sigma",
  "σ": "\\sigma",
  "ρ": "\\rho",
  "Π": "\\Pi",
  "π": "\\pi",
  "Ξ": "\\Xi",
  "ξ": "\\xi",
  "ν": "\\nu",
  "μ": "\\mu",
  "Λ": "\\Lambda",
  "λ": "\\lambda",
  "κ": "\\kappa",
  "ι": "\\iota",
  "ϑ": "\\vartheta",
  "Θ": "\\Theta",
  "θ": "\\theta",
  "η": "\\eta",
  "ζ": "\\zeta",
  "ɛ": "\\varepsilon",
  "ε": "\\epsilon",
  "Δ": "\\Delta",
  "δ": "\\delta",
  "Γ": "\\Gamma",
  "γ": "\\gamma",
  "β": "\\beta",
  "α": "\\alpha",
  "∞": "\\infty",
  "ϵ": "\\epsilon",
  "µ": "\\mu",
  "²": "^{2}",
  "ı": "\\imath",
  "∎": "\\blacksquare",
  "ม": "\\mathbf{m}",
  "Ω": "\\Omega",
  "⟲": "\\circlearrowleft",
  "⟳": "\\circlearrowright",
  "त": " ",
  "¥": "\\yen",
  "⁽": "^{(}",
  "⁾": "^{)}",
  "ß": "\\ss",
  "Ћ": "\\hbar",
  "⦵": "\\ominus",
  "⊿": "\\bigtriangleup",
  "↛'": "\\nrightarrow",
  "†": "\\dagger",
  "เ": "\\prime",
  "白": " ",
  "⿱": " ",
  "ℸ": "\\wp",
  "퓰": " ",
  "ⁿ": "^{n}",
  "✔": "\\checkmark",
  "✗": "\\times",
  "½": "\\dfrac{1}{2}",
  "Ө": "\\theta",
  "✓": "\\checkmark",
  "⟩": "\\rangle",
  "⟨": "\\langle",
  "〈": "\\langle",
  "¼": "\\dfrac{1}{4}",
  "…": "\\ldots",
  "ℏ": "\\hbar",
  "ℜ": "\\mathfrak{R}",
  "Ѳ": "\\theta",
  "Ø": "\\emptyset",
  "ϱ": "\\varrho",
  "ф": "\\phi",
  "T": "T",
  "∙": "\\cdot",
  "Ρ": "P",
  "ᐁ": "\\nabla",
  "ƞ": "\\eta",
  "ɣ": "\\gamma",
  "ћ": "\\hbar",
  "Ɛ": "\\varepsilon",
  "ⅅ": "\\_{D}",
  "𝜆": "\\lambda",
  "〗": "\\rangle",
  "〖": "\\langle",
  ";": ";",
  "𝑥": "x",
  "𝑦": "y",
  "𝑧": "z",
  "𝑖": "i",
  "𝑗": "j",
  "𝑘": "k",
  "𝑚": "m",
  "𝑒": "e",
  "𝑟": "r",
  "ɳ": "\\eta",
  "𝛽": "\\beta",
  "⍵": "\\omega",
  "℘": "\\wp",
  "𝜋": "\\pi",
  "Є": "\\epsilon",
  "є": "\\epsilon",
  "𝜀": "\\epsilon",
  "п": "\\pi",
  "Ν": "\\nu",
  "ɵ": "\\theta",
  "𝜓": "\\psi",
  "ϴ": "\\theta",
  "ɸ": "\\phi",
  "Ӷ": "\\Gamma",
  "ɭ": "\\ell",
  "ʋ": "\\upsilon",
  "𝛟": "\\varphi",
  "⍬": "\\theta",
  "Ф": "\\Phi",
  "𝜑": "\\varphi",
  "ⅈ": "i",
  "ο": "o",
  "ơ": "o",
  "ƒ": "f",
  "⍴": "\\rho",
  "🇽": "x",
  "𝑝": "p",
  "𝑞": "q",
  "𝑠": "s",
  "𝑡": "t",
  "𝑢": "u",
  "𝑣": "v",
  "𝑤": "w",
  "𝑎": "a",
  "𝑏": "b",
  "𝑐": "c",
  "𝑑": "d",
  "𝑓": "f",
  "𝑔": "g",
  "𝑙": "l",
  "𝑛": "n",
  "𝑜": "o",
  "𝔀": "w",
  "𝚟": "v",
  "ṁ": "m",
  "൦": "\\circ",
  "┴": "\\perp",
  "✕": "\\times",
  "∣": "\\mid",
  "Փ": "\\Phi",
  "⎜": "\\mid",
  "ħ": "\\hbar",
  "ፈ": " ",
  "⦨": "\\llbracket",
  "ế": "\\hat{e}",
  "¢": "\\cent",
  "⤹": "\\downarrow",
  "⤸": "\\downarrow",
  "⤷": "\\Rsh",
  "⤶": "\\Lsh",
  "⤵": "\\downarrow",
  "⤴": "\\uparrow",
  "⤳": "\\rightarrow",
  "|": "\\mid",
  "⎥": "\\mid",
  "♥": "\\heartsuit",
  "О": "0",
  "Υ": "Y",
  "х": "x",
  "𝓏": "z",
  "𝓎": "y",
  "𝓍": "x",
  "р": "p",
  "а": "a",
  "£": "\\pounds",
  "m": "m",
  "𝚵": "\\Xi",
  "⓪": "\\textcircled{0}",
  "①": "\\textcircled{1}",
  "②": "\\textcircled{2}",
  "③": "\\textcircled{3}",
  "④": "\\textcircled{4}",
  "⑤": "\\textcircled{5}",
  "⑥": "\\textcircled{6}",
  "⑦": "\\textcircled{7}",
  "⑧": "\\textcircled{8}",
  "⑨": "\\textcircled{9}",
  "⑩": "\\textcircled{10}",
  "⑪": "\\textcircled{11}",
  "⑫": "\\textcircled{12}",
  "⑬": "\\textcircled{13}",
  "⑭": "\\textcircled{14}",
  "⑮": "\\textcircled{15}",
  "⑯": "\\textcircled{16}",
  "⑰": "\\textcircled{17}",
  "⑱": "\\textcircled{18}",
  "⑲": "\\textcircled{19}",
  "⑳": "\\textcircled{20}",
  "㉑": "\\textcircled{21}",
  "㉒": "\\textcircled{22}",
  "㉓": "\\textcircled{23}",
  "㉔": "\\textcircled{24}",
  "㉕": "\\textcircled{25}",
  "㉖": "\\textcircled{26}",
  "㉗": "\\textcircled{27}",
  "㉘": "\\textcircled{28}",
  "㉙": "\\textcircled{29}",
  "㉚": "\\textcircled{30}",
  "㉛": "\\textcircled{31}",
  "㉜": "\\textcircled{32}",
  "㉝": "\\textcircled{33}",
  "㉞": "\\textcircled{34}",
  "㉟": "\\textcircled{35}",
  "㊱": "\\textcircled{36}",
  "㊲": "\\textcircled{37}",
  "㊳": "\\textcircled{38}",
  "㊴": "\\textcircled{39}",
  "㊵": "\\textcircled{40}",
  "㊶": "\\textcircled{41}",
  "㊷": "\\textcircled{42}",
  "㊸": "\\textcircled{43}",
  "㊹": "\\textcircled{44}",
  "㊺": "\\textcircled{45}",
  "㊻": "\\textcircled{46}",
  "㊼": "\\textcircled{47}",
  "㊽": "\\textcircled{48}",
  "㊾": "\\textcircled{49}",
  "㊿": "\\textcircled{50}",
  "&": "\\&",
  "‖": "\\parallel",
  "%": "\\%",
  "“": "\\text{``}",
  "\$": "\\\$",
  "#": "\\#",
  "℃": "\\text{\\textdegree C}",
  "℉": "\\text{\\textdegree F}",
  "█": "\\blacksquare",
  "℧": "\\mho",
  "⌋": "\\rfloor",
  "⌊": "\\lfloor",
  "⌉": "\\rceil",
  "⌈": "\\lceil",
  "ℇ": "\\varepsilon",
  "ⅇ": "\\text{e}",
  "ɼ": "r",
  "↛": "\\nrightarrow",
  "ˆ": "\\hat{}",
  "‾": "\\overline",
  "→": "\\rightarrow",
  "‡": "\\ddagger",
  "・": "\\cdot",
  "▱": "\\square",
  "∆": "\\Delta",
  "ἱ": "i",
  "∡": "\\angle",
  "ϒ": "\\Upsilon",
  "↓": "\\downarrow",
  "↑": "\\uparrow",
  "»": "\\gg",
  "⊤": "\\top",
  "⧸": "/",
  "𝛿": "\\delta",
  "˳": "\\cdot",
  "։": ":",
  "⦪": "\\measuredangle",
  "⦩": "\\measuredangle",
  "⦫": "\\measuredangle",
  "⦁": "\\cdot",
  "ѳ": "\\theta",
  "⦢": "\\measuredangle",
  "¸": ",",
  "⎻": "\\overline",
  "⟦": "\\llbracket",
  "𝜙": "\\phi",
  "П": "\\prod",
  "о": "o",
  "≈": "\\approx",
  "≤": "\\leq",
  "ђ": "\\hbar",
  "Ʌ": "\\Lambda",
  "土": "\\pm",
  "⎼": "-",
  "十": "+",
  "≠": "\\neq",
  "←": "\\leftarrow",
  "।": "\\mid",
  "€": "\\euro",
  "˘": " ",
  "ῡ": "\\bar{u}",
  "∥": "\\parallel",
  "↔": "\\leftrightarrow",
  "√": "\\sqrt{}",
  "ȼ": "c",
  "𝞮": "\\epsilon",
  "·": "\\cdot",
  "⦬": "\\measuredangle",
  "⦮": "\\measuredangle",
  "⦭": "\\measuredangle",
  "«": "\\ll",
  "Χ": "\\mathsf{X}",
  "│": "\\mid",
  "〉": "\\rangle",
  "ₙ": "_{n}",
  "▫": "\\square",
  "●": "\\circle",
  "”": "\\\"",
};

// ---- mathNumberByGlyph ----

final Map<String, String> _mathNumberByGlyph = {
  "₀": "_{0}",
  "₁": "_{1}",
  "₂": "_{2}",
  "₃": "_{3}",
  "₄": "_{4}",
  "₅": "_{5}",
  "₆": "_{6}",
  "₇": "_{7}",
  "₈": "_{8}",
  "₉": "_{9}",
  "⁰": "^{0}",
  "¹": "^{1}",
  "²": "^{2}",
  "³": "^{3}",
  "⁴": "^{4}",
  "⁵": "^{5}",
  "⁶": "^{6}",
  "⁷": "^{7}",
  "⁸": "^{8}",
  "⁹": "^{9}",
  "ⁿ": "^{n}",
  "ₙ": "_{n}",
  "⓪": "\\textcircled{0}",
  "①": "\\textcircled{1}",
  "②": "\\textcircled{2}",
  "③": "\\textcircled{3}",
  "④": "\\textcircled{4}",
  "⑤": "\\textcircled{5}",
  "⑥": "\\textcircled{6}",
  "⑦": "\\textcircled{7}",
  "⑧": "\\textcircled{8}",
  "⑨": "\\textcircled{9}",
  "⑩": "\\textcircled{10}",
  "⑪": "\\textcircled{11}",
  "⑫": "\\textcircled{12}",
  "⑬": "\\textcircled{13}",
  "⑭": "\\textcircled{14}",
  "⑮": "\\textcircled{15}",
  "⑯": "\\textcircled{16}",
  "⑰": "\\textcircled{17}",
  "⑱": "\\textcircled{18}",
  "⑲": "\\textcircled{19}",
  "⑳": "\\textcircled{20}",
  "㉑": "\\textcircled{21}",
  "㉒": "\\textcircled{22}",
  "㉓": "\\textcircled{23}",
  "㉔": "\\textcircled{24}",
  "㉕": "\\textcircled{25}",
  "㉖": "\\textcircled{26}",
  "㉗": "\\textcircled{27}",
  "㉘": "\\textcircled{28}",
  "㉙": "\\textcircled{29}",
  "㉚": "\\textcircled{30}",
  "㉛": "\\textcircled{31}",
  "㉜": "\\textcircled{32}",
  "㉝": "\\textcircled{33}",
  "㉞": "\\textcircled{34}",
  "㉟": "\\textcircled{35}",
  "㊱": "\\textcircled{36}",
  "㊲": "\\textcircled{37}",
  "㊳": "\\textcircled{38}",
  "㊴": "\\textcircled{39}",
  "㊵": "\\textcircled{40}",
  "㊶": "\\textcircled{41}",
  "㊷": "\\textcircled{42}",
  "㊸": "\\textcircled{43}",
  "㊹": "\\textcircled{44}",
  "㊺": "\\textcircled{45}",
  "㊻": "\\textcircled{46}",
  "㊼": "\\textcircled{47}",
  "㊽": "\\textcircled{48}",
  "㊾": "\\textcircled{49}",
  "㊿": "\\textcircled{50}",
  "½": "\\dfrac{1}{2}",
  "⅓": "\\dfrac{1}{3}",
  "⅔": "\\dfrac{2}{3}",
  "¼": "\\dfrac{1}{4}",
  "¾": "\\dfrac{3}{4}",
  "⅕": "\\dfrac{1}{5}",
  "⅖": "\\dfrac{2}{5}",
  "⅗": "\\dfrac{3}{5}",
  "⅘": "\\dfrac{4}{5}",
  "⅙": "\\dfrac{1}{6}",
  "⅚": "\\dfrac{5}{6}",
  "⅐": "\\dfrac{1}{7}",
  "⅛": "\\dfrac{1}{8}",
  "⅜": "\\dfrac{3}{8}",
  "⅝": "\\dfrac{5}{8}",
  "⅞": "\\dfrac{7}{8}",
  "⅑": "\\dfrac{1}{9}",
  "⅒": "\\dfrac{1}{10}",
};

// ---- vowelsWithAccents ----

final Map<String, List<String>> _vowelsWithAccents = {
  "á": <String>["a", "´"],
  "à": <String>["a", "`"],
  "â": <String>["a", "^"],
  "ã": <String>["a", "~"],
  "ä": <String>["a", "¨"],
  "å": <String>["a", "˚"],
  "ą": <String>["a", "˙"],
  "ă": <String>["a", "˘"],
  "ǎ": <String>["a", "ˇ"],
  "ǟ": <String>["a", "ˆ"],
  "ǻ": <String>["a", "˙"],
  "ǡ": <String>["a", "-"],
  "ā": <String>["a", "-"],
  "é": <String>["e", "´"],
  "è": <String>["e", "`"],
  "ê": <String>["e", "^"],
  "ë": <String>["e", "¨"],
  "ę": <String>["e", "˙"],
  "ě": <String>["e", "ˇ"],
  "ȇ": <String>["i", "^"],
  "ё": <String>["e", "¨"],
  "ē": <String>["e", "-"],
  "í": <String>["i", "´"],
  "ì": <String>["i", "`"],
  "î": <String>["i", "^"],
  "ï": <String>["i", "¨"],
  "į": <String>["i", "˙"],
  "ǐ": <String>["i", "ˇ"],
  "ȉ": <String>["i", "`"],
  "ȋ": <String>["i", "¨"],
  "ī": <String>["i", "-"],
  "ó": <String>["o", "´"],
  "ò": <String>["o", "`"],
  "ô": <String>["o", "^"],
  "õ": <String>["o", "~"],
  "ö": <String>["o", "¨"],
  "ő": <String>["o", "˝"],
  "ǒ": <String>["o", "ˇ"],
  "ȍ": <String>["o", "`"],
  "ȏ": <String>["o", "¨"],
  "ȫ": <String>["o", "˘"],
  "ȭ": <String>["o", "˝"],
  "ȯ": <String>["o", "˙"],
  "ō": <String>["o", "-"],
  "ú": <String>["u", "´"],
  "ù": <String>["u", "`"],
  "û": <String>["u", "^"],
  "ü": <String>["u", "¨"],
  "ű": <String>["u", "˝"],
  "ǔ": <String>["u", "ˇ"],
  "ǖ": <String>["u", "¨"],
  "ǘ": <String>["u", "¨"],
  "ǚ": <String>["u", "¨"],
  "ǜ": <String>["u", "¨"],
  "ȕ": <String>["u", "`"],
  "ȗ": <String>["u", "¨"],
  "ū": <String>["u", "-"],
  "ý": <String>["y", "´"],
  "ỳ": <String>["y", "`"],
  "ŷ": <String>["y", "^"],
  "ÿ": <String>["y", "¨"],
  "ȳ": <String>["y", "-"],
  "Á": <String>["A", "´"],
  "À": <String>["A", "`"],
  "Â": <String>["A", "^"],
  "Ã": <String>["A", "~"],
  "Ä": <String>["A", "¨"],
  "Å": <String>["A", "˚"],
  "Å": <String>["A", "˚"],
  "Ȧ": <String>["A", "˙"],
  "Ă": <String>["A", "˘"],
  "Ǎ": <String>["A", "ˇ"],
  "Ǟ": <String>["A", "˝"],
  "Ǻ": <String>["A", "˚"],
  "Ǡ": <String>["A", "-"],
  "Ā": <String>["A", "-"],
  "É": <String>["E", "´"],
  "È": <String>["E", "`"],
  "Ė": <String>["E", "˙"],
  "Ê": <String>["E", "^"],
  "Ë": <String>["E", "¨"],
  "Ě": <String>["E", "ˇ"],
  "Ȅ": <String>["E", "`"],
  "Ȇ": <String>["E", "¨"],
  "Ē": <String>["E", "-"],
  "Í": <String>["I", "´"],
  "Ì": <String>["I", "`"],
  "Î": <String>["I", "^"],
  "Ï": <String>["I", "¨"],
  "Ĭ": <String>["I", "˘"],
  "Ǐ": <String>["I", "ˇ"],
  "Ȉ": <String>["I", "`"],
  "Ȋ": <String>["I", "¨"],
  "Ī": <String>["I", "-"],
  "Ó": <String>["O", "´"],
  "Ò": <String>["O", "`"],
  "Ô": <String>["O", "^"],
  "Õ": <String>["O", "~"],
  "Ö": <String>["O", "¨"],
  "Ő": <String>["O", "˝"],
  "Ǒ": <String>["O", "ˇ"],
  "Ȍ": <String>["O", "`"],
  "Ȏ": <String>["O", "¨"],
  "Ȫ": <String>["O", "˘"],
  "Ȭ": <String>["O", "˝"],
  "Ȯ": <String>["O", "˙"],
  "Ō": <String>["O", "-"],
  "Ú": <String>["U", "´"],
  "Ù": <String>["U", "`"],
  "Û": <String>["U", "^"],
  "Ü": <String>["U", "¨"],
  "Ű": <String>["U", "˝"],
  "Ǔ": <String>["U", "ˇ"],
  "Ǖ": <String>["U", "¨"],
  "Ȕ": <String>["U", "`"],
  "Ȗ": <String>["U", "¨"],
  "Ū": <String>["U", "-"],
  "Ý": <String>["Y", "´"],
  "Ỳ": <String>["Y", "`"],
  "Ŷ": <String>["Y", "^"],
  "Ÿ": <String>["Y", "¨"],
  "Ȳ": <String>["Y", "-"],
  "ñ": <String>["n", "~"],
  "Ñ": <String>["N", "~"],
  "ç": <String>["c", "˙"],
  "Ç": <String>["C", "˙"],
  "ṽ": <String>["v", "~"],
  "Ṽ": <String>["V", "~"],
  "ĵ": <String>["j", "^"],
  "Ĵ": <String>["J", "^"],
  "ź": <String>["z", "´"],
  "Ź": <String>["Z", "´"],
  "Ż": <String>["Z", "^"],
  "ż": <String>["z", "^"],
  "Ž": <String>["Z", "ˇ"],
  "ž": <String>["z", "ˇ"],
  "ẑ": <String>["z", "ˆ"],
};

// ---- accentToLTXCmd ----

final Map<String, String> _accentToLTXCmd = {
  "´": "acute",
  "`": "grave",
  "^": "hat",
  "~": "tilde",
  "¨": "ddot",
  "˚": "mathring",
  "˘": "breve",
  "ˇ": "check",
  "˝": "H",
  "˙": "dot",
  "-": "bar",
  "ˆ": "hat",
  "˜": "tilde",
};

// ---- specialFontChars ----

final Map<String, List<String>> _specialFontChars = {
  "𝐀": <String>["A", "mathbf"],
  "𝐁": <String>["B", "mathbf"],
  "𝐂": <String>["C", "mathbf"],
  "𝐃": <String>["D", "mathbf"],
  "𝐄": <String>["E", "mathbf"],
  "Ε": <String>["E", "mathbf"],
  "𝐅": <String>["F", "mathbf"],
  "𝐆": <String>["G", "mathbf"],
  "𝐇": <String>["H", "mathbf"],
  "𝐈": <String>["I", "mathbf"],
  "𝐉": <String>["J", "mathbf"],
  "𝐊": <String>["K", "mathbf"],
  "𝐋": <String>["L", "mathbf"],
  "𝐌": <String>["M", "mathbf"],
  "𝐍": <String>["N", "mathbf"],
  "𝐎": <String>["O", "mathbf"],
  "𝐏": <String>["P", "mathbf"],
  "𝐐": <String>["Q", "mathbf"],
  "𝐑": <String>["R", "mathbf"],
  "𝐒": <String>["S", "mathbf"],
  "𝐓": <String>["T", "mathbf"],
  "𝐔": <String>["U", "mathbf"],
  "𝐕": <String>["V", "mathbf"],
  "𝐖": <String>["W", "mathbf"],
  "𝐗": <String>["X", "mathbf"],
  "𝞆": <String>["X", "mathbf"],
  "𝐘": <String>["Y", "mathbf"],
  "𝐙": <String>["Z", "mathbf"],
  "𝟎": <String>["0", "mathbf"],
  "𝟏": <String>["1", "mathbf"],
  "𝟐": <String>["2", "mathbf"],
  "𝟑": <String>["3", "mathbf"],
  "𝟒": <String>["4", "mathbf"],
  "𝟓": <String>["5", "mathbf"],
  "𝟔": <String>["6", "mathbf"],
  "𝟕": <String>["7", "mathbf"],
  "𝟖": <String>["8", "mathbf"],
  "𝟗": <String>["9", "mathbf"],
  "𝐴": <String>["A", "mathit"],
  "𝐵": <String>["B", "mathit"],
  "𝐶": <String>["C", "mathit"],
  "𝐷": <String>["D", "mathit"],
  "𝐸": <String>["E", "mathit"],
  "𝐹": <String>["F", "mathit"],
  "𝐺": <String>["G", "mathit"],
  "𝐻": <String>["H", "mathit"],
  "𝐼": <String>["I", "mathit"],
  "Ι": <String>["I", "mathit"],
  "𝐽": <String>["J", "mathit"],
  "𝐾": <String>["K", "mathit"],
  "𝐿": <String>["L", "mathit"],
  "𝑀": <String>["M", "mathit"],
  "𝑁": <String>["N", "mathit"],
  "𝑂": <String>["O", "mathit"],
  "𝑃": <String>["P", "mathit"],
  "𝑄": <String>["Q", "mathit"],
  "𝑅": <String>["R", "mathit"],
  "𝑆": <String>["S", "mathit"],
  "𝑇": <String>["T", "mathit"],
  "𝑈": <String>["U", "mathit"],
  "𝑉": <String>["V", "mathit"],
  "𝑊": <String>["W", "mathit"],
  "𝑋": <String>["X", "mathit"],
  "𝑌": <String>["Y", "mathit"],
  "𝑍": <String>["Z", "mathit"],
  "𝔸": <String>["A", "mathbb"],
  "𝔹": <String>["B", "mathbb"],
  "ℂ": <String>["C", "mathbb"],
  "𝔻": <String>["D", "mathbb"],
  "𝔼": <String>["E", "mathbb"],
  "𝔽": <String>["F", "mathbb"],
  "𝔾": <String>["G", "mathbb"],
  "ℍ": <String>["H", "mathbb"],
  "𝕀": <String>["I", "mathbb"],
  "𝕁": <String>["J", "mathbb"],
  "𝕂": <String>["K", "mathbb"],
  "𝕃": <String>["L", "mathbb"],
  "𝕄": <String>["M", "mathbb"],
  "ℕ": <String>["N", "mathbb"],
  "𝕆": <String>["O", "mathbb"],
  "ℙ": <String>["P", "mathbb"],
  "ℚ": <String>["Q", "mathbb"],
  "ℝ": <String>["R", "mathbb"],
  "𝕊": <String>["S", "mathbb"],
  "𝕋": <String>["T", "mathbb"],
  "𝕌": <String>["U", "mathbb"],
  "𝕍": <String>["V", "mathbb"],
  "𝕎": <String>["W", "mathbb"],
  "𝕏": <String>["X", "mathbb"],
  "𝕐": <String>["Y", "mathbb"],
  "ℤ": <String>["Z", "mathbb"],
  "𝟘": <String>["0", "mathbb"],
  "𝟙": <String>["1", "mathbb"],
  "𝟚": <String>["2", "mathbb"],
  "𝟛": <String>["3", "mathbb"],
  "𝟜": <String>["4", "mathbb"],
  "𝟝": <String>["5", "mathbb"],
  "𝟞": <String>["6", "mathbb"],
  "𝟟": <String>["7", "mathbb"],
  "𝟠": <String>["8", "mathbb"],
  "𝟡": <String>["9", "mathbb"],
  "𝒜": <String>["A", "mathcal"],
  "𝓐": <String>["A", "mathcal"],
  "ℬ": <String>["B", "mathcal"],
  "𝒞": <String>["C", "mathcal"],
  "𝒟": <String>["D", "mathcal"],
  "𝓓": <String>["D", "mathcal"],
  "ℰ": <String>["E", "mathcal"],
  "ℱ": <String>["F", "mathcal"],
  "𝓕": <String>["F", "mathcal"],
  "𝒢": <String>["G", "mathcal"],
  "ℋ": <String>["H", "mathcal"],
  "ℐ": <String>["I", "mathcal"],
  "𝒥": <String>["J", "mathcal"],
  "𝒦": <String>["K", "mathcal"],
  "ℒ": <String>["L", "mathcal"],
  "𝓛": <String>["L", "mathcal"],
  "ℳ": <String>["M", "mathcal"],
  "𝒩": <String>["N", "mathcal"],
  "𝒪": <String>["O", "mathcal"],
  "𝓞": <String>["O", "mathcal"],
  "𝒫": <String>["P", "mathcal"],
  "𝒬": <String>["Q", "mathcal"],
  "ℛ": <String>["R", "mathcal"],
  "𝕽": <String>["R", "mathcal"],
  "℟": <String>["R", "mathcal"],
  "𝒮": <String>["S", "mathcal"],
  "𝒯": <String>["T", "mathcal"],
  "𝒰": <String>["U", "mathcal"],
  "𝒱": <String>["V", "mathcal"],
  "𝒲": <String>["W", "mathcal"],
  "𝒳": <String>["X", "mathcal"],
  "𝒴": <String>["Y", "mathcal"],
  "𝒵": <String>["Z", "mathcal"],
  "𝔄": <String>["A", "mathfrak"],
  "𝔅": <String>["B", "mathfrak"],
  "ℭ": <String>["C", "mathfrak"],
  "𝔇": <String>["D", "mathfrak"],
  "𝔈": <String>["E", "mathfrak"],
  "𝔉": <String>["F", "mathfrak"],
  "𝔊": <String>["G", "mathfrak"],
  "ℌ": <String>["H", "mathfrak"],
  "ℑ": <String>["I", "mathfrak"],
  "𝔍": <String>["J", "mathfrak"],
  "𝔎": <String>["K", "mathfrak"],
  "𝔏": <String>["L", "mathfrak"],
  "𝔐": <String>["M", "mathfrak"],
  "𝔑": <String>["N", "mathfrak"],
  "𝔒": <String>["O", "mathfrak"],
  "𝔓": <String>["P", "mathfrak"],
  "𝔔": <String>["Q", "mathfrak"],
  "ℜ": <String>["R", "mathfrak"],
  "𝔖": <String>["S", "mathfrak"],
  "𝔗": <String>["T", "mathfrak"],
  "𝔘": <String>["U", "mathfrak"],
  "𝔙": <String>["V", "mathfrak"],
  "𝔚": <String>["W", "mathfrak"],
  "𝔛": <String>["X", "mathfrak"],
  "𝔜": <String>["Y", "mathfrak"],
  "ℨ": <String>["Z", "mathfrak"],
  "𝖠": <String>["A", "mathsf"],
  "Α": <String>["A", "mathsf"],
  "𝖡": <String>["B", "mathsf"],
  "Β": <String>["B", "mathsf"],
  "𝖢": <String>["C", "mathsf"],
  "𝖣": <String>["D", "mathsf"],
  "𝖤": <String>["E", "mathsf"],
  "𝖥": <String>["F", "mathsf"],
  "𝖦": <String>["G", "mathsf"],
  "𝖧": <String>["H", "mathsf"],
  "𝖨": <String>["I", "mathsf"],
  "𝖩": <String>["J", "mathsf"],
  "ȷ": <String>["J", "mathsf"],
  "𝖪": <String>["K", "mathsf"],
  "Κ": <String>["K", "mathsf"],
  "𝖫": <String>["L", "mathsf"],
  "𝖬": <String>["M", "mathsf"],
  "𝖭": <String>["N", "mathsf"],
  "𝖮": <String>["O", "mathsf"],
  "𝖯": <String>["P", "mathsf"],
  "𝖰": <String>["Q", "mathsf"],
  "𝖱": <String>["R", "mathsf"],
  "𝖲": <String>["S", "mathsf"],
  "𝖳": <String>["T", "mathsf"],
  "𝖴": <String>["U", "mathsf"],
  "𝖵": <String>["V", "mathsf"],
  "𝖶": <String>["W", "mathsf"],
  "𝖷": <String>["X", "mathsf"],
  "Χ": <String>["X", "mathsf"],
  "𝖸": <String>["Y", "mathsf"],
  "𝖹": <String>["Z", "mathsf"],
  "𝚨": <String>["A", "mathtt"],
  "𝚩": <String>["B", "mathtt"],
  "𝚪": <String>["\\Gamma", "mathtt"],
  "𝚫": <String>["\\Delta", "mathtt"],
  "𝚬": <String>["E", "mathtt"],
  "𝚭": <String>["F", "mathtt"],
  "𝚮": <String>["G", "mathtt"],
  "𝚯": <String>["\\Theta", "mathtt"],
  "𝚰": <String>["I", "mathtt"],
  "𝚱": <String>["J", "mathtt"],
  "𝚲": <String>["\\Lambda", "mathtt"],
  "𝚳": <String>["L", "mathtt"],
  "𝚴": <String>["M", "mathtt"],
  "𝚵": <String>["\\Pi", "mathtt"],
  "𝚶": <String>["O", "mathtt"],
  "𝚷": <String>["\\Pi", "mathtt"],
  "𝚸": <String>["Q", "mathtt"],
  "𝚹": <String>["R", "mathtt"],
  "𝚺": <String>["S", "mathtt"],
  "𝚻": <String>["T", "mathtt"],
  "𝚼": <String>["U", "mathtt"],
  "𝚽": <String>["\\Phi", "mathtt"],
  "𝚾": <String>["W", "mathtt"],
  "𝚿": <String>["\\Psi", "mathtt"],
  "𝛀": <String>["\\Omega", "mathtt"],
};

/*
 * --------------------------------------
 *
 *    Internal element tree
 *
 * --------------------------------------
 */

/// Mutable internal representation of a MathML element, mirroring upstream's
/// `MathMLElement` interface (`name`, `value`, `children`, `attributes`).
class _MathMLElement {
  _MathMLElement({
    required this.name,
    this.value = '',
    List<_MathMLElement>? children,
    Map<String, String>? attributes,
  })  : children = children ?? <_MathMLElement>[],
        attributes = attributes ?? <String, String>{};

  final String name;
  final String value;
  final List<_MathMLElement> children;
  final Map<String, String> attributes;

  /// Shallow copy sharing [attributes], replacing the children list.
  _MathMLElement copyWithChildren(List<_MathMLElement> newChildren) =>
      _MathMLElement(
        name: name,
        value: value,
        children: newChildren,
        attributes: attributes,
      );
}

/// Null-object element used when no element is available.
class _VoidMathMLElement extends _MathMLElement {
  _VoidMathMLElement() : super(name: 'void');
}

/*
 * --------------------------------------
 *
 *    Conversion memo
 *
 * --------------------------------------
 */

/// Active memo consulted by [_mathMLElementToLaTeXConverter] during an
/// iterative conversion, or `null` when no conversion is running.
Map<_MathMLElement, String>? _conversionMemo;

Map<_MathMLElement, String>? _setConversionMemo(
    Map<_MathMLElement, String>? memo) {
  final previous = _conversionMemo;
  _conversionMemo = memo;
  return previous;
}

_ToLatexConverter _mathMLElementToLaTeXConverter(_MathMLElement element) {
  final precomputed = _conversionMemo?[element];
  if (precomputed != null) return _PrecomputedConverter(precomputed);
  return _MathMLElementToLatexConverterAdapter(element).toLatexConverter();
}

/*
 * --------------------------------------
 *
 *    Shared helpers
 *
 * --------------------------------------
 */

/// Collapses every run of whitespace into a single space.
String _normalizeWhiteSpaces(String str) => str.replaceAll(RegExp(r'\s+'), ' ');

/// Own-property lookup: distinguishes a missing key from an empty-string value.
String? _ownLookup(Map<String, String> table, String key) =>
    table.containsKey(key) ? table[key] : null;

/// Whether a string attribute value is truthy (present and non-empty).
bool _truthy(String? value) => value != null && value.isNotEmpty;

/// Splits a string into its Unicode code points (like JS `Array.from(str)`).
List<String> _chars(String str) => str.runes.map(String.fromCharCode).toList();

/*
 * --------------------------------------
 *
 *    Wrappers
 *
 * --------------------------------------
 */

class _Wrapper {
  _Wrapper(this._open, this._close);
  final String _open;
  final String _close;
  String wrap(String str) => '$_open$str$_close';
}

/// Wraps a string in LaTeX curly braces.
class _BracketWrapper {
  String wrap(String str) => _Wrapper('{', '}').wrap(str);
}

/// Wraps a string in auto-sizing LaTeX parentheses.
class _ParenthesisWrapper {
  static const String _open = '\\left(';
  static const String _close = '\\right)';

  String wrap(String str) => _Wrapper(_open, _close).wrap(str);

  String wrapIfMoreThanOneChar(String str) {
    if (str.length <= 1) return str;
    return wrap(str);
  }
}

/// MathML fence characters that map to a different LaTeX delimiter.
final Map<String, String> _delimiterTranslations = <String, String>{
  '{': '\\{',
  '}': '\\}',
  for (final glyph in <String>['||', '‖', '∥']) glyph: '\\|',
};

/// Wraps a string in `\left`/`\right` delimiters derived from the given fences.
class _GenericWrapper {
  _GenericWrapper(String open, String close)
      : _open = '\\left${_toLatexDelimiter(open)}',
        _close = '\\right${_toLatexDelimiter(close)}';

  final String _open;
  final String _close;

  String wrap(String str) => _Wrapper(_open, _close).wrap(str);

  static String _toLatexDelimiter(String delimiter) =>
      _delimiterTranslations[delimiter] ?? delimiter;
}

/*
 * --------------------------------------
 *
 *    Joining
 *
 * --------------------------------------
 */

/// Joins strings using a list of separators, one per gap; the last separator is
/// reused when gaps outnumber separators.
class _JoinWithManySeparators {
  _JoinWithManySeparators(this._separators);

  final List<String> _separators;

  static String join(
    List<String> arr,
    List<String> separators, [
    String defaultSeparator = '',
  ]) {
    final effective =
        separators.isNotEmpty ? separators : <String>[defaultSeparator];
    return _JoinWithManySeparators(effective)._join(arr);
  }

  String _join(List<String> arr) {
    final buffer = StringBuffer();
    for (var i = 0; i < arr.length; i++) {
      buffer.write(arr[i]);
      if (i != arr.length - 1) buffer.write(_get(i));
    }
    return buffer.toString();
  }

  String _get(int index) {
    final value = index < _separators.length ? _separators[index] : null;
    if (value == null || value.isEmpty) return _separators.last;
    return value;
  }
}

/*
 * --------------------------------------
 *
 *    Unicode → LaTeX conversion
 *
 * --------------------------------------
 */

/// Converts accents and special characters from UTF-8 to LaTeX math commands.
class _HashUTF8ToLtXConverter {
  static final RegExp _alphanumeric = RegExp(r'[a-z0-9]', caseSensitive: false);

  String convert(String char) {
    if (_alphanumeric.hasMatch(char)) return char;

    final accentEntry = _vowelsWithAccents[char];
    if (accentEntry != null) {
      final lxtCmd = _convertAccentCharToLtX(accentEntry);
      return lxtCmd ?? char;
    }

    final specialChar = _convertSpecialCharToLtX(char);
    return specialChar ?? char;
  }

  String? _convertAccentCharToLtX(List<String> entry) {
    final vowel = entry[0];
    final accent = entry[1];
    final cmd = _accentToLTXCmd[accent];
    if (cmd == null) return null;
    return '\\$cmd{$vowel}';
  }

  String? _convertSpecialCharToLtX(String char) {
    final entry = _specialFontChars[char];
    if (entry == null) return null;
    final letter = entry[0];
    final fontCmd = entry[1];
    return '\\$fontCmd{$letter}';
  }
}

/// Resolves a single identifier value via the symbol tables, falling back to
/// UTF-8 conversion.
class _Character {
  _Character(this._value);
  final String _value;

  static String apply(String value) => _Character(value)._apply();

  String _apply() {
    final byCharacter = _ownLookup(_allMathSymbolsByChar, _value);
    final byGlyph = byCharacter ?? _ownLookup(_allMathSymbolsByGlyph, _value);
    final byNumber = byGlyph ?? _ownLookup(_mathNumberByGlyph, _value);
    return byNumber ?? _HashUTF8ToLtXConverter().convert(_value);
  }
}

/// Resolves a single operator value via the operator tables, falling back to
/// UTF-8 conversion.
class _Operator {
  _Operator(this._value);
  final String _value;

  static String operate(String value) => _Operator(value)._operate();

  String _operate() {
    final byCharacter = _ownLookup(_allMathOperatorsByChar, _value);
    final byGlyph = byCharacter ?? _ownLookup(_allMathOperatorsByGlyph, _value);
    final byNumber = byGlyph ?? _ownLookup(_mathNumberByGlyph, _value);
    return byNumber ?? _HashUTF8ToLtXConverter().convert(_value);
  }
}

/*
 * --------------------------------------
 *
 *    Converter interface and dispatch
 *
 * --------------------------------------
 */

abstract class _ToLatexConverter {
  String convert();
}

class _PrecomputedConverter implements _ToLatexConverter {
  _PrecomputedConverter(this._latex);
  final String _latex;
  @override
  String convert() => _latex;
}

typedef _ConverterFactory = _ToLatexConverter Function(_MathMLElement);

/// Registry mapping each supported MathML tag name to its converter.
final Map<String, _ConverterFactory> _fromMathMLElementToLatexConverter =
    <String, _ConverterFactory>{
  'math': _MathConverter.new,
  'mi': _MI.new,
  'mo': _MO.new,
  'mn': _MN.new,
  'msqrt': _MSqrt.new,
  'mfenced': _MFenced.new,
  'mfrac': _MFrac.new,
  'mroot': _MRoot.new,
  'maction': _MAction.new,
  'menclose': _MEnclose.new,
  'merror': _MError.new,
  'mphantom': _MPhantom.new,
  'msup': _MSup.new,
  'msub': _MSub.new,
  'msubsup': _MSubsup.new,
  'mmultiscripts': _MMultiscripts.new,
  'mtext': _MText.new,
  'munderover': _MUnderover.new,
  'mtable': _MTable.new,
  'mtr': _MTr.new,
  'mover': _GenericUnderOver.new,
  'munder': _GenericUnderOver.new,
  'mrow': _MRow.new,
  'mspace': _MSpace.new,
  'mpadded': _GenericSpacingWrapper.new,
  'void': _Void.new,
};

class _MathMLElementToLatexConverterAdapter {
  _MathMLElementToLatexConverterAdapter(_MathMLElement? element)
      : _element = element ?? _VoidMathMLElement();

  final _MathMLElement _element;

  _ToLatexConverter toLatexConverter() {
    final factory = _fromMathMLElementToLatexConverter[_element.name] ??
        _GenericSpacingWrapper.new;
    return factory(_element);
  }
}

/// Converts every child and joins the results with single spaces.
List<String> _convertChildren(_MathMLElement element) => element.children
    .map((child) => _mathMLElementToLaTeXConverter(child).convert())
    .toList();

/*
 * --------------------------------------
 *
 *    Leaf and container converters
 *
 * --------------------------------------
 */

/// `<math>` root: converts children, joins with spaces, normalizes whitespace.
class _MathConverter implements _ToLatexConverter {
  _MathConverter(this._element);
  final _MathMLElement _element;

  @override
  String convert() =>
      _normalizeWhiteSpaces(_convertChildren(_element).join(' '));
}

class _MI implements _ToLatexConverter {
  _MI(this._element);
  final _MathMLElement _element;
  final _HashUTF8ToLtXConverter _utf8Converter = _HashUTF8ToLtXConverter();

  @override
  String convert() {
    final normalizedValue = _normalizeWhiteSpaces(_element.value);
    if (normalizedValue == ' ') return _Character.apply(normalizedValue);

    final trimmedValue = normalizedValue.trim();
    final convertedChar = _Character.apply(trimmedValue);
    final parsedChar = _utf8Converter.convert(convertedChar);
    if (parsedChar != convertedChar) return parsedChar;

    return _wrapInMathVariant(
      convertedChar,
      _element.attributes['mathvariant'],
    );
  }

  String _wrapInMathVariant(String value, String? mathVariant) {
    switch (mathVariant) {
      case 'bold':
        return '\\mathbf{$value}';
      case 'italic':
        return '\\mathit{$value}';
      case 'bold-italic':
        return '\\mathbf{\\mathit{$value}}';
      case 'double-struck':
        return '\\mathbb{$value}';
      case 'bold-fraktur':
        return '\\mathbf{\\mathfrak{$value}}';
      case 'script':
        return '\\mathcal{$value}';
      case 'bold-script':
        return '\\mathbf{\\mathcal{$value}}';
      case 'fraktur':
        return '\\mathfrak{$value}';
      case 'sans-serif':
        return '\\mathsf{$value}';
      case 'bold-sans-serif':
        return '\\mathbf{\\mathsf{$value}}';
      case 'sans-serif-italic':
        return '\\mathsf{\\mathit{$value}}';
      case 'sans-serif-bold-italic':
        return '\\mathbf{\\mathsf{\\mathit{$value}}}';
      case 'monospace':
        return '\\mathtt{$value}';
      default:
        return value;
    }
  }
}

class _MO implements _ToLatexConverter {
  _MO(this._element);
  final _MathMLElement _element;

  @override
  String convert() =>
      _Operator.operate(_normalizeWhiteSpaces(_element.value).trim());
}

class _MN implements _ToLatexConverter {
  _MN(this._element);
  final _MathMLElement _element;

  @override
  String convert() {
    final normalizedValue = _normalizeWhiteSpaces(_element.value).trim();
    final convertedValue = _ownLookup(_mathNumberByGlyph, normalizedValue);
    if (convertedValue != null && convertedValue.isNotEmpty) {
      return convertedValue;
    }
    return normalizedValue;
  }
}

class _MSqrt implements _ToLatexConverter {
  _MSqrt(this._element);
  final _MathMLElement _element;

  @override
  String convert() => '\\sqrt{${_convertChildren(_element).join(' ')}}';
}

/// Joins converted children with separators and wraps them in fences.
class _Vector {
  _Vector(String? open, String? close, this.separators, this.defaultSeparator)
      : open = (open == null || open.isEmpty) ? '(' : open,
        close = (close == null || close.isEmpty) ? ')' : close;

  final String open;
  final String close;
  final List<String> separators;
  final String defaultSeparator;

  String apply(List<String> latexContents) {
    final contentWithoutWrapper = _JoinWithManySeparators.join(
      latexContents,
      separators,
      defaultSeparator,
    );
    return _GenericWrapper(open, close).wrap(contentWithoutWrapper);
  }
}

/// Classifies a pair of open/close fences and wraps content in them.
class _Separators {
  _Separators(this.open, this.close);
  final String open;
  final String close;

  String wrap(String str) => _GenericWrapper(open, close).wrap(str);

  bool areParentheses() => _compare('(', ')');
  bool areSquareBrackets() => _compare('[', ']');
  bool areBrackets() => _compare('{', '}');
  bool areDivides() => _compare('|', '|');
  bool areParallels() => open == close && _doubleBarFenceGlyphs.contains(open);
  bool areNotEqual() => open != close;

  bool _compare(String openToCompare, String closeToCompare) =>
      open == openToCompare && close == closeToCompare;
}

/// Renders converted children as a LaTeX matrix environment.
class _Matrix {
  _Matrix(String open, String close) : _separators = _Separators(open, close);

  final _Separators _separators;

  String apply(List<String> latexContents) {
    final command = _command;
    final matrix =
        '\\begin{$command}\n${latexContents.join('')}\n\\end{$command}';
    return command == 'matrix' ? _separators.wrap(matrix) : matrix;
  }

  String get _command {
    if (_separators.areParentheses()) return 'pmatrix';
    if (_separators.areSquareBrackets()) return 'bmatrix';
    if (_separators.areBrackets()) return 'Bmatrix';
    if (_separators.areDivides()) return 'vmatrix';
    if (_separators.areParallels()) return 'Vmatrix';
    if (_separators.areNotEqual()) return 'matrix';
    return 'bmatrix';
  }
}

class _MFenced implements _ToLatexConverter {
  _MFenced(this._element)
      : open = _element.attributes['open'] ?? '',
        close = _element.attributes['close'] ?? '';

  final _MathMLElement _element;
  final String open;
  final String close;

  @override
  String convert() {
    final latexChildren = _convertChildren(_element);
    if (_isThereRelativeOfName(_element.children, 'mtable')) {
      return _Matrix(open, close).apply(latexChildren);
    }
    final separatorsAttr = _element.attributes['separators'];
    final hasSeparatorsAttribute =
        _element.attributes.containsKey('separators');
    final separatorsArray =
        separatorsAttr != null ? _chars(separatorsAttr) : <String>[];
    final defaultSeparator = hasSeparatorsAttribute ? '' : ',';
    return _Vector(open, close, separatorsArray, defaultSeparator)
        .apply(latexChildren);
  }

  bool _isThereRelativeOfName(List<_MathMLElement> elements, String name) {
    final stack = List<_MathMLElement>.from(elements);
    while (stack.isNotEmpty) {
      final element = stack.removeLast();
      if (element.name == name) return true;
      stack.addAll(element.children);
    }
    return false;
  }
}

/*
 * --------------------------------------
 *
 *    Fractions and roots
 *
 * --------------------------------------
 */

/// Approximates the default fraction rule thickness (MathML leaves it open).
const double _defaultRuleThicknessPt = 0.4;
const double _ptPerPx = 0.75;
const List<String> _texLengthUnits = <String>[
  'pt',
  'pc',
  'in',
  'cm',
  'mm',
  'em',
  'ex',
  'bp',
  'dd',
  'cc',
];

/// Interprets an `<mfrac>` `linethickness` attribute as a LaTeX bar thickness.
class _LineThickness {
  _LineThickness(this._raw);
  final String? _raw;

  static final RegExp _valuePattern = RegExp(r'^(-?\d*\.?\d+)\s*([a-z%]*)$');

  String? toLaTeX() {
    final raw = _raw;
    if (raw == null || raw.isEmpty) return null;
    final value = raw.trim().toLowerCase();

    if (value == 'medium') return null;
    if (value == 'thin') return _formatPoints(_defaultRuleThicknessPt * 0.5);
    if (value == 'thick') return _formatPoints(_defaultRuleThicknessPt * 2);

    final match = _valuePattern.firstMatch(value);
    if (match == null) return null;
    final amount = double.parse(match.group(1)!);
    final unit = match.group(2)!;

    if (amount == 0) return '0pt';
    if (unit.isEmpty) {
      return amount == 1
          ? null
          : _formatPoints(amount * _defaultRuleThicknessPt);
    }
    if (unit == 'px') return _formatPoints(amount * _ptPerPx);
    if (unit == '%') {
      return _formatPoints((amount / 100) * _defaultRuleThicknessPt);
    }
    if (_texLengthUnits.contains(unit)) return '${_jsNumber(amount)}$unit';
    return null;
  }

  /// Formats a point value, trimming floating-point noise (e.g. `0.8pt`).
  static String _formatPoints(double valuePt) =>
      '${_jsNumber((valuePt * 10000).round() / 10000)}pt';

  /// Renders a double the way JavaScript's number-to-string does.
  static String _jsNumber(double value) {
    if (value == value.truncateToDouble()) return value.toInt().toString();
    return value.toString();
  }
}

class _MFrac implements _ToLatexConverter {
  _MFrac(this._element);
  final _MathMLElement _element;
  final _ParenthesisWrapper _parenthesisWrapper = _ParenthesisWrapper();

  @override
  String convert() {
    final children = _element.children;
    if (children.length != 2) {
      throw _InvalidNumberOfChildrenError(_element.name, 2, children.length);
    }
    final num = _mathMLElementToLaTeXConverter(children[0]).convert();
    final den = _mathMLElementToLaTeXConverter(children[1]).convert();

    if (_truthy(_element.attributes['bevelled'])) {
      return '${_parenthesisWrapper.wrapIfMoreThanOneChar(num)}'
          '/${_parenthesisWrapper.wrapIfMoreThanOneChar(den)}';
    }
    final thickness =
        _LineThickness(_element.attributes['linethickness']).toLaTeX();
    if (thickness != null) {
      return '\\genfrac{}{}{$thickness}{}{$num}{$den}';
    }
    return '\\frac{$num}{$den}';
  }
}

class _MRoot implements _ToLatexConverter {
  _MRoot(this._element);
  final _MathMLElement _element;

  @override
  String convert() {
    final children = _element.children;
    if (children.length != 2) {
      throw _InvalidNumberOfChildrenError(_element.name, 2, children.length);
    }
    final content = _mathMLElementToLaTeXConverter(children[0]).convert();
    final rootIndex = _mathMLElementToLaTeXConverter(children[1]).convert();
    return '\\sqrt[$rootIndex]{$content}';
  }
}

/*
 * --------------------------------------
 *
 *    Actions, boxes, phantoms, errors
 *
 * --------------------------------------
 */

class _MAction implements _ToLatexConverter {
  _MAction(this._element);
  final _MathMLElement _element;

  @override
  String convert() {
    final children = _element.children;
    final actiontype = _element.attributes['actiontype'];
    if (actiontype == 'toggle' || !_truthy(actiontype)) {
      return children
          .map((child) => _mathMLElementToLaTeXConverter(child).convert())
          .join(' \\Longrightarrow ');
    }
    return _mathMLElementToLaTeXConverter(children.first).convert();
  }
}

class _MEnclose implements _ToLatexConverter {
  _MEnclose(this._element);
  final _MathMLElement _element;

  String get _notation => _element.attributes['notation'] ?? 'longdiv';

  @override
  String convert() {
    final latexJoinedChildren = _convertChildren(_element).join(' ');
    switch (_notation) {
      case 'actuarial':
        return '\\overline{\\left.$latexJoinedChildren\\right|}';
      case 'radical':
        return '\\sqrt{$latexJoinedChildren}';
      case 'box':
      case 'roundedbox':
      case 'circle':
        return '\\boxed{$latexJoinedChildren}';
      case 'left':
        return '\\left|$latexJoinedChildren';
      case 'right':
        return '$latexJoinedChildren\\right|';
      case 'top':
        return '\\overline{$latexJoinedChildren}';
      case 'bottom':
        return '\\underline{$latexJoinedChildren}';
      case 'updiagonalstrike':
        return '\\cancel{$latexJoinedChildren}';
      case 'downdiagonalstrike':
        return '\\bcancel{$latexJoinedChildren}';
      case 'updiagonalarrow':
        return '\\cancelto{}{$latexJoinedChildren}';
      case 'verticalstrike':
      case 'horizontalstrike':
        return '\\hcancel{$latexJoinedChildren}';
      case 'madruwb':
        return '\\underline{$latexJoinedChildren\\right|}';
      case 'phasorangle':
        return '{\\angle \\underline{$latexJoinedChildren}}';
      default:
        return '\\overline{\\left.\\right)$latexJoinedChildren}';
    }
  }
}

class _MError implements _ToLatexConverter {
  _MError(this._element);
  final _MathMLElement _element;

  @override
  String convert() => '\\color{red}{${_convertChildren(_element).join(' ')}}';
}

class _MPhantom implements _ToLatexConverter {
  _MPhantom(this._element);
  // ignore: unused_field
  final _MathMLElement _element;

  @override
  String convert() => '';
}

/*
 * --------------------------------------
 *
 *    Scripts
 *
 * --------------------------------------
 */

/// Parenthesizes a multi-child base and returns its LaTeX.
String _handleBaseChild(_MathMLElement base) {
  final baseChildren = base.children;
  final baseStr = _mathMLElementToLaTeXConverter(base).convert();
  if (baseChildren.length <= 1) return baseStr;
  return _ParenthesisWrapper().wrapIfMoreThanOneChar(baseStr);
}

String _bracketed(_MathMLElement element) =>
    _BracketWrapper().wrap(_mathMLElementToLaTeXConverter(element).convert());

class _MSup implements _ToLatexConverter {
  _MSup(this._element);
  final _MathMLElement _element;

  @override
  String convert() {
    final children = _element.children;
    if (children.length != 2) {
      throw _InvalidNumberOfChildrenError(_element.name, 2, children.length);
    }
    return '${_handleBaseChild(children[0])}^${_bracketed(children[1])}';
  }
}

class _MSub implements _ToLatexConverter {
  _MSub(this._element);
  final _MathMLElement _element;

  @override
  String convert() {
    final children = _element.children;
    if (children.length != 2) {
      throw _InvalidNumberOfChildrenError(_element.name, 2, children.length);
    }
    return '${_handleBaseChild(children[0])}_${_bracketed(children[1])}';
  }
}

class _MSubsup implements _ToLatexConverter {
  _MSubsup(this._element);
  final _MathMLElement _element;

  @override
  String convert() {
    final children = _element.children;
    if (children.length != 3) {
      throw _InvalidNumberOfChildrenError(_element.name, 3, children.length);
    }
    return '${_handleBaseChild(children[0])}_${_bracketed(children[1])}'
        '^${_bracketed(children[2])}';
  }
}

class _MMultiscripts implements _ToLatexConverter {
  _MMultiscripts(this._element);
  final _MathMLElement _element;

  @override
  String convert() {
    final children = _element.children;
    if (children.isEmpty) {
      throw _InvalidNumberOfChildrenError(_element.name, 1, 0, 'at least');
    }
    final base = _baseLatex(children[0]);
    final scripts = _splitScripts(children.sublist(1));
    return _pairsLatex(scripts.prescripts, true) +
        base +
        _pairsLatex(scripts.postscripts, false);
  }

  String _baseLatex(_MathMLElement base) {
    final latex = _mathMLElementToLaTeXConverter(base).convert();
    if (latex.isEmpty) return '{}';
    return latex.length == 1 ? latex : '{$latex}';
  }

  ({List<_ScriptPair> prescripts, List<_ScriptPair> postscripts}) _splitScripts(
      List<_MathMLElement> scripts) {
    final markerIndex = scripts.indexWhere((c) => c.name == 'mprescripts');
    final postElements =
        markerIndex == -1 ? scripts : scripts.sublist(0, markerIndex);
    final preElements = markerIndex == -1
        ? <_MathMLElement>[]
        : scripts.sublist(markerIndex + 1);
    return (
      prescripts: _toPairs(preElements),
      postscripts: _toPairs(postElements),
    );
  }

  List<_ScriptPair> _toPairs(List<_MathMLElement> elements) {
    final pairs = <_ScriptPair>[];
    for (var i = 0; i < elements.length; i += 2) {
      pairs.add(_ScriptPair(
        sub: _scriptLatex(i < elements.length ? elements[i] : null),
        sup: _scriptLatex(i + 1 < elements.length ? elements[i + 1] : null),
      ));
    }
    return pairs;
  }

  String _scriptLatex(_MathMLElement? element) {
    if (element == null || element.name == 'none') return '';
    return _mathMLElementToLaTeXConverter(element).convert();
  }

  String _pairsLatex(List<_ScriptPair> pairs, bool isPrescript) {
    final buffer = StringBuffer();
    var attachesToBase = !isPrescript;
    for (final pair in pairs) {
      final scripts = (pair.sub.isNotEmpty ? '_{${pair.sub}}' : '') +
          (pair.sup.isNotEmpty ? '^{${pair.sup}}' : '');
      if (scripts.isEmpty) continue;
      buffer.write(attachesToBase ? '' : '{}');
      buffer.write(scripts);
      attachesToBase = false;
    }
    return buffer.toString();
  }
}

class _ScriptPair {
  _ScriptPair({required this.sub, required this.sup});
  final String sub;
  final String sup;
}

/*
 * --------------------------------------
 *
 *    Text
 *
 * --------------------------------------
 */

/// Wraps a text value in the text/font command matching the `mathvariant`.
class _TextCommand {
  _TextCommand(String? mathvariant)
      : _mathvariant = (mathvariant == null || mathvariant.isEmpty)
            ? 'normal'
            : mathvariant;

  final String _mathvariant;

  List<String> get _commands {
    switch (_mathvariant) {
      case 'bold':
        return <String>['\\textbf'];
      case 'italic':
        return <String>['\\textit'];
      case 'bold-italic':
        return <String>['\\textit', '\\textbf'];
      case 'double-struck':
        return <String>['\\mathbb'];
      case 'monospace':
        return <String>['\\mathtt'];
      case 'bold-fraktur':
      case 'fraktur':
        return <String>['\\mathfrak'];
      default:
        return <String>['\\text'];
    }
  }

  String apply(String value) {
    var acc = '';
    final commands = _commands;
    for (var i = 0; i < commands.length; i++) {
      acc = i == 0 ? '${commands[i]}{$value}' : '${commands[i]}{$acc}';
    }
    return acc;
  }
}

class _MText implements _ToLatexConverter {
  _MText(this._element);
  final _MathMLElement _element;

  static final RegExp _alphanumeric = RegExp(r'^[a-zA-Z0-9]$');

  @override
  String convert() {
    final mathvariant = _element.attributes['mathvariant'];

    final grouped = <_TextPart>[];
    for (final char in _chars(_element.value)) {
      final isAlphanumeric = _alphanumeric.hasMatch(char) || char == ' ';
      if (isAlphanumeric && grouped.isNotEmpty && grouped.last.isAlphanumeric) {
        grouped.last.value += char;
      } else {
        grouped.add(_TextPart(char, isAlphanumeric));
      }
    }

    final buffer = StringBuffer();
    for (final part in grouped) {
      if (!part.isAlphanumeric) {
        buffer.write(_MI(_MathMLElement(
          name: 'mi',
          value: part.value,
          children: <_MathMLElement>[],
          attributes: <String, String>{},
        )).convert());
      } else {
        buffer.write(_TextCommand(mathvariant).apply(part.value));
      }
    }
    return buffer.toString();
  }
}

class _TextPart {
  _TextPart(this.value, this.isAlphanumeric);
  String value;
  final bool isAlphanumeric;
}

/*
 * --------------------------------------
 *
 *    Under/over scripts and accents
 *
 * --------------------------------------
 */

const List<String> _latexAccents = <String>[
  '\\hat',
  '\\bar',
  '\\underbrace',
  '\\overbrace',
];

enum _TagType { under, over }

class _UnderOverSetter {
  _UnderOverSetter(this._type);
  final _TagType _type;

  String apply(String content, String accent) {
    if (_latexAccents.contains(accent)) return '$accent{$content}';
    return '$_defaultCommand{$accent}{$content}';
  }

  String get _defaultCommand =>
      _type == _TagType.under ? '\\underset' : '\\overset';
}

class _MUnderover implements _ToLatexConverter {
  _MUnderover(this._element);
  final _MathMLElement _element;

  @override
  String convert() {
    final children = _element.children;
    if (children.length != 3) {
      throw _InvalidNumberOfChildrenError(_element.name, 3, children.length);
    }
    final base = _mathMLElementToLaTeXConverter(children[0]).convert();
    final underContent = _mathMLElementToLaTeXConverter(children[1]).convert();
    final overContent = _mathMLElementToLaTeXConverter(children[2]).convert();
    return '${base}_{$underContent}^{$overContent}';
  }
}

class _GenericUnderOver implements _ToLatexConverter {
  _GenericUnderOver(this._element);
  final _MathMLElement _element;

  @override
  String convert() {
    final children = _element.children;
    if (children.length != 2) {
      throw _InvalidNumberOfChildrenError(_element.name, 2, children.length);
    }
    final content = _mathMLElementToLaTeXConverter(children[0]).convert();
    final accent = _mathMLElementToLaTeXConverter(children[1]).convert();
    final type =
        _element.name.contains('under') ? _TagType.under : _TagType.over;
    return _UnderOverSetter(type).apply(content, accent);
  }
}

/*
 * --------------------------------------
 *
 *    Tables and rows
 *
 * --------------------------------------
 */

/// Detects whether an `<mtable>` declares multiline equation alignment.
class _EquationAlignment {
  _EquationAlignment(this._table);
  final _MathMLElement _table;

  static bool matches(_MathMLElement table) =>
      _EquationAlignment(table)._matches();

  bool _matches() {
    final tokens = _columnAlignTokens().toSet();
    return tokens.contains('right') && tokens.contains('left');
  }

  List<String> _columnAlignTokens() {
    final rows = _rows();
    final cells = rows.expand(_cells).toList();
    final tokens = <String>[];
    for (final element in <_MathMLElement>[_table, ...rows, ...cells]) {
      final value = element.attributes['columnalign'];
      if (!_truthy(value)) continue;
      tokens.addAll(value!.trim().split(RegExp(r'\s+')));
    }
    return tokens;
  }

  List<_MathMLElement> _rows() =>
      _table.children.where((child) => child.name == 'mtr').toList();

  List<_MathMLElement> _cells(_MathMLElement row) =>
      row.children.where((child) => child.name == 'mtd').toList();
}

class _MTable implements _ToLatexConverter {
  _MTable(this._element);
  final _MathMLElement _element;

  static final String _rowSeparator = ' ${r'\\'}\n';

  @override
  String convert() {
    final tableContent = _convertChildren(_element).join(_rowSeparator);
    if (_truthy(_element.attributes['innerTable'])) {
      return _wrap(tableContent, 'matrix');
    }
    if (_truthy(_element.attributes['bareTable'])) {
      final environment =
          _EquationAlignment.matches(_element) ? 'aligned' : 'matrix';
      return _wrap(tableContent, environment);
    }
    return tableContent;
  }

  String _wrap(String latex, String environment) =>
      '\\begin{$environment}$latex\\end{$environment}';
}

class _MTr implements _ToLatexConverter {
  _MTr(this._element);
  final _MathMLElement _element;

  @override
  String convert() {
    final row = _convertChildren(_element).join(' & ');
    if (_truthy(_element.attributes['bareRow'])) {
      return '\\begin{matrix}$row\\end{matrix}';
    }
    return row;
  }
}

/// Fallback converter that joins its children with single spaces.
class _GenericSpacingWrapper implements _ToLatexConverter {
  _GenericSpacingWrapper(this._element);
  final _MathMLElement _element;

  @override
  String convert() => _convertChildren(_element).join(' ');
}

/*
 * --------------------------------------
 *
 *    Rows and spacing
 *
 * --------------------------------------
 */

/// Detects the linear-system/piecewise shape rendered as a `cases` environment.
class _LinearSystemPattern {
  _LinearSystemPattern(this._element);
  final _MathMLElement _element;

  static bool matches(_MathMLElement element) =>
      _LinearSystemPattern(element)._matches();

  bool _matches() {
    if (_element.name != 'mrow') return false;
    final children = _element.children;
    if (children.length != 2 && children.length != 3) return false;
    return _isOpeningBrace(children[0]) &&
        _isTable(children[1]) &&
        _isEmptyClosing(children.length > 2 ? children[2] : null);
  }

  bool _isOpeningBrace(_MathMLElement child) =>
      child.name == 'mo' && child.value.trim() == '{';

  bool _isTable(_MathMLElement child) => child.name == 'mtable';

  bool _isEmptyClosing(_MathMLElement? child) =>
      child == null || (child.name == 'mo' && child.value.trim() == '');
}

class _MRow implements _ToLatexConverter {
  _MRow(this._element);
  final _MathMLElement _element;

  static final String _rowSeparator = ' ${r'\\'} ';

  @override
  String convert() {
    if (_LinearSystemPattern.matches(_element)) {
      return _convertAsLinearSystem();
    }
    return _convertChildren(_element).join(' ');
  }

  String _convertAsLinearSystem() {
    final mtableChild = _element.children[1];
    final tableContent = _convertChildren(mtableChild).join(_rowSeparator);
    return '\\begin{cases} $tableContent \\end{cases}';
  }
}

class _MSpace implements _ToLatexConverter {
  _MSpace(this._element);
  final _MathMLElement _element;

  @override
  String convert() {
    if (_element.attributes['linebreak'] == 'newline') {
      return ' ${r'\\'} ';
    }
    return ' ';
  }
}

class _Void implements _ToLatexConverter {
  _Void(_MathMLElement element);

  @override
  String convert() => '';
}

/*
 * --------------------------------------
 *
 *    Tree normalization passes
 *
 * --------------------------------------
 */

abstract class _TreeNormalizer {
  void normalize();
}

const Set<String> _doubleBarFenceGlyphs = <String>{'||', '‖', '∥'};

/// Pairs sibling fence operators into `<mfenced>` elements, in place.
class _FenceNormalizer implements _TreeNormalizer {
  _FenceNormalizer(this._root);
  final _MathMLElement _root;

  @override
  void normalize() {
    final stack = <_MathMLElement>[_root];
    while (stack.isNotEmpty) {
      final node = stack.removeLast();
      final children = node.children;
      if (children.isEmpty) continue;

      final paired = _FencePairing(children).pair();
      if (!identical(paired, children)) {
        children
          ..clear()
          ..addAll(paired);
      }
      for (final child in children) {
        stack.add(child);
      }
    }
  }
}

class _FenceFrame {
  _FenceFrame(this.opener);
  final _MathMLElement opener;
  final List<_MathMLElement> content = <_MathMLElement>[];
}

class _FencePairing {
  _FencePairing(this._children);
  final List<_MathMLElement> _children;

  static const Set<String> _openers = <String>{'(', '[', '{'};
  static const Set<String> _closers = <String>{')', ']', '}'};
  static const Set<String> _bars = <String>{
    '|',
    '||',
    '‖',
    '∥',
  };
  static const Set<String> _scriptElements = <String>{
    'msub',
    'msup',
    'msubsup',
  };

  List<_MathMLElement> pair() {
    final root = <_MathMLElement>[];
    final openFrames = <_FenceFrame>[];
    var current = root;
    var paired = false;

    for (final child in _children) {
      final top = openFrames.isEmpty ? null : openFrames.last;

      if (_opensFrame(child, top)) {
        final frame = _FenceFrame(child);
        openFrames.add(frame);
        current = frame.content;
        continue;
      }

      if (_closesFrame(child, top)) {
        final frame = openFrames.removeLast();
        current = openFrames.isEmpty ? root : openFrames.last.content;
        current.add(_makeFence(frame.opener, child, frame.content));
        paired = true;
        continue;
      }

      final scriptCloser = _scriptBaseCloser(child, top);
      if (scriptCloser != null) {
        final frame = openFrames.removeLast();
        current = openFrames.isEmpty ? root : openFrames.last.content;
        final fence = _makeFence(frame.opener, scriptCloser, frame.content);
        current.add(child.copyWithChildren(<_MathMLElement>[
          fence,
          ...child.children.sublist(1),
        ]));
        paired = true;
        continue;
      }

      current.add(child);
    }

    if (!paired) return _children;
    for (final frame in openFrames) {
      _spill(frame, root);
    }
    return root;
  }

  void _spill(_FenceFrame frame, List<_MathMLElement> target) {
    target.add(frame.opener);
    target.addAll(frame.content);
  }

  _MathMLElement _makeFence(
    _MathMLElement opener,
    _MathMLElement closer,
    List<_MathMLElement> content,
  ) {
    return _MathMLElement(
      name: 'mfenced',
      value: '',
      children: <_MathMLElement>[
        content.length == 1 ? content[0] : _wrapInRow(content),
      ],
      attributes: <String, String>{
        'open': opener.value.trim(),
        'close': closer.value.trim(),
      },
    );
  }

  _MathMLElement _wrapInRow(List<_MathMLElement> children) =>
      _MathMLElement(name: 'mrow', value: '', children: children);

  _MathMLElement? _scriptBaseCloser(_MathMLElement child, _FenceFrame? top) {
    if (top == null || !_isBar(top.opener)) return null;
    if (!_scriptElements.contains(child.name) || child.children.isEmpty) {
      return null;
    }
    final base = child.children[0];
    final bar = (base.name == 'mrow' && base.children.length == 1)
        ? base.children[0]
        : base;
    if (bar.name != 'mo' || bar.value.trim() != top.opener.value.trim()) {
      return null;
    }
    return bar;
  }

  bool _opensFrame(_MathMLElement child, _FenceFrame? top) {
    if (_isOpener(child)) return true;
    return _isBar(child) && !_closesBar(child, top);
  }

  bool _closesFrame(_MathMLElement child, _FenceFrame? top) {
    if (top == null) return false;
    if (_isCloser(child) && _isOpener(top.opener)) return true;
    return _closesBar(child, top);
  }

  bool _closesBar(_MathMLElement child, _FenceFrame? top) {
    if (top == null || !_isBar(child) || !_isBar(top.opener)) return false;
    return top.opener.value.trim() == child.value.trim();
  }

  bool _isOpener(_MathMLElement element) =>
      element.name == 'mo' && _openers.contains(element.value.trim());

  bool _isCloser(_MathMLElement element) =>
      element.name == 'mo' && _closers.contains(element.value.trim());

  bool _isBar(_MathMLElement element) =>
      element.name == 'mo' && _bars.contains(element.value.trim());
}

/// Flags tables and rows for their converters in a single top-down walk.
class _TableAnnotator implements _TreeNormalizer {
  _TableAnnotator(this._root);
  final _MathMLElement _root;

  @override
  void normalize() {
    final stack = <_AnnotatorFrame>[
      _AnnotatorFrame(_root, insideMtable: false, wrapped: false),
    ];
    while (stack.isNotEmpty) {
      final frame = stack.removeLast();
      _annotate(frame);
      _pushChildren(frame, stack);
    }
  }

  void _annotate(_AnnotatorFrame frame) {
    final node = frame.node;
    if (node.name == 'mtable') {
      if (frame.insideMtable) {
        node.attributes['innerTable'] = 'innerTable';
      } else if (!frame.wrapped) {
        node.attributes['bareTable'] = 'bareTable';
      }
    }
    if (node.name == 'mtr' && !frame.insideMtable) {
      node.attributes['bareRow'] = 'bareRow';
    }
  }

  void _pushChildren(_AnnotatorFrame frame, List<_AnnotatorFrame> stack) {
    final node = frame.node;
    final childInsideMtable = frame.insideMtable || node.name == 'mtable';
    final childWrapped = frame.wrapped || node.name == 'mfenced';
    final linearSystemTable =
        _LinearSystemPattern.matches(node) ? node.children[1] : null;
    final children = node.children;
    for (var i = 0; i < children.length; i++) {
      stack.add(_AnnotatorFrame(
        children[i],
        insideMtable: childInsideMtable,
        wrapped: childWrapped || identical(children[i], linearSystemTable),
      ));
    }
  }
}

class _AnnotatorFrame {
  _AnnotatorFrame(this.node,
      {required this.insideMtable, required this.wrapped});
  final _MathMLElement node;
  final bool insideMtable;
  final bool wrapped;
}

/// Converts an element tree to LaTeX iteratively, memoizing each node's result.
String _convertTreeToLatex(_MathMLElement root) {
  for (final normalizer in <_TreeNormalizer>[
    _FenceNormalizer(root),
    _TableAnnotator(root),
  ]) {
    normalizer.normalize();
  }

  final memo = <_MathMLElement, String>{};
  final stack = <_ConvertFrame>[_ConvertFrame(root, visited: false)];
  final previousMemo = _setConversionMemo(memo);
  try {
    while (stack.isNotEmpty) {
      final frame = stack.last;
      if (!frame.visited) {
        frame.visited = true;
        final children = frame.node.children;
        for (var i = children.length - 1; i >= 0; i--) {
          stack.add(_ConvertFrame(children[i], visited: false));
        }
        continue;
      }
      stack.removeLast();
      memo[frame.node] = _MathMLElementToLatexConverterAdapter(frame.node)
          .toLatexConverter()
          .convert();
    }
  } finally {
    _setConversionMemo(previousMemo);
  }
  return memo[root] ?? '';
}

class _ConvertFrame {
  _ConvertFrame(this.node, {required this.visited});
  final _MathMLElement node;
  bool visited;
}

/*
 * --------------------------------------
 *
 *    Parsing
 *
 * --------------------------------------
 */

class _InvalidNumberOfChildrenError implements Exception {
  _InvalidNumberOfChildrenError(
    this.tagName,
    this.expected,
    this.current, [
    this.comparison = 'exactly',
  ]);

  final String tagName;
  final int expected;
  final int current;
  final String comparison;

  @override
  String toString() => 'InvalidNumberOfChildrenError: $tagName tag must have '
      '$comparison $expected children. It\'s actually $current';
}

/// Parses markup into internal element trees, one per `<math>` element.
class _XmlToMathMLAdapter {
  List<_MathMLElement> convert(String xml) {
    var cleaned = xml.replaceAll(RegExp(r'\n|\r\n|\r'), '');
    cleaned = cleaned.replaceAll('mml:', '');
    final document = html_parser.parse(cleaned);
    return _ElementsToMathMLAdapter()
        .convert(document.querySelectorAll('math'));
  }
}

class _ElementsToMathMLAdapter {
  List<_MathMLElement> convert(List<dom.Element> elements) {
    final result = <_MathMLElement>[];
    final stack = <_BuildTarget>[];
    for (var i = elements.length - 1; i >= 0; i--) {
      stack.add(_BuildTarget(elements[i], result));
    }
    while (stack.isNotEmpty) {
      final target = stack.removeLast();
      final node = _convertElement(target.el);
      target.target.add(node);
      final children = target.el.children;
      for (var i = children.length - 1; i >= 0; i--) {
        stack.add(_BuildTarget(children[i], node.children));
      }
    }
    return result;
  }

  _MathMLElement _convertElement(dom.Element el) {
    return _MathMLElement(
      name: el.localName?.toLowerCase() ?? '',
      attributes: _convertAttributes(el),
      value: _hasElementChild(el) ? '' : el.text,
      children: <_MathMLElement>[],
    );
  }

  Map<String, String> _convertAttributes(dom.Element el) {
    final acc = <String, String>{};
    el.attributes.forEach((key, value) {
      final name = key.toString();
      acc[name] = value == name ? '' : value;
    });
    return acc;
  }

  bool _hasElementChild(dom.Element el) =>
      el.nodes.any((node) => node is! dom.Text);
}

class _BuildTarget {
  _BuildTarget(this.el, this.target);
  final dom.Element el;
  final List<_MathMLElement> target;
}

class _MakeToMathElementsConverter {
  List<_MathMLElement> convert(String xml) =>
      _XmlToMathMLAdapter().convert(xml);
}

_MakeToMathElementsConverter _makeToMathElementsConverter() =>
    _MakeToMathElementsConverter();
