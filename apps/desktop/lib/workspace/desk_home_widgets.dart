part of 'desk_home.dart';

class _ModeFade extends StatefulWidget {
  const _ModeFade({required this.simple, required this.child});

  final bool simple;
  final Widget child;

  @override
  State<_ModeFade> createState() => _ModeFadeState();
}

class _ModeFadeState extends State<_ModeFade>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 310),
    value: 1,
  );
  late final Animation<double> _curve = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );

  @override
  void didUpdateWidget(covariant _ModeFade oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.simple != widget.simple) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    final direction = widget.simple ? -1.0 : 1.0;
    return ClipRect(
      child: FadeTransition(
        opacity: Tween<double>(begin: .22, end: 1).animate(_curve),
        child: SlideTransition(
          position: Tween<Offset>(
            begin: Offset(direction * .055, 0),
            end: Offset.zero,
          ).animate(_curve),
          child: ScaleTransition(
            alignment: widget.simple
                ? Alignment.centerLeft
                : Alignment.centerRight,
            scale: Tween<double>(begin: .975, end: 1).animate(_curve),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

class _OpenBookIntent extends Intent {
  const _OpenBookIntent();
}

class _OpenSettingsIntent extends Intent {
  const _OpenSettingsIntent();
}

class _DeskTopBar extends StatelessWidget {
  const _DeskTopBar({
    required this.view,
    required this.onView,
    required this.preferences,
    required this.onOpenSettings,
    required this.onToggleTheme,
    required this.onToggleMode,
    required this.engineConnected,
  });

  final _DeskView view;
  final ValueChanged<_DeskView> onView;
  final DesktopPreferences preferences;
  final VoidCallback onOpenSettings;
  final Future<void> Function() onToggleTheme;
  final VoidCallback onToggleMode;
  final bool engineConnected;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final compact =
        MediaQuery.sizeOf(context).width <
        790 * MediaQuery.textScalerOf(context).scale(14) / 14;
    final themeIcon = switch (preferences.themeMode) {
      DeskThemeMode.light => Icons.light_mode_outlined,
      DeskThemeMode.dark => Icons.dark_mode_outlined,
      DeskThemeMode.system => Icons.brightness_auto_outlined,
    };
    final themeTip = switch (preferences.themeMode) {
      DeskThemeMode.light => '当前浅色，点击切换深色',
      DeskThemeMode.dark => '当前深色，点击切换浅色',
      DeskThemeMode.system => '跟随系统深浅色，点击切换',
    };
    return Container(
      height: 50,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [palette.headerTop, palette.headerBottom],
        ),
        border: Border(bottom: BorderSide(color: palette.lineSoft)),
      ),
      child: Row(
        children: [
          Semantics(
            button: true,
            label: '净书阁，返回转换',
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => onView(_DeskView.convert),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const DeskSeal(size: 34, glyph: '書'),
                    const SizedBox(width: 9),
                    Text(
                      '净书阁',
                      style: TextStyle(
                        fontFamily: DeskType.serif,
                        fontFamilyFallback: const ['SimSun'],
                        fontSize: DeskType.title,
                        fontWeight: FontWeight.w700,
                        letterSpacing: .8,
                        color: palette.ink,
                        decoration: TextDecoration.none,
                      ),
                    ),
                    if (!compact) ...[
                      const SizedBox(width: 12),
                      Text(
                        '去芜存菁，净字成书',
                        style: TextStyle(
                          fontSize: DeskType.caption,
                          color: palette.inkFaint,
                          letterSpacing: .6,
                          decoration: TextDecoration.none,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: palette.line),
                          color: palette.cardRaised.withValues(alpha: .45),
                        ),
                        child: Text(
                          'v$kAppVersion',
                          style: TextStyle(
                            fontSize: DeskType.caption,
                            color: palette.inkFaint,
                            fontFamily: DeskType.sans,
                            fontFamilyFallback: DeskType.fallback,
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const Spacer(),
          if (!engineConnected)
            Tooltip(
              message: 'Rust 引擎未连接',
              child: Container(
                width: 6,
                height: 6,
                margin: const EdgeInsets.only(right: 10),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: palette.cinnabar,
                ),
              ),
            ),
          _ModeSwitch(
            simple: preferences.simpleMode,
            onChanged: (_) => onToggleMode(),
          ),
          const SizedBox(width: 8),
          _RoundIconButton(
            tooltip: '设置',
            icon: Icons.tune_rounded,
            onPressed: onOpenSettings,
          ),
          const SizedBox(width: 8),
          _RoundIconButton(
            tooltip: themeTip,
            icon: themeIcon,
            onPressed: () => onToggleTheme(),
          ),
          const SizedBox(width: 14),
          _NavButton(
            label: '转换',
            selected: view == _DeskView.convert,
            onTap: () => onView(_DeskView.convert),
          ),
          const SizedBox(width: 4),
          _NavButton(
            label: '历史记录',
            selected: view == _DeskView.history,
            onTap: () => onView(_DeskView.history),
          ),
          const SizedBox(width: 4),
          _NavButton(
            label: '关于',
            selected: view == _DeskView.about,
            onTap: () => onView(_DeskView.about),
          ),
        ],
      ),
    );
  }
}

class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 17),
      style: IconButton.styleFrom(
        fixedSize: const Size(34, 34),
        padding: EdgeInsets.zero,
        backgroundColor: palette.card.withValues(alpha: .55),
        foregroundColor: palette.inkSoft,
        shape: CircleBorder(side: BorderSide(color: palette.line)),
      ),
    );
  }
}

