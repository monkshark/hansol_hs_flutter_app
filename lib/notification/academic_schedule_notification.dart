import 'dart:developer';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:hansol_high_school/api/notice_data_api.dart';
import 'package:hansol_high_school/data/setting_data.dart';
import 'package:hansol_high_school/l10n/app_localizations.dart';
import 'package:hansol_high_school/main.dart' show onNotificationTap;
import 'package:timezone/timezone.dart' as tz;

class AcademicScheduleNotification {
  static const _idBase = 5000;
  static const _maxEvents = 300;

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
    final dayBefore = settings.isAcademicDayBeforeNotificationOn;
    final dayOf = settings.isAcademicDayOfNotificationOn;
    if (!dayBefore && !dayOf) return;

    List<UpcomingEvent> events;
    try {
      events = await NoticeDataApi().getEventsInRange(days: 60);
    } catch (e) {
      log('AcademicScheduleNotification: getEventsInRange error: $e');
      return;
    }

    final l = await _getLocalizations();
    final now = tz.TZDateTime.now(tz.local);

    for (int i = 0; i < events.length && i < _maxEvents; i++) {
      final event = events[i];

      if (dayOf) {
        final dt = tz.TZDateTime(tz.local, event.date.year, event.date.month, event.date.day, 8, 0);
        if (dt.isAfter(now)) {
          await _schedule(
            id: _idBase + i * 2,
            title: l.noti_academicDayOfTitle,
            body: l.noti_academicDayOfBody(event.name),
            scheduledDate: dt,
            l: l,
          );
        }
      }

      if (dayBefore) {
        final before = event.date.subtract(const Duration(days: 1));
        final dt = tz.TZDateTime(tz.local, before.year, before.month, before.day, 21, 0);
        if (dt.isAfter(now)) {
          await _schedule(
            id: _idBase + i * 2 + 1,
            title: l.noti_academicDayBeforeTitle,
            body: l.noti_academicDayBeforeBody(event.name),
            scheduledDate: dt,
            l: l,
          );
        }
      }
    }
  }

  Future<void> _schedule({
    required int id,
    required String title,
    required String body,
    required tz.TZDateTime scheduledDate,
    required AppLocalizations l,
  }) async {
    final androidDetails = AndroidNotificationDetails(
      'academic_schedule_channel_id',
      l.noti_academicChannelName,
      channelDescription: l.noti_academicChannelDesc,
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
    for (int i = 0; i < _maxEvents * 2; i++) {
      await _localNotificationsPlugin.cancel(_idBase + i);
    }
  }
}
