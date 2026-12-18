import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../attendance_policy.dart';
import '../../data/models/models.dart';
import 'overtime_reminder_handler.dart';

typedef RegisterDeviceToken = Future<void> Function(String token);
typedef RemoveDeviceToken = Future<void> Function(String token);

/// Called with a push's data payload (type, referenceType, referenceId…).
typedef PushDataAction = Future<void> Function(Map<String, dynamic> data);

@pragma('vm:entry-point')
Future<void> specterraFirebaseMessagingBackgroundHandler(
  RemoteMessage message,
) async {
  await Firebase.initializeApp();

  // Notification payloads are displayed by FCM while the app is backgrounded.
  // Only data-only messages need a local notification here.
  if (message.notification != null) return;

  final title = (message.data['title'] ?? 'SPECTERRA update').toString();
  final body = (message.data['body'] ?? message.data['message'] ?? '')
      .toString();
  if (body.trim().isEmpty) return;

  final localNotifications = FlutterLocalNotificationsPlugin();
  await localNotifications.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(),
    ),
  );
  await localNotifications
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >()
      ?.createNotificationChannel(
        const AndroidNotificationChannel(
          'general_notifications',
          'SPECTERRA updates',
          description:
              'Work assignments, report decisions, and attendance updates.',
          importance: Importance.high,
          playSound: true,
          enableVibration: true,
        ),
      );
  await localNotifications.show(
    id:
        (message.messageId?.hashCode ?? DateTime.now().millisecondsSinceEpoch) &
        0x7fffffff,
    title: title,
    body: body,
    notificationDetails: const NotificationDetails(
      android: AndroidNotificationDetails(
        'general_notifications',
        'SPECTERRA updates',
        channelDescription:
            'Work assignments, report decisions, and attendance updates.',
        importance: Importance.high,
        priority: Priority.high,
        playSound: true,
        enableVibration: true,
      ),
      iOS: DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
    ),
    payload: jsonEncode(message.data),
  );
}

class PushNotificationService {
  PushNotificationService({
    FirebaseMessaging? messaging,
    FlutterLocalNotificationsPlugin? localNotifications,
  }) : _messaging = messaging ?? FirebaseMessaging.instance,
       _localNotifications =
           localNotifications ?? FlutterLocalNotificationsPlugin();

  final FirebaseMessaging _messaging;
  final FlutterLocalNotificationsPlugin _localNotifications;
  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  StreamSubscription<RemoteMessage>? _tapSubscription;
  StreamSubscription<String>? _tokenSubscription;
  OvertimeReminderHandler? _handler;
  OvertimeReminderAction? _onOvertimeReminder;
  OvertimeReminderAction? _onCheckoutReminder;
  PushDataAction? _onOpenNotification;
  PushDataAction? _onForegroundNotification;
  RegisterDeviceToken? _registerToken;
  bool _initialized = false;
  bool _localNotificationsReady = false;
  bool? _localNotificationsAllowed;
  bool _supported = false;
  String? _registeredToken;

  static const int _overtimeReminderId = 88001;
  static const int _checkoutReminderId = 88002;

  static const _channel = AndroidNotificationChannel(
    'general_notifications',
    'SPECTERRA updates',
    description: 'Work assignments, report decisions, and attendance updates.',
    importance: Importance.high,
    playSound: true,
    enableVibration: true,
  );

  static const _shiftChannel = AndroidNotificationChannel(
    'shift_alarm_notifications',
    'Shift reminders',
    description: 'Overtime and attendance reminders for your shift.',
    importance: Importance.max,
    playSound: true,
    enableVibration: true,
  );

