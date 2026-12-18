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

/// An early start can be any time before the regular 9:00 check-in.
bool isEarlyStart(TimeOfDay time) =>
    time.hour * 60 + time.minute < AttendanceTiming.workdayStartMinutes;

/// Early check-in: staff travelling to a distant site ask to start a day
/// early. Once an admin approves it, that day's 8 h 30 min, check-out and
/// overtime windows all run from the early start.
class EarlyStartScreen extends StatefulWidget {
  const EarlyStartScreen({super.key});

  @override
  State<EarlyStartScreen> createState() => _EarlyStartScreenState();
}

class _EarlyStartScreenState extends State<EarlyStartScreen> {
  List<EarlyStartRequest> _items = const [];
  bool _loading = true;
  String? _error;
  final Set<String> _busy = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await AppScope.read(context).repository.fetchEarlyStarts();
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  void _show(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  Future<void> _request() async {
    final sent = await showModalBottomSheet<EarlyStartRequest>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _RequestSheet(),
    );
    if (sent == null || !mounted) return;
    _show('Request sent. You will be notified when an admin decides.');
    await _load();
  }

  Future<void> _cancel(EarlyStartRequest item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancel early check-in?'),
        content: Text(
          'Your day on ${Formatters.dayMonthYear(item.date)} will start at '
          '9:00 AM as usual.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Cancel request'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy.add(item.id));
    final result = await AppScope.read(
      context,
    ).repository.cancelEarlyStart(item.id);
    if (!mounted) return;
    setState(() => _busy.remove(item.id));
    switch (result) {
      case Failure<EarlyStartRequest>(:final message):
        _show(message);
      case Success<EarlyStartRequest>():
        await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Early check-in'),
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _request,
        icon: const Icon(Icons.wb_twilight_rounded),
        label: const Text('Request early check-in'),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppTheme.gutter,
            AppTheme.gutter,
            AppTheme.gutter,
            96,
          ),
          children: [
            const Text(
              'Travelling to a distant site? Ask to start early, at any time '
              'before 9:00 AM. Once an admin approves it, your 8h 30m day, '
              'check-out and overtime window move with your start time.',
              style: TextStyle(color: AppColors.muted, height: 1.4),
            ),
            const SizedBox(height: 16),
            if (_loading)
              const Padding(
                padding: EdgeInsets.only(top: 80),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              ErrorState(message: _error!, onRetry: _load)
            else if (_items.isEmpty)
              const EmptyState(
                icon: Icons.wb_twilight_rounded,
                title: 'No early check-ins yet',
                message: 'Your requests and their approval will appear here.',
              )
            else
              for (final item in _items) ...[
                _RequestCard(
                  item: item,
                  busy: _busy.contains(item.id),
                  onCancel: () => _cancel(item),
                ),
                const SizedBox(height: 10),
              ],
          ],
        ),
      ),
    );
  }
}

class _RequestCard extends StatelessWidget {
  const _RequestCard({
    required this.item,
    required this.busy,
    required this.onCancel,
  });

  final EarlyStartRequest item;
  final bool busy;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (item.status) {
      'APPROVED' => ('Approved', AppColors.success),
      'REJECTED' => ('Rejected', AppColors.danger),
      'CANCELLED' => ('Cancelled', AppColors.muted),
      _ => ('Waiting for approval', AppColors.warning),
    };
    final today = DateTime.now();
    final upcoming = !item.date.isBefore(
      DateTime(today.year, today.month, today.day),
    );
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  Formatters.dayMonthYear(item.date),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      color: color,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Check in ${item.checkInFrom}–${item.checkInUntil} · '
            'day ends ${item.dayEnds}',
          ),
          Text(
            'Overtime can be applied for ${item.overtimeApplyFrom}–'
            '${item.overtimeApplyUntil}',
            style: const TextStyle(color: AppColors.muted, fontSize: 12),
          ),
          if (item.reason.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              '“${item.reason}”',
              style: const TextStyle(fontStyle: FontStyle.italic),
            ),
          ],
          if (item.decisionNote.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Admin: ${item.decisionNote}',
              style: const TextStyle(color: AppColors.muted, fontSize: 12),
            ),
          ],
          if (item.isOpen && upcoming) ...[
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: busy ? null : onCancel,
              child: const Text('Cancel request'),
            ),
          ],
        ],
      ),
    );
  }
}

