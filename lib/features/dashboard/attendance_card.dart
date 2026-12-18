import 'package:material_ui/material_ui.dart';

import '../../core/attendance_policy.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/models.dart';
import '../../state/app_controller.dart';
import '../../widgets/common_widgets.dart';
import '../../widgets/staff_widgets.dart';
import '../attendance/attendance_sheets.dart';

/// "Today's Attendance" card at the top of the dashboard (spec §11).
///
/// Renders three states from the same widget:
///  * not checked in  -> status, current time, CHECK IN
///  * checked in      -> check-in time, live duration, CHECK OUT
///  * checked out     -> check-in/out, total hours and overtime
class AttendanceCard extends StatelessWidget {
  const AttendanceCard({super.key, required this.record, required this.now});

  final AttendanceRecord record;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context).data;
    final busy = data.busy;
    final overtime = overtimeOn(data.overtime, record.date);

    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 15, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      "Today's Attendance",
                      style: TextStyle(
                        color: AppColors.ink,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const Spacer(),
                    // §15 — status is always spelled out, never colour-only.
                    StatusBadge.attendance(record.status, dense: true),
                  ],
                ),
                const SizedBox(height: 14),
                _Metrics(record: record, now: now),
                if (overtime != null) ...[
                  const SizedBox(height: 12),
                  _OvertimeSummary(entry: overtime),
                ],
              ],
            ),
          ),
          _ActionBar(record: record, now: now, busy: busy),
        ],
      ),
    );
  }
}

/// The overtime request for [day]; a live request wins over a rejected one.
OvertimeEntry? overtimeOn(List<OvertimeEntry> entries, DateTime day) {
  OvertimeEntry? rejected;
  for (final entry in entries) {
    if (Formatters.dayOf(entry.date) != Formatters.dayOf(day)) continue;
    if (entry.status.toUpperCase() != 'REJECTED') return entry;
    rejected ??= entry;
  }
  return rejected;
}

/// Today's overtime: planned time, approval and how it is counted.
class _OvertimeSummary extends StatelessWidget {
  const _OvertimeSummary({required this.entry});

  final OvertimeEntry entry;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (entry.status.toUpperCase()) {
      'APPROVED' => ('Approved', AppColors.success),
      'REJECTED' => ('Rejected', AppColors.danger),
      _ => ('Waiting for approval', AppColors.warning),
    };
    final rejected = entry.status.toUpperCase() == 'REJECTED';
    final net = entry.netOvertimeMinutes;
    final makesUp = entry.overtimeUsedForShortfall;
    final detail = rejected
        ? 'This time is not counted.'
        : net == null
        ? Formatters.hoursMinutes(entry.hours)
        : makesUp == 0
        ? '${Formatters.hoursMinutes(net / 60)} overtime'
        : '${Formatters.hoursMinutes(net / 60)} overtime, '
              '${Formatters.hoursMinutes(makesUp / 60)} makes up short hours';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: AppColors.backgroundAlt,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.more_time_rounded,
                size: 17,
                color: AppColors.warning,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  entry.endLabel.isEmpty
                      ? 'Overtime'
                      : 'Overtime ${entry.startLabel} – ${entry.endLabel}',
                  style: const TextStyle(
                    color: AppColors.ink,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            detail,
            style: const TextStyle(
              color: AppColors.muted,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _Metrics extends StatelessWidget {
  const _Metrics({required this.record, required this.now});

  final AttendanceRecord record;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final checkIn = record.checkIn;
    final checkOut = record.checkOut;

    if (checkIn == null) {
      return _Row(
        children: [
          _Metric(label: 'Current Time', value: Formatters.time(now)),
          _Metric(
            label: 'Shift Starts',
            value: AttendanceTiming.clockLabel(
              AttendanceTiming.shiftStartOn(now),
            ),
          ),
        ],
      );
    }

    if (checkOut == null) {
      return _Row(
        children: [
          _Metric(label: 'Check-in Time', value: Formatters.time(checkIn)),
          _Metric(
            label: 'Working Duration',
            value: Formatters.hoursMinutes(record.workedHours(now: now)),
            highlight: true,
          ),
        ],
      );
    }

    final total = record.workedHours();
    final overtime = record.overtimeHours();
    // Two rows: four figures side by side do not fit on a phone.
    return Column(
      children: [
        _Row(
          children: [
            _Metric(label: 'Check-in', value: Formatters.time(checkIn)),
            _Metric(label: 'Check-out', value: Formatters.time(checkOut)),
          ],
        ),
        const SizedBox(height: 12),
        _Row(
          children: [
            _Metric(
              label: 'Total Hours',
              value: Formatters.hoursMinutes(total),
              highlight: true,
            ),
            _Metric(
              label: 'Overtime',
              value: Formatters.hoursMinutes(overtime),
              highlight: overtime > 0,
              highlightColor: AppColors.warning,
            ),
          ],
        ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const _MetricDivider(),
            Expanded(child: children[i]),
          ],
        ],
      ),
    );
  }
}

class _MetricDivider extends StatelessWidget {
  const _MetricDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      margin: const EdgeInsets.symmetric(horizontal: 8),
      color: AppColors.border,
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.label,
    required this.value,
    this.highlight = false,
    this.highlightColor,
  });

  final String label;
  final String value;
  final bool highlight;
  final Color? highlightColor;

  @override
  Widget build(BuildContext context) {
    final tint = highlight
        ? (highlightColor ?? AppColors.primary)
        : AppColors.ink;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: AppColors.muted,
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          maxLines: 1,
          style: TextStyle(
            color: tint,
            fontSize: highlight ? 15 : 14,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.2,
          ),
        ),
      ],
    );
  }
}

