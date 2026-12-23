import 'package:material_ui/material_ui.dart';

/// 底栏本身的磨砂玻璃底板：不实时模糊背景，用半透明渐变、顶部高光和描边模拟玻璃，
/// 拖动时不会因为每帧重算背景模糊而卡顿。
class WorkflowDockSurface extends StatelessWidget {
  const WorkflowDockSurface({
    super.key,
    required this.colors,
    required this.light,
    required this.radius,
  });

  final ColorScheme colors;
  final bool light;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: const [0, .45, 1],
          colors: light
              ? [
                  Colors.white.withValues(alpha: .96),
                  colors.surfaceContainerLowest.withValues(alpha: .90),
                  colors.surfaceContainerLow.withValues(alpha: .86),
                ]
              : [
                  colors.surfaceContainerHigh.withValues(alpha: .92),
                  colors.surfaceContainerLowest.withValues(alpha: .88),
                  colors.surfaceContainerLowest.withValues(alpha: .84),
                ],
        ),
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: light ? .55 : .4),
        ),
        boxShadow: [
          BoxShadow(
            color: colors.shadow.withValues(alpha: light ? .16 : .38),
            blurRadius: 26,
            offset: const Offset(0, 10),
            spreadRadius: -8,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0, .5, 1],
              colors: [
                Colors.white.withValues(alpha: light ? .30 : .07),
                Colors.white.withValues(alpha: 0),
                Colors.white.withValues(alpha: light ? .04 : .02),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 抬起的玻璃块：对称胶囊，拖动时沿运动方向拉长、垂直方向压扁（两端保持圆润），
/// 配半透明渐变、顶部镜面高光、内圈玻璃厚度高光、底部主色内发光和折射描边。
class WorkflowDockPillPainter extends CustomPainter {
  WorkflowDockPillPainter({
    required this.colors,
    required this.light,
    required this.lift,
    required this.flash,
  });

  final ColorScheme colors;
  final bool light;
  final double lift;
  final double flash;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect,
      Radius.circular(size.height / 2),
    );

    // 柔和投影：三层半透明胶囊叠出衰减，不用模糊滤镜，拖动时不触发首帧卡顿。
    final shadowAlpha = (light ? .035 : .065) * (.35 + .65 * lift);
    for (var i = 3; i >= 1; i--) {
      final grow = i * 1.5 + 1.5 * lift;
      final s = rect.inflate(grow).shift(Offset(0, 2.4 + 2.2 * lift));
      canvas.drawRRect(
        RRect.fromRectAndRadius(s, Radius.circular(s.height / 2)),
        Paint()..color = colors.shadow.withValues(alpha: shadowAlpha),
      );
    }

    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: const [0, .5, 1],
          colors: light
              ? [
                  Colors.white.withValues(alpha: .65),
                  colors.primary.withValues(alpha: .19 + .08 * lift),
                  Colors.white.withValues(alpha: .38),
                ]
              : [
                  Colors.white.withValues(alpha: .16 + .08 * lift),
                  colors.primary.withValues(alpha: .26 + .10 * lift),
                  Colors.white.withValues(alpha: .06),
                ],
        ).createShader(rect),
    );
    if (flash > 0.001) {
      canvas.drawRRect(
        rrect,
        Paint()
          ..color = Colors.white.withValues(alpha: (light ? .26 : .15) * flash),
      );
    }
    canvas.save();
    canvas.clipRRect(rrect);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: Alignment(-.48 + .35 * lift, -.96),
          radius: .92,
          colors: [
            Colors.white.withValues(
              alpha: (light ? .78 : .32) * (.48 + .52 * lift),
            ),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(rect),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [.35, 1],
          colors: [
            Colors.transparent,
            colors.primary.withValues(
              alpha: (light ? .12 : .2) * (.4 + .6 * lift),
            ),
          ],
        ).createShader(rect),
    );
    // 内圈玻璃厚度高光：上亮下淡。
    canvas.drawRRect(
      rrect.deflate(2.4),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(
              alpha: (light ? .65 : .28) * (.4 + .6 * lift),
            ),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(rect),
    );
    canvas.restore();
    canvas.drawRRect(
      rrect.deflate(.6),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: light ? .95 : .45),
            colors.primary.withValues(alpha: .26 + .16 * lift),
            Colors.white.withValues(alpha: light ? .4 : .12),
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant WorkflowDockPillPainter oldDelegate) =>
      oldDelegate.lift != lift ||
      oldDelegate.flash != flash ||
      oldDelegate.light != light ||
      oldDelegate.colors.primary != colors.primary ||
      oldDelegate.colors.shadow != colors.shadow;
}

class WorkflowDockItem extends StatelessWidget {
  const WorkflowDockItem({
    super.key,
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.index,
    required this.proximity,
    required this.lift,
    required this.selected,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final int index;

  /// 玻璃块与该入口重合的程度（0 到 1），随拖动连续变化。
  final double proximity;
  final double lift;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final t = proximity.clamp(0.0, 1.0);
    final eased = t * t * (3 - 2 * t);
    final iconColor = Color.lerp(
      colors.onSurfaceVariant,
      colors.primary,
      eased,
    );
    final labelColor = Color.lerp(
      colors.onSurfaceVariant.withValues(alpha: .78),
      colors.primary,
      eased,
    );
    final base = theme.textTheme.labelSmall ?? const TextStyle(fontSize: 11);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: KeyedSubtree(
        key: ValueKey('workflow-dock-$index'),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Transform.translate(
              offset: Offset(0, -2.0 * eased * lift),
              child: Transform.scale(
                scale: 1 + .20 * eased * lift,
                child: Icon(
                  eased > .5 ? selectedIcon : icon,
                  size: 24,
                  color: iconColor,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              style: base.copyWith(
                color: labelColor,
                fontSize: 11.5,
                // 字重固定，拖动时只变色，避免每帧重排文字造成卡顿。
                fontWeight: FontWeight.w600,
                height: 1.2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
