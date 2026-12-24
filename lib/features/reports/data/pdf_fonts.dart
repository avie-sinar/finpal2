import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:pdf/widgets.dart' as pw;

/// Fonts for the PDF summary. The PDF standard fonts only draw Latin
/// letters, so names in other scripts (Cyrillic, Greek, Vietnamese, Chinese)
/// come out blank without these.
///
/// Noto Sans covers Latin, Greek, Cyrillic and Vietnamese. Chinese needs a
/// much larger font, so it is read only when a name actually contains
/// Chinese, Japanese or Korean characters (Han and kana).
class PdfFonts {
  PdfFonts({required this.regular, required this.bold, this.loadCjk});

  /// Reads fonts from bytes. [cjk] is called only if it is needed.
  factory PdfFonts.fromBytes({
    required ByteData regular,
    required ByteData bold,
    Future<ByteData> Function()? cjk,
  }) {
    return PdfFonts(
      regular: pw.Font.ttf(regular),
      bold: pw.Font.ttf(bold),
      loadCjk: cjk == null ? null : () async => pw.Font.ttf(await cjk()),
    );
  }

  final pw.Font regular;
  final pw.Font bold;
  final Future<pw.Font> Function()? loadCjk;
}

const String _fontFolder = 'assets/fonts';

/// The fonts shipped with the app, or `null` if they cannot be read (the PDF
/// then falls back to its standard fonts and still works).
Future<PdfFonts?> loadBundledPdfFonts({AssetBundle? bundle}) async {
  final source = bundle ?? rootBundle;
  try {
    return PdfFonts.fromBytes(
      regular: await source.load('$_fontFolder/NotoSans-Regular.ttf'),
      bold: await source.load('$_fontFolder/NotoSans-Bold.ttf'),
      cjk: () => source.load('$_fontFolder/NotoSansSC-Regular.ttf'),
    );
  } on Object {
    return null;
  }
}

/// Adds the fonts' licence to the app's licence page.
void registerBundledFontLicense({AssetBundle? bundle}) {
  LicenseRegistry.addLicense(() async* {
    try {
      final text = await (bundle ?? rootBundle).loadString(
        '$_fontFolder/OFL.txt',
      );
      yield LicenseEntryWithLineBreaks(['Noto Sans', 'Noto Sans SC'], text);
    } on Object {
      // The licence page simply lacks this entry.
    }
  });
}

/// True if any text holds Han, kana or Hangul characters, or full-width
/// forms, which Noto Sans does not draw.
bool needsCjkFont(Iterable<String> texts) {
  for (final text in texts) {
    for (final rune in text.runes) {
      if ((rune >= 0x2E80 && rune <= 0x9FFF) ||
          (rune >= 0xAC00 && rune <= 0xD7AF) ||
          (rune >= 0xF900 && rune <= 0xFAFF) ||
          (rune >= 0xFF00 && rune <= 0xFFEF) ||
          (rune >= 0x20000 && rune <= 0x2FA1F)) {
        return true;
      }
    }
  }
  return false;
}