class _RequestSheet extends StatefulWidget {
  const _RequestSheet();

  @override
  State<_RequestSheet> createState() => _RequestSheetState();
}

class _RequestSheetState extends State<_RequestSheet> {
  DateTime? _date;
  TimeOfDay? _start;
  final _reason = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 60)),
      initialDate: _date ?? now.add(const Duration(days: 1)),
      helpText: 'Day to start early',
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _pickStart() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _start ?? const TimeOfDay(hour: 7, minute: 0),
      helpText: 'Start time (before 9:00 AM)',
    );
    if (picked == null) return;
    setState(() {
      _start = picked;
      _error = isEarlyStart(picked)
          ? null
          : 'Choose a start time before 9:00 AM, the usual check-in.';
    });
  }

  Future<void> _submit() async {
    final date = _date;
    final start = _start;
    if (date == null || start == null) {
      setState(
        () => _error = date == null
            ? 'Choose the date.'
            : 'Choose your start time.',
      );
      return;
    }
    if (!isEarlyStart(start)) {
      setState(
        () =>
            _error = 'Choose a start time before 9:00 AM, the usual check-in.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final result = await AppScope.read(context).repository.requestEarlyStart(
      date: date,
      startTime: AttendanceTiming.hhmm(start.hour * 60 + start.minute),
      reason: _reason.text,
    );
    if (!mounted) return;
    switch (result) {
      case Failure<EarlyStartRequest>(:final message):
        setState(() {
          _saving = false;
          _error = message;
        });
      case Success<EarlyStartRequest>(:final value):
        Navigator.pop(context, value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final picked = _start;
    final start = picked == null ? null : picked.hour * 60 + picked.minute;
    final end = start == null
        ? null
        : start + AttendanceTiming.requiredDailyMinutes;
    final showPreview = picked != null && isEarlyStart(picked);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppTheme.gutter,
        0,
        AppTheme.gutter,
        MediaQuery.viewInsetsOf(context).bottom + AppTheme.gutter,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Request early check-in',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: _saving ? null : _pickDate,
            icon: const Icon(Icons.calendar_today_rounded),
            label: Text(
              _date == null ? 'Choose date' : Formatters.dayMonthYear(_date!),
            ),
          ),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: _saving ? null : _pickStart,
            icon: const Icon(Icons.schedule_rounded),
            label: Text(
              start == null
                  ? 'Choose start time (before 9:00 AM)'
                  : 'Start at ${AttendanceTiming.clockLabel(start)}',
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _reason,
            maxLength: 500,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Reason (optional)',
              hintText: 'e.g. Travelling to the Kochi site',
            ),
          ),
          if (showPreview)
            Text(
              'If approved: check in '
              '${AttendanceTiming.clockLabel(start!)}–'
              '${AttendanceTiming.clockLabel(start + AttendanceTiming.earlyWindowMinutes)}. '
              'Your 8h 30m day ends at ${AttendanceTiming.clockLabel(end!)}. '
              'Apply for overtime '
              '${AttendanceTiming.clockLabel(end - AttendanceTiming.checkOutGraceMinutes)}–'
              '${AttendanceTiming.clockLabel(end + AttendanceTiming.checkOutGraceMinutes)} '
              'if you need it.',
              style: const TextStyle(color: AppColors.success, height: 1.4),
            ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: const TextStyle(color: AppColors.danger)),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _saving ? null : _submit,
            child: Text(_saving ? 'Sending…' : 'Send request'),
          ),
        ],
      ),
    );
  }
}
