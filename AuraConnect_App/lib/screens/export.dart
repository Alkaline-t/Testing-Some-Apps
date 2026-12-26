import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../app_state.dart';
import '../logic.dart';
import '../models.dart';
import '../pdf_export.dart';
import '../widgets.dart';

class ExportScreen extends StatefulWidget {
  const ExportScreen({super.key, required this.noteIds});
  final List<String> noteIds;

  @override
  State<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends State<ExportScreen> {
  final _options = PdfOptions();
  List<Note>? _notes;
  Map<String, String> _owners = {};
  int _version = 0; // forces the preview to rebuild

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final store = Scope.read(context).store;
    final notes = <Note>[];
    for (final id in widget.noteIds) {
      final note = await store.note(id);
      if (note != null) notes.add(note);
    }
    final owners = {for (final p in await store.profiles()) p.id: p.name};
    if (!mounted) return;
    setState(() {
      _notes = notes;
      _owners = owners;
      _options.title = notes.length == 1 ? notes.first.title : '';
    });
  }

  void _set(VoidCallback change) => setState(() {
    change();
    _version++;
  });

  @override
  Widget build(BuildContext context) {
    final notes = _notes;
    final name = safeFileName(
      _options.title.isEmpty
          ? 'notes_${DateTime.now().millisecondsSinceEpoch}'
          : _options.title,
    );
    Widget chip(String label, bool value, ValueChanged<bool> change) =>
        FilterChip(
          label: Text(label),
          selected: value,
          onSelected: (v) => _set(() => change(v)),
        );

    return Scaffold(
      appBar: AppBar(
        title: const Text('PDF export'),
        actions: [
          if (notes != null && notes.length == 1)
            IconButton(
              tooltip: 'PDF title',
              icon: const Icon(Icons.title),
              onPressed: () async {
                final t = await askText(context, 'PDF title', _options.title);
                if (t != null && mounted) _set(() => _options.title = t);
              },
            ),
          PopupMenuButton<String>(
            tooltip: 'Page size',
            icon: const Icon(Icons.crop_portrait),
            onSelected: (v) => _set(() => _options.size = v),
            itemBuilder: (_) => [
              for (final size in paperSizes.keys)
                CheckedPopupMenuItem(
                  value: size,
                  checked: size == _options.size,
                  child: Text(size),
                ),
            ],
          ),
        ],
      ),
      body: notes == null
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Wrap(
                  spacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    chip('Text', _options.text, (v) => _options.text = v),
                    chip('Handwriting', _options.ink, (v) => _options.ink = v),
                    chip('Date', _options.date, (v) => _options.date = v),
                    chip(
                      'Page numbers',
                      _options.pageNumbers,
                      (v) => _options.pageNumbers = v,
                    ),
                  ],
                ),
                if (_options.text &&
                    notes.any((n) => n.text.isEmpty || n.textIsStale))
                  const Padding(
                    padding: EdgeInsets.all(8),
                    child: Text(
                      'Some text is missing or older than the ink. Open the '
                      'note and tap "To text" to update it.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                Expanded(
                  child: PdfPreview(
                    key: ValueKey(_version),
                    build: (_) => buildPdf(notes, _owners, _options),
                    initialPageFormat: paperSizes[_options.size],
                    canChangePageFormat: false,
                    canChangeOrientation: false,
                    canDebug: false,
                    pdfFileName: '$name.pdf',
                    actions: [
                      PdfPreviewAction(
                        icon: const Icon(Icons.save_alt),
                        onPressed: (context, build, format) async {
                          final file = await savePdf(await build(format), name);
                          if (context.mounted) {
                            toast(
                              context,
                              'Saved in app documents: ${file.uri.pathSegments.last}',
                            );
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
