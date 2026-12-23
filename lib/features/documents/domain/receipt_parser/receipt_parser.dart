/// Rule-based parser for Malaysian receipts, invoices and bills.
///
/// Input is OCR text already split into lines (one list per page). Output is a
/// [ParsedReceipt] whose fields are `null` when the parser is not sure.
///
/// Design rules:
/// * Pure Dart, deterministic, no network, no logging of document content.
/// * Amounts are only recognised with exactly two decimals, so quantities,
///   phone numbers and percentages are not mistaken for money.
/// * Dates are read day-first (Malaysian convention).
/// * Totals, dates and document numbers are far more reliable than line
///   items; item confidence is lower and the review screen must say so.
library;

import 'parsed_receipt.dart';

/// Parses OCR text into structured receipt data.
class ReceiptParser {
  const ReceiptParser();

  /// Parses [pages] (each a list of OCR lines). [today] bounds plausible
  /// dates (a date more than one day in the future is rejected).
  ParsedReceipt parse(List<List<String>> pages, {DateTime? today}) {
    final now = today ?? DateTime.now();
    final todayUtc = DateTime.utc(now.year, now.month, now.day);

    final lines = <String>[];
    for (final page in pages) {
      for (final raw in page) {
        final n = _norm(raw);
        if (n.isNotEmpty) lines.add(n);
      }
    }
    final up = lines.map((l) => l.toUpperCase()).toList();
    final n = lines.length;
    final warnings = <String>[];

    if (n == 0) {
      return const ParsedReceipt(
        kind: ParsedField<ParsedDocumentKind>(ParsedDocumentKind.receipt, 0),
        warnings: ['No text was recognised.'],
      );
    }

    // --- kind -------------------------------------------------------------
    var kind = ParsedDocumentKind.receipt;
    var kindConf = 0.4;
    final head = up.take(12);
    if (head.any(_billKind.hasMatch)) {
      kind = ParsedDocumentKind.bill;
      kindConf = 0.7;
    } else if (head.any(_invoiceKind.hasMatch)) {
      kind = ParsedDocumentKind.invoice;
      kindConf = 0.7;
    }

    // --- labelled amounts -------------------------------------------------
    final strong = <(int, int)>[];
    final plain = <(int, int)>[];
    final sub = <(int, int)>[];
    final rounds = <(int, int)>[]; // (line, signed value)
    final taxes = <(int, int)>[];
    final svc = <(int, int)>[];
    int? cash;
    int? change;
    int? firstTotalIdx;

    for (var i = 0; i < up.length; i++) {
      final u = up[i];
      if (_subtotal.hasMatch(u)) {
        final a = _labelAmount(lines, i);
        if (a != null) sub.add((i, a.minor));
        firstTotalIdx ??= i;
        continue;
      }
      if (_strong.hasMatch(u) && !_totalSavings.hasMatch(u)) {
        final a = _labelAmount(lines, i);
        if (a != null) strong.add((i, a.minor));
        firstTotalIdx ??= i;
        continue;
      }
      if (_plain.hasMatch(u) && !_notTotal.hasMatch(u)) {
        final a = _labelAmount(lines, i);
        if (a != null) plain.add((i, a.minor));
        firstTotalIdx ??= i;
        continue;
      }
      if (_rounding.hasMatch(u)) {
        final a = _labelAmount(lines, i);
        if (a != null) rounds.add((i, a.negative ? -a.minor : a.minor));
        continue;
      }
      if (_service.hasMatch(u)) {
        final a = _labelAmount(lines, i);
        if (a != null) svc.add((i, a.minor));
        firstTotalIdx ??= i;
        continue;
      }
      if (_tax.hasMatch(u) && !_taxExclude.hasMatch(u)) {
        final a = _labelAmount(lines, i);
        if (a != null) taxes.add((i, a.minor));
        firstTotalIdx ??= i;
        continue;
      }
      if (_change.hasMatch(u)) {
        final a = _labelAmount(lines, i);
        if (a != null) change = a.minor;
        continue;
      }
      if (_cash.hasMatch(u) && cash == null) {
        final a = _labelAmount(lines, i);
        if (a != null) cash = a.minor;
      }
    }

    final int? paid = (cash != null && change != null) ? cash - change : null;

    // --- total and rounding ----------------------------------------------
    (int, int)? total;
    var totalConf = 0.0;
    if (strong.isNotEmpty) {
      total = strong.last;
      totalConf = 0.85;
    } else if (plain.isNotEmpty) {
      total = plain.last;
      totalConf = 0.7;
    } else if (paid != null && paid != 0) {
      total = (-1, paid);
      totalConf = 0.5;
    }

    int? rounding;
    if (total != null && rounds.isNotEmpty) {
      final tv = total.$2;
      final ri = rounds.last.$1;
      final rv = rounds.last.$2;
      (int, int)? earlier;
      for (final c in [...strong, ...plain]) {
        if (c != total && c.$1 < ri && (tv - c.$2).abs() == rv.abs()) {
          earlier = c;
        }
      }
      if (earlier != null) {
        rounding = tv - earlier.$2;
      } else if (plain.contains(total) &&
          total.$1 < ri &&
          paid != null &&
          paid != 0 &&
          (paid - tv).abs() == rv.abs()) {
        rounding = paid - tv;
        total = (total.$1, paid);
      } else {
        rounding = rv;
      }
    }

    final subtotalV = sub.isEmpty ? null : sub.last.$2;
    final taxV = taxes.isEmpty ? null : taxes.fold<int>(0, (s, e) => s + e.$2);
    final svcV = svc.isEmpty ? null : svc.fold<int>(0, (s, e) => s + e.$2);

    if (total == null) {
      warnings.add('Total amount not found.');
    } else if (subtotalV != null) {
      final parts = subtotalV + (taxV ?? 0) + (svcV ?? 0) + (rounding ?? 0);
      if (parts == total.$2) {
        totalConf = 0.95;
      } else {
        warnings.add(
          'Subtotal, tax, service charge and rounding do not add '
          'up to the total.',
        );
      }
    }

    // --- payment method ---------------------------------------------------
    final blob = up.join(' ');
    String? payment;
    if (_payEwallet.hasMatch(blob)) {
      payment = 'E-wallet';
    } else if (_payDebit.hasMatch(blob)) {
      payment = 'Debit card';
    } else if (_payCredit.hasMatch(blob)) {
      payment = 'Credit card';
    } else if (_payTransfer.hasMatch(blob)) {
      payment = 'Bank transfer';
    } else if (_cash.hasMatch(blob)) {
      payment = 'Cash';
    }

    // --- date -------------------------------------------------------------
    DateTime? bestDate;
    var dateConf = 0.0;
    final dated = <(DateTime, bool, bool)>[]; // (date, keyword, due)
    for (var i = 0; i < lines.length; i++) {
      final kw = _dateKeyword.hasMatch(up[i]);
      final due = _dueKeyword.hasMatch(up[i]);
      for (final dt in _parseDates(lines[i], todayUtc)) {
        dated.add((dt, kw, due));
      }
    }
    for (final d in dated) {
      if (!d.$3 && d.$2) {
        bestDate = d.$1;
        dateConf = 0.85;
        break;
      }
    }
    if (bestDate == null) {
      for (final d in dated) {
        if (!d.$3) {
          bestDate = d.$1;
          dateConf = 0.6;
          break;
        }
      }
    }
    if (bestDate == null) warnings.add('Date not found.');

    // --- document number --------------------------------------------------
    final docNo = _findDocumentNumber(up, n);

    // --- merchant ---------------------------------------------------------
    String? merchant;
    var merchantConf = 0.0;
    for (final l in lines) {
      final m = _payee.firstMatch(l);
      if (m != null && m.group(1)!.length > 2) {
        merchant = _norm(m.group(1)!);
        merchantConf = 0.8;
        break;
      }
    }
    if (merchant == null) {
      final limit = n < 6 ? n : 6;
      for (var i = 0; i < limit; i++) {
        final l = lines[i];
        final letters = l.runes.where(_isLetter).length;
        final compact = l.replaceAll(' ', '').length;
        if (letters < 3 || letters / compact < 0.6) continue;
        if (_notMerchant.hasMatch(up[i])) continue;
        if (_amount.hasMatch(l)) continue;
        merchant = _norm(l.replaceAll(_registrationNo, ''));
        merchantConf = 0.6;
        break;
      }
    }
    if (merchant == null || merchant.isEmpty) {
      merchant = null;
      warnings.add('Merchant not found.');
    }

    // --- items ------------------------------------------------------------
    final items = _parseItems(lines, up, firstTotalIdx);

    return ParsedReceipt(
      kind: ParsedField<ParsedDocumentKind>(kind, kindConf),
      merchant: merchant == null
          ? null
          : ParsedField<String>(merchant, merchantConf),
      date: bestDate == null ? null : ParsedField<DateTime>(bestDate, dateConf),
      documentNumber: docNo == null ? null : ParsedField<String>(docNo, 0.7),
      subtotalMinor: subtotalV == null
          ? null
          : ParsedField<int>(subtotalV, 0.8),
      taxMinor: taxV == null ? null : ParsedField<int>(taxV, 0.75),
      serviceChargeMinor: svcV == null ? null : ParsedField<int>(svcV, 0.75),
      roundingMinor: rounding == null ? null : ParsedField<int>(rounding, 0.7),
      totalMinor: total == null ? null : ParsedField<int>(total.$2, totalConf),
      paymentMethod: payment == null ? null : ParsedField<String>(payment, 0.6),
      items: items,
      warnings: warnings,
    );
  }

