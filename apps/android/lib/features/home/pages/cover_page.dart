import 'package:material_ui/material_ui.dart';

import '../../../core/engine/cover_image.dart';
import '../../../core/engine/cover_template.dart';
import '../cover_controller.dart';

/// 封面页：直接选择本地图片，或用共享模板生成封面。
class CoverPage extends StatefulWidget {
  const CoverPage({
    super.key,
    required this.controller,
    required this.onGenerateTemplate,
  });

  final CoverController controller;
  final VoidCallback onGenerateTemplate;

  @override
  State<CoverPage> createState() => _CoverPageState();
}

class _CoverPageState extends State<CoverPage> {
  bool _templateMode = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final controller = widget.controller;
    return Scaffold(
      key: const ValueKey('cover-page'),
      appBar: AppBar(title: const Text('封面')),
      body: AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          final busy = controller.picking || controller.generating;
          final cover = controller.cover;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(
                    value: false,
                    icon: Icon(Icons.image_outlined),
                    label: Text('选择图片'),
                  ),
                  ButtonSegment(
                    value: true,
                    icon: Icon(Icons.auto_awesome_outlined),
                    label: Text('模板生成'),
                  ),
                ],
                selected: {_templateMode},
                onSelectionChanged: (value) =>
                    setState(() => _templateMode = value.first),
              ),
              const SizedBox(height: 14),
              Material(
                color: colors.surfaceContainerLow,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: BorderSide(
                    color: colors.outlineVariant.withValues(alpha: .8),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: _templateMode
                        ? _templateFields(controller, busy)
                        : _pickFields(controller, busy),
                  ),
                ),
              ),
              if (cover != null) ..._coverPreview(cover, controller, busy),
              if (controller.error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    controller.error!,
                    style: TextStyle(color: colors.error),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _pickFields(CoverController controller, bool busy) => [
    Text(
      '选择一张本地图片作为封面。TXT 导入时没有封面，可在这里补充；EPUB 会沿用原封面。',
      style: Theme.of(context).textTheme.bodyMedium
          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
    const SizedBox(height: 12),
    FilledButton.tonalIcon(
      onPressed: busy ? null : controller.pick,
      icon: controller.picking
          ? const SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.photo_library_outlined),
      label: Text(controller.picking ? '正在选择…' : '选择封面图片'),
    ),
  ];

  List<Widget> _templateFields(CoverController controller, bool busy) => [
    DropdownButtonFormField<String>(
      initialValue: controller.template.styleKey,
      decoration: const InputDecoration(labelText: '样式'),
      items: [
        for (final entry in coverTemplateStyles.entries)
          DropdownMenuItem(value: entry.key, child: Text(entry.value)),
      ],
      onChanged: busy
          ? null
          : (value) {
              if (value == null) return;
              controller.selectTemplate(
                controller.template.copyWith(styleKey: value),
              );
            },
    ),
    const SizedBox(height: 8),
    DropdownButtonFormField<String>(
      initialValue: controller.template.paletteKey,
      decoration: const InputDecoration(labelText: '配色'),
      items: [
        for (final entry in coverTemplatePalettes.entries)
          DropdownMenuItem(value: entry.key, child: Text(entry.value)),
      ],
      onChanged: busy
          ? null
          : (value) {
              if (value == null) return;
              controller.selectTemplate(
                controller.template.copyWith(paletteKey: value),
              );
            },
    ),
    const SizedBox(height: 10),
    const Text('模板沿用桌面端样式，使用系统默认字体绘制。'),
    const SizedBox(height: 10),
    FilledButton.tonalIcon(
      onPressed: busy ? null : widget.onGenerateTemplate,
      icon: busy
          ? const SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.auto_awesome_outlined),
      label: Text(controller.generating ? '正在绘制…' : '生成模板封面'),
    ),
  ];

  List<Widget> _coverPreview(
    CoverImage cover,
    CoverController controller,
    bool busy,
  ) => [
    const SizedBox(height: 14),
    Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: Theme.of(context).colorScheme.outlineVariant
              .withValues(alpha: .8),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.memory(
                cover.bytes,
                width: 72,
                height: 96,
                fit: BoxFit.cover,
                gaplessPlayback: true,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                '${cover.name}\n${cover.width}×${cover.height}',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            TextButton(
              onPressed: busy ? null : controller.clear,
              child: const Text('移除'),
            ),
          ],
        ),
      ),
    ),
  ];
}
