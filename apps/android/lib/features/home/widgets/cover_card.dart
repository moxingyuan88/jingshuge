import 'package:material_ui/material_ui.dart';

import '../../../core/engine/cover_image.dart';
import '../../../core/engine/cover_template.dart';
import '../cover_controller.dart';

/// Lets the reader attach a cover: pick an image or render a shared template.
class CoverCard extends StatefulWidget {
  const CoverCard({
    super.key,
    required this.controller,
    required this.onGenerateTemplate,
  });

  final CoverController controller;
  final VoidCallback onGenerateTemplate;

  @override
  State<CoverCard> createState() => _CoverCardState();
}

class _CoverCardState extends State<CoverCard> {
  bool _templateMode = false;

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final busy = controller.picking || controller.generating;
    final cover = controller.cover;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('封面', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('选择图片')),
                ButtonSegment(value: true, label: Text('模板生成')),
              ],
              selected: {_templateMode},
              onSelectionChanged: (value) =>
                  setState(() => _templateMode = value.first),
            ),
            const SizedBox(height: 12),
            if (_templateMode) ..._templateFields(controller, busy) else
              const Text('未选择封面。TXT 导入时没有封面，可在这里补充；EPUB 会沿用原封面。'),
            if (cover != null) ..._coverPreview(cover, controller, busy),
            if (controller.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  controller.error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    );
  }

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
    const SizedBox(height: 8),
    const Text('模板沿用桌面端样式，使用系统默认字体绘制。'),
    const SizedBox(height: 8),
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
    const SizedBox(height: 12),
    Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Image.memory(
            cover.bytes,
            width: 48,
            height: 64,
            fit: BoxFit.cover,
            gaplessPlayback: true,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            '${cover.name}\n${cover.width}×${cover.height}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        TextButton(
          onPressed: busy ? null : controller.clear,
          child: const Text('移除'),
        ),
      ],
    ),
  ];
}
