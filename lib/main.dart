import 'dart:async';
import 'dart:developer';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_performance/firebase_performance.dart';
import 'package:hansol_high_school/data/analytics_service.dart';
import 'package:flutter/material.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:get_it/get_it.dart';
import 'package:hansol_high_school/data/auth_service.dart';
import 'package:hansol_high_school/data/device.dart';
import 'package:hansol_high_school/data/local_database.dart';
import 'package:hansol_high_school/data/service_locator.dart';
import 'package:hansol_high_school/data/setting_data.dart';
import 'package:hansol_high_school/notification/academic_schedule_notification.dart';
import 'package:hansol_high_school/notification/daily_meal_notification.dart';
import 'package:hansol_high_school/notification/personal_schedule_notification.dart';
import 'package:hansol_high_school/network/offline_queue_manager.dart';
import 'package:hansol_high_school/notification/deep_link_service.dart';
import 'package:hansol_high_school/notification/fcm_service.dart';
import 'package:hansol_high_school/notification/popup_notice.dart';
import 'package:hansol_high_school/notification/update_checker.dart';
import 'package:hansol_high_school/screens/auth/login_screen.dart';
import 'package:hansol_high_school/screens/auth/profile_setup_screen.dart';
import 'package:hansol_high_school/screens/sub/onboarding_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:hansol_high_school/screens/main/home_screen.dart';
import 'package:hansol_high_school/screens/main/meal_screen.dart';
import 'package:hansol_high_school/screens/main/notice_screen.dart';
import 'package:hansol_high_school/firebase_options.dart';
import 'package:hansol_high_school/widgets/offline_banner.dart';
import 'package:hansol_high_school/styles/app_colors.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:hansol_high_school/l10n/app_localizations.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hansol_high_school/providers/settings_provider.dart';
import 'package:hansol_high_school/providers/theme_provider.dart' hide Theme;
import 'package:hansol_high_school/api/kakao_keys.dart';
import 'package:hansol_high_school/api/timetable_data_api.dart';
import 'package:hansol_high_school/widgets/home_widget/widget_service.dart';
import 'package:home_widget/home_widget.dart';
import 'package:kakao_flutter_sdk_user/kakao_flutter_sdk_user.dart' show KakaoSdk;

/// 글로벌 ProviderContainer — main()이나 non-widget 코드에서 Riverpod 접근용
late final ProviderContainer providerContainer;
final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

final StreamController<String?> notificationStream =
    StreamController<String?>.broadcast();

void onNotificationTap(NotificationResponse notificationResponse) {
  notificationStream.add(notificationResponse.payload);
  FcmService.handleLocalNotificationTap(notificationResponse.payload);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitDown,
    DeviceOrientation.portraitUp,
  ]);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
  ));
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
    }
  } catch (e, st) {
    log('Firebase init failed: $e\n$st', name: 'main');
  }

  FlutterError.onError = (details) {
    try { FirebaseCrashlytics.instance.recordFlutterFatalError(details); } catch (e) { log('Crashlytics report error: $e', name: 'main'); }
    try { _logCrashToFirestore(details); } catch (e) { log('Firestore crash log error: $e', name: 'main'); }
  };

  KakaoSdk.init(nativeAppKey: KakaoKeys.nativeAppKey);
  tz.initializeTimeZones();
  tz.setLocalLocation(tz.getLocation('Asia/Seoul'));
  providerContainer = ProviderContainer();

  await Future.wait([SettingData().init(), setupServiceLocator()]);

  await initializeDateFormatting();
  runApp(UncontrolledProviderScope(container: providerContainer, child: const HansolHighSchool()));

  unawaited(_deferredInit());
}

