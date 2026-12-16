import 'package:flutter/painting.dart';

/// WCAG 2 contrast ratio between two opaque colours, from 1 to 21.
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final lighter = la > lb ? la : lb;
  final darker = la > lb ? lb : la;
  return (lighter + 0.05) / (darker + 0.05);
}

/// WCAG AA minimum for normal-size text.
const double wcagAaNormalText = 4.5;

/// Parses `#RRGGBB`, `RRGGBB`, `#AARRGGBB` or `AARRGGBB` into an ARGB value.
/// Returns null when [input] is not a valid hex colour.
int? parseHexColor(String input) {
  var text = input.trim();
  if (text.startsWith('#')) text = text.substring(1);
  if (!RegExp(r'^([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$').hasMatch(text)) {
    return null;
  }
  final value = int.parse(text, radix: 16);
  return text.length == 6 ? 0xFF000000 | value : value;
}

/// `#RRGGBB` for an ARGB value (alpha is dropped).
String toHexColor(int argb) =>
    '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
