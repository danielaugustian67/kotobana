import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/pressable.dart';
import 'floating_note.dart';
import 'notes.dart';

const _monthsShort = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "14:05" today, "3 Dec" this year, "3 Dec 2025" before.
String noteDate(DateTime at, DateTime now) {
  final l = at.toLocal(), n = now.toLocal();
  if (l.year == n.year && l.month == n.month && l.day == n.day) {
    return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }
  final day = '${l.day} ${_monthsShort[l.month - 1]}';
  return l.year == n.year ? day : '$day ${l.year}';
}

/// Every note, newest first, with the general note on top. Hides the floating button: both edit the same notes.
class NotesScreen extends StatefulWidget {
  const NotesScreen({super.key, required this.notes, this.clock});
  final Notes notes;
  final DateTime Function()? clock;

  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends State<NotesScreen> {
  Map<String, Note>? _all;

  @override
  void initState() {
    super.initState();
    _load(sync: true);
  }

  Future<void> _load({bool sync = false}) async {
    final all = await (sync ? widget.notes.sync() : widget.notes.load());
    if (mounted) setState(() => _all = all);
  }

  Future<void> _edit(NoteTopic topic) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NoteEditorScreen(notes: widget.notes, topic: topic),
      ),
    );
    await _load(sync: true);
  }

  Future<void> _delete(Note note) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this note?'),
        content: Text(note.title),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.roseDeep),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await widget.notes.remove(note.topic);
    await _load(sync: true);
  }

  @override
  Widget build(BuildContext context) {
    final all = _all;
    final now = (widget.clock ?? DateTime.now)();
    final general = all?[NoteTopic.general.id];
    final others = [
      for (final n in all?.values ?? const <Note>[])
        if (n.live && n.topic != NoteTopic.general.id) n,
    ]..sort((a, b) => b.updated.compareTo(a.updated));
    return NoteTopicScope(
      hide: true,
      child: Scaffold(
        backgroundColor: AppColors.mistTop,
        appBar: AppBar(
          title: const Text('Notes'),
          backgroundColor: AppColors.mistTop,
          foregroundColor: AppColors.ink,
          surfaceTintColor: Colors.transparent,
        ),
        body: all == null
            ? Center(child: CircularProgressIndicator(color: AppColors.plum))
            : RefreshIndicator(
                color: AppColors.plum,
                onRefresh: () => _load(sync: true),
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom),
                  children: [
                    _NoteTile(
                      title: NoteTopic.general.title,
                      preview: general != null && general.live ? general.body : 'Notes that belong to no lesson.',
                      date: general != null && general.live ? noteDate(general.updated, now) : null,
                      onTap: () => _edit(NoteTopic.general),
                      onDelete: general != null && general.live ? () => _delete(general) : null,
                    ),
                    if (others.isEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 24, 8, 0),
                        child: Text(
                          'No lesson notes yet. Turn on the floating note in Profile and write while you study: '
                          'each lesson keeps its own note.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 14, height: 1.4, color: AppColors.muted),
                        ),
                      ),
                    for (final n in others)
                      _NoteTile(
                        title: n.title,
                        preview: n.body,
                        date: noteDate(n.updated, now),
                        onTap: () => _edit(NoteTopic(n.topic, n.title)),
                        onDelete: () => _delete(n),
                      ),
                  ],
                ),
              ),
      ),
    );
  }
}

class _NoteTile extends StatelessWidget {
  const _NoteTile({required this.title, required this.preview, required this.onTap, this.date, this.onDelete});
  final String title, preview;
  final String? date;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Pressable(
      onTap: onTap,
      semanticLabel: title,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
        decoration: BoxDecoration(
          color: AppColors.lilacCard,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.line),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: AppColors.ink),
                        ),
                      ),
                      if (date case final d?) Text(d, style: TextStyle(fontSize: 12.5, color: AppColors.muted)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    preview,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, height: 1.35, color: AppColors.plumMid),
                  ),
                ],
              ),
            ),
            if (onDelete case final delete?)
              IconButton(
                tooltip: 'Delete note',
                icon: Icon(CupertinoIcons.trash, size: 20, color: AppColors.muted),
                onPressed: delete,
              )
            else
              const SizedBox(width: 12),
          ],
        ),
      ),
    ),
  );
}

/// One note, full screen; saved as you type.
class NoteEditorScreen extends StatefulWidget {
  const NoteEditorScreen({super.key, required this.notes, required this.topic});
  final Notes notes;
  final NoteTopic topic;

  @override
  State<NoteEditorScreen> createState() => _NoteEditorScreenState();
}

class _NoteEditorScreenState extends State<NoteEditorScreen> {
  final _text = TextEditingController();
  var _dirty = false;
  var _loaded = false;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    widget.notes.body(widget.topic.id).then((body) {
      if (!mounted) return;
      if (!_dirty) _text.text = body;
      setState(() => _loaded = true);
    });
  }

  @override
  void dispose() {
    unawaited(_save()); // queued in Notes, so the list reloads it after this screen pops
    _text.dispose();
    super.dispose();
  }

  void _changed(String _) {
    _dirty = true;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 600), _save);
  }

  Future<void> _save() async {
    _debounce?.cancel();
    if (!_dirty) return;
    _dirty = false;
    await widget.notes.edit(widget.topic, _text.text);
  }

  @override
  Widget build(BuildContext context) => NoteTopicScope(
    hide: true,
    child: Scaffold(
      backgroundColor: AppColors.mistTop,
      appBar: AppBar(
        title: Text(widget.topic.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        backgroundColor: AppColors.mistTop,
        foregroundColor: AppColors.ink,
        surfaceTintColor: Colors.transparent,
      ),
      body: !_loaded
          ? const SizedBox.shrink()
          : SafeArea(
              top: false,
              child: TextField(
                controller: _text,
                onChanged: _changed,
                expands: true,
                maxLines: null,
                maxLength: maxNoteLength,
                keyboardType: TextInputType.multiline,
                textAlignVertical: TextAlignVertical.top,
                style: TextStyle(fontSize: 16, height: 1.45, color: AppColors.ink),
                decoration: InputDecoration(
                  hintText: 'Write your note…',
                  hintStyle: TextStyle(color: AppColors.muted),
                  border: InputBorder.none,
                  counterText: '',
                  contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                ),
              ),
            ),
    ),
  );
}

/// Profile's Notes card: the floating note switch and a way to every note.
class NoteSettings extends StatelessWidget {
  const NoteSettings({super.key, required this.notes});
  final Notes notes;

  @override
  Widget build(BuildContext context) {
    final title = TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink);
    final note = TextStyle(fontSize: 13.5, color: AppColors.muted);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(CupertinoIcons.square_pencil, color: AppColors.plum),
            const SizedBox(width: 12),
            Expanded(child: Text('Floating note', style: title)),
            ValueListenableBuilder(
              valueListenable: FloatingNotes.enabled,
              builder: (context, on, _) =>
                  Switch(value: on, activeThumbColor: AppColors.rose, onChanged: (v) => FloatingNotes.setEnabled(v)),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(left: 36),
          child: Text('A note button on every screen. Each lesson keeps its own note.', style: note),
        ),
        const Divider(height: 28),
        Pressable(
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => NotesScreen(notes: notes))),
          semanticLabel: 'All notes',
          child: Row(
            children: [
              Icon(CupertinoIcons.square_list, color: AppColors.plum),
              const SizedBox(width: 12),
              Expanded(child: Text('All notes', style: title)),
              Icon(CupertinoIcons.chevron_right, size: 18, color: AppColors.muted),
            ],
          ),
        ),
      ],
    );
  }
}
