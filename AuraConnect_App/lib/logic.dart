import 'dart:math' as math;

import 'models.dart';

/// Groups strokes into written lines, top to bottom. The recognizer works
/// much better on one line at a time. Writing order is kept inside a line.
List<List<InkStroke>> groupLines(List<InkStroke> strokes) {
  final boxes = <(int, double, double)>[]; // index, top, bottom
  for (var i = 0; i < strokes.length; i++) {
    if (strokes[i].points.isEmpty) continue;
    final ys = strokes[i].points.map((p) => p.y);
    boxes.add((i, ys.reduce(math.min), ys.reduce(math.max)));
  }
  if (boxes.isEmpty) return [];

  // Small marks (dots, dashes) must not start their own line.
  final heights = boxes.map((b) => b.$3 - b.$2).toList()..sort();
  final typical = math.max(heights[(heights.length * 3) ~/ 4], 0.02);

  boxes.sort((a, b) => (a.$2 + a.$3).compareTo(b.$2 + b.$3));
  final lines = <List<int>>[];
  var centre = 0.0;
  for (final b in boxes) {
    final c = (b.$2 + b.$3) / 2;
    if (lines.isEmpty || c - centre > typical * 0.8) {
      lines.add([b.$1]);
      centre = c;
    } else {
      lines.last.add(b.$1);
      centre += (c - centre) / lines.last.length;
    }
  }
  return [
    for (final l in lines) [for (final i in l..sort()) strokes[i]],
  ];
}

List<String> words(String s) =>
    s.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();

/// Word pairs the user changed one-for-one (for example teh -> the).
/// Uses a longest-common-subsequence alignment so added or removed words
/// do not shift everything after them.
List<(String, String)> corrections(String recognized, String corrected) {
  final a = words(recognized), b = words(corrected);
  final dp = List.generate(a.length + 1, (_) => List.filled(b.length + 1, 0));
  for (var i = a.length - 1; i >= 0; i--) {
    for (var j = b.length - 1; j >= 0; j--) {
      dp[i][j] = a[i] == b[j]
          ? dp[i + 1][j + 1] + 1
          : math.max(dp[i + 1][j], dp[i][j + 1]);
    }
  }
  final result = <(String, String)>[];
  var gapA = <String>[], gapB = <String>[];
  void flush() {
    if (gapA.length == gapB.length) {
      for (var k = 0; k < gapA.length; k++) {
        result.add((gapA[k], gapB[k]));
      }
    }
    gapA = [];
    gapB = [];
  }

  var i = 0, j = 0;
  while (i < a.length || j < b.length) {
    if (i < a.length && j < b.length && a[i] == b[j]) {
      flush();
      i++;
      j++;
    } else if (j >= b.length ||
        (i < a.length && dp[i + 1][j] >= dp[i][j + 1])) {
      gapA.add(a[i++]);
    } else {
      gapB.add(b[j++]);
    }
  }
  flush();
  return result;
}

/// A message from the pad, checked before the app uses it.
/// Returns null for anything malformed.
Map<String, dynamic>? validateMessage(Object? decoded) {
  if (decoded is! Map<String, dynamic>) return null;
  switch (decoded['type']) {
    case 'hello':
      return (decoded['code'] ?? decoded['pair_code']) is String
          ? decoded
          : null;
    case 'pair_request':
      return decoded['pairing_code'] is String ? decoded : null;
    case 'stroke_start':
    case 'point':
      if (decoded['type'] == 'stroke_start' &&
          !decoded.containsKey('x') &&
          !decoded.containsKey('y')) {
        return decoded;
      }
      final x = decoded['x'], y = decoded['y'];
      final t = decoded['t_ms'] ?? decoded['t'];
      final p = decoded['pressure'];
      bool unit(Object? v) => v is num && v >= 0 && v <= 1;
      return unit(x) &&
              unit(y) &&
              (t == null || t is int) &&
              (p == null || unit(p))
          ? decoded
          : null;
    case 'stroke_end':
    case 'clear':
    case 'undo':
    case 'redo':
    case 'page_next':
    case 'page_prev':
    case 'ping':
      return decoded;
    default:
      return null;
  }
}

InkPoint pointFrom(Map<String, dynamic> m) => InkPoint(
  (m['x'] as num).toDouble(),
  (m['y'] as num).toDouble(),
  (m['t_ms'] ?? m['t'] ?? 0) as int,
  (m['pressure'] as num?)?.toDouble() ?? 0.5,
);

String safeFileName(String title) {
  final s = title
      .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '')
      .trim()
      .replaceAll(RegExp(r'\s+'), '_');
  if (s.isEmpty) return 'note';
  return s.length > 60 ? s.substring(0, 60) : s;
}

