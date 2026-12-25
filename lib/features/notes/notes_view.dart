import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show TextInputFormatter;

import '../../core/theme/app_colors.dart';
import '../../core/widgets/pressable.dart';
import 'notes.dart';

/// Floats over a lesson or practice, above its bottom button, and opens the notes without leaving it.
class NotesButton extends StatelessWidget {
  const NotesButton({super.key});

  /// Bottom padding for the list behind it, so its last row can scroll clear of the button.
  static const space = 64.0;

  @override
  Widget build(BuildContext context) {
    final notes = Notes.current;
    if (notes == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 66), // clears the lesson's bottom button
      child: FloatingActionButton.small(
        heroTag: null,
        tooltip: 'Notes',
        backgroundColor: AppColors.plum,
        foregroundColor: Colors.white,
        shape: const CircleBorder(),
        onPressed: withHaptic(
          () => _showSheet(context, NotesList(notes: notes, padding: const EdgeInsets.fromLTRB(22, 0, 22, 22))),
        ),
        child: const Icon(CupertinoIcons.square_pencil, size: 20),
      ),
    );
  }
}

Future<void> _showSheet(BuildContext context, Widget child) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  backgroundColor: AppColors.mistTop,
  builder: (context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: FractionallySizedBox(heightFactor: 0.85, child: child),
  ),
);

Future<void> _edit(BuildContext context, Notes notes, [Note? note]) =>
    _showSheet(context, _NoteEditor(notes: notes, note: note));

/// Every note, last edited first, with a button to write a new one. The Notes tab and the sheet over a lesson.
class NotesList extends StatefulWidget {
  const NotesList({super.key, required this.notes, required this.padding});
  final Notes notes;
  final EdgeInsets padding;

  @override
  State<NotesList> createState() => _NotesListState();
}

class _NotesListState extends State<NotesList> {
  List<Note>? _notes;
  var _failed = false;

  @override
  void initState() {
    super.initState();
    widget.notes.addListener(_load);
    _load();
    widget.notes.sync().ignore();
  }

  @override
  void dispose() {
    widget.notes.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final notes = await widget.notes.load();
      if (mounted) setState(() => _notes = notes);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _delete(Note note) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this note?'),
        content: Text(note.text!.trim(), maxLines: 3, overflow: TextOverflow.ellipsis),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: const Color(0xFFC0392B)),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    await widget.notes.delete(note.key);
    widget.notes.sync().ignore();
  }

  @override
  Widget build(BuildContext context) {
    final notes = _notes;
    return ListView(
      padding: widget.padding,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Notes',
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: AppColors.ink),
              ),
            ),
            FilledButton.icon(
              onPressed: withHaptic(() => _edit(context, widget.notes)),
              style: FilledButton.styleFrom(backgroundColor: AppColors.plum, foregroundColor: Colors.white),
              icon: const Icon(CupertinoIcons.add, size: 18),
              label: const Text('New note'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (_failed && notes == null)
          Text("Couldn't load your notes.", style: TextStyle(color: AppColors.muted))
        else if (notes == null)
          Center(child: CircularProgressIndicator(color: AppColors.plum))
        else if (notes.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 40),
            child: Text(
              'No notes yet.\nWrite down anything while you study.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, height: 1.5, color: AppColors.muted),
            ),
          )
        else
          for (final n in notes)
            _NoteTile(
              key: ValueKey(n.key),
              note: n,
              onTap: () => _edit(context, widget.notes, n),
              onDelete: () => _delete(n),
            ),
      ],
    );
  }
}

/// A note's first line as its title, the start of the rest, and when it was last edited.
class _NoteTile extends StatelessWidget {
  const _NoteTile({super.key, required this.note, required this.onTap, required this.onDelete});
  final Note note;
  final VoidCallback onTap, onDelete;

  @override
  Widget build(BuildContext context) {
    final lines = note.text!.trim().split('\n');
    final rest = lines.skip(1).where((l) => l.trim().isNotEmpty).join('\n');
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Pressable(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.85),
            borderRadius: const BorderRadius.all(Radius.circular(18)),
            boxShadow: [
              BoxShadow(
                color: AppColors.petalStroke.withValues(alpha: 0.08),
                offset: const Offset(0, 4),
                blurRadius: 12,
              ),
            ],
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      lines.first,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink),
                    ),
                    if (rest.isNotEmpty)
                      Text(
                        rest,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14, height: 1.4, color: AppColors.plumMid),
                      ),
                    const SizedBox(height: 4),
                    Text(
                      MaterialLocalizations.of(context).formatMediumDate(note.updated.toLocal()),
                      style: TextStyle(fontSize: 12, color: AppColors.muted),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Delete note',
                onPressed: onDelete,
                icon: Icon(CupertinoIcons.trash, size: 19, color: AppColors.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Free text; saved when the sheet closes, however it closes, and when the app goes to the background.
class _NoteEditor extends StatefulWidget {
  const _NoteEditor({required this.notes, this.note});
  final Notes notes;
  final Note? note;

  @override
  State<_NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<_NoteEditor> {
  late final _key = widget.note?.key ?? Notes.newKey();
  late final _text = TextEditingController(text: widget.note?.text);
  late var _saved = widget.note?.text ?? '';
  late final AppLifecycleListener _lifecycle;
  var _full = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onHide: _save);
  }

  @override
  void dispose() {
    _save();
    _lifecycle.dispose();
    _text.dispose();
    super.dispose();
  }

  void _save() {
    if (_text.text == _saved) return;
    _saved = _text.text;
    widget.notes.save(_key, _saved).then((_) => widget.notes.sync()).ignore();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(22, 0, 22, 16),
    child: Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                widget.note == null ? 'New note' : 'Edit note',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.ink),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              style: TextButton.styleFrom(foregroundColor: AppColors.roseDeep),
              child: const Text('Save', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
        Expanded(
          child: TextField(
            controller: _text,
            autofocus: widget.note == null,
            expands: true,
            maxLines: null,
            textAlignVertical: TextAlignVertical.top,
            textCapitalization: TextCapitalization.sentences,
            inputFormatters: [
              TextInputFormatter.withFunction((old, next) {
                final fits = Notes.fits(next.text);
                if (_full == fits) setState(() => _full = !fits);
                return fits ? next : old;
              }),
            ],
            style: TextStyle(fontSize: 16, height: 1.5, color: AppColors.ink),
            decoration: InputDecoration(
              hintText: 'Write anything…',
              border: InputBorder.none,
              errorText: _full ? 'This note is full. Start a new one to write more.' : null,
            ),
          ),
        ),
      ],
    ),
  );
}