  // ------------------------------------------------------------------------
  // Items
  // ------------------------------------------------------------------------

  List<ParsedItem> _parseItems(
    List<String> lines,
    List<String> up,
    int? firstTotalIdx,
  ) {
    final n = lines.length;
    final items = <_Item>[];

    var start = 0;
    final scanLimit = n * 6 ~/ 10 < 1 ? 1 : n * 6 ~/ 10;
    for (var i = 0; i < scanLimit && i < n; i++) {
      final hits = _headerWord.allMatches(up[i]).length;
      if (hits >= 2 || _qtyWord.hasMatch(up[i])) start = i + 1;
    }
    final end = firstTotalIdx ?? n;

    var i = start;
    while (i < end) {
      final l = lines[i];
      final u = up[i];
      i++;
      if (_itemMeta.hasMatch(u) || _timeOfDay.hasMatch(l)) continue;

      final am = _amounts(l);
      if (am.isEmpty) {
        // Two-line item: a name line followed by "qty x unit total".
        if (i < end && _hasWord.hasMatch(l)) {
          final nx = lines[i];
          final m = _qtyTimes.firstMatch(nx);
          final na = _amounts(nx);
          if (m != null && na.isNotEmpty) {
            final qty = (double.parse(m.group(1)!) * 1000).round();
            final tot = na.last.minor;
            final unit = na.length >= 2 ? na[na.length - 2].minor : tot;
            items.add(_Item(l, qty < 1 ? 1000 : qty, unit, 0, tot, 0.7));
            i++;
          }
        }
        continue;
      }

      final last = am.last;
      if (_discountWord.hasMatch(u) || last.negative) {
        if (items.isNotEmpty) {
          items.last.discount += last.minor;
          items.last.total -= last.minor;
        }
        continue;
      }
      if (_itemTotalWord.hasMatch(u)) continue;

      var headText = l
          .substring(0, am.length >= 2 ? am[am.length - 2].start : last.start)
          .trim();
      int? unit;
      var qty = 1000;
      final mq = _qtyBefore.firstMatch(headText);
      if (am.length >= 2) {
        unit = am[am.length - 2].minor;
        if (mq != null) {
          qty = (double.parse(mq.group(1)!) * 1000).round();
          headText = headText.substring(0, mq.start).trim();
        } else {
          final mt = _trailingQty3.firstMatch(headText);
          if (mt != null) {
            qty = int.parse(mt.group(1)!) * 1000;
            headText = headText.substring(0, mt.start).trim();
          }
        }
      } else {
        final mt = _trailingQty2.firstMatch(headText);
        if (mt != null && headText.substring(0, mt.start).trim().isNotEmpty) {
          qty = int.parse(mt.group(1)!) * 1000;
          headText = headText.substring(0, mt.start).trim();
        }
      }
      final ml = _leadingQty.firstMatch(headText);
      if (ml != null &&
          qty == 1000 &&
          (unit == null || (mq == null && am.length >= 2))) {
        qty = int.parse(ml.group(1)!) * 1000;
        headText = headText.substring(ml.end);
      }
      var name = _norm(headText.replaceFirst(_taxCodeSuffix, ''));
      name = _strip(name, ' -:.');
      name = name.replaceFirst(_leadingCode, '');
      if (_letterCount(name) < 2) continue;
      if (qty < 1) qty = 1000;

      final tot = last.minor;
      final double conf;
      if (unit == null) {
        unit = qty == 1000 ? tot : (tot * 1000 / qty).round();
        conf = 0.5;
      } else {
        conf = ((qty * unit / 1000).round() - tot).abs() <= 1 ? 0.8 : 0.4;
      }
      items.add(_Item(name, qty, unit, 0, tot, conf));
    }

    return [
      for (final it in items)
        ParsedItem(
          name: it.name,
          quantityMilli: it.qty,
          unitPriceMinor: it.unit,
          discountMinor: it.discount,
          totalMinor: it.total,
          confidence: it.confidence,
        ),
    ];
  }

