import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../ink_canvas.dart';
import '../logic.dart';
import '../models.dart';
import '../recognition.dart';
import '../theme.dart';
import '../widgets.dart';

const _prompts = <String, List<String>>{
  'en': [
    'The quick brown fox jumps over the lazy dog',
    'Science chapter one',
    'Pack my box with five dozen jugs',
    '0123456789',
  ],
  'hi': ['भारत मेरा देश है', 'विज्ञान का पहला अध्याय', 'नमस्ते दोस्तों'],
};

/// The user writes a known sentence. The pair is stored, and every mistake of
/// the recognizer becomes a correction for this profile.
class CalibrationScreen extends StatefulWidget {
  const CalibrationScreen({super.key, required this.profile});
  final Profile profile;

  @override
  State<CalibrationScreen> createState() => _CalibrationScreenState();
}

class _CalibrationScreenState extends State<CalibrationScreen> {
  late final AppState _app = Scope.read(context);
  late final List<String> _list =
      _prompts[widget.profile.language.split('-').first] ??
      widget.profile.termList;
  late final _expected = TextEditingController(
    text: _list.isEmpty ? '' : _list.first,
  );
  final _strokes = <InkStroke>[];
  final _repaint = ValueNotifier(0);
  StreamSubscription<Map<String, dynamic>>? _pad;
  int _index = 0;
  bool _busy = false;
  String? _result;

  late final _recorder = StrokeRecorder(
    strokes: () => _strokes,
    page: () => 0,
    onBegin: () {},
    onPoint: () => _repaint.value++,
    onEnd: () => _repaint.value++,
  );

  @override
  void initState() {
    super.initState();
    _pad = _app.pad.messages.listen((m) {
      if (!_recorder.pad(m) && m['type'] == 'clear') _clear();
    });
  }

  @override
  void dispose() {
    _pad?.cancel();
    _expected.dispose();
    _repaint.dispose();
    super.dispose();
  }

  void _clear() {
    _recorder.reset();
    _strokes.clear();
    _repaint.value++;
  }

  Future<void> _check() async {
    final expected = _expected.text.trim();
    final language = widget.profile.language;
    if (expected.isEmpty || _strokes.isEmpty) {
      return toast(context, 'Type the sentence and write it first.');
    }
    setState(() => _busy = true);
    String message;
    try {
      if (!await _app.recognizer.hasModel(language)) {
        message = 'Download the recognition model first (above).';
      } else {
        final read = Recognizer.plain(
          await _app.recognizer.recognize(
            _strokes,
            aspect: _app.aspect,
            language: language,
          ),
        ).replaceAll('\n', ' ');
        await _app.store.addSample(
          widget.profile,
          expected,
          read,
          List.of(_strokes),
        );
        final match =
            (100 *
                    math.max(
                      0,
                      1 - editDistance(expected, read) / expected.length,
                    ))
                .round();
        message = 'Read as: $read\nMatch: $match%. Sample saved.';
        _clear();
        if (_list.isNotEmpty) {
          _index = (_index + 1) % _list.length;
          _expected.text = _list[_index];
        }
      }
    } catch (e) {
      message = 'Recognition unavailable: $e';
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _result = message;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text('Samples: ${widget.profile.name}'),
      actions: const [PadChip()],
    ),
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          spacing: 8,
          children: [
            ModelTile(widget.profile.language),
            TextField(
              controller: _expected,
              decoration: const InputDecoration(
                labelText: 'Write exactly this (you can edit it)',
              ),
            ),
            Expanded(
              child: InkSurface(
                aspect: _app.aspect,
                recorder: _recorder,
                painter: InkPainter(
                  strokes: () => _strokes,
                  page: 0,
                  colors: Theme.of(context).extension<PaperColors>()!,
                  paper: _app.paper,
                  repaint: _repaint,
                ),
              ),
            ),
            if (_result != null) Text(_result!),
            Row(
              spacing: 12,
              children: [
                OutlinedButton(onPressed: _clear, child: const Text('Clear')),
                Expanded(
                  child: FilledButton(
                    onPressed: _busy ? null : _check,
                    child: Text(_busy ? 'Reading...' : 'Check and save'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
