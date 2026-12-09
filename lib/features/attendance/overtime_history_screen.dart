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
    // Overtime is the time after regular hours (5:30 PM) until work ended.
    var start = const TimeOfDay(
      hour: AttendanceTiming.workdayEndMinutes ~/ 60,
      minute: AttendanceTiming.workdayEndMinutes % 60,
    );
    final nowTime = TimeOfDay.now();
    TimeOfDay? end =
        _minutes(nowTime) > AttendanceTiming.workdayEndMinutes ? nowTime : null;
    String? timeError;
    final formKey = GlobalKey<FormState>();

    String? validateSpan() {
      if (end == null) return 'Select when your overtime ended.';
      if (_minutes(start) < AttendanceTiming.workdayEndMinutes) {
        return 'Overtime must start at or after 5:30 PM.';
      }
      if (_minutes(end!) <= _minutes(start)) {
        return 'End time must be after the start time.';
      }
      return null;
    }

    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          Future<void> pick({required bool isStart}) async {
            final picked = await showTimePicker(
              context: context,
              initialTime: isStart ? start : (end ?? start),
              helpText: isStart ? 'Overtime started' : 'Overtime ended',
            );
            if (picked == null) return;
            setDialogState(() {
              if (isStart) {
                start = picked;
              } else {
                end = picked;
              }
              timeError = null;
            });
          }

          final span = end == null ? null : _minutes(end!) - _minutes(start);
          return AlertDialog(
            title: const Text('Apply for overtime'),
            content: SingleChildScrollView(
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Regular hours are 9:00 AM – 5:30 PM. Enter the time you '
                      'worked after 5:30 PM. Approved overtime first makes up '
                      'any hours you are short today; the rest counts as overtime.',
                      style: TextStyle(color: AppColors.muted, fontSize: 12.5),
                    ),
                    const SizedBox(height: 12),
                    _TimeField(
                      label: 'Start time',
                      value: start.format(context),
                      onTap: () => pick(isStart: true),
                    ),
                    const SizedBox(height: 10),
                    _TimeField(
                      label: 'End time',
                      value: end?.format(context) ?? 'Select',
                      onTap: () => pick(isStart: false),
                    ),
                    if (span != null && span > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'Overtime: ${span ~/ 60}h ${span % 60}m',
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
      startTime: AttendanceTiming.hhmm(_minutes(start)),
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
        const SnackBar(content: Text('Overtime request submitted.')),
      );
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
    final beforeWorkdayEnd = eligibility.eligibleAt != null &&
        DateTime.now().isBefore(eligibility.eligibleAt!);
    final details = eligibility.checkInTime == null
        ? 'You have not checked in today, so overtime cannot be requested.'
        : beforeWorkdayEnd
        ? 'Regular hours end at 5:30 PM. Overtime requests open after that.'
        : !eligibility.hasOngoingWork
        ? 'Overtime can be requested only while you have work in progress, '
              'or for work you completed after 5:30 PM.'
        : eligibility.canApply
        ? 'You worked past 5:30 PM. Submit your overtime start and end time '
              'for approval.'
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

class _OvertimeReminderNotice extends StatelessWidget {
  const _OvertimeReminderNotice();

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
        const Expanded(
          child: Text(
            'Regular hours end in 10 minutes (5:30 PM) and you will be '
            'checked out automatically. If your work continues, submit an '
            'overtime request here with your start and end time.',
            style: TextStyle(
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
                        ? 'You were checked out at ${TimeOfDay.fromDateTime(attendance!.checkOut!.toLocal()).format(context)}, the end of regular hours. ${attendance?.workingMinutes ?? 0} regular minutes were recorded. If you kept working, request overtime below.'
                        : 'You are checked out automatically at 5:30 PM. Request overtime below for work after that.',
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
        if (entry.requestedMinutes > 0)
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Text('Planned overtime: ${entry.requestedMinutes} minutes'),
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
            child: Text('Requested ${Formatters.hoursMinutes(entry.hours)}'),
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