Future<void> _deferredInit() async {
  unawaited(_safeInit('AnalyticsOpen', () => AnalyticsService.logAppOpen(source: 'organic')));
  unawaited(_safeInit('OfflineQueue', () => OfflineQueueManager.instance.initialize()));
  unawaited(_safeInit('AppCheck', () => FirebaseAppCheck.instance.activate(
    androidProvider: const bool.fromEnvironment('dart.vm.product')
        ? AndroidProvider.playIntegrity
        : AndroidProvider.debug,
    appleProvider: AppleProvider.debug,
  )));
  unawaited(_safeInit('Performance', () => FirebasePerformance.instance.setPerformanceCollectionEnabled(true)));
  unawaited(_safeInit('Analytics', () async {
    final prefs = await SharedPreferences.getInstance();
    final userEnabled = prefs.getBool('analyticsEnabled') ?? true;
    const isRelease = bool.fromEnvironment('dart.vm.product');
    await FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(isRelease && userEnabled);
  }));

  unawaited(_preloadSubjects(2));
  unawaited(_preloadSubjects(3));

  final meal = DailyMealNotification();
  await meal.initializeNotifications();
  await meal.scheduleDailyNotifications();

  unawaited(_safeInit('AcademicScheduleNotification', () => AcademicScheduleNotification().rescheduleAll()));
  unawaited(_safeInit('PersonalScheduleNotification', () => PersonalScheduleNotification().rescheduleAll()));

  FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  unawaited(_safeInit('FcmService', () => FcmService.initialize()));
  unawaited(_safeInit('DeepLink', () => DeepLinkService.initialize()));
  unawaited(_safeInit('WidgetService', () async {
    await WidgetService.initialize();
    WidgetService.updateAll();
    HomeWidget.registerInteractivityCallback(widgetBackgroundCallback);
  }));
}


void _logCrashToFirestore(FlutterErrorDetails details) {
  try {
    if (!AuthService.isLoggedIn) return;
    FirebaseFirestore.instance.collection('crash_logs').add({
      'error': details.exceptionAsString().substring(0, details.exceptionAsString().length.clamp(0, 500)),
      'stack': details.stack?.toString().substring(0, details.stack.toString().length.clamp(0, 1000)) ?? '',
      'library': details.library ?? '',
      'uid': AuthService.currentUser?.uid ?? '',
      'createdAt': FieldValue.serverTimestamp(),
    });
  } catch (e) {
    log('_logCrashToFirestore error: $e', name: 'main');
  }
}

Future<void> _safeInit(String name, Future<void> Function() fn) async {
  try {
    await fn();
  } catch (e) {
    log('$name init failed: $e', name: 'main');
  }
}

Future<void> _preloadSubjects(int grade) async {
  try {
    await TimetableDataApi.getAllSubjectCombinations(grade: grade);
  } catch (e) {
    log('Preload subjects error for grade $grade: $e');
  }
}

final _lightTheme = ThemeData(
  brightness: Brightness.light,
  primaryColor: const Color(0xFF3F72AF),
  scaffoldBackgroundColor: const Color(0xFFF2F3F5),
  cardColor: Colors.white,
  dividerColor: const Color(0xFFE5E5EA),
  appBarTheme: const AppBarTheme(
    backgroundColor: Color(0xFF3F72AF),
    foregroundColor: Colors.white,
    elevation: 0,
    surfaceTintColor: Colors.transparent,
  ),
  navigationBarTheme: NavigationBarThemeData(
    backgroundColor: const Color(0xFFF2F3F5),
    indicatorColor: const Color(0xFF3F72AF).withAlpha(30),
    surfaceTintColor: Colors.transparent,
  ),
  colorScheme: ColorScheme.fromSeed(
    seedColor: const Color(0xFF3F72AF),
    brightness: Brightness.light,
  ),
);

final _darkTheme = ThemeData(
  brightness: Brightness.dark,
  primaryColor: const Color(0xFF3D5A80),
  scaffoldBackgroundColor: const Color(0xFF17191E),
  cardColor: const Color(0xFF1E2028),
  dividerColor: const Color(0xFF2A2D35),
  appBarTheme: const AppBarTheme(
    backgroundColor: Color(0xFF1E2028),
    foregroundColor: Color(0xFFEEEEEE),
    elevation: 0,
    surfaceTintColor: Colors.transparent,
  ),
  navigationBarTheme: NavigationBarThemeData(
    backgroundColor: const Color(0xFF1E2028),
    surfaceTintColor: Colors.transparent,
    indicatorColor: const Color(0xFF3D5A80).withAlpha(50),
    iconTheme: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.selected)) {
        return const IconThemeData(color: Color(0xFF7EB8DA));
      }
      return const IconThemeData(color: Color(0xFF8B8F99));
    }),
    labelTextStyle: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.selected)) {
        return const TextStyle(color: Color(0xFF7EB8DA), fontSize: 12);
      }
      return const TextStyle(color: Color(0xFF8B8F99), fontSize: 12);
    }),
  ),
  colorScheme: ColorScheme.fromSeed(
    seedColor: const Color(0xFF3D5A80),
    brightness: Brightness.dark,
    surface: const Color(0xFF1E2028),
  ),
);

