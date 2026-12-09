import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../../data/models/enums.dart';
import '../../data/models/models.dart';
import '../../data/staff_repository.dart';
import '../../state/app_controller.dart';
import '../../widgets/action_widgets.dart';

/// Managers choose an eligible assignee or keep the current assignment.
///
/// The employee's reason is shown on the request card; selecting a replacement
/// and approving the request performs the reassignment atomically.
class TransferDecisionBar extends StatelessWidget {
  const TransferDecisionBar({super.key, required this.request});

  final TransferRequest request;

  Future<void> _approve(BuildContext context) async {
    final targetsResult = await AppScope.read(
      context,
    ).fetchReassignmentTargets(request.workId);
    if (!context.mounted) return;
    if (targetsResult is Failure<List<StaffMember>>) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(targetsResult.error!)));
      return;
    }
    final staff = (targetsResult as Success<List<StaffMember>>).value;
    if (staff.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No eligible staff are available to assign.'),
        ),
      );
      return;
    }
    final targetEmployeeId = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Reassign work to'),
        children: staff
            .map(
              (member) => SimpleDialogOption(
                onPressed: () => Navigator.of(dialogContext).pop(member.id),
                child: Text('${member.name} · ${member.role}'),
              ),
            )
            .toList(),
      ),
    );
    if (!context.mounted || targetEmployeeId == null) return;
    final result = await AppScope.read(
      context,
    ).approveTransfer(request.id, targetEmployeeId: targetEmployeeId);
    if (!context.mounted) return;
    _report(context, result);
  }

  Future<void> _keep(BuildContext context) async {
    final result = await AppScope.read(context).keepAssignment(request.id);
    if (!context.mounted) return;
    _report(context, result);
  }

  void _report(BuildContext context, Result<TransferRequest> result) {
    final messenger = ScaffoldMessenger.of(context);
    if (result is Failure<TransferRequest>) {
      messenger.showSnackBar(SnackBar(content: Text(result.error!)));
      return;
    }
    final updated = (result as Success<TransferRequest>).value;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          updated.status == TransferStatus.transferApproved ||
                  updated.status == TransferStatus.transferred
              ? 'Work reassigned to ${updated.requestedStaffName} for '
                    '${updated.workId}.'
              : 'Original assignment kept for ${updated.workId}.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final busy = AppScope.of(context).data.busy;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(
              Icons.rate_review_outlined,
              size: 15,
              color: AppColors.muted,
            ),
            const SizedBox(width: 7),
            const Expanded(
              child: Text(
                'Choose an eligible staff member to take this assignment.',
                style: TextStyle(
                  color: AppColors.muted,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 11),
        PrimaryButton(
          label: 'REASSIGN TO STAFF',
          icon: Icons.thumb_up_alt_outlined,
          busy: busy,
          onPressed: () => _approve(context),
        ),
        const SizedBox(height: 9),
        SecondaryButton(
          label: 'KEEP CURRENT ASSIGNMENT',
          icon: Icons.person_pin_outlined,
          onPressed: busy ? null : () => _keep(context),
        ),
      ],
    );
  }
}
