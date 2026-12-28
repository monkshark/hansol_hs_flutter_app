import 'dart:developer';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:get_it/get_it.dart';
import 'package:hansol_high_school/data/local_database.dart';
import 'package:hansol_high_school/data/schedule_data.dart';
import 'package:hansol_high_school/data/setting_data.dart';
import 'package:hansol_high_school/l10n/app_localizations.dart';
import 'package:hansol_high_school/main.dart' show onNotificationTap;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

class PersonalScheduleNotification {
  static const _idBase = 6000;
  static const _scheduledIdsKey = 'personal_schedule_noti_ids';

  final FlutterLocalNotificationsPlugin _localNotificationsPlugin =
      FlutterLocalNotificationsPlugin();
  bool _isInitialized = false;

  Future<void> initializeNotifications() async {
    const androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    const iosSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );

    await _localNotificationsPlugin.initialize(
      const InitializationSettings(android: androidSettings, iOS: iosSettings),
      onDidReceiveNotificationResponse: onNotificationTap,
    );

    _isInitialized = true;
  }

  Future<AppLocalizations> _getLocalizations() async {
    final deviceLocale = WidgetsBinding.instance.platformDispatcher.locale;
    final supported = AppLocalizations.supportedLocales.any((l) => l.languageCode == deviceLocale.languageCode);
    return await AppLocalizations.delegate.load(supported ? deviceLocale : const Locale('ko'));
  }

  Future<void> rescheduleAll() async {
    if (!_isInitialized) await initializeNotifications();
    await cancelAllNotifications();

    final settings = SettingData();
    final onTime = settings.isPersonalScheduleOnTimeNotificationOn;
    final tenMinBefore = settings.isPersonalScheduleTenMinBeforeNotificationOn;
    final dayBefore = settings.isPersonalScheduleDayBeforeNotificationOn;
    if (!onTime && !tenMinBefore && !dayBefore) return;

    List<Schedule> schedules;
    try {
      schedules = await GetIt.I<LocalDataBase>().getAllSchedules();
    } catch (e) {
      log('PersonalScheduleNotification: getAllSchedules error: $e');
      return;
    }

    final l = await _getLocalizations();
    final now = tz.TZDateTime.now(tz.local);
    final scheduledIds = <int>[];

    for (final s in schedules) {
      if (s.id == null) continue;
      final DateTime date;
      try {
        date = DateTime.parse(s.date);
      } catch (e) {
        continue;
      }
      final base = _idBase + s.id! * 3;
      final hasTime = s.startTime >= 0;

      if (onTime && hasTime) {
        final dt = tz.TZDateTime(tz.local, date.year, date.month, date.day, s.startTime ~/ 60, s.startTime % 60);
        if (dt.isAfter(now)) {
          await _schedule(id: base, title: l.noti_scheduleOnTimeTitle, body: l.noti_scheduleOnTimeBody(s.content), scheduledDate: dt, l: l);
          scheduledIds.add(base);
        }
      }

      if (tenMinBefore && hasTime) {
        final dt = tz.TZDateTime(tz.local, date.year, date.month, date.day, s.startTime ~/ 60, s.startTime % 60)
            .subtract(const Duration(minutes: 10));
        if (dt.isAfter(now)) {
          await _schedule(id: base + 1, title: l.noti_scheduleTenMinBeforeTitle, body: l.noti_scheduleTenMinBeforeBody(s.content), scheduledDate: dt, l: l);
          scheduledIds.add(base + 1);
        }
      }

      if (dayBefore) {
        final before = date.subtract(const Duration(days: 1));
        final dt = tz.TZDateTime(tz.local, before.year, before.month, before.day, 21, 0);
        if (dt.isAfter(now)) {
          await _schedule(id: base + 2, title: l.noti_scheduleDayBeforeTitle, body: l.noti_scheduleDayBeforeBody(s.content), scheduledDate: dt, l: l);
          scheduledIds.add(base + 2);
        }
      }
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_scheduledIdsKey, scheduledIds.map((e) => e.toString()).toList());
  }

  Future<void> _schedule({
    required int id,
    required String title,
    required String body,
    required tz.TZDateTime scheduledDate,
    required AppLocalizations l,
  }) async {
    final androidDetails = AndroidNotificationDetails(
      'personal_schedule_channel_id',
      l.noti_scheduleChannelName,
      channelDescription: l.noti_scheduleChannelDesc,
      importance: Importance.high,
      priority: Priority.high,
      styleInformation: BigTextStyleInformation(body, contentTitle: title, summaryText: l.noti_schoolName),
      showWhen: true,
    );

    await _localNotificationsPlugin.zonedSchedule(
      id,
      title,
      body,
      scheduledDate,
      NotificationDetails(android: androidDetails, iOS: DarwinNotificationDetails(subtitle: body)),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.wallClockTime,
      payload: 'notice_screen',
    );
  }

  Future<void> cancelAllNotifications() async {
    final prefs = await SharedPreferences.getInstance();
    final ids = prefs.getStringList(_scheduledIdsKey) ?? [];
    for (final idStr in ids) {
      final id = int.tryParse(idStr);
      if (id != null) await _localNotificationsPlugin.cancel(id);
    }
    await prefs.remove(_scheduledIdsKey);
  }
}
