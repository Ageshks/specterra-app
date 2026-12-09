import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/models.dart';
import '../../data/staff_repository.dart';
import '../../state/app_controller.dart';
import '../../widgets/common_widgets.dart';
import '../../widgets/feedback_views.dart';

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
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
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
                children: const [
                  SizedBox(height: 80),
                  EmptyState(
                    icon: Icons.assignment_outlined,
                    title: 'No office work assigned',
                    message: 'New tasks assigned to you will appear here.',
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
      _ => ('Started', AppColors.info),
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