  Future<void> initialize({
    required OvertimeReminderAction onOvertimeReminder,
    required OvertimeReminderAction onCheckoutReminder,
    PushDataAction? onOpenNotification,
    PushDataAction? onForegroundNotification,
  }) async {
    _handler = OvertimeReminderHandler(onOpen: onOvertimeReminder);
    _onOvertimeReminder = onOvertimeReminder;
    _onCheckoutReminder = onCheckoutReminder;
    _onOpenNotification = onOpenNotification;
    _onForegroundNotification = onForegroundNotification;
    if (_initialized) return;
    _initialized = true;

    try {
      final initialized = await _localNotifications.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ),
        onDidReceiveNotificationResponse: _onLocalNotificationTap,
      );
      if (initialized == true) {
        await _localNotifications
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.createNotificationChannel(_channel);
        await _localNotifications
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.createNotificationChannel(_shiftChannel);
        _localNotificationsReady = true;
      } else {
        debugPrint(
          'Local notifications reported an unsuccessful initialization.',
        );
      }
    } catch (error) {
      debugPrint('Local notifications could not initialize: $error');
    }

    if (_localNotificationsReady) {
      try {
        final localLaunch = await _localNotifications
            .getNotificationAppLaunchDetails();
        final payload = localLaunch?.notificationResponse?.payload;
        if (localLaunch?.didNotificationLaunchApp == true && payload != null) {
          await _onLocalNotificationTap(
            NotificationResponse(
              id: localLaunch!.notificationResponse?.id,
              payload: payload,
              notificationResponseType:
                  localLaunch.notificationResponse?.notificationResponseType ??
                  NotificationResponseType.selectedNotification,
            ),
          );
        }
      } catch (error) {
        debugPrint('Could not read the launched local notification: $error');
      }
    }

    if (Firebase.apps.isEmpty) {
      debugPrint(
        'Firebase push notifications are disabled because Firebase is not '
        'configured. Local shift reminders remain available.',
      );
      return;
    }
    try {
      _supported = await _messaging.isSupported();
      if (!_supported) return;
      await _messaging.setForegroundNotificationPresentationOptions(
        alert: false,
        badge: false,
        sound: false,
      );
      _foregroundSubscription = FirebaseMessaging.onMessage.listen(
        _onForegroundMessage,
        onError: (Object error) =>
            debugPrint('Foreground push listener failed: $error'),
      );
      _tapSubscription = FirebaseMessaging.onMessageOpenedApp.listen(
        _onRemoteNotificationTap,
        onError: (Object error) =>
            debugPrint('Push tap listener failed: $error'),
      );
      // FCM Admin multicast requires a registration token; onRegistered now
      // exposes a Firebase Installation ID instead of the legacy FCM token.
      // ignore: deprecated_member_use
      _tokenSubscription = _messaging.onTokenRefresh.listen(
        _registerRefreshedToken,
        onError: (Object error) =>
            debugPrint('Push token refresh listener failed: $error'),
      );
      final initialMessage = await _messaging.getInitialMessage();
      if (initialMessage != null) {
        await _onRemoteNotificationTap(initialMessage);
      }
    } on FirebaseException catch (error) {
      debugPrint(
        'Push notifications could not initialize (${error.code}): '
        '${error.message ?? error.toString()}',
      );
    } catch (error) {
      debugPrint('Push notifications could not initialize: $error');
    }
  }

  Future<bool> registerAfterAuthentication({
    required RegisterDeviceToken registerToken,
  }) async {
    _registerToken = registerToken;
    await requestLocalNotificationPermissions();
    if (!_supported) return false;
    try {
      final settings = await _messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      if (settings.authorizationStatus != AuthorizationStatus.authorized &&
          settings.authorizationStatus != AuthorizationStatus.provisional) {
        debugPrint('Push notifications are disabled by the user.');
        return false;
      }
      // Keep using the FCM registration token expected by the backend.
      // ignore: deprecated_member_use
      final token = await _messaging.getToken();
      if (token == null || token.trim().isEmpty) {
        debugPrint('Firebase did not provide a device token.');
        return false;
      }
      await _registerRefreshedToken(token);
      return true;
    } on FirebaseException catch (error) {
      debugPrint('Could not register push token (${error.code}): $error');
      return false;
    } catch (error) {
      debugPrint('Could not register push token: $error');
      return false;
    }
  }

  Future<bool> requestLocalNotificationPermissions() async {
    if (!_localNotificationsReady) {
      debugPrint(
        'Local notification permissions cannot be requested before initialization.',
      );
      return false;
    }
    try {
      bool? granted;
      if (defaultTargetPlatform == TargetPlatform.android) {
        granted = await _localNotifications
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.requestNotificationsPermission();
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        granted = await _localNotifications
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >()
            ?.requestPermissions(alert: true, badge: true, sound: true);
      }
      _localNotificationsAllowed = granted != false;
      if (_localNotificationsAllowed == false) {
        debugPrint(
          'Local notifications are disabled by the user; shift reminders '
          'cannot appear on this device.',
        );
      }
      return _localNotificationsAllowed!;
    } catch (error) {
      _localNotificationsAllowed = false;
      debugPrint('Could not request local notification permission: $error');
      return false;
    }
  }

  Future<void> scheduleShiftReminders(AttendanceRecord record) async {
    if (!_localNotificationsReady) {
      debugPrint(
        'Shift reminders were not scheduled: local notifications are unavailable.',
      );
      return;
    }
    if (_localNotificationsAllowed == false) return;
    await cancelShiftReminders();

    final checkIn = record.checkIn;
    if (checkIn == null || record.checkOut != null) return;

    final now = DateTime.now();
    final shiftStart = record.shiftStartMinutes;
    final checkoutAt = AttendanceTiming.workdayEndOn(checkIn, shiftStart);
    final endLabel = AttendanceTiming.clockLabel(
      AttendanceTiming.minutesOfDayIst(checkoutAt),
    );
    final byLabel = AttendanceTiming.clockLabel(
      AttendanceTiming.minutesOfDayIst(checkoutAt) +
          AttendanceTiming.checkOutGraceMinutes,
    );
    final overtimeAt = checkoutAt.subtract(const Duration(minutes: 10));

    // With overtime they check out when it ends, not when regular hours end.
    final overtimeEndsAt = record.overtimeEndsAt;
    if (overtimeEndsAt != null) {
      if (overtimeEndsAt.isAfter(now)) {
        final by = record.checkOutBy;
        await _scheduleShiftReminder(
          id: _checkoutReminderId,
          title: 'Overtime ended',
          body: by == null
              ? 'Check out with location on now.'
              : 'Check out with location on by '
                    '${AttendanceTiming.clockLabel(AttendanceTiming.minutesOfDayIst(by))}.',
          scheduledAt: overtimeEndsAt,
          localShiftReminder: 'checkout',
        );
      }
      return;
    }
    if (overtimeAt.isAfter(now)) {
      await _scheduleShiftReminder(
        id: _overtimeReminderId,
        title: 'Regular hours end soon',
        body:
            'Regular hours end at $endLabel. If work continues, apply for '
            'overtime before $byLabel and stay checked in.',
        scheduledAt: overtimeAt,
        localShiftReminder: 'overtime',
      );
    }

    if (checkoutAt.isAfter(now)) {
      await _scheduleShiftReminder(
        id: _checkoutReminderId,
        title: 'Regular hours ended',
        body:
            'Check out with location on by $byLabel, or you are checked out '
            'automatically. Still working? Apply for overtime before $byLabel '
            'instead, and check out when you finish.',
        scheduledAt: checkoutAt,
        localShiftReminder: 'checkout',
      );
    }
  }

  Future<void> _scheduleShiftReminder({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledAt,
    required String localShiftReminder,
  }) async {
    try {
      await _localNotifications.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: tz.TZDateTime.from(scheduledAt, tz.UTC),
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'shift_alarm_notifications',
            'Shift reminders',
            channelDescription:
                'Overtime and attendance reminders for your shift.',
            importance: Importance.max,
            priority: Priority.max,
            category: AndroidNotificationCategory.alarm,
            visibility: NotificationVisibility.public,
            playSound: true,
            enableVibration: true,
          ),
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
            presentBanner: true,
            presentList: true,
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: jsonEncode({'localShiftReminder': localShiftReminder}),
      );
    } catch (error) {
      debugPrint('Could not schedule shift reminder $id: $error');
    }
  }

  Future<void> cancelShiftReminders() async {
    if (!_localNotificationsReady) return;
    for (final id in const [_overtimeReminderId, _checkoutReminderId]) {
      try {
        await _localNotifications.cancel(id: id);
      } catch (error) {
        debugPrint('Could not cancel shift reminder $id: $error');
      }
    }
  }

  Future<void> unregisterOnLogout({
    required RemoveDeviceToken removeToken,
  }) async {
    await cancelShiftReminders();
    final token = _registeredToken;
    if (token != null) {
      try {
        await removeToken(token);
      } catch (error) {
        debugPrint('Could not unregister push token on logout: $error');
      }
    }
    _registeredToken = null;
    _registerToken = null;
  }

  Future<void> _registerRefreshedToken(String token) async {
    if (token.isEmpty || token == _registeredToken) return;
    final register = _registerToken;
    if (register == null) return;
    try {
      await register(token);
      _registeredToken = token;
    } catch (error) {
      debugPrint('Could not register refreshed push token: $error');
    }
  }

  Future<void> _onForegroundMessage(RemoteMessage message) async {
    Future<void> showNotification() async {
      await _localNotifications.show(
        id: _notificationId(message.data, message.messageId),
        title: message.notification?.title ?? 'SPECTERRA update',
        body: message.notification?.body ?? 'You have a new update.',
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'general_notifications',
            'SPECTERRA updates',
            channelDescription:
                'Work assignments, report decisions, and attendance updates.',
            importance: Importance.high,
            priority: Priority.high,
            playSound: true,
            enableVibration: true,
          ),
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
            presentBanner: true,
            presentList: true,
          ),
        ),
        payload: jsonEncode(message.data),
      );
    }

    // Overtime reminders are deduplicated by the handler; everything else
    // (work, office work, attendance…) is always shown.
    if (_handler?.isReminder(message.data) == true) {
      await _handler!.handleForeground(
        data: message.data,
        eventId: message.messageId,
        showLocalNotification: showNotification,
      );
    } else {
      await showNotification();
    }
    // Let the app refresh lists and the unread badge.
    try {
      await _onForegroundNotification?.call(message.data);
    } catch (error) {
      debugPrint('Foreground notification refresh failed: $error');
    }
  }

  Future<void> _onRemoteNotificationTap(RemoteMessage message) =>
      _handleTap(message.data, message.messageId);

  Future<void> _onLocalNotificationTap(NotificationResponse response) async {
    final payload = response.payload;
    if (payload == null) return;
    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map<String, dynamic>) {
        switch (decoded['localShiftReminder']) {
          case 'overtime':
            await _onOvertimeReminder?.call();
            return;
          case 'checkout':
            await _onCheckoutReminder?.call();
            return;
        }
        await _handleTap(decoded, response.id?.toString());
      }
    } on FormatException catch (error) {
      debugPrint('Ignoring invalid local notification payload: $error');
    }
  }

  Future<void> _handleTap(Map<String, dynamic> data, String? eventId) async {
    final handler = _handler;
    if (handler != null && handler.isReminder(data)) {
      await handler.handleTap(data: data, eventId: eventId);
      return;
    }
    await _onOpenNotification?.call(data);
  }

  int _notificationId(Map<String, dynamic> data, String? eventId) {
    final id =
        data['notificationId']?.toString() ??
        data['referenceId']?.toString() ??
        eventId ??
        'overtime-reminder';
    return id.hashCode & 0x7fffffff;
  }

  Future<void> dispose() async {
    await _foregroundSubscription?.cancel();
    await _tapSubscription?.cancel();
    await _tokenSubscription?.cancel();
  }
}
