import 'dart:developer';
import 'package:shared_preferences/shared_preferences.dart';

class SettingData {
  static final SettingData _instance = SettingData._internal();
  late SharedPreferences _sharedPreferences;

  factory SettingData() {
    return _instance;
  }

  SettingData._internal();

  Future<void> init() async {
    _sharedPreferences = await SharedPreferences.getInstance();
  }

  /// Firestore UserProfile에서 학년/반을 복원 (로컬에 미설정일 때만)
  void restoreGradeIfNeeded({required int profileGrade, required int profileClassNum}) {
    if (isGradeSet) return;
    if (profileGrade <= 0 || profileClassNum <= 0) return;
    grade = profileGrade;
    classNum = profileClassNum;
    log('SettingData: restored grade=$profileGrade, class=$profileClassNum from Firestore');
  }

  set grade(int value) => _sharedPreferences.setInt('Grade', value);
  int get grade => _sharedPreferences.getInt('Grade') ?? 0;

  set classNum(int value) => _sharedPreferences.setInt('Class', value);
  int get classNum => _sharedPreferences.getInt('Class') ?? 0;

  bool get isGradeSet => grade > 0 && classNum > 0;

  set isDarkMode(bool value) => _sharedPreferences.setBool('isDarkMode', value);
  bool get isDarkMode => _sharedPreferences.getBool('isDarkMode') ?? false;

  /// 접근성: 큰 글씨 (1.0 = 보통, 1.3 = 큼, 1.6 = 매우 큼)
  set fontScale(double value) => _sharedPreferences.setDouble('a11y_fontScale', value);
  double get fontScale => _sharedPreferences.getDouble('a11y_fontScale') ?? 1.0;

  /// 접근성: 고대비 모드
  set highContrast(bool value) => _sharedPreferences.setBool('a11y_highContrast', value);
  bool get highContrast => _sharedPreferences.getBool('a11y_highContrast') ?? false;

  /// 접근성: 색맹 보정 ('none', 'protanopia', 'deuteranopia', 'tritanopia')
  set colorBlindMode(String value) => _sharedPreferences.setString('a11y_colorBlindMode', value);
  String get colorBlindMode => _sharedPreferences.getString('a11y_colorBlindMode') ?? 'none';

  set themeModeIndex(int value) => _sharedPreferences.setInt('themeModeIndex', value);
  int get themeModeIndex => _sharedPreferences.getInt('themeModeIndex') ?? 2;

  set isBreakfastNotificationOn(bool value) =>
      _sharedPreferences.setBool('isBreakfastNotificationOn', value);
  bool get isBreakfastNotificationOn =>
      _sharedPreferences.getBool('isBreakfastNotificationOn') ?? true;

  set breakfastTime(String value) =>
      _sharedPreferences.setString('breakfastTime', value);
  String get breakfastTime =>
      _sharedPreferences.getString('breakfastTime') ?? '06:30';

  set isLunchNotificationOn(bool value) =>
      _sharedPreferences.setBool('isLunchNotificationOn', value);
  bool get isLunchNotificationOn =>
      _sharedPreferences.getBool('isLunchNotificationOn') ?? true;

  set lunchTime(String value) =>
      _sharedPreferences.setString('lunchTime', value);
  String get lunchTime => _sharedPreferences.getString('lunchTime') ?? '12:00';

  set isDinnerNotificationOn(bool value) =>
      _sharedPreferences.setBool('isDinnerNotificationOn', value);
  bool get isDinnerNotificationOn =>
      _sharedPreferences.getBool('isDinnerNotificationOn') ?? true;

  set dinnerTime(String value) =>
      _sharedPreferences.setString('dinnerTime', value);
  String get dinnerTime =>
      _sharedPreferences.getString('dinnerTime') ?? '17:00';

  set isBoardNotificationOn(bool value) =>
      _sharedPreferences.setBool('isBoardNotificationOn', value);
  bool get isBoardNotificationOn =>
      _sharedPreferences.getBool('isBoardNotificationOn') ?? true;

  set localeCode(String value) => _sharedPreferences.setString('localeCode', value);
  String get localeCode => _sharedPreferences.getString('localeCode') ?? '';

  set isAcademicDayBeforeNotificationOn(bool value) =>
      _sharedPreferences.setBool('isAcademicDayBeforeNotificationOn', value);
  bool get isAcademicDayBeforeNotificationOn =>
      _sharedPreferences.getBool('isAcademicDayBeforeNotificationOn') ?? false;

  set isAcademicDayOfNotificationOn(bool value) =>
      _sharedPreferences.setBool('isAcademicDayOfNotificationOn', value);
  bool get isAcademicDayOfNotificationOn =>
      _sharedPreferences.getBool('isAcademicDayOfNotificationOn') ?? false;

  set isPersonalScheduleOnTimeNotificationOn(bool value) =>
      _sharedPreferences.setBool('isPersonalScheduleOnTimeNotificationOn', value);
  bool get isPersonalScheduleOnTimeNotificationOn =>
      _sharedPreferences.getBool('isPersonalScheduleOnTimeNotificationOn') ?? false;

  set isPersonalScheduleTenMinBeforeNotificationOn(bool value) =>
      _sharedPreferences.setBool('isPersonalScheduleTenMinBeforeNotificationOn', value);
  bool get isPersonalScheduleTenMinBeforeNotificationOn =>
      _sharedPreferences.getBool('isPersonalScheduleTenMinBeforeNotificationOn') ?? false;

  set isPersonalScheduleDayBeforeNotificationOn(bool value) =>
      _sharedPreferences.setBool('isPersonalScheduleDayBeforeNotificationOn', value);
  bool get isPersonalScheduleDayBeforeNotificationOn =>
      _sharedPreferences.getBool('isPersonalScheduleDayBeforeNotificationOn') ?? false;

  bool getBool(String key, {bool defaultValue = false}) =>
      _sharedPreferences.getBool(key) ?? defaultValue;
  void setBool(String key, bool value) =>
      _sharedPreferences.setBool(key, value);
}
