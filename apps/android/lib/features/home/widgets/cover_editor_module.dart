import 'package:material_ui/material_ui.dart';

import 'dart:typed_data';

import '../../../core/engine/cover_template.dart';
import '../cover_controller.dart';

/// Image selection, template setup, generation and preview in one visible module.
class CoverEditorModule extends StatelessWidget {
  const CoverEditorModule({
    super.key,
    required this.controller,
    required this.title,
    required this.author,
    this.sourceCoverBytes = const <int>[],
  });

  final CoverController controller;
  final String title;
  final String author;
  final List<int> sourceCoverBytes;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) {
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      final busy = controller.picking || controller.generating;
      final cover = controller.cover;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '选图片或直接生成模板封面；模板样式和配色可在这里调整。',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                onPressed: busy ? null : controller.pick,
                icon: controller.picking
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.photo_library_outlined),
                label: Text(controller.picking ? '正在选择…' : '选择图片'),
              ),
              FilledButton.tonalIcon(
                onPressed: busy
                    ? null
                    : () => controller.generateFromTemplate(
                        title: title,
                        author: author,
                      ),
                icon: controller.generating
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.auto_awesome_outlined),
                label: Text(controller.generating ? '正在绘制…' : '生成模板封面'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            key: const ValueKey('cover-template-style'),
            initialValue: controller.template.styleKey,
            decoration: const InputDecoration(labelText: '模板样式'),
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
            key: const ValueKey('cover-template-palette'),
            initialValue: controller.template.paletteKey,
            decoration: const InputDecoration(labelText: '模板配色'),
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
          if (cover == null && sourceCoverBytes.isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.memory(
                    Uint8List.fromList(sourceCoverBytes),
                    key: const ValueKey('source-cover-image'),
                    width: 64,
                    height: 86,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '原书封面\n未选择图片或生成模板时，导出将直接沿用原书封面。',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ] else if (cover == null) ...[
            const SizedBox(height: 10),
            Text(
              '尚未设置封面。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ] else ...[
            const SizedBox(height: 12),
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.memory(
                    cover.bytes,
                    width: 64,
                    height: 86,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '${cover.name}\n${cover.width} × ${cover.height}',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                TextButton(
                  onPressed: busy ? null : controller.clear,
                  child: const Text('移除'),
                ),
              ],
            ),
          ],
          if (controller.error != null) ...[
            const SizedBox(height: 8),
            Text(controller.error!, style: TextStyle(color: colors.error)),
          ],
        ],
      );
    },
  );
}
