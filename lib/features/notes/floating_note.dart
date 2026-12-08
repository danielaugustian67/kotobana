import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../core/theme/app_colors.dart';
import 'notes.dart';
import 'notes_screen.dart';

/// App-wide state of the floating note: the signed-in account's notes, the on/off setting, and the topic of the
/// screen on top.
abstract final class FloatingNotes {
  /// Notes of the signed-in account; null when signed out (no button then).
  static final notes = ValueNotifier<Notes?>(null);

  /// The Profile setting, saved on this device.
  static final enabled = ValueNotifier(false);

  /// What the open note is about: the top [NoteTopicScope]'s topic, null outside lessons.
  static final topic = ValueNotifier<NoteTopic?>(null);

  /// True while a screen on top hides the button (the Notes screen edits the same notes).
  static final hidden = ValueNotifier(false);

  /// Lets the panel, which sits above the Navigator, open the Notes screen.
  static final navigatorKey = GlobalKey<NavigatorState>();

  static const _key = 'floating_note';
  static final _scopes = <_NoteTopicScopeState>[];

  static Future<void> load({FlutterSecureStorage? storage}) async {
    try {
      enabled.value = await (storage ?? const FlutterSecureStorage()).read(key: _key) == 'on';
    } catch (e) {
      debugPrint('Floating note setting not loaded: $e');
    }
  }

  static Future<void> setEnabled(bool on, {FlutterSecureStorage? storage}) async {
    enabled.value = on;
    await (storage ?? const FlutterSecureStorage()).write(key: _key, value: on ? 'on' : 'off');
  }

  /// Switches to [account]'s notes (null on sign-out) and pulls them in the background.
  static void signIn(Notes? account) {
    notes.value = account;
    if (account != null) unawaited(account.sync().then((_) {}, onError: (Object e) => debugPrint('Notes sync: $e')));
  }

  static void _refresh() {
    void apply() {
      final top = _scopes.isEmpty ? null : _scopes.last.widget;
      topic.value = top?.topic;
      hidden.value = top?.hide ?? false;
    }

    // Scopes come and go while screens build; listeners may not rebuild in the middle of that.
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => apply());
    } else {
      apply();
    }
  }
}

/// Marks a screen's subtree with what a note written on it is about, or hides the button with [hide].
/// The most recently shown scope wins, so a lesson pushed over Home takes over and hands back when popped.
class NoteTopicScope extends StatefulWidget {
  const NoteTopicScope({super.key, this.topic, this.hide = false, required this.child});
  final NoteTopic? topic;
  final bool hide;
  final Widget child;

  @override
  State<NoteTopicScope> createState() => _NoteTopicScopeState();
}

class _NoteTopicScopeState extends State<NoteTopicScope> {
  @override
  void initState() {
    super.initState();
    FloatingNotes._scopes.add(this);
    FloatingNotes._refresh();
  }

  @override
  void didUpdateWidget(NoteTopicScope old) {
    super.didUpdateWidget(old);
    if (old.topic != widget.topic || old.hide != widget.hide) FloatingNotes._refresh();
  }

  @override
  void dispose() {
    FloatingNotes._scopes.remove(this);
    FloatingNotes._refresh();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The floating note over every screen; give it to MaterialApp.builder.
class FloatingNoteLayer extends StatelessWidget {
  const FloatingNoteLayer({super.key});

  /// [child] (the app's Navigator) with the floating note above it.
  static Widget wrap(BuildContext context, Widget? child) =>
      Stack(fit: StackFit.expand, children: [?child, const FloatingNoteLayer()]);

  // Its own Overlay: the text field's selection handles and toolbar need one, and the Navigator's is below us.
  @override
  Widget build(BuildContext context) => Overlay.wrap(child: const _FloatingNote());
}

class _FloatingNote extends StatefulWidget {
  const _FloatingNote();

  @override
  State<_FloatingNote> createState() => _FloatingNoteState();
}

class _FloatingNoteState extends State<_FloatingNote> {
  static const _size = 52.0;
  static const _margin = 12.0;

  /// Kept across opens so the button stays where it was dragged.
  static Offset? _pos;

  final _text = TextEditingController();
  late final _life = AppLifecycleListener(onHide: _flushAndSync);
  var _open = false;
  var _dirty = false;
  Timer? _debounce;

  /// What the text field holds: the note being edited and the store it belongs to.
  NoteTopic? _editing;
  Notes? _editingIn;

  NoteTopic get _topic => FloatingNotes.topic.value ?? NoteTopic.general;

  @override
  void initState() {
    super.initState();
    _life; // starts listening
    FloatingNotes.topic.addListener(_onTopic);
    FloatingNotes.notes.addListener(_onAvailability);
    FloatingNotes.enabled.addListener(_onAvailability);
    FloatingNotes.hidden.addListener(_onAvailability);
  }

  @override
  void dispose() {
    FloatingNotes.topic.removeListener(_onTopic);
    FloatingNotes.notes.removeListener(_onAvailability);
    FloatingNotes.enabled.removeListener(_onAvailability);
    FloatingNotes.hidden.removeListener(_onAvailability);
    _life.dispose();
    unawaited(_save());
    _text.dispose();
    super.dispose();
  }

  bool get _available =>
      FloatingNotes.notes.value != null && FloatingNotes.enabled.value && !FloatingNotes.hidden.value;

  void _onAvailability() {
    if (!_available && _open) unawaited(_close());
    if (mounted) setState(() {});
  }

  /// A lesson opened or closed under the open panel: save the old note, show the new one.
  Future<void> _onTopic() async {
    if (!_open || _editing == _topic) {
      if (mounted) setState(() {});
      return;
    }
    await _save();
    await _load();
  }

  Future<void> _load() async {
    final notes = FloatingNotes.notes.value;
    if (notes == null) return;
    final topic = _topic;
    setState(() {
      _editing = topic;
      _editingIn = notes;
      _dirty = false;
      _text.clear();
    });
    final body = await notes.body(topic.id);
    // Ignore a load overtaken by another topic, or text typed meanwhile.
    if (!mounted || _editing != topic || _dirty) return;
    _text.value = TextEditingValue(
      text: body,
      selection: TextSelection.collapsed(offset: body.length),
    );
  }

  void _changed(String _) {
    _dirty = true;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 600), _save);
  }

