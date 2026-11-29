import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kotobana/features/profile/reminders.dart';
import 'package:kotobana/features/profile/streak.dart';

void main() {
  const t = ReminderTime(19, 0);

  test('parse and value round-trip; bad values are off', () {
    expect(ReminderTime.parse('07:05'), const ReminderTime(7, 5));
    expect(const ReminderTime(7, 5).value, '07:05');
    expect([ReminderTime.parse(null), ReminderTime.parse('25:00'), ReminderTime.parse('x')], [null, null, null]);
  });

  test('a week of reminders from today when the time is still ahead', () {
    final at = reminderTimes(DateTime(2026, 11, 29, 10), t, done: {});
    expect(at.length, 7);
    expect(at.first, DateTime(2026, 11, 29, 19));
    expect(at.last, DateTime(2026, 12, 5, 19));
  });

  test('today is skipped once its goal is reached, or once the time has passed', () {
    expect(reminderTimes(DateTime(2026, 11, 29, 10), t, done: {'2026-11-29'}).first, DateTime(2026, 11, 30, 19));
    expect(reminderTimes(DateTime(2026, 11, 29, 20), t, done: {}).first, DateTime(2026, 11, 30, 19));
  });

  test('the time is saved on the device; null switches reminders off', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final r = Reminders();
    expect(await r.time(), isNull);
    await r.setTime(t);
    expect(await Reminders().time(), t);
    await r.setTime(null);
    expect(await r.time(), isNull);
  });

  test('the reminder names a streak only on the day it would break', () {
    const d = '2026-11-29';
    final at = DateTime(2026, 11, 29, 19), tomorrow = DateTime(2026, 11, 30, 19), later = DateTime(2026, 12, 1, 19);
    // Studied up to yesterday: today keeps it.
    final open = Streak.compute({'2026-11-27', '2026-11-28'}, const {}, '2026-11-29');
    expect(reminderBody(at, open, today: d), 'Your 2-day streak is waiting. One short session keeps it.');
    expect(reminderBody(tomorrow, open, today: d), ReminderTime.plain);
    // Studied today too: tomorrow keeps it.
    final kept = Streak.compute({'2026-11-28', '2026-11-29'}, const {}, '2026-11-29');
    expect(reminderBody(tomorrow, kept, today: d), 'Your 2-day streak is waiting. One short session keeps it.');
    expect(reminderBody(later, kept, today: d), ReminderTime.plain);
    expect(reminderBody(at, Streak.none, today: d), ReminderTime.plain);
  });
}