class _ModeSwitch extends StatelessWidget {
  const _ModeSwitch({required this.simple, required this.onChanged});

  final bool simple;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Tooltip(
      message: simple ? '当前为简单模式：放入书稿，自动整理后直接导出' : '当前为详细模式：逐步核对清理、排版与导出',
      child: Container(
        height: 34,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: palette.card.withValues(alpha: .55),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: palette.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _ModeOption(
              key: const ValueKey('mode-simple'),
              label: '简单',
              selected: simple,
              onTap: simple ? null : () => onChanged(true),
            ),
            _ModeOption(
              key: const ValueKey('mode-detailed'),
              label: '详细',
              selected: !simple,
              onTap: simple ? () => onChanged(false) : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeOption extends StatelessWidget {
  const _ModeOption({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? palette.cinnabarWash : Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 13),
            alignment: Alignment.center,
            child: Text(
              label,
              style: TextStyle(
                fontSize: DeskType.label,
                height: 1.2,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? palette.cinnabar : palette.inkSoft,
                fontFamily: DeskType.sans,
                fontFamilyFallback: DeskType.fallback,
                decoration: TextDecoration.none,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 32),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        foregroundColor: selected ? palette.cinnabar : palette.inkSoft,
        backgroundColor: selected ? palette.cinnabarWash : Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: const TextStyle(
          fontFamily: DeskType.sans,
          fontFamilyFallback: DeskType.fallback,
          fontSize: DeskType.label,
          fontWeight: FontWeight.w600,
        ),
      ),
      child: Text(label),
    );
  }
}

class _DeskStepper extends StatelessWidget {
  const _DeskStepper({required this.step, required this.ready, this.onSelect});

  final int step;
  final bool ready;
  final ValueChanged<int>? onSelect;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox(
              width: math.max(
                300 +
                    20 * MediaQuery.textScalerOf(context).scale(DeskType.label),
                math.min(1100.0, MediaQuery.sizeOf(context).width - 90),
              ),
              child: Row(
                children: [
                  for (var i = 0; i < _stepLabels.length; i++) ...[
                    if (i > 0)
                      Expanded(
                        child: Container(
                          height: 1,
                          margin: const EdgeInsets.symmetric(horizontal: 9),
                          color: i <= step && ready
                              ? palette.jade
                              : palette.line,
                        ),
                      ),
                    _StepNode(
                      key: ValueKey('workflow-step-${i + 1}'),
                      index: i,
                      label: _stepLabels[i],
                      active: i == step,
                      done: ready && i < step,
                      enabled:
                          onSelect != null && (i == 0 || ready || i == step),
                      onTap: () => onSelect?.call(i),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StepNode extends StatelessWidget {
  const _StepNode({
    super.key,
    required this.index,
    required this.label,
    required this.active,
    required this.done,
    required this.enabled,
    required this.onTap,
  });

  final int index;
  final String label;
  final bool active;
  final bool done;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final circleColor = active
        ? palette.cinnabar
        : done
        ? palette.jade
        : Colors.transparent;
    final textColor = active
        ? palette.ink
        : enabled
        ? palette.inkFaint
        : palette.inkFaint.withValues(alpha: .55);
    return Semantics(
      button: true,
      selected: active,
      enabled: enabled,
      label: '第 ${index + 1} 步，$label',
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: enabled ? onTap : null,
        child: AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 180),
          decoration: BoxDecoration(
            color: active
                ? palette.cinnabar.withValues(alpha: .105)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(22),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: circleColor,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: active
                        ? palette.cinnabar
                        : done
                        ? palette.jade
                        : palette.inkFaint.withValues(
                            alpha: enabled ? .55 : .3,
                          ),
                    width: 1,
                  ),
                ),
                child: Text(
                  _stepNumerals[index],
                  style: TextStyle(
                    fontFamily: DeskType.serif,
                    fontFamilyFallback: const ['SimSun'],
                    fontSize: DeskType.caption,
                    height: 1,
                    fontWeight: FontWeight.w600,
                    color: active || done ? palette.onAccent : palette.inkFaint,
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
              const SizedBox(width: 5),
              Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: DeskType.label,
                  height: 1.2,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                  color: active ? palette.cinnabar : textColor,
                  fontFamily: DeskType.sans,
                  fontFamilyFallback: DeskType.fallback,
                  decoration: TextDecoration.none,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DeskFooter extends StatelessWidget {
  const _DeskFooter({
    required this.step,
    required this.canGoBack,
    required this.onBack,
    required this.nextLabel,
    required this.onNext,
  });

  final int step;
  final bool canGoBack;
  final VoidCallback? onBack;
  final String nextLabel;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final size = MediaQuery.sizeOf(context);
    final margin = DeskGrid.gutter(size.width);
    final actionWidth = nextLabel.length > 3 ? 148.0 : 116.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        margin,
        0,
        margin,
        size.height < 720 ? 8 : 14,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: DeskGrid.width),
        child: DeskCard(
          key: const ValueKey('workflow-actions'),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            children: [
              SizedBox(
                width: actionWidth,
                height: 38,
                child: OutlinedButton(
                  onPressed: canGoBack ? onBack : null,
                  style: OutlinedButton.styleFrom(
                    padding: EdgeInsets.zero,
                    backgroundColor: palette.card.withValues(alpha: .35),
                  ),
                  child: const Text('上一步'),
                ),
              ),
              Expanded(
                child: Center(
                  child: Text(
                    '第 ${step + 1} 步 / 共 6 步',
                    style: TextStyle(
                      fontSize: DeskType.label,
                      color: palette.inkSoft,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: actionWidth,
                height: 38,
                child: FilledButton(
                  onPressed: onNext,
                  style: FilledButton.styleFrom(padding: EdgeInsets.zero),
                  child: Text(nextLabel),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FormatChip extends StatelessWidget {
  const _FormatChip({
    required this.letter,
    required this.name,
    required this.note,
  });

  final String letter;
  final String name;
  final String note;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: palette.cardRaised.withValues(alpha: palette.isDark ? .6 : .78),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: palette.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 19,
            height: 19,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: palette.cinnabar.withValues(alpha: .55),
              ),
            ),
            child: Text(
              letter,
              style: TextStyle(
                fontSize: DeskType.caption,
                fontWeight: FontWeight.w700,
                color: palette.cinnabar,
                height: 1,
                decoration: TextDecoration.none,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            name,
            style: TextStyle(
              fontSize: DeskType.caption,
              fontWeight: FontWeight.w600,
              color: palette.inkSoft,
              decoration: TextDecoration.none,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            note,
            style: TextStyle(
              fontSize: DeskType.caption,
              color: palette.inkFaint,
              decoration: TextDecoration.none,
            ),
          ),
        ],
      ),
    );
  }
}

/// Keep the same frame and manuscript centre when the mode slides sideways.
/// The detailed controls live inside the margins rather than shifting the book.
class _WelcomePanel extends StatelessWidget {
  const _WelcomePanel({
    required this.simple,
    required this.dragging,
    required this.choosing,
    required this.onChoose,
    this.onRecover,
  });
  final bool simple, dragging, choosing;
  final VoidCallback onChoose;
  final VoidCallback? onRecover;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final margin = MediaQuery.sizeOf(context).width < 620 ? 12.0 : 18.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(margin, 10, margin, 8),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: LayoutBuilder(
            builder: (context, box) {
              final tight = box.maxHeight < 430;
              final title = dragging
                  ? '松开导入'
                  : simple
                  ? '拖入书稿或点击选择'
                  : '把 TXT、EPUB 或 DOCX 拖到这里';
              final hint = choosing
                  ? '正在打开文件选择器…'
                  : simple
                  ? '仅在本机处理'
                  : '点击框内任意位置选书 · 仅在本机处理';
              return Material(
                color: palette.card.withValues(
                  alpha: palette.isDark ? .12 : .20,
                ),
                borderRadius: BorderRadius.circular(16),
                clipBehavior: Clip.antiAlias,
                child: CustomPaint(
                  foregroundPainter: _DashedBorderPainter(
                    color: dragging
                        ? palette.cinnabar
                        : palette.inkFaint.withValues(alpha: .48),
                    radius: 16,
                    dashed: true,
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Semantics(
                        button: true,
                        label: '选择书稿文件，支持 TXT、EPUB 和 DOCX',
                        child: InkWell(
                          mouseCursor: choosing
                              ? SystemMouseCursors.progress
                              : SystemMouseCursors.click,
                          onTap: choosing ? null : onChoose,
                          child: ColoredBox(
                            color: dragging
                                ? palette.cinnabar.withValues(alpha: .055)
                                : Colors.transparent,
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                vertical: simple ? 0 : 56,
                              ),
                              child: Center(
                                child: SingleChildScrollView(
                                  primary: false,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 8,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        dragging ? '放' : '卷',
                                        style: TextStyle(
                                          fontFamily: DeskType.kai,
                                          fontFamilyFallback: const ['KaiTi'],
                                          fontSize: tight ? 40 : 56,
                                          height: 1.1,
                                          fontWeight: FontWeight.w600,
                                          color: palette.cinnabar,
                                        ),
                                      ),
                                      SizedBox(height: tight ? 4 : 10),
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          title,
                                          style: TextStyle(
                                            fontFamily: DeskType.serif,
                                            fontFamilyFallback: const [
                                              'SimSun',
                                            ],
                                            fontSize: DeskType.title,
                                            height: 1.35,
                                            fontWeight: FontWeight.w600,
                                            color: palette.ink,
                                          ),
                                        ),
                                      ),
                                      SizedBox(height: tight ? 5 : 8),
                                      Text(
                                        hint,
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: DeskType.label,
                                          color: palette.inkFaint,
                                        ),
                                      ),
                                      SizedBox(height: tight ? 10 : 16),
                                      const Wrap(
                                        alignment: WrapAlignment.center,
                                        spacing: 9,
                                        runSpacing: 8,
                                        children: [
                                          _FormatChip(
                                            letter: 'T',
                                            name: 'TXT',
                                            note: '自动认编码',
                                          ),
                                          _FormatChip(
                                            letter: 'E',
                                            name: 'EPUB',
                                            note: '提取文字',
                                          ),
                                          _FormatChip(
                                            letter: 'D',
                                            name: 'DOCX',
                                            note: '提取文字',
                                          ),
                                        ],
                                      ),
                                      SizedBox(height: tight ? 8 : 14),
                                      Text(
                                        simple ? '自动清理 · 自动分卷' : '逐条复核 · 自定排版',
                                        style: TextStyle(
                                          fontSize: DeskType.caption,
                                          letterSpacing: .4,
                                          color: palette.inkSoft,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (!simple) ...[
                        const Positioned(
                          top: 6,
                          left: 4,
                          right: 4,
                          child: IgnorePointer(
                            child: _DeskStepper(step: 0, ready: false),
                          ),
                        ),
                        Positioned(
                          bottom: 8,
                          left: 16,
                          right: 16,
                          child: Row(
                            children: [
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: onRecover == null
                                      ? null
                                      : TextButton(
                                          onPressed: onRecover,
                                          child: const Text(
                                            '恢复上次工作流程',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                ),
                              ),
                              IgnorePointer(
                                child: Text(
                                  '第 1 步 / 共 6 步',
                                  style: TextStyle(
                                    color: palette.inkFaint,
                                    fontSize: DeskType.label,
                                  ),
                                ),
                              ),
                              const Spacer(),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _LoadedPanel extends StatelessWidget {
  const _LoadedPanel({
    required this.book,
    required this.state,
    required this.dragging,
    required this.choosing,
    required this.onChoose,
  });

  final XFile book;
  final BookInspectionState state;
  final bool dragging;
  final bool choosing;
  final VoidCallback onChoose;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final inspection = state.inspection;
    final outline = inspection?.outline;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: DeskGrid.width),
        child: SingleChildScrollView(
          child: DeskCard(
            padding: DeskGrid.panel,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DeskSectionTitle(
                  '已载入',
                  note: '书稿只在本机处理',
                  compact: true,
                  trailing: TextButton(
                    onPressed: choosing ? null : onChoose,
                    child: Text(choosing ? '正在打开…' : '更换书稿'),
                  ),
                ),
                DeskGrid.titleGap,
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const DeskSeal(size: 34, glyph: '卷'),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Tooltip(
                            message: book.name,
                            child: Text(
                              book.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: DeskType.serif,
                                fontFamilyFallback: const ['SimSun'],
                                fontSize: DeskType.section,
                                fontWeight: FontWeight.w600,
                                color: palette.ink,
                                decoration: TextDecoration.none,
                              ),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            state.status == BookInspectionStatus.loading
                                ? '正在本机检查书稿…'
                                : state.status == BookInspectionStatus.ready
                                ? '检查完成，可以进入章节分卷。'
                                : '尚不能进入后续步骤。',
                            style: TextStyle(
                              fontSize: DeskType.label,
                              color: palette.inkFaint,
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (state.status == BookInspectionStatus.loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 22),
                    child: Center(
                      child: DeskLoadingIndicator(
                        title: '正在检查书稿',
                        detail: '读取目录与书目信息。',
                      ),
                    ),
                  )
                else if (inspection == null)
                  DeskNotice(
                    state.message ?? '未能读取书稿详情，请重新选择文件。',
                    kind: state.status == BookInspectionStatus.failed
                        ? DeskNoticeKind.error
                        : DeskNoticeKind.warning,
                  )
                else ...[
                  _BookStats(inspection: inspection),
                  if (inspection.nulCharacterCount > 0) ...[
                    const SizedBox(height: 8),
                    DeskNotice(
                      '发现 ${inspection.nulCharacterCount} 个空字符，已计入字符数。原文未改写，请核查编码或是否混入控制字符。',
                      kind: DeskNoticeKind.warning,
                    ),
                  ],
                  if (outline == null) ...[
                    const SizedBox(height: 8),
                    const DeskNotice(
                      '未能确认卷章目录。仍可在下一步查看候选诊断，或先更换书稿。',
                      kind: DeskNoticeKind.warning,
                    ),
                  ],
                ],
                const SizedBox(height: 10),
                Text(
                  state.status == BookInspectionStatus.ready
                      ? '点击右下角「下一步」核对章节与分卷。'
                      : '书稿解析暂不可用，可重新选择其他文件。',
                  style: TextStyle(
                    fontSize: DeskType.caption,
                    height: 1.5,
                    color: palette.inkFaint,
                    decoration: TextDecoration.none,
                  ),
                ),
                const SizedBox(height: 8),
                _ReplaceDropZone(
                  dragging: dragging,
                  choosing: choosing,
                  onChoose: onChoose,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Keeps the first-step drop gesture visible after a book is already loaded.
///
/// The root [DropTarget] accepts a drop anywhere in the window; this compact
/// dashed area explains that ability and doubles as the usual click-to-choose
/// entry point.
class _ReplaceDropZone extends StatelessWidget {
  const _ReplaceDropZone({
    required this.dragging,
    required this.choosing,
    required this.onChoose,
  });

  final bool dragging;
  final bool choosing;
  final VoidCallback onChoose;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final active = dragging;
    final accent = palette.cinnabar;
    final border = active
        ? accent
        : palette.inkFaint.withValues(alpha: palette.isDark ? .58 : .50);
    final surface = active
        ? accent.withValues(alpha: .075)
        : palette.paperDeep.withValues(alpha: palette.isDark ? .30 : .36);
    final title = active
        ? '松开即可更换这本书'
        : choosing
        ? '正在打开文件选择器…'
        : '把新书稿拖到这里更换';
    final note = active
        ? '松开鼠标后载入新书稿；原有选择不会改写源稿。'
        : '支持 TXT、EPUB、DOCX；也可以点击这里选择文件。';
    return Semantics(
      button: true,
      enabled: !choosing,
      label: title,
      child: MouseRegion(
        cursor: choosing
            ? SystemMouseCursors.progress
            : SystemMouseCursors.click,
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: choosing ? null : onChoose,
            child: CustomPaint(
              foregroundPainter: _DashedBorderPainter(
                color: border,
                radius: 8,
                dashed: true,
              ),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.folder_open_outlined,
                      size: 20,
                      color: active ? accent : palette.jade,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: DeskType.label,
                              fontWeight: FontWeight.w600,
                              height: 1.35,
                              color: active ? accent : palette.inkSoft,
                              decoration: TextDecoration.none,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            note,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: DeskType.caption,
                              height: 1.4,
                              color: palette.inkFaint,
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!choosing)
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 17,
                        color: active ? accent : palette.inkFaint,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BookStats extends StatelessWidget {
  const _BookStats({required this.inspection});

  final BookInspection inspection;

  @override
  Widget build(BuildContext context) {
    final outline = inspection.outline;
    final entries = <(String, String)>[
      ('编码', inspection.encoding),
      ('行数', _formatCount(inspection.lineCount)),
      ('卷数', '${outline?.volumeCount ?? 0}'),
      ('章节数', '${outline?.chapterCount ?? 0}'),
      ('字符数', formatWordCount(inspection.characterCount)),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final columns = box.maxWidth >= 600
            ? 5
            : box.maxWidth >= 380
            ? 3
            : 2;
        final width = (box.maxWidth - (columns - 1) * 7) / columns - .01;
        return Wrap(
          spacing: 7,
          runSpacing: 7,
          children: [
            for (final (label, value) in entries)
              SizedBox(
                width: width,
                child: _BookStatTile(label: label, value: value),
              ),
          ],
        );
      },
    );
  }
}

class _BookStatTile extends StatelessWidget {
  const _BookStatTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      constraints: const BoxConstraints(minHeight: 55),
      padding: const EdgeInsets.fromLTRB(10, 7, 8, 7),
      decoration: BoxDecoration(
        color: palette.cardSoft.withValues(alpha: palette.isDark ? .5 : .9),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: palette.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: DeskType.caption,
              height: 1.2,
              color: palette.inkFaint,
              decoration: TextDecoration.none,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: DeskType.serif,
              fontFamilyFallback: const ['SimSun'],
              fontSize: DeskType.section,
              height: 1.2,
              fontWeight: FontWeight.w600,
              color: palette.ink,
              decoration: TextDecoration.none,
            ),
          ),
        ],
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({
    required this.color,
    required this.radius,
    required this.dashed,
  });

  final Color color;
  final double radius;
  final bool dashed;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final border = RRect.fromRectAndRadius(
      rect.deflate(.5),
      Radius.circular(radius),
    );
    final path = Path()..addRRect(border);
    if (!dashed) {
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
      return;
    }
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        canvas.drawPath(
          metric.extractPath(distance, math.min(metric.length, distance + 7)),
          paint,
        );
        distance += 13;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorderPainter oldDelegate) =>
      color != oldDelegate.color ||
      radius != oldDelegate.radius ||
      dashed != oldDelegate.dashed;
}

String _formatCount(int value) {
  final text = value.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    if (i > 0 && (text.length - i) % 3 == 0) buffer.write(',');
    buffer.write(text[i]);
  }
  return buffer.toString();
}