  // ------------------------------------------------------------------------
  // Document number
  // ------------------------------------------------------------------------

  String? _findDocumentNumber(List<String> up, int n) {
    final limit = n * 5 ~/ 10 > 12 ? n * 5 ~/ 10 : 12;
    for (final u in up.take(limit)) {
      for (final rx in [_docNoMalay, _docNo]) {
        for (final m in rx.allMatches(u)) {
          final tok = m.group(1)!;
          if (_hasDigit.hasMatch(tok) && !_oneOrTwoDigits.hasMatch(tok)) {
            return tok;
          }
        }
      }
    }
    return null;
  }

  // ------------------------------------------------------------------------
  // Dates
  // ------------------------------------------------------------------------

  List<DateTime> _parseDates(String text, DateTime todayUtc) {
    final found = <(int, DateTime)>[];

    void add(int pos, int? y, int? mo, int? d) {
      if (y == null || mo == null || d == null) return;
      if (y < 2000) return;
      final dt = DateTime.utc(y, mo, d);
      // DateTime normalises overflow (31 Feb -> 3 Mar); reject those.
      if (dt.year != y || dt.month != mo || dt.day != d) return;
      if (dt.difference(todayUtc).inDays > 1) return;
      found.add((pos, dt));
    }

    for (final m in _dateDmy.allMatches(text)) {
      var y = int.parse(m.group(3)!);
      if (y < 100) y += 2000;
      add(m.start, y, int.parse(m.group(2)!), int.parse(m.group(1)!));
    }
    for (final m in _dateYmd.allMatches(text)) {
      add(
        m.start,
        int.parse(m.group(1)!),
        int.parse(m.group(2)!),
        int.parse(m.group(3)!),
      );
    }
    for (final m in _dateDMonY.allMatches(text)) {
      add(
        m.start,
        int.parse(m.group(3)!),
        _months[m.group(2)!.toUpperCase()],
        int.parse(m.group(1)!),
      );
    }
    for (final m in _dateMonDY.allMatches(text)) {
      add(
        m.start,
        int.parse(m.group(3)!),
        _months[m.group(1)!.toUpperCase()],
        int.parse(m.group(2)!),
      );
    }
    found.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final f in found) f.$2];
  }

  // ------------------------------------------------------------------------
  // Amounts
  // ------------------------------------------------------------------------

  /// All two-decimal amounts on [line], skipping percentages.
  List<_Amount> _amounts(String line) {
    final out = <_Amount>[];
    for (final m in _amount.allMatches(line)) {
      final afterEnd = m.end + 2 > line.length ? line.length : m.end + 2;
      final after = line.substring(m.end, afterEnd);
      if (after.trimLeft().startsWith('%')) continue;
      final before = line.substring(0, m.start).trimRight();
      final negative =
          before.endsWith('-') ||
          before.endsWith('(') ||
          after.startsWith('-') ||
          after.startsWith(')');
      final minor = int.parse(
        '${m.group(1)!.replaceAll(',', '')}${m.group(2)}',
      );
      out.add(_Amount(minor, negative, m.start));
    }
    return out;
  }

  /// The amount belonging to the label on line [i]: the last amount on the
  /// same line, or a lone amount on the next line (labels split by OCR).
  _Amount? _labelAmount(List<String> lines, int i) {
    final a = _amounts(lines[i]);
    if (a.isNotEmpty) return a.last;
    if (i + 1 < lines.length) {
      final next = lines[i + 1];
      final n = _amounts(next);
      if (n.length == 1 &&
          _strip(
            next.replaceAll(_amount, '').toUpperCase(),
            ' RM:MYR-()',
          ).isEmpty) {
        return n.first;
      }
    }
    return null;
  }

  // ------------------------------------------------------------------------
  // Small helpers
  // ------------------------------------------------------------------------

  static String _norm(String s) => s.replaceAll(_whitespace, ' ').trim();

  static bool _isLetter(int rune) =>
      (rune >= 0x41 && rune <= 0x5A) || (rune >= 0x61 && rune <= 0x7A);

  static int _letterCount(String s) => s.runes.where(_isLetter).length;

  /// Removes any of the characters in [chars] from both ends of [s].
  static String _strip(String s, String chars) {
    var a = 0;
    var b = s.length;
    while (a < b && chars.contains(s[a])) {
      a++;
    }
    while (b > a && chars.contains(s[b - 1])) {
      b--;
    }
    return s.substring(a, b);
  }

  // ------------------------------------------------------------------------
  // Patterns
  // ------------------------------------------------------------------------

  static final RegExp _whitespace = RegExp(r'\s+');
  static final RegExp _amount = RegExp(
    r'(?<![\d.,])(\d{1,3}(?:,\d{3})+|\d+)[.,](\d{2})(?!\d|[.,]\d)',
  );

  static final RegExp _strong = RegExp(
    r'\b(GRAND\s*TOTAL|NET\s*TOTAL|TOTAL\s*(AMOUNT|DUE|PAYABLE|PAYMENT)'
    r'|AMOUNT\s*(DUE|PAYABLE)|AMT\s*DUE|BALANCE\s*DUE'
    r'|JUMLAH\s*(BESAR|BAYARAN|PERLU\s*DIBAYAR)|ROUNDED\s*TOTAL'
    r'|TOTAL\s*\(?(RM|MYR)\)?|TOTAL\s*(INCL|INCLUDING)\b)',
  );
  static final RegExp _totalSavings = RegExp(r'TOTAL\s*(SAVINGS?|DISC)');
  static final RegExp _plain = RegExp(r'\bTOTAL\b|\bJUMLAH\b');
  static final RegExp _notTotal = RegExp(
    r'TOTAL\s*(SAVINGS?|DISC\w*|QTY|ITEMS?|TAX|SST|GST|SERVICE|PCS|POINTS?)'
    r'|\bITEMS?\s*TOTAL|\bSUB\s*-?\s*TOTAL|TOTAL\s*\(?EXCL|JUMLAH\s*KECIL',
  );
  static final RegExp _subtotal = RegExp(
    r'\bSUB\s*-?\s*TOTAL\b|TOTAL\s*\(?EXCL|\bJUMLAH\s*KECIL\b',
  );
  static final RegExp _rounding = RegExp(
    r'\bROUND(ING|ED)?\b|\bPEMBULATAN\b|\bADJ(USTMENT)?\b',
  );
  static final RegExp _tax = RegExp(r'\b(SST|GST|TAX|CUKAI|VAT)\b');
  static final RegExp _taxExclude = RegExp(
    r'INVOICE|INVOIS|\bTOTAL\b|REG|SUMMARY|\bID\b|\bNO\b|\bCODE\b',
  );
  static final RegExp _service = RegExp(r'\bSERVICE\s*(CHARGE|CHG)\b|\bSVC\b');
  static final RegExp _cash = RegExp(r'\b(CASH|TUNAI)\b');
  static final RegExp _change = RegExp(r'\b(CHANGE|BAKI)\b');

  static final RegExp _billKind = RegExp(r'\b(BILL|BIL|PENYATA)\b');
  static final RegExp _invoiceKind = RegExp(r'\b(INVOICE|INVOIS)\b');

  static final RegExp _payEwallet = RegExp(
    r'E-?WALLET|TOUCH\s*.?N\s*GO|\bTNG\b|GRABPAY|BOOST|SHOPEEPAY|DUITNOW|\bQR\b',
  );
  static final RegExp _payDebit = RegExp(r'\bDEBIT\b');
  static final RegExp _payCredit = RegExp(r'\b(VISA|MASTER(CARD)?|CREDIT)\b');
  static final RegExp _payTransfer = RegExp(r'\bTRANSFER\b|\bFPX\b|\bIBG\b');

  static final RegExp _dateKeyword = RegExp(r'\b(DATE|TARIKH|TKH)\b');
  static final RegExp _dueKeyword = RegExp(
    r'\b(DUE|PAY BY|BEFORE|EXPIRY|EXP)\b',
  );
  static final RegExp _dateDmy = RegExp(
    r'(?<!\d)(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{4}|\d{2})(?!\d)',
  );
  static final RegExp _dateYmd = RegExp(
    r'(?<!\d)(\d{4})[/.\-](\d{1,2})[/.\-](\d{1,2})(?!\d)',
  );
  static final RegExp _dateDMonY = RegExp(
    r'(?<!\d)(\d{1,2})[ \-]([A-Za-z]{3,9})[ \-,]*(\d{4})(?!\d)',
  );
  static final RegExp _dateMonDY = RegExp(
    r'\b([A-Za-z]{3,9})\.? (\d{1,2}),? (\d{4})(?!\d)',
  );

  static const Map<String, int> _months = {
    'JAN': 1, 'FEB': 2, 'MAR': 3, 'APR': 4, 'MAY': 5, 'JUN': 6, //
    'JUL': 7, 'AUG': 8, 'SEP': 9, 'OCT': 10, 'NOV': 11, 'DEC': 12,
    'JANUARI': 1, 'FEBRUARI': 2, 'MAC': 3, 'MEI': 5, 'OGOS': 8, 'OKT': 10,
    'DIS': 12, 'JANUARY': 1, 'FEBRUARY': 2, 'MARCH': 3, 'APRIL': 4,
    'JUNE': 6, 'JULY': 7, 'AUGUST': 8, 'SEPTEMBER': 9, 'OCTOBER': 10,
    'NOVEMBER': 11, 'DECEMBER': 12, 'SEPT': 9,
  };

  static final RegExp _docNo = RegExp(
    r'\b(?:INVOICE|INVOIS|INV|RECEIPT|RCPT|RESIT|BILL|BIL|DOC|DOCUMENT'
    r'|TRANS(?:ACTION)?|TXN|REF(?:ERENCE)?|ORDER|SLIP)\b'
    r'\s*(?:NO|NUM(?:BER)?|#|ID)?\s*[:.#]?\s*#?([A-Z0-9][A-Z0-9\-/]{2,})',
  );
  static final RegExp _docNoMalay = RegExp(
    r'\bNO\.?\s*(?:RESIT|BIL|INVOIS|INVOICE|RECEIPT)\s*[:.#]?\s*'
    r'([A-Z0-9][A-Z0-9\-/]{2,})',
  );
  static final RegExp _hasDigit = RegExp(r'\d');
  static final RegExp _oneOrTwoDigits = RegExp(r'^\d{1,2}$');

  static final RegExp _payee = RegExp(
    r'\b(?:PAID\s*TO|PAYEE|MERCHANT)\b\s*[:\-]?\s*(.+)$',
    caseSensitive: false,
  );
  static final RegExp _notMerchant = RegExp(
    r'\b(TAX\s*INVOICE|INVOICE|INVOIS|RECEIPT|RESIT|TEL|PHONE|FAX|WWW|HTTP'
    r'|EMAIL|GST|SST|DATE|TARIKH|CASHIER|NO\.?|PAYMENT|SUCCESSFUL|PENYATA'
    r'|BILL)\b',
  );
  static final RegExp _registrationNo = RegExp(r'\(\s*[\dA-Z\-]+\s*\)');

  static final RegExp _headerWord = RegExp(
    r'\b(QTY|DESCRIPTION|DESC|ITEM|ITEMS|PRICE|AMOUNT|AMT|BUTIRAN|KETERANGAN'
    r'|HARGA)\b',
  );
  static final RegExp _qtyWord = RegExp(r'\bQTY\b');
  static final RegExp _itemMeta = RegExp(
    r'\b(TEL|PHONE|FAX|WWW|HTTP|EMAIL|GST|SST|REG|CASHIER|KASIER|TABLE|MEJA'
    r'|INVOICE|INVOIS|RECEIPT|RESIT|DATE|TARIKH|TIME|MASA|SERVED|ORDER|BILL'
    r'|OPERATOR|TERMINAL|POS|PUMP|ACCOUNT)\b|\bNO\b',
  );
  static final RegExp _timeOfDay = RegExp(r'\d{1,2}:\d{2}');
  static final RegExp _hasWord = RegExp(r'[A-Za-z]{2,}');
  static final RegExp _qtyTimes = RegExp(
    r'^(\d+(?:\.\d{1,3})?)\s*(?:KG|G|L|LTR)?\s*[xX@]\s*',
    caseSensitive: false,
  );
  static final RegExp _discountWord = RegExp(
    r'\b(DISC\w*|PROMO\w*|VOUCHER|REBATE|DISKAUN)\b',
  );
  static final RegExp _itemTotalWord = RegExp(
    r'\b(TOTAL|CASH|CHANGE|TUNAI|BAKI|ROUND|ROUNDING)\b',
  );
  static final RegExp _qtyBefore = RegExp(
    r'(\d+(?:\.\d{1,3})?)\s*(?:KG|G|L|LTR|PCS|PC)?\s*[xX@*]\s*$',
    caseSensitive: false,
  );
  // \x27 is an apostrophe (kept out of the raw string for the lint).
  static final RegExp _trailingQty3 = RegExp(r'(?<![\w"\x27.])(\d{1,3})\s*$');
  static final RegExp _trailingQty2 = RegExp(r'(?<![\w"\x27.])(\d{1,2})\s*$');
  static final RegExp _leadingQty = RegExp(
    r'^(\d{1,3})\s*[xX]?\s+(?=[A-Za-z])',
  );
  static final RegExp _taxCodeSuffix = RegExp(
    r'\b(SR|ZR|TX|T|S|E|ES|Z|SV|OS)\s*$',
  );
  static final RegExp _leadingCode = RegExp(r'^\d{6,}\s+');
}

class _Amount {
  const _Amount(this.minor, this.negative, this.start);

  final int minor;
  final bool negative;
  final int start;
}

class _Item {
  _Item(
    this.name,
    this.qty,
    this.unit,
    this.discount,
    this.total,
    this.confidence,
  );

  final String name;
  final int qty;
  final int unit;
  int discount;
  int total;
  final double confidence;
}
