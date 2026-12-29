import 'package:material_ui/material_ui.dart';
import 'choice_controls.dart';
import 'review_action_style.dart';
import 'workflow_module.dart';

enum ExportPreflightChoice {
  keepPending,
  cleanPending,
  reviewCleanup,
  reviewStructure,
}

/// Phone confirmation stays within thumb reach; desktop uses a bounded dialog.
/// Selecting a policy never exports: the final action is always explicit.
Future<ExportPreflightChoice?> confirmExportPreflight(
  BuildContext context, {
  required int pendingCleanup,
  required int pendingLarge,
}) {
  Widget content(BuildContext context) => _ExportConfirmation(
    pendingCleanup: pendingCleanup,
    pendingLarge: pendingLarge,
  );
  if (MediaQuery.sizeOf(context).width < 600) {
    return showModalBottomSheet<ExportPreflightChoice>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: content(context),
        ),
      ),
    );
  }
  return showDialog<ExportPreflightChoice>(
    context: context,
    builder: (context) => Dialog(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: content(context),
      ),
    ),
  );
}

class _ExportConfirmation extends StatefulWidget {
  const _ExportConfirmation({
    required this.pendingCleanup,
    required this.pendingLarge,
  });
  final int pendingCleanup, pendingLarge;
  @override
  State<_ExportConfirmation> createState() => _ExportConfirmationState();
}

class _ExportConfirmationState extends State<_ExportConfirmation> {
  ExportPreflightChoice _choice = ExportPreflightChoice.keepPending;
  bool _largeConfirmed = false;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final canExport = widget.pendingLarge == 0 || _largeConfirmed;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: 580,
        maxHeight: MediaQuery.sizeOf(context).height * .8,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('导出前确认', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '清理建议未确认 ${widget.pendingCleanup} 条 · 超大章未确认 ${widget.pendingLarge} 个',
                  ),
                  const SizedBox(height: 12),
                  if (widget.pendingCleanup > 0) ...[
                    const Text('未确认建议如何处理？'),
                    const SizedBox(height: 8),
                    ChoiceButtonGroup<ExportPreflightChoice>(
                      value: _choice,
                      minItemWidth: 150,
                      minHeight: 44,
                      optionKeys: const {
                        ExportPreflightChoice.keepPending: ValueKey(
                          'preflight-keep',
                        ),
                        ExportPreflightChoice.cleanPending: ValueKey(
                          'preflight-clean',
                        ),
                      },
                      options: const [
                        ChoiceOption(
                          value: ExportPreflightChoice.keepPending,
                          label: '全部保留原文',
                          icon: Icons.shield_outlined,
                        ),
                        ChoiceOption(
                          value: ExportPreflightChoice.cleanPending,
                          label: '按推荐清理',
                          icon: Icons.auto_fix_high_outlined,
                        ),
                      ],
                      onChanged: (value) => setState(() => _choice = value),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _choice == ExportPreflightChoice.keepPending
                          ? '仅把待确认建议标为保留；原有决定和修订保持不变。'
                          : '仅采纳待确认建议的推荐结果；已保留和手工修订不会被覆盖。',
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        height: 1.5,
                      ),
                    ),
                  ],
                  if (widget.pendingLarge > 0) ...[
                    const SizedBox(height: 8),
                    CheckboxListTile(
                      key: const ValueKey('preflight-confirm-large'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('已检查超大章，保留现有结构'),
                      value: _largeConfirmed,
                      onChanged: (value) =>
                          setState(() => _largeConfirmed = value ?? false),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (widget.pendingCleanup > 0)
                        OutlinedButton.icon(
                          style: reviewActionStyle(context, primary: false),
                          onPressed: () => Navigator.pop(
                            context,
                            ExportPreflightChoice.reviewCleanup,
                          ),
                          icon: const Icon(Icons.fact_check_outlined, size: 18),
                          label: const Text('去复核清理'),
                        ),
                      if (widget.pendingLarge > 0)
                        OutlinedButton.icon(
                          style: reviewActionStyle(context, primary: false),
                          onPressed: () => Navigator.pop(
                            context,
                            ExportPreflightChoice.reviewStructure,
                          ),
                          icon: const Icon(
                            Icons.account_tree_outlined,
                            size: 18,
                          ),
                          label: const Text('去检查超大章'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              OutlinedButton(
                style: reviewActionStyle(context, primary: false),
                onPressed: () => Navigator.pop(context),
                child: const Text('取消'),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  key: const ValueKey('preflight-confirm'),
                  style: reviewActionStyle(context, primary: true),
                  onPressed: canExport
                      ? () => Navigator.pop(context, _choice)
                      : null,
                  icon: const Icon(Icons.file_download_outlined, size: 18),
                  label: const Text('确认并导出'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class ExportPreflightCard extends StatelessWidget {
  const ExportPreflightCard({
    super.key,
    required this.hasTitle,
    required this.hasCover,
    required this.pendingCleanup,
    required this.pendingLarge,
    required this.complete,
    required this.onMetadata,
    required this.onCleanup,
    required this.onStructure,
    this.busy = false,
    this.error,
  });
  final bool hasTitle, hasCover, complete, busy;
  final int pendingCleanup, pendingLarge;
  final String? error;
  final VoidCallback onMetadata, onCleanup, onStructure;
  @override
  Widget build(BuildContext context) => WorkflowModule(
    key: const ValueKey('export-preflight'),
    icon: Icons.fact_check_outlined,
    title: '导出前检查',
    children: [
      _row(
        '书名：${hasTitle ? "已填写" : "未填写"} · 封面：${hasCover ? "已设置" : "可选"}',
        '编辑书籍',
        Icons.edit_outlined,
        onMetadata,
      ),
      _row(
        '超大章未确认 $pendingLarge 个',
        '检查结构',
        Icons.account_tree_outlined,
        onStructure,
      ),
      _row(
        complete
            ? '清理建议未确认 $pendingCleanup 条'
            : '正在核对清理建议 · 已知 $pendingCleanup 条',
        '复核清理',
        Icons.cleaning_services_outlined,
        onCleanup,
      ),
      if (error != null)
        Text(
          error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
    ],
  );
  Widget _row(
    String text,
    String actionLabel,
    IconData icon,
    VoidCallback action,
  ) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Row(
      children: [
        Expanded(child: Text(text)),
        const SizedBox(width: 8),
        ChoiceButton(
          label: actionLabel,
          icon: icon,
          selected: false,
          compact: true,
          minHeight: 40,
          onTap: busy ? null : action,
        ),
      ],
    ),
  );
}
