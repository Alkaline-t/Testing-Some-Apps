import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../logic.dart';
import '../models.dart';
import '../recognition.dart';
import '../widgets.dart';
import 'export.dart';

class ReviewScreen extends StatefulWidget {
  const ReviewScreen({super.key, required this.note, required this.profile});
  final Note note;
  final Profile profile;

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  late final AppState _app = Scope.read(context);
  late final _text = TextEditingController(text: widget.note.text);
  Map<String, List<String>> _others = {}; // uncertain word -> other readings
  Map<String, String> _memory = {};
  final _ignored = <String>{};
  bool _busy = false, _editing = false, _needModel = false;
  String? _problem;

  Note get _note => widget.note;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final memory = await _app.store.memory(widget.profile);
    if (!mounted) return;
    setState(() => _memory = memory);
    if (_text.text.isEmpty && _note.strokes.isNotEmpty) await _recognize();
  }

  @override
  void dispose() {
    _save();
    _text.dispose();
    super.dispose();
  }

  /// Stores the text and remembers what was corrected.
  Future<void> _save() async {
    final text = _text.text;
    if (text == _note.text) return;
    final pairs = _note.raw.isEmpty
        ? <(String, String)>[]
        : learnable(_note.raw, text);
    _note.text = text;
    _note.raw = text; // so the same fix is not counted twice
    _note.textAt = DateTime.now().millisecondsSinceEpoch;
    await _app.store.learn(widget.profile, pairs);
    await _app.store.saveNote(_note, withStrokes: false);
  }

  Future<void> _recognize() async {
    if (_text.text.isNotEmpty &&
        !await confirm(
          context,
          'Read the ink again?',
          'The current text is replaced.',
          action: 'Replace',
        )) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _busy = true;
      _problem = null;
      _needModel = false;
    });
    try {
      final language = widget.profile.language;
      if (!_app.recognizer.supported) {
        _problem =
            'Recognition needs an Android or iOS phone. '
            'You can still type the text.';
      } else if (!await _app.recognizer.hasModel(language)) {
        _needModel = true;
      } else {
        final lines = await _app.recognizer.recognize(
          _note.strokes,
          aspect: _note.aspect,
          language: language,
          terms: widget.profile.termList,
        );
        if (lines.isEmpty) {
          _problem =
              'Nothing could be read. Write a little larger and '
              'keep lines apart.';
        } else {
          _text.text = Recognizer.plain(lines);
          _others = {
            for (final line in lines)
              for (final w in line)
                if (w.alternatives.isNotEmpty) w.text: w.alternatives,
          };
          _note.raw = _text.text;
          // Store the fresh reading so only later edits count as corrections.
          _note.text = _text.text;
          _note.textAt = DateTime.now().millisecondsSinceEpoch;
          await _app.store.saveNote(_note, withStrokes: false);
        }
      }
    } catch (e) {
      _problem = 'Recognition failed: $e';
    }
    if (mounted) setState(() => _busy = false);
  }

  String? _suggestion(String word) =>
      _ignored.contains(word) ? null : suggestionFor(word, _memory);

  void _replace(int start, int end, String value) =>
      setState(() => _text.text = _text.text.replaceRange(start, end, value));

  void _applyAll() {
    final matches = RegExp(r'\S+').allMatches(_text.text).toList();
    var result = _text.text;
    for (final m in matches.reversed) {
      final better = _suggestion(m[0]!);
      if (better != null) result = result.replaceRange(m.start, m.end, better);
    }
    setState(() => _text.text = result);
  }

  Future<void> _fix(RegExpMatch m) async {
    final word = m[0]!;
    var typed = word;
    final suggestion = _suggestion(word);
    final value = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            if (suggestion != null) ...[
              const Text('From your corrections'),
              Wrap(
                spacing: 8,
                children: [
                  ActionChip(
                    label: Text(suggestion),
                    onPressed: () => Navigator.pop(context, suggestion),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context, '\u0000'),
                    child: const Text('Keep as written'),
                  ),
                ],
              ),
            ],
            if (_others[word] != null) ...[
              const Text('Other readings'),
              Wrap(
                spacing: 8,
                children: [
                  for (final other in _others[word]!)
                    ActionChip(
                      label: Text(other),
                      onPressed: () => Navigator.pop(context, other),
                    ),
                ],
              ),
            ],
            TextFormField(
              initialValue: word,
              decoration: const InputDecoration(
                labelText: 'Type the right word',
              ),
              onChanged: (v) => typed = v,
              onFieldSubmitted: (v) => Navigator.pop(context, v),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, typed),
              child: const Text('Use this'),
            ),
          ],
        ),
      ),
    );
    if (value == null || !mounted) return;
    if (value == '\u0000') {
      setState(() => _ignored.add(word));
    } else {
      _replace(m.start, m.end, value.trim());
    }
  }

  Widget _words() {
    final scheme = Theme.of(context).colorScheme;
    var offset = 0;
    final rows = <Widget>[];
    for (final line in _text.text.split('\n')) {
      final base = offset;
      offset += line.length + 1;
      rows.add(
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final m in RegExp(r'\S+').allMatches(_text.text))
              if (m.start >= base && m.end <= base + line.length)
                ActionChip(
                  label: Text(m[0]!),
                  backgroundColor: _suggestion(m[0]!) != null
                      ? scheme.primaryContainer
                      : null,
                  side: _others.containsKey(m[0])
                      ? BorderSide(color: scheme.error, width: 1.5)
                      : null,
                  onPressed: () => _fix(m),
                ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 10,
      children: rows,
    );
  }

  @override
  Widget build(BuildContext context) {
    final suggestions = RegExp(r'\S+')
        .allMatches(_text.text)
        .where((m) => _suggestion(m[0]!) != null)
        .length;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Check the text'),
        actions: [
          IconButton(
            tooltip: 'Copy',
            icon: const Icon(Icons.copy),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: _text.text));
              toast(context, 'Copied');
            },
          ),
          IconButton(
            tooltip: 'PDF',
            icon: const Icon(Icons.picture_as_pdf),
            onPressed: () async {
              await _save();
              if (context.mounted) {
                await open(context, ExportScreen(noteIds: [_note.id]));
              }
            },
          ),
          IconButton(
            tooltip: 'Done',
            icon: const Icon(Icons.check),
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
      body: _busy
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_needModel)
                  ModelTile(widget.profile.language, onReady: _recognize),
                if (_problem != null)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.warning_amber),
                      title: Text(_problem!),
                    ),
                  ),
                if (suggestions > 0)
                  Card(
                    child: ListTile(
                      title: Text(
                        '$suggestions suggestion(s) for '
                        '${widget.profile.name}',
                      ),
                      trailing: FilledButton(
                        onPressed: _applyAll,
                        child: const Text('Apply all'),
                      ),
                    ),
                  ),
                if (_others.isNotEmpty && !_editing)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Red outline: the recognizer was unsure. '
                      'Tap a word to fix it.',
                    ),
                  ),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('Tap words')),
                    ButtonSegment(value: true, label: Text('Type freely')),
                  ],
                  selected: {_editing},
                  onSelectionChanged: (v) => setState(() => _editing = v.first),
                ),
                const SizedBox(height: 12),
                if (_editing)
                  TextField(
                    controller: _text,
                    minLines: 8,
                    maxLines: null,
                    onChanged: (_) => setState(() {}),
                  )
                else if (_text.text.trim().isEmpty)
                  const Text('No text yet.')
                else
                  _words(),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: _note.strokes.isEmpty ? null : _recognize,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Read the ink again'),
                ),
              ],
            ),
    );
  }
}
