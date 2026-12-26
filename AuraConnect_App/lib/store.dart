/// SQLite storage. Strokes get one row each, because Android limits a single
/// row to about 2 MB and a long note would pass that as one blob.
import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'logic.dart';
import 'models.dart';

const _tables = ['profiles', 'notes', 'strokes', 'corrections', 'samples'];

class Store {
  Store._(this._db);
  final Database _db;

  static Future<Store> open() async {
    final db = await openDatabase(
      p.join(await getDatabasesPath(), 'handwriting.db'),
      version: 1,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, _) async {
        await db.execute('''CREATE TABLE profiles(
          id TEXT PRIMARY KEY, name TEXT NOT NULL, language TEXT NOT NULL,
          createdAt INTEGER NOT NULL, terms TEXT NOT NULL DEFAULT '')''');
        await db.execute(
          '''CREATE TABLE notes(
          id TEXT PRIMARY KEY,
          profileId TEXT NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
          title TEXT NOT NULL, folder TEXT, text TEXT, raw TEXT, aspect REAL,
          createdAt INTEGER, updatedAt INTEGER, inkAt INTEGER, textAt INTEGER)''',
        );
        await db.execute('''CREATE TABLE strokes(
          noteId TEXT NOT NULL REFERENCES notes(id) ON DELETE CASCADE,
          seq INTEGER NOT NULL, data TEXT NOT NULL,
          PRIMARY KEY(noteId, seq))''');
        await db.execute('''CREATE TABLE corrections(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          profileId TEXT NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
          language TEXT NOT NULL, observed TEXT NOT NULL,
          preferred TEXT NOT NULL, count INTEGER NOT NULL, createdAt INTEGER,
          UNIQUE(profileId, language, observed, preferred))''');
        await db.execute('''CREATE TABLE samples(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          profileId TEXT NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
          expected TEXT, recognized TEXT, strokes TEXT, createdAt INTEGER)''');
      },
    );
    return Store._(db);
  }

  static int get _now => DateTime.now().millisecondsSinceEpoch;

  // Profiles ----------------------------------------------------------------

  Future<List<Profile>> profiles() async => (await _db.query(
    'profiles',
    orderBy: 'createdAt',
  )).map(Profile.fromMap).toList();

  Future<Profile?> profile(String id) async {
    final rows = await _db.query('profiles', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : Profile.fromMap(rows.first);
  }

  /// Update then insert. INSERT OR REPLACE would delete the old row first and
  /// take the profile's notes with it.
  Future<void> _upsert(
    DatabaseExecutor db,
    String table,
    Map<String, Object?> row,
  ) async {
    final changed = await db.update(
      table,
      row,
      where: 'id = ?',
      whereArgs: [row['id']],
    );
    if (changed == 0) await db.insert(table, row);
  }

  Future<void> saveProfile(Profile profile) =>
      _upsert(_db, 'profiles', profile.toMap());

  Future<void> deleteProfile(String id) =>
      _db.delete('profiles', where: 'id = ?', whereArgs: [id]);

  // Notes -------------------------------------------------------------------

  /// Notes without their strokes, newest first.
  Future<List<Note>> notes({String? profileId}) async => (await _db.query(
    'notes',
    where: profileId == null ? null : 'profileId = ?',
    whereArgs: profileId == null ? null : [profileId],
    orderBy: 'updatedAt DESC',
  )).map((m) => Note.fromMap(m)).toList();

  Future<List<InkStroke>> _strokes(String noteId) async =>
      (await _db.query(
            'strokes',
            where: 'noteId = ?',
            whereArgs: [noteId],
            orderBy: 'seq',
          ))
          .map(
            (r) => InkStroke.fromJson(
              jsonDecode(r['data'] as String) as Map<String, dynamic>,
            ),
          )
          .toList();

  Future<Note?> note(String id) async {
    final rows = await _db.query('notes', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return null;
    return Note.fromMap(rows.first, await _strokes(id));
  }

  /// Saves the note. Pass [withStrokes] false when the ink was not loaded or
  /// not changed, so it is left alone.
  Future<void> saveNote(Note note, {bool withStrokes = true}) async {
    note.updatedAt = _now;
    // Snapshot first: the pad may add points while the database is busy.
    final ink = withStrokes
        ? [
            for (final s in note.strokes)
              if (s.points.isNotEmpty) jsonEncode(s.toJson()),
          ]
        : null;
    await _db.transaction((txn) async {
      await _upsert(txn, 'notes', note.toMap());
      if (ink == null) return;
      await txn.delete('strokes', where: 'noteId = ?', whereArgs: [note.id]);
      final batch = txn.batch();
      for (var i = 0; i < ink.length; i++) {
        batch.insert('strokes', {'noteId': note.id, 'seq': i, 'data': ink[i]});
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> deleteNote(String id) =>
      _db.delete('notes', where: 'id = ?', whereArgs: [id]);

  // Recognition memory --------------------------------------------------------

  Future<void> learn(Profile profile, List<(String, String)> pairs) async {
    for (final (observed, preferred) in pairs) {
      final key = [profile.id, profile.language, observed, preferred];
      final changed = await _db.rawUpdate(
        'UPDATE corrections SET count = count + 1, createdAt = ? '
        'WHERE profileId = ? AND language = ? AND observed = ? '
        'AND preferred = ?',
        [_now, ...key],
      );
      if (changed == 0) {
        await _db.insert('corrections', {
          'profileId': profile.id,
          'language': profile.language,
          'observed': observed,
          'preferred': preferred,
          'count': 1,
          'createdAt': _now,
        });
      }
    }
  }

  Future<List<CorrectionRule>> rules(Profile profile) async =>
      (await _db.query(
            'corrections',
            where: 'profileId = ? AND language = ?',
            whereArgs: [profile.id, profile.language],
            orderBy: 'count DESC, createdAt DESC',
          ))
          .map(
            (r) => CorrectionRule(
              r['id'] as int,
              r['observed'] as String,
              r['preferred'] as String,
              r['count'] as int,
            ),
          )
          .toList();

  /// The most used replacement for each observed word.
  Future<Map<String, String>> memory(Profile profile) async {
    final map = <String, String>{};
    for (final rule in await rules(profile)) {
      map.putIfAbsent(rule.observed, () => rule.preferred);
    }
    return map;
  }

  Future<void> deleteRule(int id) =>
      _db.delete('corrections', where: 'id = ?', whereArgs: [id]);

  Future<void> addSample(
    Profile profile,
    String expected,
    String recognized,
    List<InkStroke> strokes,
  ) async {
    await _db.insert('samples', {
      'profileId': profile.id,
      'expected': expected,
      'recognized': recognized,
      'strokes': jsonEncode([for (final s in strokes) s.toJson()]),
      'createdAt': _now,
    });
    await learn(profile, learnable(recognized, expected));
  }

  Future<List<Sample>> samples(String profileId) async =>
      (await _db.query(
            'samples',
            columns: ['id', 'expected', 'recognized', 'createdAt'],
            where: 'profileId = ?',
            whereArgs: [profileId],
            orderBy: 'createdAt DESC',
          ))
          .map(
            (r) => Sample(
              r['id'] as int,
              r['expected'] as String,
              r['recognized'] as String,
              r['createdAt'] as int,
            ),
          )
          .toList();

  Future<void> deleteSample(int id) =>
      _db.delete('samples', where: 'id = ?', whereArgs: [id]);

  // Backup ------------------------------------------------------------------

  Future<String> exportJson() async => jsonEncode({
    'app': 'handwriting_app',
    'version': 1,
    for (final table in _tables) table: await _db.query(table),
  });

  /// Merges a backup into the current data. All or nothing.
  Future<void> importJson(String source) async {
    final data = jsonDecode(source);
    if (data is! Map || data['app'] != 'handwriting_app') {
      throw const FormatException('Not a backup from this app');
    }
    await _db.transaction((txn) async {
      for (final table in _tables) {
        final restoredStrokeNotes = <Object?>{};
        for (final item in (data[table] as List? ?? const [])) {
          final row = Map<String, Object?>.from(item as Map);
          switch (table) {
            case 'profiles' || 'notes':
              await _upsert(txn, table, row);
            case 'strokes':
              if (restoredStrokeNotes.add(row['noteId'])) {
                await txn.delete(
                  'strokes',
                  where: 'noteId = ?',
                  whereArgs: [row['noteId']],
                );
              }
              await txn.insert(table, row);
            default:
              row.remove('id'); // local numbering may differ
              await txn.insert(
                table,
                row,
                conflictAlgorithm: ConflictAlgorithm.ignore,
              );
          }
        }
      }
    });
  }
}