/// Single primary button for the card: CHECK IN or CHECK OUT.
class _ActionBar extends StatelessWidget {
  const _ActionBar({
    required this.record,
    required this.now,
    required this.busy,
  });

  final AttendanceRecord record;
  final DateTime now;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    // §14 — once the day is closed there is no check-in button to offer.
    if (record.isCheckedOut) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(13),
        decoration: const BoxDecoration(
          color: AppColors.mintSoft,
          borderRadius: BorderRadius.vertical(
            bottom: Radius.circular(AppTheme.radiusMd),
          ),
        ),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.check_circle_rounded,
              color: AppColors.primary,
              size: 17,
            ),
            SizedBox(width: 7),
            Text(
              'Attendance completed for today',
              style: TextStyle(
                color: AppColors.primaryDark,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      );
    }

    final isCheckedIn = record.isCheckedIn;
    final checkInClosed = !isCheckedIn && !AttendanceTiming.isCheckInOpen(now);
    final nextOpening = AttendanceTiming.nextCheckInOpening(now);
    final checkInLabel = !checkInClosed
        ? 'CHECK IN'
        : nextOpening != null
        ? 'CHECK-IN OPENS $nextOpening'
        : 'CHECK-IN CLOSED';
    final accent = checkInClosed ? AppColors.muted : AppColors.primary;
    return Container(
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.border)),
        borderRadius: BorderRadius.vertical(
          bottom: Radius.circular(AppTheme.radiusMd),
        ),
      ),
      child: TextButton(
        onPressed: busy
            ? null
            : () => showAttendanceSheet(context, record: record, now: now),
        style: TextButton.styleFrom(
          minimumSize: const Size.fromHeight(50),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(
              bottom: Radius.circular(AppTheme.radiusMd),
            ),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              isCheckedIn
                  ? Icons.logout_rounded
                  : checkInClosed
                  ? Icons.lock_clock_outlined
                  : Icons.login_rounded,
              size: 18,
              color: accent,
            ),
            const SizedBox(width: 7),
            // Spec wording is uppercase for these two buttons.
            Text(
              isCheckedIn ? 'CHECK OUT' : checkInLabel,
              style: TextStyle(
                color: accent,
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
