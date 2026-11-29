import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../core/study_day.dart';
import 'daily_stats.dart';
import 'streak.dart';

/// Time of the daily reminder.
@immutable
class ReminderTime {
  const ReminderTime(this.hour, this.minute);
  final int hour, minute;

  /// Offered when reminders are first switched on.
  static const suggested = ReminderTime(19, 0);

  /// The reminder's text when no streak is at stake.
  static const plain = 'Time for a little Japanese. A few minutes is enough.';

  static ReminderTime? parse(String? v) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(v ?? '');
    if (m == null) return null;
    final h = int.parse(m[1]!), min = int.parse(m[2]!);
    return h < 24 && min < 60 ? ReminderTime(h, min) : null;
  }

  String get value => '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  @override
  bool operator ==(Object other) => other is ReminderTime && other.hour == hour && other.minute == minute;

  @override
  int get hashCode => Object.hash(hour, minute);
}

/// [time] on each of the [days] days from today, leaving out times already past and study days whose goal is
/// [done] (`yyyy-MM-dd`): a reminder never comes after the day's study is done.
List<DateTime> reminderTimes(DateTime now, ReminderTime time, {required Set<String> done, int days = 7}) => [
  for (var i = 0; i < days; i++)
    if (DateTime(now.year, now.month, now.day + i, time.hour, time.minute) case final at
        when at.isAfter(now) && !done.contains(studyDate(at)))
      at,
];

/// The reminder's text at [at]: the streak by name on the day it would break (today, or tomorrow once today is
/// studied), the plain text otherwise.
String reminderBody(DateTime at, Streak streak, {required String today}) {
  final due = streak.activeToday ? addDays(today, 1) : today;
  return streak.current > 0 && studyDate(at) == due
      ? 'Your ${streak.current}-day streak is waiting. One short session keeps it.'
      : ReminderTime.plain;
}

/// The daily reminder: its time on this device, and local notifications planned a week ahead.
/// shortcut: one-off notifications for 7 days, re-planned when the app opens or the user studies; someone away for
/// over a week gets no more until they open the app again.
class Reminders {
  Reminders({FlutterSecureStorage? storage}) : _store = storage ?? const FlutterSecureStorage();
  final FlutterSecureStorage _store;
  static const _key = 'reminder_time';
  static final _plugin = FlutterLocalNotificationsPlugin();
  static Future<bool>? _ready;
  static Future<void> _last = Future.value();

  /// Android and iOS only: nothing happens in tests or on desktop.
  static bool get supported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  Future<ReminderTime?> time() async => ReminderTime.parse(await _store.read(key: _key));

  /// Saves [t]; null switches reminders off.
  Future<void> setTime(ReminderTime? t) =>
      t == null ? _store.delete(key: _key) : _store.write(key: _key, value: t.value);

  static Future<bool> _init() => _ready ??= () async {
    if (!supported) return false;
    try {
      tzdata.initializeTimeZones();
      final zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('ic_stat_reminder'),
          // Asked for when reminders are switched on, not at launch.
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ),
      );
      return true;
    } catch (e) {
      debugPrint('reminders unavailable: $e');
      return false;
    }
  }();

  /// Asks to show notifications (Android 13+, iOS); true when allowed.
  Future<bool> requestPermission() async {
    if (!supported) return true; // nothing to ask, and nothing is ever shown
    if (!await _init()) return false;
    if (Platform.isAndroid) {
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      return await android?.requestNotificationsPermission() ?? false;
    }
    final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    return await ios?.requestPermissions(alert: true, sound: true) ?? false;
  }

  /// Re-plans the week's reminders from the saved time and the study days in [stats], or cancels them when off.
  /// Calls run one after another; a failure only leaves the previous plan.
  Future<void> refresh(DailyStats stats) {
    if (!supported) return Future.value();
    return _last = _last.then((_) async {
      try {
        if (!await _init()) return;
        await _plugin.cancelAllPendingNotifications();
        final t = await time();
        if (t == null) return;
        final (days, goal) = await (stats.load(), DailyGoal.load(storage: _store)).wait;
        final active = {
          for (final MapEntry(:key, :value) in days.entries)
            if (value.active) key,
        };
        final done = {
          for (final MapEntry(:key, :value) in days.entries)
            if (value.xp >= goal.xp) key,
        };
        final now = DateTime.now();
        final today = studyDate(now);
        final streak = Streak.compute(active, const {}, today);
        const details = NotificationDetails(
          android: AndroidNotificationDetails(
            'daily_reminder',
            'Daily reminder',
            channelDescription: 'A once-a-day study reminder',
          ),
          iOS: DarwinNotificationDetails(),
        );
        for (final (i, at) in reminderTimes(now, t, done: done).indexed) {
          await _plugin.zonedSchedule(
            id: i + 1,
            title: 'Kotobana',
            body: reminderBody(at, streak, today: today),
            scheduledDate: tz.TZDateTime.from(at, tz.local),
            notificationDetails: details,
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          );
        }
      } catch (e) {
        debugPrint('reminders not re-planned: $e');
      }
    });
  }
}