final _highContrastLight = ThemeData(
  brightness: Brightness.light,
  primaryColor: const Color(0xFF003B73),
  scaffoldBackgroundColor: Colors.white,
  cardColor: Colors.white,
  dividerColor: Colors.black,
  appBarTheme: const AppBarTheme(
    backgroundColor: Color(0xFF003B73),
    foregroundColor: Colors.white,
    elevation: 0,
    surfaceTintColor: Colors.transparent,
  ),
  textTheme: const TextTheme().apply(bodyColor: Colors.black, displayColor: Colors.black),
  colorScheme: const ColorScheme.highContrastLight(),
);

final _highContrastDark = ThemeData(
  brightness: Brightness.dark,
  primaryColor: const Color(0xFFFFD600),
  scaffoldBackgroundColor: Colors.black,
  cardColor: Colors.black,
  dividerColor: Colors.white,
  appBarTheme: const AppBarTheme(
    backgroundColor: Colors.black,
    foregroundColor: Colors.white,
    elevation: 0,
    surfaceTintColor: Colors.transparent,
  ),
  textTheme: const TextTheme().apply(bodyColor: Colors.white, displayColor: Colors.white),
  colorScheme: const ColorScheme.highContrastDark(),
);

class HansolHighSchool extends ConsumerStatefulWidget {
  const HansolHighSchool({super.key});

  @override
  ConsumerState<HansolHighSchool> createState() => _HansolHighSchoolState();
}

