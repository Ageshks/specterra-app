import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/models.dart';
import '../../data/staff_repository.dart';
import '../../state/app_controller.dart';
import '../../widgets/common_widgets.dart';
import '../../widgets/feedback_views.dart';

/// Bumped when a push about office work arrives, so an open list reloads.
final ValueNotifier<int> officeTasksChanged = ValueNotifier<int>(0);

class OfficeTasksScreen extends StatefulWidget {
  const OfficeTasksScreen({super.key});

  @override
  State<OfficeTasksScreen> createState() => _OfficeTasksScreenState();
}

class _OfficeTasksScreenState extends State<OfficeTasksScreen> {
  List<OfficeTask> _tasks = const [];
  bool _loading = true;
  String? _error;
  final Set<String> _updating = {};

  @override
  void initState() {
    super.initState();
    officeTasksChanged.addListener(_reloadQuietly);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    officeTasksChanged.removeListener(_reloadQuietly);
    super.dispose();
  }

  /// Reloads without hiding the list; on failure the current list stays.
  Future<void> _reloadQuietly() async {
    try {
      final tasks = await AppScope.read(context).repository.fetchOfficeTasks();
      if (!mounted) return;
      setState(() {
        _tasks = tasks;
        _error = null;
        _loading = false;
      });
    } on Object catch (_) {}
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final tasks = await AppScope.read(context).repository.fetchOfficeTasks();
      if (!mounted) return;
      setState(() {
        _tasks = tasks;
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

  Future<void> _advance(OfficeTask task) async {
    // "Mark complete" takes the place of "Start task", so a double tap would
    // otherwise finish the task; completing also cannot be undone.
    if (task.nextStatus == 'COMPLETED') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Mark as complete?'),
          content: Text('"${task.title}" is finished. This cannot be undone.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Not yet'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Yes, complete'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() => _updating.add(task.id));
    final result = await AppScope.read(context).repository.advanceOfficeTask(
      task,
    );
    if (!mounted) return;
    setState(() => _updating.remove(task.id));
    switch (result) {
      case Failure<OfficeTask>(:final message):
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
        // Someone else may have moved the task on: show where it stands now.
        await _reloadQuietly();
      case Success<OfficeTask>(:final value):
        setState(() {
          _tasks = _tasks
              .map((item) => item.id == value.id ? value : item)
              .toList();
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    // Managers see the whole company's tasks, so each one names its owner.
    final showAssignee = AppScope.read(context).repository.isManager;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Office work'),
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        actions: [
          IconButton(
            tooltip: 'Refresh tasks',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _loading
            ? ListView(
                children: const [
                  SizedBox(height: 180),
                  Center(child: CircularProgressIndicator()),
                ],
              )
            : _error != null
            ? ListView(
                padding: const EdgeInsets.all(AppTheme.gutter),
                children: [
                  ErrorState(message: _error!, onRetry: _load),
                ],
              )
            : _tasks.isEmpty
            ? ListView(
                padding: const EdgeInsets.all(AppTheme.gutter),
                children: [
                  const SizedBox(height: 80),
                  EmptyState(
                    icon: Icons.assignment_outlined,
                    title: 'No office work assigned',
                    message: showAssignee
                        ? 'Tasks assigned to you or your staff will appear here.'
                        : 'New tasks assigned to you will appear here.',
                  ),
                ],
              )
            : ListView.separated(
                padding: const EdgeInsets.all(AppTheme.gutter),
                itemCount: _tasks.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final task = _tasks[index];
                  return AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                task.title,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            _TaskStatusBadge(status: task.status),
                          ],
                        ),
                        if (task.description?.isNotEmpty ?? false) ...[
                          const SizedBox(height: 8),
                          Text(task.description!),
                        ],
                        if (showAssignee && task.assigneeName.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            'Assigned to ${task.assigneeName}',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                        if (task.dueDate != null ||
                            task.createdBy.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text(
                            [
                              if (task.dueDate != null)
                                'Due ${Formatters.dayMonthYear(task.dueDate!)}',
                              if (task.createdBy.isNotEmpty)
                                'Assigned by ${task.createdBy}',
                            ].join(' · '),
                            style: const TextStyle(
                              color: AppColors.muted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                        if (task.completedAt case final completed?) ...[
                          const SizedBox(height: 8),
                          Text(
                            'Completed ${Formatters.dayMonthYear(Formatters.inIndia(completed))}',
                            style: const TextStyle(
                              color: AppColors.success,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                        if (task.nextStatus case final next?) ...[
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: _updating.contains(task.id)
                                ? null
                                : () => _advance(task),
                            icon: _updating.contains(task.id)
                                ? const SizedBox.square(
                                    dimension: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Icon(
                                    next == 'COMPLETED'
                                        ? Icons.check_rounded
                                        : Icons.play_arrow_rounded,
                                  ),
                            label: Text(
                              next == 'COMPLETED'
                                  ? 'Mark complete'
                                  : 'Start task',
                            ),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }
}

class _TaskStatusBadge extends StatelessWidget {
  const _TaskStatusBadge({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (status) {
      'IN_PROGRESS' => ('In progress', AppColors.warning),
      'COMPLETED' => ('Completed', AppColors.success),
      _ => ('Not started', AppColors.info),
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        child: Text(
          label,
          style: TextStyle(
            color: color,
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
