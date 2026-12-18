import 'package:material_ui/material_ui.dart';

import '../../data/models/models.dart';
import '../../features/attendance/attendance_screen.dart';
import '../../features/attendance/early_start_screen.dart';
import '../../features/attendance/overtime_approvals_screen.dart';
import '../../features/attendance/overtime_history_screen.dart';
import '../../features/dashboard/office_tasks_screen.dart';
import '../../features/jobs/job_details_screen.dart';
import '../../features/jobs/jobs_screen.dart';
import '../../state/app_controller.dart';

/// Opens the screen a notification points at (work, office work,
/// attendance, overtime). Shared by push-notification taps and the in-app
/// notifications list so both lead to the same place.
///
/// Returns false when the notification has no dedicated screen, so the
/// caller can fall back (e.g. show the message or the notifications list).
Future<bool> openNotificationTarget(
  NavigatorState navigator,
  AppController controller, {
  required String type,
  String? referenceType,
  String? referenceId,
}) async {
  final kind = type.toUpperCase();
  final reference = (referenceType ?? '').toLowerCase();
  final isManager = controller.repository.isManager;

  void push(Widget screen) =>
      navigator.push(MaterialPageRoute<void>(builder: (_) => screen));

  if (reference == 'earlystart' || kind.startsWith('EARLY_START')) {
    push(const EarlyStartScreen());
    return true;
  }

  if (reference == 'officetask' || kind.startsWith('OFFICE_TASK')) {
    push(const OfficeTasksScreen());
    return true;
  }

  if (kind == 'OVERTIME_REQUESTED') {
    push(isManager ? const OvertimeApprovalsScreen() : const OvertimeHistoryScreen());
    return true;
  }
  if (kind == 'ATTENDANCE_AUTO_CHECKOUT') {
    push(const OvertimeHistoryScreen(showAutoCheckoutNotice: true));
    return true;
  }
  if (kind == 'OVERTIME_DECISION' ||
      kind == 'OVERTIME_REMINDER' ||
      reference == 'overtime' ||
      reference == 'overtime_reminder') {
    push(const OvertimeHistoryScreen());
    return true;
  }
  if (reference == 'attendance' || kind.startsWith('ATTENDANCE_')) {
    push(const AttendanceScreen());
    return true;
  }

  final isWork = reference == 'workorder' ||
      const {
        'WORK_ASSIGNED',
        'WORK_SCHEDULE_CHANGED',
        'WORK_STATUS_UPDATED',
        'MANAGER_INSTRUCTION',
      }.contains(kind);
  if (isWork && !isManager) {
    WorkJob? find() {
      if (referenceId == null || referenceId.isEmpty) return null;
      for (final job in controller.data.jobs) {
        if (job.workOrderId == referenceId || job.id == referenceId) return job;
      }
      return null;
    }

    var job = find();
    if (job == null) {
      // A newly assigned job is not in the cached list yet.
      await controller.refresh();
      job = find();
    }
    push(job != null ? JobDetailsScreen(jobId: job.id) : const JobsScreen());
    return true;
  }
  return false;
}
