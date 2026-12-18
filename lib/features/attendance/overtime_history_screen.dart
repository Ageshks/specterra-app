import 'package:material_ui/material_ui.dart';

import '../../core/attendance_policy.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/models.dart';
import '../../data/staff_repository.dart';
import '../../state/app_controller.dart';
import '../../widgets/common_widgets.dart';
import '../../widgets/feedback_views.dart';

/// Employee overtime eligibility, active-shift application, and own history.
class OvertimeHistoryScreen extends StatefulWidget {
  const OvertimeHistoryScreen({
    super.key,
    this.showAutoCheckoutNotice = false,
    this.showReminderNotice = false,
  });

  final bool showAutoCheckoutNotice;
  final bool showReminderNotice;

  @override
  State<OvertimeHistoryScreen> createState() => _OvertimeHistoryScreenState();
}

class _OvertimeHistoryScreenState extends State<OvertimeHistoryScreen> {
  OvertimeEligibility? _eligibility;
  AttendanceRecord? _todayAttendance;
  List<OvertimeEntry> _entries = const [];
  bool _loading = true;
  bool _submitting = false;
  String? _error;
  String? _historyError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final repository = AppScope.read(context).repository;
    final eligibilityRequest = repository.fetchOvertimeEligibility();
    final attendanceRequest = repository.fetchToday();
    final historyRequest = repository.fetchOvertime();
    try {
      final eligibility = await eligibilityRequest;
      if (mounted) setState(() => _eligibility = eligibility);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
    try {
      final attendance = await attendanceRequest;
      if (mounted) setState(() => _todayAttendance = attendance);
    } catch (_) {}
    // A history outage should not prevent overtime eligibility or attendance
    // details from being displayed.
    try {
      final entries = await historyRequest;
      if (mounted) {
        setState(() {
          _entries = entries;
          _historyError = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _historyError = error.toString());
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _apply() async {
    final eligibility = _eligibility;
    if (eligibility == null ||
        !eligibility.canApply ||
        eligibility.existingRequest != null) {
      return;
    }
    final reason = TextEditingController();
    // Overtime always starts when regular hours end (5:30 PM, earlier after
    // an early start), so staff only choose when they expect to finish.
    final start =
        eligibility.startMinutes ?? AttendanceTiming.shiftEndOn(DateTime.now());
    final startLabel = AttendanceTiming.clockLabel(start);
    TimeOfDay? end;
    String? timeError;
    final formKey = GlobalKey<FormState>();

    String? validateSpan() {
      if (end == null) return 'Select when you expect to finish.';
      if (_minutes(end!) <= start) return 'End time must be after $startLabel.';
      return null;
    }

    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          Future<void> pickEnd() async {
            final picked = await showTimePicker(
              context: context,
              initialTime: end ?? const TimeOfDay(hour: 18, minute: 30),
              helpText: 'Overtime ends',
            );
            if (picked == null) return;
            setDialogState(() {
              end = picked;
              timeError = null;
            });
          }

          final span = end == null ? null : _minutes(end!) - start;
          return AlertDialog(
            title: const Text('Apply for overtime'),
            content: SingleChildScrollView(
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Overtime starts at $startLabel once it is approved. It '
                      'first makes up any hours you are short of 8h 30m today; '
                      'the rest counts as overtime.',
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 12.5,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Starts at ${AttendanceTiming.clockLabel(start)}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 10),
                    _TimeField(
                      label: 'End time',
                      value: end?.format(context) ?? 'Select',
                      onTap: pickEnd,
                    ),
                    if (span != null && span > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          _splitText(
                            total: span,
                            makesUp: span < eligibility.shortfallMinutes
                                ? span
                                : eligibility.shortfallMinutes,
                          ),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    if (timeError case final error?)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          error,
                          style: const TextStyle(
                            color: AppColors.danger,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: reason,
                      maxLines: 3,
                      maxLength: 1000,
                      decoration: const InputDecoration(
                        labelText: 'Reason',
                        border: OutlineInputBorder(),
                      ),
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                          ? 'Please enter a reason.'
                          : null,
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('CANCEL'),
              ),
              FilledButton(
                onPressed: () {
                  final spanError = validateSpan();
                  setDialogState(() => timeError = spanError);
                  if (formKey.currentState!.validate() && spanError == null) {
                    Navigator.pop(dialogContext, true);
                  }
                },
                child: const Text('SUBMIT'),
              ),
            ],
          );
        },
      ),
    );
    if (accepted != true || !mounted) {
      reason.dispose();
      return;
    }
    setState(() => _submitting = true);
    final result = await AppScope.read(context).repository.requestOvertime(
      date: eligibility.date,
      startTime: AttendanceTiming.hhmm(start),
      endTime: AttendanceTiming.hhmm(_minutes(end!)),
      reason: reason.text,
    );
    reason.dispose();
    if (!mounted) return;
    setState(() => _submitting = false);
    if (result case Failure<OvertimeEntry>(:final message)) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Overtime request submitted. Stay checked in and check out when '
            'you finish.',
          ),
        ),
      );
      // Moves the check-out reminder to the end of the overtime.
      await AppScope.read(context).refresh();
      if (!mounted) return;
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Overtime'),
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppTheme.gutter,
                  14,
                  AppTheme.gutter,
                  24,
                ),
                children: [
                  if (widget.showReminderNotice) ...[
                    const _OvertimeReminderNotice(),
                    const SizedBox(height: 12),
                  ],
                  if (widget.showAutoCheckoutNotice ||
                      _todayAttendance?.isAutoCheckedOut == true)
                    _AutoCheckoutNotice(attendance: _todayAttendance),
                  _eligibilityCard(),
                  const SizedBox(height: 20),
                  const Text(
                    'OVERTIME HISTORY',
                    style: TextStyle(
                      color: AppColors.muted,
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (_historyError != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(
                        'Could not load overtime history: $_historyError',
                        style: const TextStyle(
                          color: AppColors.danger,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  if (_entries.isEmpty)
                    const EmptyState(
                      icon: Icons.more_time_rounded,
                      title: 'No overtime requests',
                      message: 'Your submitted requests will appear here.',
                    )
                  else
                    for (final entry in _entries)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 9),
                        child: _OvertimeRow(entry: entry),
                      ),
                ],
              ),
            ),
    );
  }

  static int _minutes(TimeOfDay time) => time.hour * 60 + time.minute;

  /// What the server told us about a request that already exists.
  String _requestText(OvertimeEntry request) {
    final by = _todayAttendance?.checkOutBy;
    final checkOut = by == null
        ? ''
        : ' Check out with location on when you finish, by '
              '${AttendanceTiming.clockLabel(AttendanceTiming.minutesOfDayIst(by))}.';
    final until = request.endLabel.isEmpty ? '' : ' until ${request.endLabel}';
    final from = request.startLabel;
    return switch (request.status.toUpperCase()) {
      'APPROVED' =>
        'Your overtime is approved. You can work from $from$until.$checkOut',
      'PENDING' =>
        'Your request to work from $from$until is waiting for approval. '
            'Time after $from counts only once it is approved.$checkOut',
      _ => 'Your overtime request was not approved.',
    };
  }

  Widget _eligibilityCard() {
    final eligibility = _eligibility;
    if (eligibility == null) {
      return AppCard(
        child: Text(
          _error ??
              'Overtime eligibility is currently unavailable. Pull to refresh.',
          style: const TextStyle(color: AppColors.danger),
        ),
      );
    }
    final request = eligibility.existingRequest;
    final allowApply = eligibility.canApply && request == null;
    final now = DateTime.now();
    final notOpenYet = eligibility.eligibleAt?.isAfter(now) ?? false;
    final closed = !(eligibility.applicationDeadline?.isAfter(now) ?? true);
    final end = AttendanceTiming.clockLabel(
      eligibility.startMinutes ?? AttendanceTiming.shiftEndOn(now),
    );
    final applyFrom = AttendanceTiming.clockLabel(
      (eligibility.startMinutes ?? AttendanceTiming.shiftEndOn(now)) -
          AttendanceTiming.checkOutGraceMinutes,
    );
    final applyUntil = AttendanceTiming.clockLabel(
      (eligibility.startMinutes ?? AttendanceTiming.shiftEndOn(now)) +
          AttendanceTiming.checkOutGraceMinutes,
    );
    final details = eligibility.checkInTime == null
        ? 'You have not checked in today, so overtime cannot be requested.'
        : request != null
        ? _requestText(request)
        : notOpenYet
        ? 'You can apply for overtime between $applyFrom and $applyUntil.'
        : closed
        ? 'Overtime applications closed at $applyUntil today.'
        : !eligibility.hasOngoingWork
        ? 'Overtime can be requested only while you have work in progress, '
              'or for work you completed after $end.'
        : eligibility.canApply
        ? 'Still working? Apply before $applyUntil. Overtime starts at $end '
              'once it is approved.'
        : 'You are not currently eligible to apply.';
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'TODAY’S SHIFT',
            style: TextStyle(
              color: AppColors.muted,
              fontWeight: FontWeight.w800,
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            details,
            style: const TextStyle(
              color: AppColors.ink,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (eligibility.checkInTime != null) ...[
            const SizedBox(height: 6),
            Text(
              'Checked in ${TimeOfDay.fromDateTime(eligibility.checkInTime!.toLocal()).format(context)}',
              style: const TextStyle(color: AppColors.muted, fontSize: 12),
            ),
          ],
          if (request != null) ...[
            const SizedBox(height: 12),
            _StatusPill(request.status),
            if (request.netOvertimeMinutes case final net?
                when request.status.toUpperCase() != 'REJECTED')
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _splitText(
                    total: net + request.overtimeUsedForShortfall,
                    makesUp: request.overtimeUsedForShortfall,
                  ),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            if (request.reason.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(request.reason),
              ),
          ] else if (allowApply) ...[
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: _submitting ? null : _apply,
              icon: _submitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.add),
              label: Text(_submitting ? 'Submitting…' : 'Apply for overtime'),
            ),
          ],
        ],
      ),
    );
  }
}

