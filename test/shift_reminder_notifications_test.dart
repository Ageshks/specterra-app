import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specterra_staff/core/attendance_policy.dart';
import 'package:specterra_staff/core/notifications/push_notification_service.dart';
import 'package:specterra_staff/data/models/enums.dart';
import 'package:specterra_staff/data/models/models.dart';
import 'package:timezone/timezone.dart' as tz;

class _FakeMessaging extends Fake implements FirebaseMessaging {}

class _ScheduledNotification {
  const _ScheduledNotification({
    required this.id,
    required this.scheduledAt,
    required this.title,
    required this.payload,
  });

  final int id;
  final tz.TZDateTime scheduledAt;
  final String? title;
  final String? payload;
}

class _FakeLocalNotifications extends Fake
    implements FlutterLocalNotificationsPlugin {
  final List<_ScheduledNotification> scheduled = [];
  final List<int> canceled = [];

  @override
  Future<bool?> initialize({
    required InitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
    DidReceiveBackgroundNotificationResponseCallback?
    onDidReceiveBackgroundNotificationResponse,
  }) async => true;

  @override
  T? resolvePlatformSpecificImplementation<
    T extends FlutterLocalNotificationsPlatform
  >() => null;

  @override
  Future<NotificationAppLaunchDetails?>
  getNotificationAppLaunchDetails() async => null;

  @override
  Future<void> zonedSchedule({
    required int id,
    required tz.TZDateTime scheduledDate,
    required NotificationDetails notificationDetails,
    required AndroidScheduleMode androidScheduleMode,
    String? title,
    String? body,
    String? payload,
    DateTimeComponents? matchDateTimeComponents,
  }) async {
    scheduled.add(
      _ScheduledNotification(
        id: id,
        scheduledAt: scheduledDate,
        title: title,
        payload: payload,
      ),
    );
  }

  @override
  Future<void> cancel({required int id, String? tag}) async {
    canceled.add(id);
  }
}

AttendanceRecord _attendance({
  required DateTime checkIn,
  DateTime? checkOut,
  DateTime? overtimeEndsAt,
}) =>
    AttendanceRecord(
      id: 'attendance-1',
      date: DateTime(checkIn.year, checkIn.month, checkIn.day),
      status: checkOut == null
          ? AttendanceStatus.present
          : AttendanceStatus.checkedOut,
      checkIn: checkIn,
      checkOut: checkOut,
      overtimeEndsAt: overtimeEndsAt,
      checkOutBy: overtimeEndsAt?.add(const Duration(minutes: 15)),
    );

/// 09:05 IST tomorrow, so the 17:20/17:30 reminders are always in the future.
DateTime _tomorrowCheckIn() => AttendanceTiming.atIstMinutes(
  DateTime.now().add(const Duration(days: 1)),
  9 * 60 + 5,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeLocalNotifications localNotifications;
  late PushNotificationService service;

  setUp(() async {
    localNotifications = _FakeLocalNotifications();
    service = PushNotificationService(
      messaging: _FakeMessaging(),
      localNotifications: localNotifications,
    );
    await service.initialize(
      onOvertimeReminder: () async {},
      onCheckoutReminder: () async {},
    );
  });

  test(
    'schedules the 5:20 PM reminder and 5:30 PM checkout notice',
    () async {
      final checkIn = _tomorrowCheckIn();

      await service.scheduleShiftReminders(_attendance(checkIn: checkIn));

      expect(localNotifications.scheduled, hasLength(2));
      expect(
        localNotifications.scheduled.map((notification) => notification.title),
        containsAll(['Regular hours end soon', 'Regular hours ended']),
      );
      final overtime = localNotifications.scheduled.firstWhere(
        (notification) => notification.id == 88001,
      );
      final checkout = localNotifications.scheduled.firstWhere(
        (notification) => notification.id == 88002,
      );
      expect(
        overtime.scheduledAt.millisecondsSinceEpoch,
        AttendanceTiming.atIstMinutes(checkIn, 17 * 60 + 20)
            .millisecondsSinceEpoch,
      );
      expect(
        checkout.scheduledAt.millisecondsSinceEpoch,
        AttendanceTiming.workdayEndOn(checkIn).millisecondsSinceEpoch,
      );
    },
  );

  test('cancels reminders when attendance is already checked out', () async {
    final checkIn = _tomorrowCheckIn();
    await service.scheduleShiftReminders(_attendance(checkIn: checkIn));

    await service.scheduleShiftReminders(
      _attendance(
        checkIn: checkIn,
        checkOut: checkIn.add(const Duration(hours: 8)),
      ),
    );

    expect(localNotifications.canceled, containsAll([88001, 88002]));
    expect(localNotifications.scheduled, hasLength(2));
  });

  test('local reminders initialize without Firebase push support', () async {
    expect(await service.requestLocalNotificationPermissions(), isTrue);
    final checkIn = _tomorrowCheckIn();

    await service.scheduleShiftReminders(_attendance(checkIn: checkIn));

    expect(localNotifications.scheduled, hasLength(2));
  });

  test('with overtime, reminds to check out when it ends', () async {
    final checkIn = _tomorrowCheckIn();
    final endsAt = AttendanceTiming.atIstMinutes(checkIn, 19 * 60 + 30);

    await service.scheduleShiftReminders(
      _attendance(checkIn: checkIn, overtimeEndsAt: endsAt),
    );

    final reminder = localNotifications.scheduled.single;
    expect(reminder.title, 'Overtime ended');
    expect(
      reminder.scheduledAt.millisecondsSinceEpoch,
      endsAt.millisecondsSinceEpoch,
    );
  });
}
