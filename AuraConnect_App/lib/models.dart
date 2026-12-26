/// Plain data classes. No Flutter imports, so they can be unit tested.
class InkPoint {
  final double x, y; // normalized 0..1
  final int t; // milliseconds
  final double p; // pressure 0..1
  const InkPoint(this.x, this.y, this.t, [this.p = 0.5]);

  static double _round(double v) => (v * 10000).round() / 10000;
  List<num> toJson() => [_round(x), _round(y), t, _round(p)];
  factory InkPoint.fromJson(List<dynamic> j) => InkPoint(
    (j[0] as num).toDouble(),
    (j[1] as num).toDouble(),
    (j[2] as num).toInt(),
    (j[3] as num).toDouble(),
  );
}

class InkStroke {
  final int page;
  final List<InkPoint> points;
  InkStroke(this.page, [List<InkPoint>? points]) : points = points ?? [];

  Map<String, dynamic> toJson() => {
    'page': page,
    'points': points.map((e) => e.toJson()).toList(),
  };
  factory InkStroke.fromJson(Map<String, dynamic> j) => InkStroke(
    j['page'] as int,
    (j['points'] as List).map((e) => InkPoint.fromJson(e as List)).toList(),
  );
}

class Profile {
  final String id;
  String name, language;
  String terms; // preferred words, comma separated
  final int createdAt;
  Profile(this.id, this.name, this.language, this.createdAt, [this.terms = '']);

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name,
    'language': language,
    'createdAt': createdAt,
    'terms': terms,
  };
  factory Profile.fromMap(Map<String, Object?> m) => Profile(
    m['id'] as String,
    m['name'] as String,
    m['language'] as String,
    m['createdAt'] as int,
    m['terms'] as String? ?? '',
  );

  List<String> get termList => terms
      .split(RegExp(r'[,\n]'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
}

class Note {
  final String id, profileId;
  String title, folder;
  String text; // the text the user sees and exports
  String raw; // what the recognizer (or last save) produced, for learning
  List<InkStroke> strokes;
  double aspect; // writing surface width / height
  final int createdAt;
  int updatedAt, inkAt, textAt;

  Note({
    required this.id,
    required this.profileId,
    required this.title,
    required this.createdAt,
    this.folder = '',
    this.text = '',
    this.raw = '',
    List<InkStroke>? strokes,
    this.aspect = 1.6,
    int? updatedAt,
    this.inkAt = 0,
    this.textAt = 0,
  }) : strokes = strokes ?? [],
       updatedAt = updatedAt ?? createdAt;

  int get pageCount => strokes.fold(0, (m, s) => s.page > m ? s.page : m) + 1;

  /// True when something was written after the text was last produced.
  bool get textIsStale => text.isNotEmpty && inkAt > textAt;

  /// Everything except the strokes, which live in their own table.
  Map<String, Object?> toMap() => {
    'id': id,
    'profileId': profileId,
    'title': title,
    'folder': folder,
    'text': text,
    'raw': raw,
    'aspect': aspect,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
    'inkAt': inkAt,
    'textAt': textAt,
  };
  factory Note.fromMap(Map<String, Object?> m, [List<InkStroke>? strokes]) =>
      Note(
        id: m['id'] as String,
        profileId: m['profileId'] as String,
        title: m['title'] as String,
        folder: m['folder'] as String? ?? '',
        text: m['text'] as String? ?? '',
        raw: m['raw'] as String? ?? '',
        aspect: (m['aspect'] as num?)?.toDouble() ?? 1.6,
        createdAt: m['createdAt'] as int,
        updatedAt: m['updatedAt'] as int?,
        inkAt: m['inkAt'] as int? ?? 0,
        textAt: m['textAt'] as int? ?? 0,
        strokes: strokes,
      );
}

class CorrectionRule {
  final int id, count;
  final String observed, preferred;
  CorrectionRule(this.id, this.observed, this.preferred, this.count);
}

class Sample {
  final int id, createdAt;
  final String expected, recognized;
  Sample(this.id, this.expected, this.recognized, this.createdAt);
}
