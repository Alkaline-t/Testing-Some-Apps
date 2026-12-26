/// Builds PDFs on the phone. Latin text stays selectable. Other scripts
/// (Hindi, Tamil, Urdu...) are drawn by Flutter and placed as images, because
/// the pdf package does not shape Indic text correctly.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'logic.dart';
import 'models.dart';

const paperSizes = <String, PdfPageFormat>{
  'A4': PdfPageFormat.a4,
  'Letter': PdfPageFormat.letter,
  'A5': PdfPageFormat.a5,
};

class PdfOptions {
  String title = '';
  String size = 'A4';
  bool text = true, ink = true, date = true, pageNumbers = true;
}

const _margin = 36.0;

String _simplify(String s) => s
    .replaceAll(RegExp('[‘’]'), "'")
    .replaceAll(RegExp('[“”]'), '"')
    .replaceAll(RegExp('[–—]'), '-')
    .replaceAll('…', '...')
    .replaceAll('\t', '  ');

bool _latin(String s) => s.runes.every(
  (r) => r == 10 || (r >= 32 && r <= 126) || (r >= 160 && r <= 255),
);

/// One widget per visual line, so long text can break across pages.
Future<List<pw.Widget>> _text(
  String source,
  double width,
  double size, {
  bool bold = false,
}) async {
  final out = <pw.Widget>[];
  for (final paragraph in _simplify(source).split('\n')) {
    if (paragraph.trim().isEmpty) {
      out.add(pw.SizedBox(height: size));
    } else if (_latin(paragraph)) {
      out.add(
        pw.Text(
          paragraph,
          overflow: pw.TextOverflow.span,
          style: pw.TextStyle(
            fontSize: size,
            lineSpacing: size * 0.35,
            fontWeight: bold ? pw.FontWeight.bold : null,
          ),
        ),
      );
    } else {
      out.addAll(await _textImages(paragraph, width, size, bold));
    }
  }
  return out;
}

Future<List<pw.Widget>> _textImages(
  String paragraph,
  double width,
  double size,
  bool bold,
) async {
  const scale = 3.0;
  final rtl = RegExp(r'[\u0590-\u08FF]').hasMatch(paragraph);
  final painter = TextPainter(
    text: TextSpan(
      text: paragraph,
      style: TextStyle(
        color: const ui.Color(0xFF000000),
        fontSize: size * scale,
        height: 1.45,
        fontWeight: bold ? FontWeight.bold : FontWeight.normal,
      ),
    ),
    textDirection: rtl ? ui.TextDirection.rtl : ui.TextDirection.ltr,
  )..layout(minWidth: width * scale, maxWidth: width * scale);

  final out = <pw.Widget>[];
  for (final line in painter.computeLineMetrics()) {
    final height = (line.ascent + line.descent).ceil();
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)
      ..translate(0, -(line.baseline - line.ascent));
    painter.paint(canvas, ui.Offset.zero);
    final picture = recorder.endRecording();
    final image = await picture.toImage((width * scale).ceil(), height);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();
    out.add(
      pw.Image(
        pw.MemoryImage(png!.buffer.asUint8List()),
        width: width,
        height: height / scale,
      ),
    );
  }
  painter.dispose();
  return out;
}

/// The original handwriting as vector lines.
pw.Widget _ink(Note note, int page, double width) {
  var w = width;
  var h = w / note.aspect;
  if (h > 480) {
    h = 480;
    w = h * note.aspect;
  }
  return pw.Container(
    margin: const pw.EdgeInsets.symmetric(vertical: 8),
    width: w,
    height: h,
    decoration: pw.BoxDecoration(
      border: pw.Border.all(color: PdfColors.grey400, width: 0.6),
    ),
    child: pw.CustomPaint(
      size: PdfPoint(w, h),
      painter: (canvas, size) {
        canvas
          ..setStrokeColor(PdfColors.blueGrey900)
          ..setFillColor(PdfColors.blueGrey900)
          ..setLineCap(PdfLineCap.round)
          ..setLineJoin(PdfLineJoin.round);
        for (final s in note.strokes.where((s) => s.page == page)) {
          if (s.points.isEmpty) continue;
          // PDF y grows upwards.
          double x(InkPoint p) => p.x * size.x;
          double y(InkPoint p) => (1 - p.y) * size.y;
          final first = s.points.first;
          if (s.points.length == 1) {
            canvas
              ..drawEllipse(x(first), y(first), 1.2, 1.2)
              ..fillPath();
            continue;
          }
          final pressure =
              s.points.fold(0.0, (a, p) => a + p.p) / s.points.length;
          canvas
            ..setLineWidth(size.x / 350 * (0.6 + pressure))
            ..moveTo(x(first), y(first));
          for (final p in s.points.skip(1)) {
            canvas.lineTo(x(p), y(p));
          }
          canvas.strokePath();
        }
      },
    ),
  );
}

/// [notes] must have their strokes loaded. [owners] maps profile id to name.
Future<Uint8List> buildPdf(
  List<Note> notes,
  Map<String, String> owners,
  PdfOptions options,
) async {
  final format = paperSizes[options.size] ?? PdfPageFormat.a4;
  final width = format.width - _margin * 2;
  final document = pw.Document(
    title: options.title,
    creator: 'Aura Connect',
  );

  for (final note in notes) {
    final title = notes.length == 1 && options.title.isNotEmpty
        ? options.title
        : note.title;
    final date = DateTime.fromMillisecondsSinceEpoch(note.createdAt);
    final owner = owners[note.profileId] ?? '';
    final meta = [
      if (owner.isNotEmpty) owner,
      note.profileId,
      if (options.date) '${date.day}/${date.month}/${date.year}',
    ].join('  |  ');

    final body = <pw.Widget>[
      ...await _text(title, width, 20, bold: true),
      ...await _text(meta, width, 9),
      pw.Divider(color: PdfColors.grey500, thickness: 0.6),
    ];
    if (options.ink) {
      final pages = {for (final s in note.strokes) s.page}.toList()..sort();
      for (final page in pages) {
        body.add(_ink(note, page, width));
      }
    }
    if (options.text) {
      if (note.text.trim().isEmpty) {
        body.add(
          pw.Text(
            '(This note has not been converted to text yet.)',
            style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
          ),
        );
      } else {
        body.add(pw.SizedBox(height: 10));
        body.addAll(await _text(note.text, width, 12));
      }
    }

    document.addPage(
      pw.MultiPage(
        pageFormat: format,
        margin: const pw.EdgeInsets.all(_margin),
        maxPages: 500,
        footer: options.pageNumbers
            ? (context) => pw.Align(
                alignment: pw.Alignment.centerRight,
                child: pw.Text(
                  'Page ${context.pageNumber}',
                  style: const pw.TextStyle(fontSize: 9),
                ),
              )
            : null,
        build: (context) => body,
      ),
    );
  }
  return document.save();
}

/// Writes to the app's documents folder without replacing an earlier export.
Future<File> savePdf(Uint8List bytes, String title) async {
  final dir = await getApplicationDocumentsDirectory();
  final base = safeFileName(title);
  var file = File('${dir.path}/$base.pdf');
  for (var i = 2; await file.exists(); i++) {
    file = File('${dir.path}/${base}_$i.pdf');
  }
  return file.writeAsBytes(bytes, flush: true);
}
