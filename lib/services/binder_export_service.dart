import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Builds a printable PDF catalogue of a binder: cards are shown as images in
/// the same order as in the app, with price, quantity, set and finish.
class BinderExportService {
  static const double _pageWidth = 595.28;
  static const double _pageHeight = 841.89;
  static const double _marginX = 26;
  static const double _marginTop = 24;
  static const double _marginBottom = 22;
  static const int _columns = 4;
  static const int _rows = 3;
  static const int _perPage = _columns * _rows;
  static const double _gapX = 12;
  static const double _gapY = 14;
  static const double _cellWidth =
      (_pageWidth - (_marginX * 2) - (_gapX * (_columns - 1))) / _columns;
  static const double _imageHeight = _cellWidth * 1.4;
  static const double _cellHeight = 224;

  static const PdfColor _ink = PdfColor.fromInt(0xFF0F172A);
  static const PdfColor _muted = PdfColor.fromInt(0xFF64748B);
  static const PdfColor _green = PdfColor.fromInt(0xFF15803D);
  static const PdfColor _line = PdfColor.fromInt(0xFFE2E8F0);
  static const PdfColor _cardBg = PdfColor.fromInt(0xFFF1F5F9);
  static const PdfColor _blue = PdfColor.fromInt(0xFF2563EB);

