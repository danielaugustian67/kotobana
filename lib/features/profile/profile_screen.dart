import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/study_day.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/pressable.dart';
import '../notes/floating_note.dart';
import '../notes/notes_screen.dart';
import 'daily_stats.dart';
import 'reminders.dart';
import 'streak.dart';

const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// Profile tab: level and XP, streak, the hanko stamp book, the last week, totals, the daily reminder, log out.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, required this.name, required this.stats, this.reminders, this.onLogout, this.clock});
  final String name;
  final DailyStats stats;
  final Reminders? reminders;
  final VoidCallback? onLogout;
  final DateTime Function()? clock;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final _reminders = widget.reminders ?? Reminders();
  DateTime get _now => (widget.clock ?? DateTime.now)();
  Map<String, DayTotals>? _days;
  var _goal = DailyGoal.regular;

  /// First day of the month the stamp book shows.
  late DateTime _month = DateTime(_now.year, _now.month);

  @override
  void initState() {
    super.initState();
    _load(sync: true);
  }

  Future<void> _load({bool sync = false}) async {
    final (days, goal) = await (sync ? widget.stats.sync() : widget.stats.load(), DailyGoal.load()).wait;
    if (mounted) {
      setState(() {
        _days = days;
        _goal = goal;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final days = _days;
    final padding = EdgeInsets.fromLTRB(22, 14, 22, 32 + MediaQuery.paddingOf(context).bottom);
    if (days == null) return ListView(padding: padding);
    final today = studyDate(_now);
    final active = {
      for (final MapEntry(:key, :value) in days.entries)
        if (value.active) key,
    };
    final streak = Streak.compute(active, const {}, today);
    final total = days.values.fold(
      const DayTotals(),
      (a, d) => DayTotals(
        lessons: a.lessons + d.lessons,
        answered: a.answered + d.answered,
        correct: a.correct + d.correct,
        xp: a.xp + d.xp,
      ),
    );
    final level = levelOf(total.xp);
    final from = xpForLevel(level), to = xpForLevel(level + 1);
    final thisMonth = DateTime(_now.year, _now.month);

    return ListView(
      padding: padding,
      children: [
        Row(
          children: [
            CircleAvatar(
              radius: 30,
              backgroundColor: AppColors.blush,
              child: Text(
                widget.name.isEmpty ? '?' : widget.name.characters.first.toUpperCase(),
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: AppColors.roseDeep),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                widget.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: AppColors.ink),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        _Card(
          child: Row(
            children: [
              Hanko(text: '$level', size: 58),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Level $level',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.ink),
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: (total.xp - from) / (to - from),
                        minHeight: 8,
                        color: AppColors.rose,
                        backgroundColor: AppColors.blush,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${total.xp} XP · ${to - total.xp} to level ${level + 1}',
                      style: TextStyle(fontSize: 13.5, color: AppColors.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _Card(
          child: Row(
            children: [
              const Icon(CupertinoIcons.flame_fill, color: Color(0xFFE0783C), size: 34),
              const SizedBox(width: 12),
              Expanded(
                child: streak.current == 0
                    ? Text(
                        'Start your streak today',
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.ink),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text(
                                '${streak.current}',
                                style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: AppColors.ink),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'day streak',
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink),
                              ),
                            ],
                          ),
                          Text(
                            [
                              streak.activeToday ? 'Done for today' : 'Study today to keep it',
                              'longest ${streak.longest}',
                            ].join(' · '),
                            style: TextStyle(fontSize: 13.5, color: AppColors.muted),
                          ),
                        ],
                      ),
              ),
              Tooltip(
                message: switch (streak.untilNextFreeze) {
                  null => 'Streak freezes held (most you can hold). One covers a missed day.',
                  final n => 'Streak freezes held. Next one in $n study days. One covers a missed day.',
                },
                child: Column(
                  children: [
                    const Icon(CupertinoIcons.snow, color: Color(0xFF5B8FC9)),
                    Text('${streak.freezes}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 26),
        Row(
          children: [
            const Expanded(child: _Heading('Stamp book')),
            IconButton(
              tooltip: 'Previous month',
              icon: const Icon(Icons.chevron_left_rounded),
              onPressed: () => setState(() => _month = DateTime(_month.year, _month.month - 1)),
            ),
            Text(
              '${_months[_month.month - 1]} ${_month.year}',
              style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink),
            ),
            IconButton(
              tooltip: 'Next month',
              icon: const Icon(Icons.chevron_right_rounded),
              onPressed: _month == thisMonth
                  ? null
                  : () => setState(() => _month = DateTime(_month.year, _month.month + 1)),
            ),
          ],
        ),
        _Card(
          child: _StampBook(month: _month, active: active, frozen: streak.frozenDays, today: today),
        ),
        const SizedBox(height: 26),
        const _Heading('Last 7 days'),
        _Card(
          child: _Week(days: days, today: today),
        ),
        const SizedBox(height: 26),
        const _Heading('Totals'),
        Row(
          children: [
            _Stat(value: '${total.xp}', label: 'XP'),
            const SizedBox(width: 10),
            _Stat(value: '${total.lessons}', label: 'Lessons'),
            const SizedBox(width: 10),
            _Stat(value: '${total.answered}', label: 'Answers'),
            const SizedBox(width: 10),
            _Stat(
              value: total.answered == 0 ? '–' : '${(100 * total.correct / total.answered).round()}%',
              label: 'Accuracy',
            ),
          ],
        ),
        const SizedBox(height: 26),
        const _Heading('Theme'),
        const _Card(child: _ThemePicker()),
        if (FloatingNotes.notes.value case final notes?) ...[
          const SizedBox(height: 26),
          const _Heading('Notes'),
          _Card(child: NoteSettings(notes: notes)),
        ],
        const SizedBox(height: 26),
        _Heading('Today · ${days[today]?.xp ?? 0} / ${_goal.xp} XP'),
        _Card(
          child: StudySettings(stats: widget.stats, reminders: _reminders, onGoal: (g) => setState(() => _goal = g)),
        ),
        if (widget.onLogout case final logout?) ...[
          const SizedBox(height: 26),
          Center(
            child: Pressable(
              child: OutlinedButton.icon(
                onPressed: withHaptic(logout),
                icon: const Icon(CupertinoIcons.square_arrow_right, size: 18),
                label: const Text('Log out'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.plum,
                  side: BorderSide(color: AppColors.petal),
                  minimumSize: const Size(0, 44),
                  shape: const StadiumBorder(),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Colours and pictures of the app: one segment per theme, with its accent as a dot.
class _ThemePicker extends StatelessWidget {
  const _ThemePicker();

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: SegmentedButton<AppTheme>(
      segments: [
        for (final t in AppTheme.values)
          ButtonSegment(
            value: t,
            icon: Icon(Icons.circle, color: t.palette.rose, size: 14),
            label: Text(t.label),
          ),
      ],
      selected: {AppTheme.current.value},
      showSelectedIcon: false,
      onSelectionChanged: (s) => AppTheme.select(s.single),
      style: SegmentedButton.styleFrom(
        selectedBackgroundColor: AppColors.blush,
        selectedForegroundColor: AppColors.roseDeep,
        padding: const EdgeInsets.symmetric(vertical: 10),
      ),
    ),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(
      text,
      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.ink),
    ),
  );
}

class _Card extends StatelessWidget {
  const _Card({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.85),
      borderRadius: const BorderRadius.all(Radius.circular(18)),
      boxShadow: [
        BoxShadow(color: AppColors.petalStroke.withValues(alpha: 0.08), offset: Offset(0, 4), blurRadius: 12),
      ],
    ),
    child: child,
  );
}

/// A red seal with [text] in the middle, like a name stamp.
class Hanko extends StatelessWidget {
  const Hanko({super.key, required this.text, required this.size});
  final String text;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(color: const Color(0xFFC8423B), width: size / 16),
    ),
    child: Text(
      text,
      locale: const Locale('ja'),
      style: GoogleFonts.notoSerifJp(
        fontSize: size * 0.42,
        fontWeight: FontWeight.w700,
        color: const Color(0xFFC8423B),
      ),
    ),
  );
}

/// One month, Monday first: a 学 stamp on each day studied, a snowflake on a day kept by a streak freeze.
class _StampBook extends StatelessWidget {
  const _StampBook({required this.month, required this.active, required this.frozen, required this.today});
  final DateTime month;
  final Set<String> active, frozen;
  final String today;

  @override
  Widget build(BuildContext context) {
    final cells = monthCells(month.year, month.month);
    return Column(
      children: [
        Row(
          children: [
            for (final d in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
              Expanded(
                child: Center(
                  child: Text(d, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        for (var row = 0; row < cells.length; row += 7)
          Row(
            children: [
              for (var i = row; i < row + 7; i++)
                Expanded(
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: switch (i < cells.length ? cells[i] : null) {
                      null => const SizedBox.shrink(),
                      final date when active.contains(date) => Semantics(
                        container: true,
                        label: '$date, studied',
                        child: Transform.rotate(
                          angle: stampTiltDegrees(date) * math.pi / 180,
                          child: const Padding(
                            padding: EdgeInsets.all(3),
                            child: Hanko(text: '学', size: 40),
                          ),
                        ),
                      ),
                      final date when frozen.contains(date) => Semantics(
                        container: true,
                        label: '$date, kept by a streak freeze',
                        child: const Icon(CupertinoIcons.snow, color: Color(0xFF5B8FC9), size: 20),
                      ),
                      final date => Center(
                        child: Text(
                          '${int.parse(date.substring(8))}',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: date == today ? FontWeight.w800 : FontWeight.w400,
                            color: date == today ? AppColors.rose : AppColors.muted,
                          ),
                        ),
                      ),
                    },
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

/// XP of each of the last seven study days as bars, today last.
class _Week extends StatelessWidget {
  const _Week({required this.days, required this.today});
  final Map<String, DayTotals> days;
  final String today;

  @override
  Widget build(BuildContext context) {
    final dates = [for (var i = 6; i >= 0; i--) addDays(today, -i)];
    final xp = [for (final d in dates) days[d]?.xp ?? 0];
    final top = math.max(1, xp.reduce(math.max));
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return SizedBox(
      height: 130,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final (i, d) in dates.indexed)
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(xp[i] == 0 ? '' : '${xp[i]}', style: TextStyle(fontSize: 11, color: AppColors.muted)),
                  const SizedBox(height: 4),
                  Container(
                    width: 18,
                    height: 2 + 80 * xp[i] / top,
                    decoration: BoxDecoration(
                      color: d == today ? AppColors.rose : AppColors.petal,
                      borderRadius: BorderRadius.circular(5),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    names[parseDate(d).weekday - 1],
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: d == today ? FontWeight.w800 : FontWeight.w400,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});
  final String value, label;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.85),
        borderRadius: const BorderRadius.all(Radius.circular(16)),
      ),
      child: Column(
        children: [
          FittedBox(
            child: Text(
              value,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.ink),
            ),
          ),
          Text(label, style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ],
      ),
    ),
  );
}

/// The daily goal and the daily reminder; on Profile and behind Home's bell.
class StudySettings extends StatefulWidget {
  const StudySettings({super.key, required this.stats, this.reminders, this.onGoal});
  final DailyStats stats;
  final Reminders? reminders;
  final ValueChanged<DailyGoal>? onGoal;

  @override
  State<StudySettings> createState() => _StudySettingsState();
}

class _StudySettingsState extends State<StudySettings> {
  late final _reminders = widget.reminders ?? Reminders();
  DailyGoal? _goal;
  ReminderTime? _reminder;

  @override
  void initState() {
    super.initState();
    (DailyGoal.load(), _reminders.time()).wait.then((r) {
      if (!mounted) return;
      setState(() {
        _goal = r.$1;
        _reminder = r.$2;
      });
    });
  }

  Future<void> _setGoal(DailyGoal g) async {
    setState(() => _goal = g);
    await g.save();
    widget.onGoal?.call(g);
    await _reminders.refresh(widget.stats);
  }

  Future<void> _setReminder(ReminderTime? t) async {
    if (t != null && !await _reminders.requestPermission()) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('Notifications are off for Kotobana. Allow them in your phone settings.')),
        );
      }
      return;
    }
    await _reminders.setTime(t);
    await _reminders.refresh(widget.stats);
    if (mounted) setState(() => _reminder = t);
  }

  Future<void> _pickTime() async {
    final r = _reminder ?? ReminderTime.suggested;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: r.hour, minute: r.minute),
    );
    if (picked != null) await _setReminder(ReminderTime(picked.hour, picked.minute));
  }

  @override
  Widget build(BuildContext context) {
    final title = TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink);
    final note = TextStyle(fontSize: 13.5, color: AppColors.muted);
    final goal = _goal;
    if (goal == null) return const SizedBox(height: 120);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(CupertinoIcons.flag_fill, color: AppColors.plum),
            SizedBox(width: 12),
            Text('Daily goal', style: title),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<DailyGoal>(
            segments: [
              for (final g in DailyGoal.values)
                ButtonSegment(
                  value: g,
                  label: Text('${g.label}\n${g.xp} XP', textAlign: TextAlign.center),
                ),
            ],
            selected: {goal},
            showSelectedIcon: false,
            onSelectionChanged: (s) => _setGoal(s.single),
            style: SegmentedButton.styleFrom(
              selectedBackgroundColor: AppColors.blush,
              selectedForegroundColor: AppColors.roseDeep,
              padding: const EdgeInsets.symmetric(vertical: 10),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text('A lesson is 10 XP; each right answer 1 XP.', style: note),
        const Divider(height: 28),
        Row(
          children: [
            Icon(CupertinoIcons.bell_fill, color: AppColors.plum),
            const SizedBox(width: 12),
            Expanded(child: Text('Daily reminder', style: title)),
            Switch(
              value: _reminder != null,
              activeThumbColor: AppColors.rose,
              onChanged: (on) => _setReminder(on ? ReminderTime.suggested : null),
            ),
          ],
        ),
        if (_reminder case final r?)
          Row(
            children: [
              const SizedBox(width: 36),
              Expanded(child: Text("Skipped once the day's goal is reached.", style: note)),
              TextButton(
                onPressed: _pickTime,
                style: TextButton.styleFrom(foregroundColor: AppColors.plum),
                child: Text(r.value, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
      ],
    );
  }
}

/// A level just reached, celebrated with its seal.
Future<void> showLevelUp(BuildContext context, XpGain gain) {
  final level = levelOf(gain.total);
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 8),
          Hanko(text: '$level', size: 96),
          const SizedBox(height: 18),
          Text(
            'Level $level!',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: AppColors.ink),
          ),
          const SizedBox(height: 6),
          Text(
            '+${gain.xp} XP · ${xpForLevel(level + 1) - gain.total} XP to level ${level + 1}',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.muted),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          style: TextButton.styleFrom(foregroundColor: AppColors.plum),
          child: const Text('Nice!'),
        ),
      ],
    ),
  );
}
