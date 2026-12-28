import 'dart:developer';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:hansol_high_school/data/auth_service.dart';
import 'package:hansol_high_school/data/setting_data.dart';
import 'package:hansol_high_school/l10n/app_localizations.dart';
import 'package:hansol_high_school/notification/academic_schedule_notification.dart';
import 'package:hansol_high_school/notification/daily_meal_notification.dart';
import 'package:hansol_high_school/notification/fcm_service.dart';
import 'package:hansol_high_school/notification/personal_schedule_notification.dart';
import 'package:hansol_high_school/styles/app_colors.dart';
import 'package:hansol_high_school/widgets/notification_permission_sheet.dart';
import 'package:permission_handler/permission_handler.dart';

class NotificationSettingScreen extends StatefulWidget {
  const NotificationSettingScreen({super.key});

  @override
  State<NotificationSettingScreen> createState() => _NotificationSettingScreenState();
}

class _NotificationSettingScreenState extends State<NotificationSettingScreen> with WidgetsBindingObserver {
  late bool _breakfast;
  late bool _lunch;
  late bool _dinner;
  late TimeOfDay _breakfastTime;
  late TimeOfDay _lunchTime;
  late TimeOfDay _dinnerTime;

  late bool _academicDayBefore;
  late bool _academicDayOf;
  late bool _personalOnTime;
  late bool _personalTenMinBefore;
  late bool _personalDayBefore;

