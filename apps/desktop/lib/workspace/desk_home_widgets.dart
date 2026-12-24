part of 'desk_home.dart';

/// Progress-driven loaded-workspace transition. Pure function of [progress]
/// (0 = 快速, 1 = 详细): dragging the slider to any position scrubs the bars,
/// frame and both pages directly to that position, and moving the thumb back
/// reverses everything immediately without waiting for timers or restarting
/// animations. Incoming page fades out last / floats in gently; once a page is
/// fully transparent it goes Offstage to avoid extra per-frame layout work.
/// Both pages keep one constant widget subtree so State is never recreated.
class _LoadedModeTransition extends StatelessWidget {
  const _LoadedModeTransition({
    required this.simple,
    required this.animate,
    required this.singleSurface,
    required this.progress,
    required this.detailed,
    required this.fast,
  });

  final bool simple;
  final bool animate;
  final bool singleSurface;
  final Animation<double> progress;
  final Widget detailed;
  final Widget fast;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return ClipRect(
      child: AnimatedBuilder(
        animation: progress,
        builder: (context, _) {
          final d = (animate && !reduce ? progress.value : (simple ? 0.0 : 1.0))
              .clamp(0.0, 1.0);
          // Mirror the two ramps. At the midpoint neither page disappears,
          // and only the middle part of a drag superimposes both layouts.
          double fade(double value) {
            final t = (value / .64).clamp(0.0, 1.0);
            return t * t * (2 - t);
          }

          Widget slot({required bool isFast, required Key slotKey}) {
            final t = d;
            final active = isFast ? simple : !simple;
            final opacity = singleSurface
                ? (active ? 1.0 : 0.0)
                : 1 - fade(isFast ? t : 1 - t);
            final offstage = singleSurface ? !active : opacity == 0;
            final interactive =
                !offstage &&
                (singleSurface ? active : (isFast ? d < .5 : d >= .5));
            return Positioned.fill(
              child: KeyedSubtree(
                key: slotKey,
                child: Offstage(
                  offstage: offstage,
                  child: ExcludeSemantics(
                    excluding: !interactive,
                    child: IgnorePointer(
                      ignoring: !interactive,
                      child: Transform.translate(
                        offset: Offset(
                          0,
                          singleSurface ? 0 : (isFast ? -5 : 5) * (1 - opacity),
                        ),
                        child: Opacity(
                          key: ValueKey(
                            'desk-mode-fade-${isFast ? 'fast' : 'detail'}',
                          ),
                          opacity: opacity.clamp(0.0, 1.0),
                          child: RepaintBoundary(
                            child: isFast ? fast : detailed,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          }

          return Stack(
            fit: StackFit.expand,
            children: [
              slot(
                isFast: false,
                slotKey: const ValueKey('desk-mode-slot-detail'),
              ),
              slot(
                isFast: true,
                slotKey: const ValueKey('desk-mode-slot-fast'),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Keeps the stateful, painter-heavy review tree from rebuilding when only
/// the mode slider changed. Real book/review/settings changes advance revision.
class _ModeStableReview extends StatefulWidget {
  const _ModeStableReview({required this.revision, required this.child});

  final int revision;
  final Widget child;

  @override
  State<_ModeStableReview> createState() => _ModeStableReviewState();
}

class _ModeStableReviewState extends State<_ModeStableReview> {
  late Widget _stableChild = widget.child;

  @override
  void didUpdateWidget(covariant _ModeStableReview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revision != widget.revision) {
      _stableChild = widget.child;
    }
  }

  @override
  Widget build(BuildContext context) => _stableChild;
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
    required this.onModeChanged,
    required this.onModePositionChanged,
    required this.onModeDraggingChanged,
    required this.engineConnected,
  });

  final _DeskView view;
  final ValueChanged<_DeskView> onView;
  final DesktopPreferences preferences;
  final VoidCallback onOpenSettings;
  final Future<void> Function() onToggleTheme;
  final ValueChanged<bool> onModeChanged;
  final ValueChanged<double> onModePositionChanged;
  final ValueChanged<bool> onModeDraggingChanged;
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
          ModeSwitchSlider(
            simple: preferences.simpleMode,
            onChanged: onModeChanged,
            onPositionChanged: onModePositionChanged,
            onDraggingChanged: onModeDraggingChanged,
            width: 156,
            height: 36,
            fontSize: 13,
            trackVerticalInset: 2,
            thumbVerticalInset: 4,
            optionPadding: const EdgeInsets.symmetric(
              horizontal: 8,
              vertical: 2,
            ),
            trackColor: palette.card,
            thumbColor: palette.cinnabar,
            selectedTextColor: palette.onAccent,
            unselectedTextColor: palette.inkSoft,
            borderColor: palette.line,
            fontFamily: DeskType.sans,
            fontFamilyFallback: DeskType.fallback,
            simpleKey: const ValueKey('mode-simple'),
            detailedKey: const ValueKey('mode-detailed'),
            thumbKey: const ValueKey('mode-thumb'),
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

class _WelcomePanel extends StatelessWidget {
  const _WelcomePanel({
    required this.simple,
    required this.style,
    required this.dragging,
    required this.choosing,
    required this.onChoose,
    this.onRecover,
    this.hasRecoverableSession = false,
  });
  final bool simple, dragging, choosing, hasRecoverableSession;
  final AppThemeStyle style;
  final VoidCallback onChoose;
  final VoidCallback? onRecover;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final title = dragging ? '松开鼠标，导入书稿' : '把书稿拖到这里';
    final subtitle = simple ? '自动分章、清理正文，确认后就能导出' : '逐章核对目录和正文，再调整排版';

    return LayoutBuilder(
      builder: (context, outer) {
        final margin = outer.maxWidth < 620 ? 12.0 : 18.0;
        final width = math
            .min(1200.0, outer.maxWidth - margin * 2)
            .clamp(0.0, double.infinity)
            .toDouble();
        final height = math.max(0.0, outer.maxHeight - 18).toDouble();
        return Padding(
          padding: EdgeInsets.fromLTRB(margin, 10, margin, 8),
          child: Center(
            child: SizedBox(
              width: width,
              height: height,
              child: Column(
                children: [
                  Expanded(
                    child: Material(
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
                        child: Semantics(
                          button: true,
                          label: '选择书稿文件，支持 TXT、EPUB 和 DOCX',
                          child: KeyedSubtree(
                            key: const ValueKey('welcome-pick-button'),
                            child: InkWell(
                              key: const ValueKey('welcome-drop-area'),
                              mouseCursor: choosing
                                  ? SystemMouseCursors.progress
                                  : SystemMouseCursors.click,
                              onTap: choosing ? null : onChoose,
                              child: ColoredBox(
                                color: dragging
                                    ? palette.cinnabar.withValues(alpha: .055)
                                    : Colors.transparent,
                                child: Center(
                                  child: SingleChildScrollView(
                                    primary: false,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 8,
                                    ),
                                    child: Column(
                                      key: const ValueKey('welcome-pick-card'),
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        ThemePrint(style, width: 240),
                                        const SizedBox(height: 18),
                                        Text(
                                          title,
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontFamily: DeskType.serif,
                                            fontSize: 26,
                                            letterSpacing: 1.4,
                                            fontWeight: FontWeight.w600,
                                            color: palette.ink,
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                        Text(
                                          subtitle,
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 15,
                                            color: palette.inkSoft,
                                          ),
                                        ),
                                        const SizedBox(height: 24),
                                        const SizedBox(height: 18),
                                        Wrap(
                                          alignment: WrapAlignment.center,
                                          spacing: 10,
                                          runSpacing: 8,
                                          children: [
                                            for (final format in [
                                              'TXT',
                                              'EPUB',
                                              'DOCX',
                                            ])
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 14,
                                                      vertical: 7,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: palette.cinnabarWash,
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        999,
                                                      ),
                                                  border: Border.all(
                                                    color: palette.cinnabar
                                                        .withValues(alpha: .28),
                                                  ),
                                                ),
                                                child: Text(
                                                  format,
                                                  style: TextStyle(
                                                    fontSize: DeskType.label,
                                                    fontWeight: FontWeight.w700,
                                                    letterSpacing: .6,
                                                    color: palette.cinnabar,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                        if (hasRecoverableSession) ...[
                                          const SizedBox(height: 12),
                                          OutlinedButton.icon(
                                            key: const ValueKey(
                                              'welcome-recover-button',
                                            ),
                                            onPressed: onRecover,
                                            icon: const Icon(
                                              Icons.history_rounded,
                                              size: 15,
                                            ),
                                            label: const Text('恢复上次工作流程'),
                                            style: OutlinedButton.styleFrom(
                                              minimumSize: const Size(0, 32),
                                              foregroundColor: palette.inkSoft,
                                              side: BorderSide(
                                                color: palette.line,
                                              ),
                                              textStyle: const TextStyle(
                                                fontSize: DeskType.caption,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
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