/// How a request is split between the 8 h 30 min day and overtime.
String _splitText({required int total, required int makesUp}) {
  final all = Formatters.hoursMinutes(total / 60);
  if (makesUp <= 0) return '$all overtime';
  return '$all requested: ${Formatters.hoursMinutes(makesUp / 60)} makes up '
      'short hours, ${Formatters.hoursMinutes((total - makesUp) / 60)} overtime';
}

class _OvertimeReminderNotice extends StatelessWidget {
  const _OvertimeReminderNotice();

  static String get _end =>
      AttendanceTiming.clockLabel(AttendanceTiming.shiftEndOn(DateTime.now()));
  static String get _by =>
      AttendanceTiming.clockLabel(AttendanceTiming.checkOutByOn(DateTime.now()));

  @override
  Widget build(BuildContext context) => AppCard(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(
          Icons.notifications_active_outlined,
          color: AppColors.primary,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            'Regular hours end at $_end. Check out with location on by '
            '$_by, or you are checked out automatically. If your work '
            'continues, apply for overtime here before $_by instead, and '
            'check out when you finish.',
            style: const TextStyle(
              color: AppColors.ink,
              fontSize: 13,
              height: 1.4,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

class _AutoCheckoutNotice extends StatelessWidget {
  const _AutoCheckoutNotice({this.attendance});
  final AttendanceRecord? attendance;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.schedule_rounded, color: AppColors.warning),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Automatically checked out',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    attendance?.checkOut != null
                        ? 'You were checked out at ${TimeOfDay.fromDateTime(attendance!.checkOut!.toLocal()).format(context)} because no check-out was received in time. ${attendance?.workingMinutes ?? 0} regular minutes were recorded. Time after that counts only as approved overtime.'
                        : 'You did not check out in time, so it was recorded for you.',
                    style: const TextStyle(color: AppColors.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OvertimeRow extends StatelessWidget {
  const _OvertimeRow({required this.entry});
  final OvertimeEntry entry;
  @override
  Widget build(BuildContext context) => AppCard(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                Formatters.dayMonthYear(entry.date),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            _StatusPill(entry.status),
          ],
        ),
        if (entry.reason.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Text(
              entry.reason,
              style: const TextStyle(color: AppColors.muted),
            ),
          ),
        if (entry.remarks.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Text(
              'Review: ${entry.remarks}',
              style: const TextStyle(color: AppColors.muted),
            ),
          ),
        if (entry.hours > 0)
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Text(
              entry.status.toUpperCase() == 'REJECTED' ||
                      entry.netOvertimeMinutes == null
                  ? 'Requested ${Formatters.hoursMinutes(entry.hours)}'
                  : _splitText(
                      total:
                          entry.netOvertimeMinutes! +
                          entry.overtimeUsedForShortfall,
                      makesUp: entry.overtimeUsedForShortfall,
                    ),
            ),
          ),
      ],
    ),
  );
}

class _StatusPill extends StatelessWidget {
  const _StatusPill(this.status);
  final String status;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: AppColors.backgroundAlt,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Text(
      status.replaceAll('_', ' '),
      style: const TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w800,
        color: AppColors.ink,
      ),
    ),
  );
}

class _TimeField extends StatelessWidget {
  const _TimeField({
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(8),
    child: InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        suffixIcon: const Icon(Icons.schedule_rounded),
      ),
      child: Text(value),
    ),
  );
}