  bool _notiComment = true;
  bool _notiReply = true;
  bool _notiMention = true;
  bool _notiNewPost = true;
  bool _notiChat = true;
  bool _notiAccount = true;
  bool _notiPopular = true;
  final Map<String, bool> _notiCategory = {};
  bool _isLoading = true;
  bool _hasPermission = true;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkPermission();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _breakfast = SettingData().isBreakfastNotificationOn;
    _lunch = SettingData().isLunchNotificationOn;
    _dinner = SettingData().isDinnerNotificationOn;
    _breakfastTime = _parseTime(SettingData().breakfastTime);
    _lunchTime = _parseTime(SettingData().lunchTime);
    _dinnerTime = _parseTime(SettingData().dinnerTime);
    _academicDayBefore = SettingData().isAcademicDayBeforeNotificationOn;
    _academicDayOf = SettingData().isAcademicDayOfNotificationOn;
    _personalOnTime = SettingData().isPersonalScheduleOnTimeNotificationOn;
    _personalTenMinBefore = SettingData().isPersonalScheduleTenMinBeforeNotificationOn;
    _personalDayBefore = SettingData().isPersonalScheduleDayBeforeNotificationOn;
    _checkPermission();
    _loadPushSettings();
  }

  Future<void> _checkPermission() async {
    final status = await Permission.notification.status;
    if (mounted) setState(() => _hasPermission = status.isGranted);
  }

  Future<bool> _ensurePermission() async {
    if (_hasPermission) return true;
    final allowed = await NotificationPermissionSheet.show(context, openSettings: true);
    if (allowed && mounted) {
      await Future.delayed(const Duration(milliseconds: 500));
      await _checkPermission();
    }
    return _hasPermission;
  }

  TimeOfDay _parseTime(String time) {
    try {
      final parts = time.split(':');
      final h = parts[0];
      final m = parts[1];
      if (m.contains(' ')) {
        final mp = m.split(' ');
        int hour = int.parse(h);
        if (mp[1] == 'PM' && hour != 12) hour += 12;
        if (mp[1] == 'AM' && hour == 12) hour = 0;
        return TimeOfDay(hour: hour, minute: int.parse(mp[0]));
      }
      return TimeOfDay(hour: int.parse(h), minute: int.parse(m));
    } catch (e) {
      log('NotificationSettingScreen: parse time error: $e');
      return const TimeOfDay(hour: 7, minute: 0);
    }
  }

  String _formatTime(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  Future<void> _loadPushSettings() async {
    if (!AuthService.isLoggedIn) {
      setState(() => _isLoading = false);
      return;
    }
    try {
      final uid = AuthService.currentUser!.uid;
      final doc = await FirebaseFirestore.instance.collection('users').doc(uid).get();
      final data = doc.data();
      if (data != null) {
        setState(() {
          _notiComment = data['notiComment'] ?? true;
          _notiReply = data['notiReply'] ?? true;
          _notiMention = data['notiMention'] ?? true;
          _notiNewPost = data['notiNewPost'] ?? true;
          _notiChat = data['notiChat'] ?? true;
          _notiAccount = data['notiAccount'] ?? true;
        });
      }
    } catch (e) {
      log('NotificationSettingScreen: load settings error: $e');
    }
    for (final cat in FcmService.boardCategories) {
      _notiCategory[cat] = SettingData().getBool('noti_board_$cat', defaultValue: true);
    }
    _notiPopular = SettingData().getBool('noti_board_popular', defaultValue: true);
    setState(() => _isLoading = false);
  }

  Future<void> _savePushSetting(String field, bool value) async {
    if (!AuthService.isLoggedIn) return;
    final uid = AuthService.currentUser!.uid;
    await FirebaseFirestore.instance.collection('users').doc(uid).update({field: value});

    if (field == 'notiNewPost') {
      await FcmService.toggleBoardNotification(value);
    }
  }

  void _saveMealSettings() {
    SettingData().isBreakfastNotificationOn = _breakfast;
    SettingData().breakfastTime = _formatTime(_breakfastTime);
    SettingData().isLunchNotificationOn = _lunch;
    SettingData().lunchTime = _formatTime(_lunchTime);
    SettingData().isDinnerNotificationOn = _dinner;
    SettingData().dinnerTime = _formatTime(_dinnerTime);
    DailyMealNotification().updateNotifications();
  }

  void _saveAcademicSettings() {
    SettingData().isAcademicDayBeforeNotificationOn = _academicDayBefore;
    SettingData().isAcademicDayOfNotificationOn = _academicDayOf;
    AcademicScheduleNotification().rescheduleAll();
  }

  void _savePersonalScheduleSettings() {
    SettingData().isPersonalScheduleOnTimeNotificationOn = _personalOnTime;
    SettingData().isPersonalScheduleTenMinBeforeNotificationOn = _personalTenMinBefore;
    SettingData().isPersonalScheduleDayBeforeNotificationOn = _personalDayBefore;
    PersonalScheduleNotification().rescheduleAll();
  }

  @override
  Widget build(BuildContext context) {
    final textColor = Theme.of(context).textTheme.bodyLarge?.color;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? const Color(0xFF1E2028) : Colors.white;

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF14151A) : const Color(0xFFF5F5F5),
      appBar: AppBar(
        backgroundColor: isDark ? const Color(0xFF14151A) : const Color(0xFFF5F5F5),
        foregroundColor: textColor,
        title: Text(AppLocalizations.of(context)!.notiSetting_screenTitle),
        centerTitle: true,
        elevation: 0,
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(16, 8, 16, MediaQuery.of(context).padding.bottom + 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _sectionTitle(AppLocalizations.of(context)!.notiSetting_mealSection),
                  _card(cardColor, [
                    _mealRow(AppLocalizations.of(context)!.notiSetting_breakfast, _breakfastTime, _breakfast, (t) {
                      setState(() { _breakfastTime = t; _saveMealSettings(); });
                    }, (v) {
                      setState(() { _breakfast = v; _saveMealSettings(); });
                    }),
                    _divider(),
                    _mealRow(AppLocalizations.of(context)!.notiSetting_lunch, _lunchTime, _lunch, (t) {
                      setState(() { _lunchTime = t; _saveMealSettings(); });
                    }, (v) {
                      setState(() { _lunch = v; _saveMealSettings(); });
                    }),
                    _divider(),
                    _mealRow(AppLocalizations.of(context)!.notiSetting_dinner, _dinnerTime, _dinner, (t) {
                      setState(() { _dinnerTime = t; _saveMealSettings(); });
                    }, (v) {
                      setState(() { _dinner = v; _saveMealSettings(); });
                    }),
                  ]),

                  _sectionTitle(AppLocalizations.of(context)!.notiSetting_academicSection),
                  _card(cardColor, [
                    _pushRow(AppLocalizations.of(context)!.notiSetting_academicDayBefore, AppLocalizations.of(context)!.notiSetting_academicDayBeforeDesc, _academicDayBefore, (v) {
                      setState(() { _academicDayBefore = v; _saveAcademicSettings(); });
                    }),
                    _divider(),
                    _pushRow(AppLocalizations.of(context)!.notiSetting_academicDayOf, AppLocalizations.of(context)!.notiSetting_academicDayOfDesc, _academicDayOf, (v) {
                      setState(() { _academicDayOf = v; _saveAcademicSettings(); });
                    }),
                  ]),

                  _sectionTitle(AppLocalizations.of(context)!.notiSetting_personalSection),
                  _card(cardColor, [
                    _pushRow(AppLocalizations.of(context)!.notiSetting_personalOnTime, AppLocalizations.of(context)!.notiSetting_personalOnTimeDesc, _personalOnTime, (v) {
                      setState(() { _personalOnTime = v; _savePersonalScheduleSettings(); });
                    }),
                    _divider(),
                    _pushRow(AppLocalizations.of(context)!.notiSetting_personalTenMinBefore, AppLocalizations.of(context)!.notiSetting_personalTenMinBeforeDesc, _personalTenMinBefore, (v) {
                      setState(() { _personalTenMinBefore = v; _savePersonalScheduleSettings(); });
                    }),
                    _divider(),
                    _pushRow(AppLocalizations.of(context)!.notiSetting_personalDayBefore, AppLocalizations.of(context)!.notiSetting_personalDayBeforeDesc, _personalDayBefore, (v) {
                      setState(() { _personalDayBefore = v; _savePersonalScheduleSettings(); });
                    }),
                  ]),

                  if (AuthService.isLoggedIn) ...[
                    _sectionTitle(AppLocalizations.of(context)!.notiSetting_boardSection),
                    _card(cardColor, [
                      _pushRow(AppLocalizations.of(context)!.notiSetting_comment, AppLocalizations.of(context)!.notiSetting_commentDesc, _notiComment, (v) {
                        setState(() => _notiComment = v);
                        _savePushSetting('notiComment', v);
                      }),
                      _divider(),
                      _pushRow(AppLocalizations.of(context)!.notiSetting_reply, AppLocalizations.of(context)!.notiSetting_replyDesc, _notiReply, (v) {
                        setState(() => _notiReply = v);
                        _savePushSetting('notiReply', v);
                      }),
                      _divider(),
                      _pushRow(AppLocalizations.of(context)!.notiSetting_mention, AppLocalizations.of(context)!.notiSetting_mentionDesc, _notiMention, (v) {
                        setState(() => _notiMention = v);
                        _savePushSetting('notiMention', v);
                      }),
                      _divider(),
                      _pushRow(AppLocalizations.of(context)!.notiSetting_newPost, AppLocalizations.of(context)!.notiSetting_newPostDesc, _notiNewPost, (v) {
                        setState(() => _notiNewPost = v);
                        _savePushSetting('notiNewPost', v);
                      }),
                      _divider(),
                      _pushRow(AppLocalizations.of(context)!.notiSetting_popular, AppLocalizations.of(context)!.notiSetting_popularDesc, _notiPopular, (v) {
                        setState(() => _notiPopular = v);
                        FcmService.togglePopularNotification(v);
                      }),
                    ]),

                    _sectionTitle(AppLocalizations.of(context)!.notiSetting_categorySection),
                    _card(cardColor, [
                      for (int i = 0; i < FcmService.boardCategories.length; i++) ...[
                        if (i > 0) _divider(),
                        _pushRow(
                          FcmService.boardCategories[i],
                          AppLocalizations.of(context)!.notiSetting_categoryDesc(FcmService.boardCategories[i]),
                          _notiCategory[FcmService.boardCategories[i]] ?? true,
                          (v) {
                            final cat = FcmService.boardCategories[i];
                            setState(() => _notiCategory[cat] = v);
                            FcmService.toggleCategoryNotification(cat, v);
                          },
                        ),
                      ],
                    ]),

                    _sectionTitle(AppLocalizations.of(context)!.notiSetting_chatSection),
                    _card(cardColor, [
                      _pushRow(AppLocalizations.of(context)!.notiSetting_chat, AppLocalizations.of(context)!.notiSetting_chatDesc, _notiChat, (v) {
                        setState(() => _notiChat = v);
                        _savePushSetting('notiChat', v);
                      }),
                    ]),

                    _sectionTitle(AppLocalizations.of(context)!.notiSetting_accountSection),
                    _card(cardColor, [
                      _pushRow(AppLocalizations.of(context)!.notiSetting_account, AppLocalizations.of(context)!.notiSetting_accountDesc, _notiAccount, (v) {
                        setState(() => _notiAccount = v);
                        _savePushSetting('notiAccount', v);
                      }),
                    ]),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _sectionTitle(String title) => Padding(
    padding: const EdgeInsets.only(left: 4, top: 20, bottom: 8),
    child: Text(title, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.theme.darkGreyColor)),
  );

  Widget _card(Color color, List<Widget> children) => Container(
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(12)),
    child: Column(children: children),
  );

  Widget _divider() => Divider(height: 1, indent: 16, endIndent: 16, color: AppColors.theme.lightGreyColor);

  Widget _pushRow(String title, String subtitle, bool value, ValueChanged<bool> onChanged) {
    final displayValue = _hasPermission && value;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        children: [
          Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: TextStyle(fontSize: 15, color: Theme.of(context).textTheme.bodyLarge?.color)),
              Text(subtitle, style: TextStyle(fontSize: 12, color: AppColors.theme.darkGreyColor)),
            ],
          )),
          Switch.adaptive(
            value: displayValue,
            activeTrackColor: AppColors.theme.primaryColor,
            onChanged: (v) async {
              if (!_hasPermission) {
                await _ensurePermission();
                return;
              }
              onChanged(v);
            },
          ),
        ],
      ),
    );
  }

  Widget _mealRow(String name, TimeOfDay time, bool enabled,
      ValueChanged<TimeOfDay> onTime, ValueChanged<bool> onSwitch) {
    final displayEnabled = _hasPermission && enabled;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Expanded(child: Text(name, style: TextStyle(fontSize: 15, color: Theme.of(context).textTheme.bodyLarge?.color))),
          GestureDetector(
            onTap: displayEnabled ? () async {
              final picked = await showTimePicker(context: context, initialTime: time);
              if (picked != null) onTime(picked);
            } : null,
            child: Text(time.format(context), style: TextStyle(
              fontSize: 14, color: displayEnabled ? AppColors.theme.primaryColor : AppColors.theme.darkGreyColor)),
          ),
          const SizedBox(width: 12),
          Switch.adaptive(
            value: displayEnabled,
            activeTrackColor: AppColors.theme.primaryColor,
            onChanged: (v) async {
              if (!_hasPermission) {
                await _ensurePermission();
                return;
              }
              onSwitch(v);
            },
          ),
        ],
      ),
    );
  }
}
