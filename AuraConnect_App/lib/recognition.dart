/// On-device handwriting recognition with Google ML Kit (Android and iOS).
/// The engine reads stroke sequences directly, so no image OCR is involved.
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_digital_ink_recognition/google_mlkit_digital_ink_recognition.dart';

import 'logic.dart';
import 'models.dart';

/// Tags from ML Kit's list of base models.
const languages = <String, String>{
  'en-US': 'English (US)',
  'en-IN': 'English (India)',
  'en-GB': 'English (UK)',
  'hi': 'हिन्दी (Hindi)',
  'hi-Latn': 'Hinglish',
  'mr': 'मराठी (Marathi)',
  'bn': 'বাংলা (Bangla)',
  'as': 'অসমীয়া (Assamese)',
  'gu': 'ગુજરાતી (Gujarati)',
  'pa': 'ਪੰਜਾਬੀ (Punjabi)',
  'or': 'ଓଡ଼ିଆ (Odia)',
  'ta': 'தமிழ் (Tamil)',
  'te': 'తెలుగు (Telugu)',
  'kn': 'ಕನ್ನಡ (Kannada)',
  'ml': 'മലയാളം (Malayalam)',
  'ur': 'اردو (Urdu)',
  'ne': 'नेपाली (Nepali)',
};

class RecognizedWord {
  RecognizedWord(this.text, this.alternatives);
  String text;
  final List<String> alternatives; // non-empty means uncertain
}

class Recognizer {
  bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  DigitalInkRecognizerModelManager get _models =>
      DigitalInkRecognizerModelManager();

  Future<bool> hasModel(String language) async =>
      supported && await _models.isModelDownloaded(language);

  Future<bool> download(String language) =>
      _models.downloadModel(language, isWifiRequired: false);

  /// Recognizes line by line, page by page. Returns lines of words.
  Future<List<List<RecognizedWord>>> recognize(
    List<InkStroke> strokes, {
    required double aspect,
    required String language,
    List<String> terms = const [],
  }) async {
    final recognizer = DigitalInkRecognizer(languageCode: language);
    const scale = 1000.0; // model works in pixel-like units
    final lines = <List<RecognizedWord>>[];
    var before = '';
    try {
      final pages = {for (final s in strokes) s.page}.toList()..sort();
      for (final page in pages) {
        for (final line in groupLines(
          strokes.where((s) => s.page == page).toList(),
        )) {
          var top = 1.0, bottom = 0.0;
          final ink = Ink();
          ink.strokes = [
            for (final s in line)
              Stroke()
                ..points = [
                  for (final p in s.points)
                    StrokePoint(
                      x: p.x * aspect * scale,
                      y: p.y * scale,
                      t: p.t,
                    ),
                ],
          ];
          for (final s in line) {
            for (final p in s.points) {
              top = math.min(top, p.y);
              bottom = math.max(bottom, p.y);
            }
          }
          final found = await recognizer.recognize(
            ink,
            context: DigitalInkRecognitionContext(
              preContext: before.length > 20
                  ? before.substring(before.length - 20)
                  : before,
              writingArea: WritingArea(
                width: aspect * scale,
                height: math.max((bottom - top) * scale * 1.3, 60),
              ),
            ),
          );
          if (found.isEmpty) continue;
          var candidates = [for (final c in found) c.text];
          final best = preferTerms(candidates, terms);
          candidates = [best, ...candidates.where((c) => c != best)];
          final others = alternatives(candidates);
          final tokens = words(best);
          lines.add([
            for (var i = 0; i < tokens.length; i++)
              RecognizedWord(tokens[i], others[i]),
          ]);
          before = '$before $best';
        }
      }
    } finally {
      await recognizer.close();
    }
    return lines;
  }

  static String plain(List<List<RecognizedWord>> lines) =>
      lines.map((l) => l.map((w) => w.text).join(' ')).join('\n');
}