// ---------------------------------------------------------------------------
// Correction memory
// ---------------------------------------------------------------------------

final _edgePunctuation = RegExp(r'^[.,;:!?()\[\]{}"]+|[.,;:!?()\[\]{}"]+$');

/// The word without surrounding punctuation.
String bare(String word) => word.replaceAll(_edgePunctuation, '');

int editDistance(String a, String b) {
  final x = a.runes.toList(), y = b.runes.toList();
  var previous = List.generate(y.length + 1, (i) => i);
  List<int>? beforePrevious;
  for (var i = 1; i <= x.length; i++) {
    final current = List.filled(y.length + 1, i);
    for (var j = 1; j <= y.length; j++) {
      final cost = x[i - 1] == y[j - 1] ? 0 : 1;
      current[j] = math.min(
        math.min(current[j - 1] + 1, previous[j] + 1),
        previous[j - 1] + cost,
      );
      if (i > 1 && j > 1 && x[i - 1] == y[j - 2] && x[i - 2] == y[j - 1]) {
        current[j] = math.min(current[j], beforePrevious![j - 2] + 1);
      }
    }
    beforePrevious = previous;
    previous = current;
  }
  return previous[y.length];
}

/// Edits worth remembering: a recognition mistake looks similar to the fix.
/// Replacing a word with an unrelated one is a content change, not a mistake.
List<(String, String)> learnable(String recognized, String corrected) => [
  for (final (a, b) in corrections(recognized, corrected))
    if (bare(a).isNotEmpty &&
        bare(b).isNotEmpty &&
        bare(a) != bare(b) &&
        editDistance(bare(a).toLowerCase(), bare(b).toLowerCase()) <=
            math.max(1, bare(b).runes.length ~/ 2))
      (bare(a), bare(b)),
];

/// The remembered replacement for [word], keeping its punctuation and
/// capital letter. Returns null when the profile has nothing for it.
String? suggestionFor(String word, Map<String, String> memory) {
  final core = bare(word);
  if (core.isEmpty) return null;
  var found = memory[core];
  if (found == null) {
    final lower = core.toLowerCase();
    final capitalised = core != lower;
    final match = memory[lower];
    if (match != null && capitalised && match.isNotEmpty) {
      found = match[0].toUpperCase() + match.substring(1);
    }
  }
  return found == null || found == core ? null : word.replaceFirst(core, found);
}

/// For each word of the best candidate, the other readings the recognizer
/// considered. A non-empty entry marks the word as uncertain.
List<List<String>> alternatives(List<String> candidates) {
  if (candidates.isEmpty) return [];
  final best = words(candidates.first);
  final result = List.generate(best.length, (_) => <String>[]);
  for (final candidate in candidates.skip(1).take(4)) {
    final other = words(candidate);
    if (other.length != best.length) continue;
    for (var i = 0; i < best.length; i++) {
      if (other[i] != best[i] && !result[i].contains(other[i])) {
        result[i].add(other[i]);
      }
    }
  }
  return result;
}

/// Prefer a candidate that contains more of the profile's own terms.
String preferTerms(List<String> candidates, List<String> terms) {
  if (candidates.isEmpty) return '';
  final wanted = terms.map((e) => e.toLowerCase()).toSet();
  int score(String c) =>
      words(c).where((w) => wanted.contains(bare(w).toLowerCase())).length;
  var best = candidates.first;
  for (final c in candidates.take(5)) {
    if (score(c) > score(best)) best = c;
  }
  return best;
}

// ---------------------------------------------------------------------------
// Replay
// ---------------------------------------------------------------------------

/// A playback time in milliseconds for every point. Pauses between strokes
/// are shortened so the replay never sits idle.
List<List<int>> replayTimeline(List<InkStroke> strokes) {
  var clock = 0;
  final result = <List<int>>[];
  for (final stroke in strokes) {
    final times = <int>[];
    int? last;
    for (final point in stroke.points) {
      if (last != null) clock += (point.t - last).clamp(1, 60);
      last = point.t;
      times.add(clock);
    }
    result.add(times);
    clock += 120;
  }
  return result;
}

/// The next free id in the HC001, HC002, ... series.
String nextProfileId(Iterable<String> existing) {
  var highest = 0;
  for (final id in existing) {
    final n = int.tryParse(RegExp(r'^HC(\d+)$').firstMatch(id)?.group(1) ?? '');
    if (n != null && n > highest) highest = n;
  }
  return 'HC${(highest + 1).toString().padLeft(3, '0')}';
}