class _HansolHighSchoolState extends ConsumerState<HansolHighSchool> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AnalyticsService.markSessionStart();

    final mode = ref.read(themeProvider);
    final isDark = _resolveIsDark(mode);
    AnimatedAppColors.instance.setDark(isDark, animate: false);
    AnimatedAppColors.instance.tick(isDark ? 1.0 : 0.0);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final shortestSide = MediaQuery.of(context).size.shortestSide;
      if (shortestSide >= 600) {
        SystemChrome.setPreferredOrientations([
          DeviceOrientation.portraitUp,
          DeviceOrientation.portraitDown,
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      unawaited(AnalyticsService.logSessionEnd());
    } else if (state == AppLifecycleState.resumed) {
      AnalyticsService.markSessionStart();
    }
  }

  bool _resolveIsDark(ThemeMode mode) {
    if (mode == ThemeMode.system) {
      return WidgetsBinding.instance.platformDispatcher.platformBrightness ==
          Brightness.dark;
    }
    return mode == ThemeMode.dark;
  }

  ColorFilter _colorBlindFilter(String mode) {
    switch (mode) {
      case 'protanopia':
        return const ColorFilter.matrix([
          0.567, 0.433, 0.000, 0, 0,
          0.558, 0.442, 0.000, 0, 0,
          0.000, 0.242, 0.758, 0, 0,
          0.000, 0.000, 0.000, 1, 0,
        ]);
      case 'deuteranopia':
        return const ColorFilter.matrix([
          0.625, 0.375, 0.000, 0, 0,
          0.700, 0.300, 0.000, 0, 0,
          0.000, 0.300, 0.700, 0, 0,
          0.000, 0.000, 0.000, 1, 0,
        ]);
      case 'tritanopia':
        return const ColorFilter.matrix([
          0.950, 0.050, 0.000, 0, 0,
          0.000, 0.433, 0.567, 0, 0,
          0.000, 0.475, 0.525, 0, 0,
          0.000, 0.000, 0.000, 1, 0,
        ]);
      default:
        return const ColorFilter.matrix([
          1, 0, 0, 0, 0,
          0, 1, 0, 0, 0,
          0, 0, 1, 0, 0,
          0, 0, 0, 1, 0,
        ]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mode = ref.watch(themeProvider);
    final locale = ref.watch(localeProvider);
    final refreshKey = ref.watch(appRefreshProvider);
    final a11y = ref.watch(a11ySettingsProvider);

    final isDark = _resolveIsDark(mode);
    AnimatedAppColors.instance.setDark(isDark, animate: false);
    AnimatedAppColors.instance.tick(isDark ? 1.0 : 0.0);

    return MaterialApp(
      navigatorKey: rootNavigatorKey,
      navigatorObservers: [AnalyticsService.observer],
      debugShowCheckedModeBanner: false,
      theme: a11y.highContrast ? _highContrastLight : _lightTheme,
      darkTheme: a11y.highContrast ? _highContrastDark : _darkTheme,
      themeMode: mode,
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) {
        final size = MediaQuery.of(context).size;
        final maxWidth = size.width > size.height
            ? size.height * (9 / 16)
            : size.width;
        final mq = MediaQuery.of(context);
        final systemScale = mq.textScaler.scale(1.0);
        final clampedScale = (systemScale * a11y.fontScale).clamp(1.0, 2.0);
        Widget content = Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: child,
          ),
        );
        if (a11y.colorBlindMode != 'none') {
          content = ColorFiltered(
            colorFilter: _colorBlindFilter(a11y.colorBlindMode),
            child: content,
          );
        }
        return MediaQuery(
          data: mq.copyWith(textScaler: TextScaler.linear(clampedScale)),
          child: content,
        );
      },
      home: MainScreen(key: ValueKey(refreshKey)),
    );
  }
}

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int _currentIndex = 1;
  final _homeKey = GlobalKey<HomeScreenState>();
  late final List<Widget> _pages;
  final PageController _pageController = PageController(initialPage: 1);
  StreamSubscription<String?>? _notificationSubscription;

  @override
  void initState() {
    super.initState();
    _pages = [const MealScreen(), HomeScreen(key: _homeKey), const NoticeScreen()];
    _notificationSubscription = notificationStream.stream.listen((payload) {
      const tabByPayload = {'meal_screen': 0, 'notice_screen': 2};
      final index = tabByPayload[payload];
      if (index == null) return;
      setState(() => _currentIndex = index);
      _pageController.jumpToPage(index);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _checkAccountExists();
      if (!mounted) return;
      await _checkNewSemester();
      if (!mounted) return;
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      if (prefs.getBool('onboarding_done') != true) {
        await Navigator.push(context, MaterialPageRoute(builder: (_) => const OnboardingScreen()));
        if (!mounted) return;
      }
      if (!AuthService.isLoggedIn) {
        await Navigator.push(context, MaterialPageRoute(builder: (_) => const LoginScreen()));
        if (!mounted) return;
      }
      if (AuthService.isLoggedIn) {
        unawaited(GetIt.I<LocalDataBase>().loadFromFirestore());
      }
      if (mounted) UpdateChecker.check(context);
      if (mounted) PopupNotice.check(context);
    });
  }

  Future<void> _checkNewSemester() async {
    if (!AuthService.isLoggedIn) return;
    try {
      final profile = await AuthService.getCachedProfile();
      if (profile == null) return;
      if (!profile.needsProfileUpdate) return;
      if (!mounted) return;

      final l = AppLocalizations.of(context)!;
      bool? graduateChoice;
      if (profile.needsGraduateCheck) {
        graduateChoice = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(l.promotion_graduateTitle),
            content: Text(l.promotion_graduateBody),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false),
                child: Text(l.promotion_graduateNo)),
              FilledButton(onPressed: () => Navigator.pop(ctx, true),
                child: Text(l.promotion_graduateYes)),
            ],
          ),
        );
        if (!mounted) return;
      }

      if (graduateChoice == true) {
        await AuthService.saveUserProfile(UserProfile(
          uid: profile.uid, name: profile.name, studentId: '',
          grade: 0, classNum: 0, email: profile.email,
          approved: profile.approved, role: profile.role,
          userType: 'graduate',
          lastProfileUpdate: DateTime.now().year.toString(),
          graduationYear: DateTime.now().year,
          blockedUsers: profile.blockedUsers,
          loginProvider: profile.loginProvider,
          profilePhotoUrl: profile.profilePhotoUrl,
          verificationStatus: profile.verificationStatus,
        ));
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l.promotion_updated)));
        AuthService.clearProfileCache();
        providerContainer.read(appRefreshProvider.notifier).refresh();
        return;
      }

      final stillSame = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(l.promotion_classCheckTitle),
          content: Text(l.promotion_classCheckBody(profile.grade, profile.classNum)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false),
              child: Text(l.promotion_classCheckNo)),
            FilledButton(onPressed: () => Navigator.pop(ctx, true),
              child: Text(l.promotion_classCheckYes)),
          ],
        ),
      );
      if (!mounted) return;

      if (stillSame == true) {
        await AuthService.saveUserProfile(UserProfile(
          uid: profile.uid, name: profile.name, studentId: profile.studentId,
          grade: profile.grade, classNum: profile.classNum, email: profile.email,
          approved: profile.approved, role: profile.role, userType: profile.userType,
          lastProfileUpdate: DateTime.now().year.toString(),
          graduationYear: profile.graduationYear,
          teacherSubject: profile.teacherSubject,
          blockedUsers: profile.blockedUsers,
          loginProvider: profile.loginProvider,
          profilePhotoUrl: profile.profilePhotoUrl,
          verificationStatus: profile.verificationStatus,
        ));
        AuthService.clearProfileCache();
        providerContainer.read(appRefreshProvider.notifier).refresh();
        return;
      }

      if (profile.isStudent) {
        final prefs = await SharedPreferences.getInstance();
        final keys = prefs.getKeys().where((k) => k.startsWith('selected_subjects_')).toList();
        for (var k in keys) {
          await prefs.remove(k);
        }
        final ttKeys = prefs.getKeys().where((k) => k.contains('timetable') || k.contains('subject_colors') || k.contains('conflict_')).toList();
        for (var k in ttKeys) {
          await prefs.remove(k);
        }
      }

      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const ProfileSetupScreen(isUpdate: true)),
      );
      if (!mounted) return;
      AuthService.clearProfileCache();
      providerContainer.read(appRefreshProvider.notifier).refresh();
    } catch (e) {
      log('_checkProfileUpdate error: $e', name: 'main');
    }
  }

  Future<void> _checkAccountExists() async {
    if (!AuthService.isLoggedIn) return;
    try {
      final profile = await AuthService.getUserProfile();
      if (profile == null && mounted) {
        await AuthService.signOut();
        AuthService.clearProfileCache();
        providerContainer.read(appRefreshProvider.notifier).refresh();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(AppLocalizations.of(context)!.main_accountDeleted)),
          );
        }
      }
    } catch (e) {
      log('_checkAccountExists error: $e', name: 'main');
    }
  }

  @override
  void dispose() {
    _notificationSubscription?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Device.init(context);
    return Scaffold(
      body: Column(
        children: [
          const OfflineBanner(),
          Expanded(child: PageView(
            controller: _pageController,
            onPageChanged: (index) {
              setState(() => _currentIndex = index);
              if (index == 1) _homeKey.currentState?.refresh();
            },
            physics: const PageScrollPhysics(),
            children: _pages,
          )),
        ],
      ),
      bottomNavigationBar: Container(
        color: Theme.of(context).navigationBarTheme.backgroundColor,
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 56,
            child: NavigationBar(
              selectedIndex: _currentIndex,
              labelBehavior: NavigationDestinationLabelBehavior.alwaysHide,
              onDestinationSelected: (index) {
                _pageController.animateToPage(
                  index,
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeIn,
                );
              },
              destinations: const [
                NavigationDestination(icon: Icon(Icons.restaurant_outlined), selectedIcon: Icon(Icons.restaurant), label: ''),
                NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: ''),
                NavigationDestination(icon: Icon(Icons.calendar_month_outlined), selectedIcon: Icon(Icons.calendar_month), label: ''),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