  Future<void> _save() async {
    _debounce?.cancel();
    final (topic, notes) = (_editing, _editingIn);
    if (!_dirty || topic == null || notes == null) return;
    _dirty = false;
    await notes.edit(topic, _text.text);
  }

  Future<void> _flushAndSync() async {
    await _save();
    final notes = _editingIn ?? FloatingNotes.notes.value;
    if (notes != null) unawaited(notes.sync().then((_) {}, onError: (Object e) => debugPrint('Notes sync: $e')));
  }

  Future<void> _openPanel() async {
    setState(() => _open = true);
    await _load();
  }

  Future<void> _close() async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (mounted) setState(() => _open = false);
    await _flushAndSync();
  }

  Future<void> _openAll() async {
    final notes = FloatingNotes.notes.value;
    await _close();
    if (notes == null) return;
    await FloatingNotes.navigatorKey.currentState?.push(MaterialPageRoute(builder: (_) => NotesScreen(notes: notes)));
  }

  @override
  Widget build(BuildContext context) {
    if (!_available) return const SizedBox.shrink();
    final safe = MediaQuery.paddingOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return LayoutBuilder(
      builder: (context, box) {
        final minX = _margin + safe.left, maxX = box.maxWidth - _size - _margin - safe.right;
        final minY = _margin + safe.top, maxY = box.maxHeight - _size - _margin - safe.bottom;
        final pos = _pos ?? Offset(maxX, box.maxHeight * 0.62);
        final at = Offset(pos.dx.clamp(minX, maxX), pos.dy.clamp(minY, maxY));
        return Stack(
          children: [
            if (_open)
              _panel(box, bottom: (keyboard > safe.bottom ? keyboard : safe.bottom) + _margin, top: safe.top)
            else
              Positioned(
                left: at.dx,
                top: at.dy,
                child: GestureDetector(
                  onPanUpdate: (d) => setState(() => _pos = at + d.delta),
                  // Rest against the nearer side, out of the way of the lesson.
                  onPanEnd: (_) => setState(() => _pos = Offset(at.dx < (minX + maxX) / 2 ? minX : maxX, at.dy)),
                  child: _Bubble(size: _size, onTap: _openPanel),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _panel(BoxConstraints box, {required double bottom, required double top}) {
    final room = box.maxHeight - bottom - top - _margin;
    final height = room < 200 ? room : (room * 0.55).clamp(200.0, 340.0);
    return Positioned(
      left: _margin,
      right: _margin,
      bottom: bottom,
      height: height,
      child: Material(
        color: AppColors.mistTop,
        elevation: 12,
        shadowColor: const Color(0x663A2C52),
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 4, 0),
              child: Row(
                children: [
                  Icon(CupertinoIcons.square_pencil, size: 20, color: AppColors.plum),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      (_editing ?? _topic).title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.ink),
                    ),
                  ),
                  IconButton(
                    tooltip: 'All notes',
                    icon: Icon(CupertinoIcons.square_list, color: AppColors.plumMid),
                    onPressed: _openAll,
                  ),
                  IconButton(
                    tooltip: 'Close notes',
                    icon: Icon(CupertinoIcons.chevron_down, color: AppColors.plumMid),
                    onPressed: _close,
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: AppColors.line),
            Expanded(
              child: TextField(
                controller: _text,
                onChanged: _changed,
                autofocus: true,
                expands: true,
                maxLines: null,
                maxLength: maxNoteLength,
                keyboardType: TextInputType.multiline,
                textAlignVertical: TextAlignVertical.top,
                style: TextStyle(fontSize: 15.5, height: 1.4, color: AppColors.ink),
                decoration: InputDecoration(
                  hintText: 'Write while you study…',
                  hintStyle: TextStyle(color: AppColors.muted),
                  border: InputBorder.none,
                  counterText: '',
                  contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.size, required this.onTap});
  final double size;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Open notes',
    child: Material(
      color: AppColors.rose,
      shape: const CircleBorder(),
      elevation: 6,
      shadowColor: const Color(0x663A2C52),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox.square(
          dimension: size,
          child: const Icon(CupertinoIcons.square_pencil, color: Colors.white, size: 24),
        ),
      ),
    ),
  );
}
