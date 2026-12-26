import 'dart:async';

import 'package:flutter/material.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../app_state.dart';
import '../ink_canvas.dart';
import '../logic.dart';
import '../models.dart';
import '../recognition.dart';
import '../theme.dart';
import '../widgets.dart';
import 'export.dart';
import 'review.dart';

class WritingScreen extends StatefulWidget {
  const WritingScreen({super.key, required this.note});
  final Note note; // strokes loaded

  @override
  State<WritingScreen> createState() => _WritingScreenState();
}

class _WritingScreenState extends State<WritingScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AppState _app = Scope.read(context);
  late final Note _note = widget.note;
  late int _pages = _note.pageCount;
  int _page = 0;
  bool _touch = true, _dirty = false, _deleted = false, _previewing = false;
  String _preview = '';
  final _undo = <List<InkStroke>>[], _redo = <List<InkStroke>>[];
  final _repaint = ValueNotifier(0);
  Timer? _saveTimer, _previewTimer;
  StreamSubscription<Map<String, dynamic>>? _pad;
  late final _replay = AnimationController(vsync: this)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) _stopReplay();
    });
  List<List<int>>? _timeline;
  int _replayEnd = 0;

  late final _recorder = StrokeRecorder(
    strokes: () => _note.strokes,
    page: () => _page,
    onBegin: () {
      _stopReplay();
      _remember();
    },
    onPoint: () => _repaint.value++,
    onEnd: _changed,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pad = _app.pad.messages.listen(_onPad);
    _app.pad.send({'type': 'resume'});
    if (_app.keepAwake) WakelockPlus.enable().ignore();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pad?.cancel();
    _app.pad.send({'type': 'pause'});
    _saveTimer?.cancel();
    _previewTimer?.cancel();
    WakelockPlus.disable().ignore();
    if (!_deleted) {
      if (_note.strokes.isEmpty && _note.text.isEmpty) {
        _app.store.deleteNote(_note.id);
      } else {
        _save();
      }
    }
    _replay.dispose();
    _repaint.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _save();
  }

  Future<void> _save() async {
    _saveTimer?.cancel();
    if (!_dirty || _deleted) return;
    _dirty = false;
    await _app.store.saveNote(_note);
  }

  void _onPad(Map<String, dynamic> m) {
    if (!mounted) return;
    if (m['type'] == 'stroke_start' && _note.strokes.isEmpty) {
      final shape = _app.pad.padAspect;
      if (shape != null) setState(() => _note.aspect = shape);
    }
    if (_recorder.pad(m)) return;
    switch (m['type']) {
      case 'clear':
        _clear();
      case 'undo':
        _step(_undo, _redo);
      case 'redo':
        _step(_redo, _undo);
      case 'page_next':
        _turn(_page + 1);
      case 'page_prev':
        _turn(_page - 1);
    }
  }

  void _remember() {
    _undo.add(List.of(_note.strokes));
    if (_undo.length > 100) _undo.removeAt(0);
    _redo.clear();
  }

  void _changed() {
    _note.inkAt = DateTime.now().millisecondsSinceEpoch;
    _dirty = true;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 800), _save);
    _previewTimer?.cancel();
    if (_app.livePreview) {
      _previewTimer = Timer(const Duration(milliseconds: 1200), _livePreview);
    }
    if (mounted) setState(() {});
    _repaint.value++;
  }

  Future<void> _livePreview() async {
    if (_previewing || !mounted) return;
    _previewing = true;
    String result;
    try {
      final profile = await _app.store.profile(_note.profileId);
      final language = profile?.language ?? 'en-US';
      final strokes = _note.strokes.where((s) => s.page == _page).toList();
      if (!await _app.recognizer.hasModel(language)) {
        result = 'Recognition unavailable. Tap "To text" for details.';
      } else {
        result = Recognizer.plain(
          await _app.recognizer.recognize(
            strokes,
            aspect: _note.aspect,
            language: language,
            terms: profile?.termList ?? const [],
          ),
        );
      }
    } catch (e) {
      result = 'Recognition unavailable: $e';
    }
    _previewing = false;
    if (mounted) setState(() => _preview = result);
  }

  void _clear() {
    if (!_note.strokes.any((s) => s.page == _page)) return;
    _recorder.reset();
    _remember();
    _note.strokes.removeWhere((s) => s.page == _page);
    _changed();
  }

  void _step(List<List<InkStroke>> from, List<List<InkStroke>> to) {
    if (from.isEmpty) return;
    _stopReplay();
    _recorder.reset();
    to.add(List.of(_note.strokes));
    _note.strokes = from.removeLast();
    _changed();
  }

  void _turn(int page) {
    if (page < 0 || page > 99) return;
    _stopReplay();
    _recorder.reset();
    setState(() {
      _page = page;
      if (page >= _pages) _pages = page + 1;
      _preview = '';
    });
  }

  void _playReplay() {
    if (_timeline != null) return _stopReplay();
    final strokes = _note.strokes.where((s) => s.page == _page).toList();
    final timeline = replayTimeline(strokes);
    final end = timeline.isEmpty || timeline.last.isEmpty
        ? 0
        : timeline.last.last;
    if (end == 0) return;
    setState(() {
      _timeline = timeline;
      _replayEnd = end;
    });
    _replay
      ..duration = Duration(milliseconds: end)
      ..forward(from: 0);
  }

  void _stopReplay() {
    if (_timeline == null) return;
    _replay.stop();
    if (mounted) setState(() => _timeline = null);
  }

  Future<void> _toText() async {
    final profile = await _app.store.profile(_note.profileId);
    if (profile == null || !mounted) return;
    _dirty = true;
    await _save();
    if (!mounted) return;
    await open(context, ReviewScreen(note: _note, profile: profile));
    if (mounted) setState(() {});
  }

  Future<void> _export() async {
    _dirty = true;
    await _save();
    if (mounted) await open(context, ExportScreen(noteIds: [_note.id]));
  }

  Future<void> _menu(String action) async {
    switch (action) {
      case 'rename':
        final title = await askText(context, 'Note title', _note.title);
        if (title == null || title.isEmpty) return;
        _note.title = title;
      case 'folder':
        final folder = await askText(context, 'Folder', _note.folder);
        if (folder == null) return;
        _note.folder = folder;
      case 'touch':
        setState(() => _touch = !_touch);
        return;
      case 'delete':
        if (!await confirm(
          context,
          'Delete this note?',
          'This cannot be undone.',
        )) {
          return;
        }
        _deleted = true;
        await _app.store.deleteNote(_note.id);
        if (mounted) Navigator.pop(context);
        return;
    }
    _dirty = true;
    await _save();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final app = Scope.of(context);
    final colors = Theme.of(context).extension<PaperColors>()!;
    const dense = VisualDensity.compact;
    IconButton button(IconData icon, String tip, VoidCallback? onPressed) =>
        IconButton(
          icon: Icon(icon),
          tooltip: tip,
          onPressed: onPressed,
          visualDensity: dense,
        );

    return Scaffold(
      appBar: AppBar(
        title: Text(_note.title),
        actions: [
          IconButton(
            tooltip: 'PDF',
            icon: const Icon(Icons.picture_as_pdf),
            onPressed: _export,
          ),
          PopupMenuButton<String>(
            onSelected: _menu,
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'rename', child: Text('Rename')),
              const PopupMenuItem(value: 'folder', child: Text('Folder')),
              CheckedPopupMenuItem(
                value: 'touch',
                checked: _touch,
                child: const Text('Finger drawing'),
              ),
              const PopupMenuItem(value: 'delete', child: Text('Delete note')),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  const PadChip(),
                  const Spacer(),
                  if (_note.textIsStale)
                    const Text('Text is older than the ink'),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: InkSurface(
                  aspect: _note.aspect,
                  recorder: _touch ? _recorder : null,
                  painter: InkPainter(
                    strokes: () => _note.strokes,
                    page: _page,
                    colors: colors,
                    paper: app.paper,
                    timeline: _timeline,
                    until: _timeline == null
                        ? null
                        : () => (_replay.value * _replayEnd).round(),
                    repaint: Listenable.merge([_repaint, _replay]),
                  ),
                ),
              ),
            ),
            if (app.livePreview && _preview.isNotEmpty)
              Card(
                margin: const EdgeInsets.symmetric(horizontal: 12),
                child: ListTile(
                  dense: true,
                  leading: const Icon(Icons.auto_awesome),
                  title: Text(
                    _preview,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                button(
                  Icons.undo,
                  'Undo',
                  _undo.isEmpty ? null : () => _step(_undo, _redo),
                ),
                button(
                  Icons.redo,
                  'Redo',
                  _redo.isEmpty ? null : () => _step(_redo, _undo),
                ),
                button(Icons.layers_clear, 'Clear page', _clear),
                button(
                  _timeline == null ? Icons.play_arrow : Icons.stop,
                  'Replay handwriting',
                  _playReplay,
                ),
                button(
                  Icons.chevron_left,
                  'Previous page',
                  _page == 0 ? null : () => _turn(_page - 1),
                ),
                Text('${_page + 1}/$_pages'),
                button(
                  Icons.chevron_right,
                  'Next or new page',
                  () => _turn(_page + 1),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _toText,
                  icon: const Icon(Icons.text_fields),
                  label: const Text('To text'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
