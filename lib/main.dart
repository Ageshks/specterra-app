import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'core/theme/app_colors.dart';
import 'core/theme/app_theme.dart';
import 'core/notifications/push_notification_service.dart';
import 'features/attendance/attendance_screen.dart';
import 'features/attendance/overtime_history_screen.dart';
import 'features/dashboard/office_tasks_screen.dart';
import 'features/splash/splash_screen.dart';
import 'state/app_controller.dart';
import 'core/attendance_location_reporter.dart';
import 'core/notifications/notification_router.dart';
import 'features/notifications/staff_notifications_screen.dart';

final GlobalKey<NavigatorState> staffNavigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp();
  } on FirebaseException catch (error) {
    debugPrint(
      'Firebase is not configured; push reminders are unavailable '
      '(${error.code}): ${error.message ?? error.toString()}',
    );
  } catch (error) {
    debugPrint(
      'Firebase initialization failed; push reminders unavailable: $error',
    );
  }
  if (Firebase.apps.isNotEmpty) {
    FirebaseMessaging.onBackgroundMessage(
      specterraFirebaseMessagingBackgroundHandler,
    );
  }
  ErrorWidget.builder = (details) =>
      _BrandedErrorWidget(message: details.exceptionAsString());
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
    ),
  );
  runApp(const StaffApp());
}

/// Keeps a failed widget from replacing a customer route with Flutter's solid
/// red debug surface, while leaving the underlying exception visible.
class _BrandedErrorWidget extends StatelessWidget {
  const _BrandedErrorWidget({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppColors.background,
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.error_outline_rounded,
              color: AppColors.danger,
              size: 36,
            ),
            const SizedBox(height: 12),
            const Text(
              'This screen could not load',
              style: TextStyle(
                color: AppColors.ink,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.muted, fontSize: 12),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Unified SPECTERRA app with customer, field staff and supervisor journeys.
class StaffApp extends StatefulWidget {
  const StaffApp({super.key});

  @override
  State<StaffApp> createState() => _StaffAppState();
}

class _StaffAppState extends State<StaffApp> {
  final AppController _controller = AppController();
  final PushNotificationService _pushNotifications = PushNotificationService();
  late final AttendanceLocationReporter _locationReporter =
      AttendanceLocationReporter(_controller);
  late final Future<void> _notificationsReady;
  bool _pendingOvertimeReminder = false;
  bool _pendingCheckoutReminder = false;
  Map<String, dynamic>? _pendingNotification;
  bool _overtimeRouteOpen = false;
  bool _attendanceRouteOpen = false;

  @override
  void initState() {
    super.initState();
    _controller
      ..onStaffAuthenticated = _afterStaffAuthenticated
      ..onAttendanceChanged = _pushNotifications.scheduleShiftReminders
      ..beforeStaffSignOut = () => _pushNotifications.unregisterOnLogout(
        removeToken: _controller.repository.removeDeviceToken,
      );
    _notificationsReady = _pushNotifications.initialize(
      onOvertimeReminder: _openOvertimeReminder,
      onCheckoutReminder: _openCheckoutReminder,
      onOpenNotification: _openNotification,
      onForegroundNotification: _onForegroundNotification,
    );
    unawaited(_notificationsReady);
  }

  Future<void> _afterStaffAuthenticated() async {
    _locationReporter.start();
    unawaited(_locationReporter.report(force: true));
    await _notificationsReady;
    await _pushNotifications.registerAfterAuthentication(
      registerToken: _controller.repository.registerDeviceToken,
    );
    if (_pendingNotification case final data?) {
      _pendingNotification = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => _openNotification(data));
    }
    if (_pendingOvertimeReminder || _pendingCheckoutReminder) {
      final openOvertime = _pendingOvertimeReminder;
      final openCheckout = _pendingCheckoutReminder;
      _pendingOvertimeReminder = false;
      _pendingCheckoutReminder = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (openOvertime) _pushOvertimeScreen();
        if (openCheckout) _pushAttendanceScreen();
      });
    }
  }

  /// A tapped push: open the work / office work / attendance screen it is
  /// about, or the notifications list when it has no dedicated screen.
  Future<void> _openNotification(Map<String, dynamic> data) async {
    final navigator = staffNavigatorKey.currentState;
    if (!_controller.data.isSignedIn || navigator == null) {
      // Cold start from a tap: open it once the session is restored.
      _pendingNotification = data;
      return;
    }
    final opened = await openNotificationTarget(
      navigator,
      _controller,
      type: data['type']?.toString() ?? '',
      referenceType: data['referenceType']?.toString(),
      referenceId: data['referenceId']?.toString(),
    );
    if (!opened) {
      navigator.push(
        MaterialPageRoute<void>(builder: (_) => const StaffNotificationsScreen()),
      );
    }
  }

  /// A push arrived while the app is open: refresh the unread badge and, for
  /// work or office work, the lists that changed.
  Future<void> _onForegroundNotification(Map<String, dynamic> data) async {
    if (!_controller.data.isSignedIn) return;
    if ((data['type']?.toString().toUpperCase() ?? '').startsWith('OFFICE_TASK')) {
      officeTasksChanged.value++;
    }
    await _controller.repository.fetchNotifications();
    await _controller.refresh();
    // "Confirm your check-out" (5:30 PM): make sure the latest location is on
    // file in case the day is closed automatically.
    if (data['type']?.toString().toUpperCase() == 'ATTENDANCE_REMINDER') {
      await _locationReporter.report(force: true);
    }
  }

  Future<void> _openCheckoutReminder() async {
    if (!_controller.data.isSignedIn) {
      _pendingCheckoutReminder = true;
      return;
    }
    _pushAttendanceScreen();
  }

  void _pushAttendanceScreen() {
    final navigator = staffNavigatorKey.currentState;
    if (navigator == null) {
      _pendingCheckoutReminder = true;
      return;
    }
    if (_attendanceRouteOpen) return;
    _attendanceRouteOpen = true;
    navigator
        .push(MaterialPageRoute<void>(builder: (_) => const AttendanceScreen()))
        .whenComplete(() => _attendanceRouteOpen = false);
  }

  Future<void> _openOvertimeReminder() async {
    if (!_controller.data.isSignedIn) {
      _pendingOvertimeReminder = true;
      return;
    }
    _pushOvertimeScreen();
  }

  void _pushOvertimeScreen() {
    final navigator = staffNavigatorKey.currentState;
    if (navigator == null) {
      _pendingOvertimeReminder = true;
      return;
    }
    if (_overtimeRouteOpen) return;
    _overtimeRouteOpen = true;
    navigator
        .push(
          MaterialPageRoute<void>(
            builder: (_) =>
                const OvertimeHistoryScreen(showReminderNotice: true),
          ),
        )
        .whenComplete(() => _overtimeRouteOpen = false);
  }

  @override
  void dispose() {
    unawaited(_pushNotifications.dispose());
    _locationReporter.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      controller: _controller,
      child: MaterialApp(
        navigatorKey: staffNavigatorKey,
        title: 'SPECTERRA',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        home: const SplashScreen(),
      ),
    );
  }
}
