import 'package:flutter/material.dart';

import '../app_state.dart';
import '../models.dart';
import '../widgets.dart';
import 'export.dart';
import 'profiles.dart';
import 'settings.dart';
import 'writing.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Note> _notes = [];
  Map<String, String> _names = {};
  final _selected = <String>{};
  String _query = '';
  String? _folder;
  DateTimeRange? _dates;
  late String? _profileFilter = Scope.read(context).profile?.id; // null = all
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final store = Scope.read(context).store;
    final names = {for (final p in await store.profiles()) p.id: p.name};
    if (!names.containsKey(_profileFilter)) _profileFilter = null;
    final notes = await store.notes(profileId: _profileFilter);
    if (!mounted) return;
    setState(() {
      _names = names;
      _notes = notes;
      _selected.retainAll(notes.map((n) => n.id));
      if (!notes.any((n) => n.folder == _folder)) _folder = null;
      _loading = false;
    });
  }

  List<Note> get _visible {
    final q = _query.toLowerCase();
    return _notes.where((n) {
      final day = DateTime.fromMillisecondsSinceEpoch(n.updatedAt);
      return (_folder == null || n.folder == _folder) &&
          (_dates == null ||
              (!day.isBefore(_dates!.start) &&
                  day.isBefore(_dates!.end.add(const Duration(days: 1))))) &&
          (q.isEmpty ||
              '${n.title}\n${n.text}\n${n.folder}'.toLowerCase().contains(q));
    }).toList();
  }

  Future<void> _write(Note note) async {
    await open(context, WritingScreen(note: note));
    if (mounted) await _load();
  }

  Future<void> _new() async {
    final state = Scope.read(context);
    final now = DateTime.now();
    await _write(
      Note(
        id: 'NOTE-${now.microsecondsSinceEpoch.toRadixString(36)}',
        profileId: state.profile!.id,
        title:
            'Note ${now.day}/${now.month} ${now.hour}:${'${now.minute}'.padLeft(2, '0')}',
        createdAt: now.millisecondsSinceEpoch,
        folder: _folder ?? '',
        aspect: state.pad.padAspect ?? state.aspect,
      ),
    );
  }

  Future<void> _openNote(Note n) async {
    final full = await Scope.read(context).store.note(n.id);
    if (full != null && mounted) await _write(full);
  }

  Future<void> _move() async {
    final folder = await askText(context, 'Move to folder (empty for none)');
    if (folder == null || !mounted) return;
    final store = Scope.read(context).store;
    for (final n in _notes.where((n) => _selected.contains(n.id))) {
      n.folder = folder;
      await store.saveNote(n, withStrokes: false);
    }
    _selected.clear();
    await _load();
  }

  Future<void> _delete() async {
    if (!await confirm(
      context,
      'Delete ${_selected.length} note(s)?',
      'This cannot be undone.',
    )) {
      return;
    }
    if (!mounted) return;
    final store = Scope.read(context).store;
    for (final id in _selected) {
      await store.deleteNote(id);
    }
    _selected.clear();
    await _load();
  }

  void _toggle(String id) => setState(
    () => _selected.contains(id) ? _selected.remove(id) : _selected.add(id),
  );

  @override
  Widget build(BuildContext context) {
    final profile = Scope.of(context).profile;
    final notes = _visible;
    final folders = {
      for (final n in _notes)
        if (n.folder.isNotEmpty) n.folder,
    };
    final selecting = _selected.isNotEmpty;

    return Scaffold(
      appBar: selecting
          ? AppBar(
              leading: IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => setState(_selected.clear),
              ),
              title: Text('${_selected.length} selected'),
              actions: [
                IconButton(
                  tooltip: 'One PDF from selected',
                  icon: const Icon(Icons.picture_as_pdf),
                  onPressed: () => open(
                    context,
                    ExportScreen(
                      noteIds: [
                        for (final n in _notes)
                          if (_selected.contains(n.id)) n.id,
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Move',
                  icon: const Icon(Icons.drive_file_move),
                  onPressed: _move,
                ),
                IconButton(
                  tooltip: 'Delete',
                  icon: const Icon(Icons.delete),
                  onPressed: _delete,
                ),
              ],
            )
          : AppBar(
              title: Text(profile?.name ?? ''),
              actions: [
                const PadChip(),
                IconButton(
                  tooltip: 'Switch profile',
                  icon: const Icon(Icons.switch_account),
                  onPressed: () async {
                    await open(context, const ProfilesScreen());
                    if (mounted) await _load();
                  },
                ),
                IconButton(
                  tooltip: 'Settings',
                  icon: const Icon(Icons.settings),
                  onPressed: () async {
                    await open(context, const SettingsScreen());
                    if (mounted) await _load();
                  },
                ),
              ],
            ),
      floatingActionButton: selecting
          ? null
          : FloatingActionButton.extended(
              onPressed: _new,
              icon: const Icon(Icons.edit),
              label: const Text('New note'),
            ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search notes',
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              spacing: 8,
              children: [
                PopupMenuButton<String>(
                  onSelected: (v) {
                    _profileFilter = v.isEmpty ? null : v;
                    _load();
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: '', child: Text('All profiles')),
                    for (final e in _names.entries)
                      PopupMenuItem(value: e.key, child: Text(e.value)),
                  ],
                  child: Chip(
                    avatar: const Icon(Icons.person, size: 18),
                    label: Text(_names[_profileFilter] ?? 'All profiles'),
                  ),
                ),
                InputChip(
                  avatar: const Icon(Icons.date_range, size: 18),
                  label: Text(
                    _dates == null
                        ? 'Any date'
                        : '${_dates!.start.day}/${_dates!.start.month} - ${_dates!.end.day}/${_dates!.end.month}',
                  ),
                  onPressed: () async {
                    final range = await showDateRangePicker(
                      context: context,
                      firstDate: DateTime(2020),
                      lastDate: DateTime.now().add(const Duration(days: 1)),
                    );
                    if (range != null && mounted)
                      setState(() => _dates = range);
                  },
                  onDeleted: _dates == null
                      ? null
                      : () => setState(() => _dates = null),
                ),
                for (final f in folders)
                  FilterChip(
                    label: Text(f),
                    selected: _folder == f,
                    onSelected: (on) => setState(() => _folder = on ? f : null),
                  ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : notes.isEmpty
                ? Center(
                    child: Text(
                      _notes.isEmpty
                          ? 'No notes yet. Tap New note.'
                          : 'Nothing matches.',
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
                    itemCount: notes.length,
                    itemBuilder: (context, i) {
                      final n = notes[i];
                      final d = DateTime.fromMillisecondsSinceEpoch(
                        n.updatedAt,
                      );
                      return Card(
                        child: ListTile(
                          selected: _selected.contains(n.id),
                          leading: Icon(
                            _selected.contains(n.id)
                                ? Icons.check_circle
                                : Icons.description_outlined,
                          ),
                          title: Text(n.title),
                          subtitle: Text(
                            [
                              '${d.day}/${d.month}/${d.year}',
                              if (n.folder.isNotEmpty) n.folder,
                              if (_profileFilter == null)
                                _names[n.profileId] ?? '',
                              if (n.text.isNotEmpty)
                                n.text.replaceAll('\n', ' '),
                            ].join('  •  '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => selecting ? _toggle(n.id) : _openNote(n),
                          onLongPress: () => _toggle(n.id),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