  Future<File> buildPdf(
    Map<String, dynamic> payload, {
    required String outputPath,
    void Function(int done, int total, String label)? onProgress,
  }) async {
    final regularData = await rootBundle.load(
      'assets/fonts/Roboto-Regular.ttf',
    );
    final boldData = await rootBundle.load('assets/fonts/Roboto-Bold.ttf');
    final regular = pw.Font.ttf(regularData);
    final bold = pw.Font.ttf(boldData);
    final theme = pw.ThemeData.withFont(base: regular, bold: bold);

    final rawCards = payload['cards'];
    final cards = rawCards is List
        ? rawCards
              .whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item))
              .toList(growable: false)
        : const <Map<String, dynamic>>[];
    if (cards.isEmpty) {
      throw StateError('Balík je prázdny.');
    }

    final binderName = _safeText(
      (payload['name'] ?? '').toString(),
      fallback: 'Balík',
    );
    var totalValue = _asDouble(payload['totalValueEur']);
    if (totalValue <= 0) {
      totalValue = cards.fold<double>(
        0,
        (sum, card) => sum + _asDouble(card['totalPriceEur']),
      );
    }
    final totalPieces = cards.fold<int>(
      0,
      (sum, card) => sum + math.max(1, _asInt(card['quantity'], 1)),
    );
    final pageCount = (cards.length / _perPage).ceil();
    final exportedAt = _parseDate(payload['exportedAt']);

    final imageCache = <String, Uint8List?>{};
    final document = pw.Document(
      title: binderName,
      author: 'Raritio',
      creator: 'Raritio',
      subject: 'Export balíka $binderName',
    );

    var done = 0;
    for (var pageIndex = 0; pageIndex < pageCount; pageIndex++) {
      final start = pageIndex * _perPage;
      final end = math.min(start + _perPage, cards.length);
      final pageCards = cards.sublist(start, end);
      final images = await _loadImages(pageCards, imageCache);
      done += pageCards.length;
      onProgress?.call(
        done,
        cards.length,
        'Pripravujem PDF… ${(done / cards.length * 100).round()} % ($done / ${cards.length})',
      );

      final cells = <pw.Widget>[];
      for (var i = 0; i < _perPage; i++) {
        if (i < pageCards.length) {
          cells.add(
            pw.SizedBox(
              width: _cellWidth,
              height: _cellHeight,
              child: _cardCell(pageCards[i], images[i]),
            ),
          );
        } else {
          cells.add(
            pw.SizedBox(
              width: _cellWidth,
              height: _cellHeight,
            ),
          );
        }
        if (i % _columns != _columns - 1) {
          cells.add(pw.SizedBox(width: _gapX));
        }
      }

      final rows = <pw.Widget>[];
      for (var row = 0; row < _rows; row++) {
        final slice = cells.sublist(
          row * (_columns * 2 - 1),
          row * (_columns * 2 - 1) + (_columns * 2 - 1),
        );
        rows.add(
          pw.SizedBox(
            height: _cellHeight,
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: slice,
            ),
          ),
        );
        if (row < _rows - 1) {
          rows.add(pw.SizedBox(height: _gapY));
        }
      }

      document.addPage(
        pw.Page(
          pageFormat: PdfPageFormat(_pageWidth, _pageHeight),
          margin: const pw.EdgeInsets.fromLTRB(
            _marginX,
            _marginTop,
            _marginX,
            _marginBottom,
          ),
          theme: theme,
          build: (context) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              _pageHeader(
                binderName,
                totalPieces,
                cards.length,
                totalValue,
                exportedAt,
              ),
              pw.SizedBox(height: 9),
              ...rows,
              pw.Spacer(),
              _pageFooter(pageIndex + 1, pageCount),
            ],
          ),
        ),
      );
    }

    final bytes = await document.save();
    final file = File(outputPath);
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  pw.Widget _pageHeader(
    String binderName,
    int totalPieces,
    int entries,
    double totalValue,
    String exportedAt,
  ) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            pw.Expanded(
              child: pw.Text(
                binderName,
                maxLines: 1,
                overflow: pw.TextOverflow.clip,
                style: pw.TextStyle(
                  fontSize: 17,
                  fontWeight: pw.FontWeight.bold,
                  color: _ink,
                ),
              ),
            ),
            pw.SizedBox(width: 12),
            pw.Text(
              'RARITIO',
              style: pw.TextStyle(
                fontSize: 8,
                fontWeight: pw.FontWeight.bold,
                color: _blue,
                letterSpacing: 1.2,
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 3),
        pw.Text(
          '$totalPieces ks • $entries záznamov • spolu ${_formatEur(totalValue)}${exportedAt.isEmpty ? '' : ' • $exportedAt'}',
          maxLines: 1,
          overflow: pw.TextOverflow.clip,
          style: const pw.TextStyle(fontSize: 8.2, color: _muted),
        ),
        pw.SizedBox(height: 6),
        pw.Container(height: 0.8, color: _line),
      ],
    );
  }

  pw.Widget _pageFooter(int page, int pageCount) {
    return pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(
          'Raritio • export balíka',
          style: const pw.TextStyle(fontSize: 7, color: _muted),
        ),
        pw.Text(
          'Strana $page / $pageCount',
          style: const pw.TextStyle(fontSize: 7, color: _muted),
        ),
      ],
    );
  }

  pw.Widget _cardCell(
    Map<String, dynamic> card,
    Uint8List? imageBytes,
  ) {
    final number = _safeText((card['number'] ?? '').toString());
    final rawName = _safeText((card['name'] ?? '').toString());
    final name = rawName.isNotEmpty
        ? rawName
        : (number.isNotEmpty ? 'Karta #$number' : 'Karta');
    final set = _safeText((card['set'] ?? '').toString());
    final finish = _safeText((card['finish'] ?? '').toString());
    final meta = [
      if (set.isNotEmpty) set,
      if (number.isNotEmpty) '#$number',
      if (finish.isNotEmpty && finish.toLowerCase() != 'normal') finish,
    ].join(' • ');
    final quantity = math.max(1, _asInt(card['quantity'], 1));
    final unit = _asDouble(card['unitPriceEur']);
    final total = _asDouble(card['totalPriceEur']);
    final priceValue = unit > 0 ? unit : 0.0;
    final hasPrice = unit > 0;
    final priceText = _formatEur(priceValue);
    final totalText = _formatEur(total > 0 ? total : priceValue * quantity);

    final image = imageBytes == null ? null : pw.MemoryImage(imageBytes);
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Container(
          width: _cellWidth,
          height: _imageHeight,
          decoration: pw.BoxDecoration(
            color: _cardBg,
            borderRadius: pw.BorderRadius.circular(4),
            border: pw.Border.all(color: _line, width: 0.6),
          ),
          alignment: pw.Alignment.center,
          child: image != null
              ? pw.ClipRRect(
                  horizontalRadius: 3.5,
                  verticalRadius: 3.5,
                  child: pw.Image(
                    image,
                    width: _cellWidth,
                    height: _imageHeight,
                    fit: pw.BoxFit.cover,
                  ),
                )
              : pw.Column(
                  mainAxisSize: pw.MainAxisSize.min,
                  children: [
                    pw.Text(
                      'Bez obrázka',
                      style: const pw.TextStyle(fontSize: 7.5, color: _muted),
                    ),
                    if (rawName.isNotEmpty) ...[
                      pw.SizedBox(height: 3),
                      pw.Padding(
                        padding: const pw.EdgeInsets.symmetric(horizontal: 8),
                        child: pw.Text(
                          rawName,
                          maxLines: 2,
                          overflow: pw.TextOverflow.clip,
                          textAlign: pw.TextAlign.center,
                          style: pw.TextStyle(
                            fontSize: 7,
                            fontWeight: pw.FontWeight.bold,
                            color: _ink,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
        ),
        pw.SizedBox(height: 4),
        pw.SizedBox(
          height: 19,
          child: pw.Text(
            name,
            maxLines: 2,
            overflow: pw.TextOverflow.clip,
            style: pw.TextStyle(
              fontSize: 7.6,
              lineSpacing: 1.1,
              fontWeight: pw.FontWeight.bold,
              color: _ink,
            ),
          ),
        ),
        pw.SizedBox(height: 1),
        pw.SizedBox(
          height: 8,
          child: pw.Text(
            meta.isEmpty ? ' ' : meta,
            maxLines: 1,
            overflow: pw.TextOverflow.clip,
            style: const pw.TextStyle(fontSize: 6.3, color: _muted),
          ),
        ),
        pw.SizedBox(height: 2),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            pw.Text(
              hasPrice ? priceText : 'Bez ceny',
              style: pw.TextStyle(
                fontSize: hasPrice ? 8.4 : 7.2,
                fontWeight: pw.FontWeight.bold,
                color: hasPrice ? _green : _muted,
              ),
            ),
            if (quantity > 1) ...[
              pw.Spacer(),
              pw.Text(
                '×$quantity = $totalText',
                maxLines: 1,
                overflow: pw.TextOverflow.clip,
                style: const pw.TextStyle(fontSize: 6.7, color: _muted),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Future<List<Uint8List?>> _loadImages(
    List<Map<String, dynamic>> cards,
    Map<String, Uint8List?> cache,
  ) async {
    final result = List<Uint8List?>.filled(cards.length, null);
    var next = 0;
    Future<void> worker() async {
      while (true) {
        final index = next++;
        if (index >= cards.length) return;
        result[index] = await _loadCardImage(cards[index], cache);
      }
    }

    final workers = math.min(6, cards.length);
    await Future.wait(List.generate(workers, (_) => worker()));
    return result;
  }

  Future<Uint8List?> _loadCardImage(
    Map<String, dynamic> card,
    Map<String, Uint8List?> cache,
  ) async {
    final dataUri = (card['imageData'] ?? '').toString().trim();
    if (dataUri.startsWith('data:image/')) {
      final cacheKey = 'data:${dataUri.hashCode}:${dataUri.length}';
      if (cache.containsKey(cacheKey)) return cache[cacheKey];
      Uint8List? bytes;
      try {
        final comma = dataUri.indexOf(',');
        if (comma > 0) {
          final header = dataUri.substring(0, comma).toLowerCase();
          final payload = dataUri.substring(comma + 1);
          final raw = header.contains(';base64')
              ? base64Decode(payload)
              : Uint8List.fromList(utf8.encode(Uri.decodeComponent(payload)));
          bytes = _normalizeImage(raw);
        }
      } catch (_) {
        bytes = null;
      }
      cache[cacheKey] = bytes;
      return bytes;
    }

    final url = (card['imageUrl'] ?? '').toString().trim();
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      return null;
    }
    if (cache.containsKey(url)) return cache[url];
    Uint8List? bytes;
    try {
      final response = await http
          .get(
            Uri.parse(url),
            headers: const {
              'User-Agent': 'RaritioTCG/1.0',
              'Accept': 'image/*',
            },
          )
          .timeout(const Duration(seconds: 12));
      if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
        bytes = _normalizeImage(response.bodyBytes);
      }
    } catch (_) {
      bytes = null;
    }
    cache[url] = bytes;
    return bytes;
  }

  /// JPEG bytes are embedded as-is. WebP/PNG (TCGdex thumbnails, custom
  /// photos) are converted to JPEG so the PDF stays small.
  Uint8List? _normalizeImage(Uint8List bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return bytes;
    }
    try {
      final decoded = img.decodeImage(bytes);
      if (decoded == null) return null;
      return Uint8List.fromList(img.encodeJpg(decoded, quality: 84));
    } catch (_) {
      return null;
    }
  }

  static double _asDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? 0;
  }

  static int _asInt(dynamic value, int fallback) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? fallback;
  }

  static String _parseDate(dynamic value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    if (parsed == null) return '';
    final local = parsed.toLocal();
    String two(int number) => number.toString().padLeft(2, '0');
    return '${two(local.day)}. ${two(local.month)}. ${local.year}';
  }

  static String _formatEur(double value) {
    final fixed = value.toStringAsFixed(2);
    final parts = fixed.split('.');
    final grouped = parts[0].replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => '\u00a0',
    );
    final decimal = parts.length > 1 ? ',${parts[1]}' : ',00';
    return '$grouped$decimal\u00a0€';
  }

  static String _safeText(String value, {String fallback = ''}) {
    var text = value
        .replaceAll(RegExp(r'[\u0000-\u0008\u000B\u000C\u000E-\u001F]'), ' ')
        // Roboto covers Latin/Greek/Cyrillic, not CJK/Korean. The card image
        // itself still shows the original name.
        .replaceAll(
          RegExp(
            r'[\u3040-\u30FF\u3400-\u4DBF\u4E00-\u9FFF\uAC00-\uD7AF\uF900-\uFAFF]',
          ),
          '',
        )
        .replaceAll(
          RegExp(r'[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}]', unicode: true),
          '',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (text.isEmpty) return fallback;
    return text;
  }
}
