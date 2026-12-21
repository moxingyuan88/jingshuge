import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

/// 底部悬浮导航栏的一个入口。
class WorkflowDockTab {
  const WorkflowDockTab({
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

/// 圆角胶囊悬浮底栏，按 iOS 26 液态玻璃底栏的手感实现：
/// 按下（或长按）时选中玻璃块抬起、变宽变高并放大下面的图标；按住拖动时玻璃块
/// 1:1 跟着手指走，速度越快压得越扁越宽，停下时像果冻一样弹一下；松手后落到
/// 最近的步骤并沉回底栏。所有弹簧在固定 4ms 步长里积分，静止后自动停表。
class WorkflowDock extends StatefulWidget {
  const WorkflowDock({
    super.key,
    required this.controller,
    required this.currentIndex,
    required this.tabs,
    required this.onSelect,
  });

  final PageController controller;
  final int currentIndex;
  final List<WorkflowDockTab> tabs;
  final ValueChanged<int> onSelect;

  static const double _height = 68;
  static const double _radius = 34;

  @override
  State<WorkflowDock> createState() => _WorkflowDockState();
}

class _WorkflowDockState extends State<WorkflowDock>
    with SingleTickerProviderStateMixin {
  // 以下参数对照 iOS 26 底栏录屏调校（逻辑像素、秒）。
  static const double _followOmega = 27;
  static const double _followZeta = .7;
  static const double _endOmega = 80;
  static const double _endZeta = .5;
  static const double _endGive = 5;
  static const double _liftInOmega = 30;
  static const double _liftInZeta = .9;
  static const double _liftOutOmega = 40;
  static const double _liftOutZeta = 1;
  static const double _widenOmega = 14.8;
  static const double _widenZeta = 1;
  static const double _pressInOmega = 31.6;
  static const double _pressInZeta = .92;
  static const double _pressOutOmega = 26.5;
  static const double _pressOutZeta = .85;
  static const double _flatOmega = 50;
  static const double _tallOmega = 5;
  static const double _tallZeta = .7;

  /// 抬起后玻璃块最大增宽 / 增高的比例（略扁长，像玻璃透镜而不是圆片）。
  static const double _growX = .34;
  static const double _growY = .26;

  /// 开始压扁的玻璃块速度（逻辑像素 / 毫秒）。
  static const double _flatFrom = .06;
  static const double _flatTo = .3;

  /// 停下时果冻回弹的增高 / 收窄比例。
  static const double _tallGrow = .16;
  static const double _tallNarrow = .09;
  static const double _kick = 55;

  /// 按下时整条底栏鼓起的比例。
  static const double _pressScale = .05;

  static const double _liftDelay = .04;
  static const double _minLift = .16;
  static const double _landNear = 6;
  static const double _widenOutDelay = .06;
  static const double _flashIn = .03;
  static const double _flashOut = .12;
  static const double _step = .004;

  late final Ticker _ticker;
  final ValueNotifier<int> _repaint = ValueNotifier<int>(0);

  double _slotPx = 1;

  /// 玻璃块中心，单位是“格”（第 i 格中心为 i）。
  double _pos = 0;
  double _vel = 0;
  double _goal = 0;

  double _lift = 0;
  double _liftVel = 0;
  double _liftGoal = 0;
  bool _liftArmed = false;
  double _liftDelayLeft = 0;

  double _widen = 0;
  double _widenVel = 0;
  double _widenGoal = 0;
  double _widenDelayLeft = 0;

  double _press = 0;
  double _pressVel = 0;
  double _pressGoal = 0;

  double _flat = 0;
  double _flatVel = 0;

  double _tall = 0;
  double _tallVel = 0;

  double _flash = 0;
  double _flashTime = 0;
  double _pressElapsed = 0;

  bool _pressed = false;
  bool _dragging = false;
  bool _landing = false;

  double _dragAnchorX = 0;
  double _dragAnchorPos = 0;
  int _previewIndex = 0;
  double _prevSpeed = 0;
  double _kickCooldown = 0;
  Duration _lastElapsed = Duration.zero;

  @override
  void initState() {
    super.initState();
    _pos = widget.currentIndex.toDouble();
    _goal = _pos;
    _previewIndex = widget.currentIndex;
    _ticker = createTicker(_onTick);
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant WorkflowDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }
    if (!_pressed &&
        !_dragging &&
        !_landing &&
        widget.currentIndex != oldWidget.currentIndex) {
      _previewIndex = widget.currentIndex;
      if (_controllerPage == null) {
        _pos = widget.currentIndex.toDouble();
        _goal = _pos;
        _vel = 0;
        _repaint.value++;
      }
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  double? get _controllerPage {
    final controller = widget.controller;
    if (!controller.hasClients) return null;
    final position = controller.position;
    if (!position.haveDimensions) return null;
    return controller.page;
  }

  void _onControllerChanged() {
    if (!mounted || _pressed || _dragging) return;
    final controller = widget.controller;
    final page = _controllerPage;
    if (page == null) return;
    if (_landing) {
      // 页面被手指接管滑动时取消落位，改为直接跟随页面，避免胶囊和页面错位。
      if (controller.position.userScrollDirection == ScrollDirection.idle) {
        return;
      }
      _landing = false;
      _liftDelayLeft = 0;
      _pressGoal = 0;
      _liftGoal = 0;
      _widenGoal = 0;
      _widenDelayLeft = _widenOutDelay;
      _ensureTicking();
    }
    final maxIndex = (widget.tabs.length - 1).toDouble();
    final clamped = page.clamp(0.0, maxIndex);
    _previewIndex = clamped.round().clamp(0, widget.tabs.length - 1);
    if ((clamped - _pos).abs() < 1e-4) return;
    _pos = clamped;
    _goal = clamped;
    _vel = 0;
    _repaint.value++;
  }

  void _ensureTicking() {
    if (_ticker.isActive) return;
    _lastElapsed = Duration.zero;
    _ticker.start();
  }

  void _onTick(Duration elapsed) {
    final raw = (elapsed - _lastElapsed).inMicroseconds / 1e6;
    _lastElapsed = elapsed;
    final dt = raw.clamp(0.0, 0.032);
    if (dt > 0) _advance(dt);
    if (_isSettled) {
      final page = _controllerPage;
      if (page != null && (page - _goal).abs() > 0.01) {
        // 页面最终停在了别处（例如落位途中被接管），胶囊对齐页面实际所在步骤。
        _goal = page.round().clamp(0, widget.tabs.length - 1).toDouble();
      }
      _landing = false;
      _liftArmed = false;
      _liftGoal = 0;
      _widenGoal = 0;
      _pressGoal = 0;
      _flash = 0;
      _pos = _goal;
      _previewIndex = _goal.round();
      _vel = 0;
      _lift = 0;
      _liftVel = 0;
      _widen = 0;
      _widenVel = 0;
      _press = 0;
      _pressVel = 0;
      _flat = 0;
      _flatVel = 0;
      _tall = 0;
      _tallVel = 0;
      _ticker.stop();
    }
    _repaint.value++;
  }

  bool get _motionSettled =>
      (_pos - _goal).abs() < 0.002 &&
      _vel.abs() < 0.02 &&
      _lift.abs() < 0.002 &&
      _liftVel.abs() < 0.02 &&
      _widen.abs() < 0.002 &&
      _widenVel.abs() < 0.02 &&
      _flat.abs() < 0.002 &&
      _flatVel.abs() < 0.02 &&
      _tall.abs() < 0.004 &&
      _tallVel.abs() < 0.04 &&
      _press.abs() < 0.002 &&
      _pressVel.abs() < 0.02;

  bool get _isSettled {
    if (_pressed || _dragging) return false;
    if (!_motionSettled) return false;
    if (_landing) {
      final page = _controllerPage;
      if (page != null && (page - _goal).abs() > 0.01 && _pressElapsed < 2.5) {
        return false;
      }
    }
    return true;
  }

  void _advance(double dt) {
    var remaining = dt;
    while (remaining > 1e-7) {
      final step = remaining > _step ? _step : remaining;
      _substep(step);
      remaining -= step;
    }
  }

  void _substep(double dt) {
    _pressElapsed += dt;
    _kickCooldown = (_kickCooldown - dt).clamp(0.0, 1.0);
    if (_flash > 0) {
      _flashTime += dt;
      if (_flashTime <= _flashIn) {
        _flash = _flashTime / _flashIn;
      } else {
        _flash = (1 - (_flashTime - _flashIn) / _flashOut).clamp(0.0, 1.0);
      }
    }
    if (_liftDelayLeft > 0) {
      _liftDelayLeft -= dt;
      if (_liftDelayLeft <= 0) {
        _liftArmed = true;
        _liftGoal = 1;
        _widenGoal = 1;
        _widenDelayLeft = 0;
      }
    }
    if (_landing && !_dragging && _liftGoal == 1) {
      final near = ((_pos - _goal).abs() * _slotPx) < _landNear;
      if ((near && _pressElapsed >= _minLift) || _pressElapsed > 0.7) {
        _liftGoal = 0;
        _widenGoal = 0;
        _widenDelayLeft = _widenOutDelay;
      }
    }

    final maxIndex = (widget.tabs.length - 1).toDouble();
    var omega = _followOmega;
    var zeta = _followZeta;
    var target = _goal;
    if (_pos < 0 || _pos > maxIndex) {
      omega = _endOmega;
      zeta = _endZeta;
      target = _goal.clamp(0.0, maxIndex);
    }
    final p = _integrate(_pos, _vel, target, omega, zeta, dt);
    _pos = p.$1;
    _vel = p.$2;

    if (_liftArmed) {
      final up = _liftGoal > _lift;
      final l = _integrate(
        _lift,
        _liftVel,
        _liftGoal,
        up ? _liftInOmega : _liftOutOmega,
        up ? _liftInZeta : _liftOutZeta,
        dt,
      );
      _lift = l.$1.clamp(0.0, 1.25);
      _liftVel = l.$2;
    }
    if (_widenDelayLeft > 0) {
      _widenDelayLeft -= dt;
    } else {
      final w = _integrate(
        _widen,
        _widenVel,
        _widenGoal,
        _widenOmega,
        _widenZeta,
        dt,
      );
      _widen = w.$1.clamp(0.0, 1.2);
      _widenVel = w.$2;
    }
    final pressUp = _pressGoal > _press;
    final pr = _integrate(
      _press,
      _pressVel,
      _pressGoal,
      pressUp ? _pressInOmega : _pressOutOmega,
      pressUp ? _pressInZeta : _pressOutZeta,
      dt,
    );
    _press = pr.$1.clamp(0.0, 1.2);
    _pressVel = pr.$2;

    final speed = _vel.abs() * _slotPx / 1000.0;
    final flatTarget = _smoothstep(_flatFrom, _flatTo, speed);
    final f = _integrate(_flat, _flatVel, flatTarget, _flatOmega, 1.0, dt);
    _flat = f.$1.clamp(0.0, 1.0);
    _flatVel = f.$2;

    final t = _integrate(_tall, _tallVel, 0.0, _tallOmega, _tallZeta, dt);
    _tall = t.$1.clamp(-0.4, 1.6);
    _tallVel = t.$2;

    if (_dragging &&
        _kickCooldown <= 0 &&
        _prevSpeed > 0.07 &&
        speed < _prevSpeed * 0.6 &&
        speed < 0.12) {
      _tallVel += _kick * _prevSpeed;
      _kickCooldown = 0.3;
    }
    _prevSpeed = speed;
  }

  static (double, double) _integrate(
    double x,
    double v,
    double target,
    double omega,
    double zeta,
    double dt,
  ) {
    final a = -omega * omega * (x - target) - 2 * zeta * omega * v;
    v += a * dt;
    x += v * dt;
    return (x, v);
  }

  static double _smoothstep(double from, double to, double value) {
    final t = ((value - from) / (to - from)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  int get _currentIndex {
    final page = _controllerPage;
    return (page?.round() ?? widget.currentIndex).clamp(
      0,
      widget.tabs.length - 1,
    );
  }

  int _indexAt(double x) {
    final slot = _slotPx <= 0 ? 1.0 : _slotPx;
    return (x / slot).floor().clamp(0, widget.tabs.length - 1);
  }

  void _select(int index) {
    _previewIndex = index;
    widget.onSelect(index);
  }

  void _handleTapDown(TapDownDetails details) {
    _pressed = true;
    _dragging = false;
    _landing = false;
    _pressElapsed = 0;
    _liftArmed = false;
    _liftDelayLeft = _liftDelay;
    _pressGoal = 1;
    _flash = 0;
    _flashTime = 0;
    _kickCooldown = 0;
    _prevSpeed = 0;
    _previewIndex = _currentIndex;
    _ensureTicking();
  }

  void _handleTapUp(TapUpDetails details) {
    if (!_pressed || _dragging) return;
    _pressed = false;
    _pressGoal = 0;
    final target = _indexAt(details.localPosition.dx);
    _goal = target.toDouble();
    _landing = true;
    if (target != _previewIndex) {
      HapticFeedback.selectionClick();
      _select(target);
    }
    _ensureTicking();
  }

  void _handleTapCancel() {
    if (!_pressed || _dragging) return;
    _pressed = false;
    _pressGoal = 0;
    _goal = _pos.round().clamp(0, widget.tabs.length - 1).toDouble();
    _landing = true;
    _ensureTicking();
  }

  void _handleDragStart(DragStartDetails details) {
    _pressed = true;
    _dragging = true;
    _landing = false;
    _dragAnchorX = details.localPosition.dx;
    _dragAnchorPos = _pos;
    _prevSpeed = 0;
    _kickCooldown = 0;
    _previewIndex = _currentIndex;
    if (!_liftArmed) {
      // 快速甩动时点按的抬起延迟还没到，直接抬起玻璃块。
      _liftDelayLeft = 0;
      _liftArmed = true;
      _liftGoal = 1;
      _widenGoal = 1;
      _widenDelayLeft = 0;
      if (_flash <= 0) {
        _flash = 1;
        _flashTime = _flashIn;
      }
    }
    _pressGoal = 1;
    _ensureTicking();
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (!_dragging) return;
    final slot = _slotPx <= 0 ? 1.0 : _slotPx;
    final maxIndex = (widget.tabs.length - 1).toDouble();
    final give = _endGive / slot;
    final dx = details.localPosition.dx - _dragAnchorX;
    // 玻璃块跟着手指走：手指往哪拖，玻璃块就往哪去，和翻页的“往左滑看下一页”相反。
    _goal = (_dragAnchorPos + dx / slot).clamp(-give, maxIndex + give);
    final preview = _goal.round().clamp(0, widget.tabs.length - 1);
    if (preview != _previewIndex) {
      HapticFeedback.selectionClick();
      _select(preview);
    }
    _ensureTicking();
  }

  void _handleDragEnd(DragEndDetails details) {
    _endDrag(details.velocity.pixelsPerSecond.dx);
  }

  void _handleDragCancel() {
    _endDrag(0);
  }

  void _endDrag(double fingerVelocityPxPerSec) {
    if (!_dragging) return;
    _dragging = false;
    _pressed = false;
    _pressGoal = 0;
    final slot = _slotPx <= 0 ? 1.0 : _slotPx;
    final velocityTabs = fingerVelocityPxPerSec / slot;
    final predicted = _pos + velocityTabs * 0.05;
    final target = predicted.round().clamp(0, widget.tabs.length - 1);
    _goal = target.toDouble();
    _landing = true;
    final speed = _vel.abs() * slot / 1000.0;
    if (speed > 0.05) _tallVel += _kick * speed;
    if (target != _previewIndex) {
      HapticFeedback.selectionClick();
      _select(target);
    }
    _ensureTicking();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final light = theme.brightness == Brightness.light;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: _handleTapDown,
      onTapUp: _handleTapUp,
      onTapCancel: _handleTapCancel,
      onHorizontalDragStart: _handleDragStart,
      onHorizontalDragUpdate: _handleDragUpdate,
      onHorizontalDragEnd: _handleDragEnd,
      onHorizontalDragCancel: _handleDragCancel,
      child: SizedBox(
        height: WorkflowDock._height,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final slot = constraints.maxWidth / widget.tabs.length;
            _slotPx = slot;
            return AnimatedBuilder(
              animation: _repaint,
              builder: (context, _) {
                final baseW = slot - 10;
                final baseH = WorkflowDock._height - 10;
                final lift = _lift.clamp(0.0, 1.0);
                final flat = _flat.clamp(0.0, 1.0);
                // 离最近一格越远，玻璃块越像被两格之间的液体拉住，拉得更长。
                final offset = (_pos - _pos.roundToDouble()).clamp(-0.5, 0.5);
                final distFlow = (offset.abs() * 3).clamp(0.0, 1.0);
                final flow =
                    ((flat * .75 + distFlow * .55).clamp(0.0, 1.0)) * lift;
                final dir = _vel.abs() > .6
                    ? _vel.sign
                    : (offset.abs() > .02 ? -offset.sign : 0.0);
                final elong =
                    (.40 * flat + .24 * distFlow).clamp(0.0, .62) * lift;
                final pillW =
                    baseW *
                    (1 + _growX * _widen) *
                    (1 + elong) *
                    (1 - _tallNarrow * _tall);
                final pillH =
                    baseH *
                    (1 + _growY * _lift) *
                    (1 - .20 * flat * lift) *
                    (1 + _tallGrow * _tall);
                final centerX = (_pos + .5) * slot;
                return Transform.scale(
                  scale: 1 + _pressScale * _press,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: _DockSurface(
                          colors: colors,
                          light: light,
                          radius: WorkflowDock._radius,
                        ),
                      ),
                      Positioned(
                        left: centerX - pillW / 2,
                        top: WorkflowDock._height / 2 - pillH / 2,
                        width: pillW,
                        height: pillH,
                        child: IgnorePointer(
                          child: RepaintBoundary(
                            child: CustomPaint(
                              key: const ValueKey('workflow-dock-indicator'),
                              painter: _GlassPillPainter(
                                colors: colors,
                                light: light,
                                lift: lift,
                                flash: _flash.clamp(0.0, 1.0),
                                flow: flow,
                                dir: dir,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned.fill(
                        child: Row(
                          children: [
                            for (var i = 0; i < widget.tabs.length; i++)
                              Expanded(
                                child: _DockItem(
                                  tab: widget.tabs[i],
                                  index: i,
                                  proximity: 1 - (_pos - i).abs(),
                                  lift: lift,
                                  selected: i == widget.currentIndex,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

/// 底栏本身的磨砂玻璃底板：不实时模糊背景，用半透明渐变、顶部高光和描边模拟玻璃，
/// 拖动时不会因为每帧重算背景模糊而卡顿。
class _DockSurface extends StatelessWidget {
  const _DockSurface({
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

/// 抬起的玻璃块：半透明渐变本体、顶部镜面高光、底部主色内发光和一圈折射描边；
/// 拖动时沿运动方向拉长、前端圆润后端收窄并略微前倾，像一滴被手指带着走的液体。
class _GlassPillPainter extends CustomPainter {
  _GlassPillPainter({
    required this.colors,
    required this.light,
    required this.lift,
    required this.flash,
    required this.flow,
    required this.dir,
  });

  final ColorScheme colors;
  final bool light;
  final double lift;
  final double flash;

  /// 形变程度（0 到 1）：速度越快或离最近一格越远越大。
  final double flow;

  /// 运动方向：1 向右，-1 向左，0 静止。
  final double dir;

  static Path _capsulePath(double w, double h, double rLeft, double rRight) {
    final path = Path()
      ..moveTo(rLeft, 0)
      ..lineTo(w - rRight, 0)
      ..arcToPoint(
        Offset(w, rRight),
        radius: Radius.circular(rRight),
        clockwise: true,
      )
      ..lineTo(w, h - rRight)
      ..arcToPoint(
        Offset(w - rRight, h),
        radius: Radius.circular(rRight),
        clockwise: true,
      )
      ..lineTo(rLeft, h)
      ..arcToPoint(
        Offset(0, h - rLeft),
        radius: Radius.circular(rLeft),
        clockwise: true,
      )
      ..lineTo(0, rLeft)
      ..arcToPoint(
        Offset(rLeft, 0),
        radius: Radius.circular(rLeft),
        clockwise: true,
      )
      ..close();
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width;
    final h = size.height;
    final rect = Offset.zero & size;
    final radius = h / 2;
    // 前端保持圆润，后端随形变收窄成水滴尾巴。
    final lead = (flow * .72).clamp(0.0, .72);
    final movingRight = dir >= 0;
    var rLeft = movingRight ? radius * (1 - lead) : radius;
    var rRight = movingRight ? radius : radius * (1 - lead);
    final sum = rLeft + rRight;
    if (sum > w) {
      final k = w / sum;
      rLeft *= k;
      rRight *= k;
    }
    final path = _capsulePath(w, h, rLeft, rRight);
    final tilt = dir * .16 * flow;

    canvas.save();
    canvas.translate(w / 2, h / 2);
    canvas.rotate(tilt);
    canvas.translate(-w / 2, -h / 2);

    canvas.drawPath(
      path.shift(Offset(0, 3 + 3 * lift)),
      Paint()
        ..color = colors.shadow.withValues(
          alpha: (light ? .22 : .42) * (.25 + .75 * lift),
        )
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 6 + 8 * lift),
    );
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: const [0, .5, 1],
          colors: light
              ? [
                  Colors.white.withValues(alpha: .82),
                  colors.primary.withValues(alpha: .16 + .12 * lift),
                  Colors.white.withValues(alpha: .34),
                ]
              : [
                  Colors.white.withValues(alpha: .16 + .08 * lift),
                  colors.primary.withValues(alpha: .36 + .14 * lift),
                  Colors.white.withValues(alpha: .06),
                ],
        ).createShader(rect),
    );
    if (flash > 0.001) {
      canvas.drawPath(
        path,
        Paint()
          ..color = Colors.white.withValues(alpha: (light ? .55 : .28) * flash),
      );
    }
    canvas.save();
    canvas.clipPath(path);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: Alignment(-.4 - dir * .35 * flow, -.9),
          radius: 1.1,
          colors: [
            Colors.white.withValues(
              alpha: (light ? .95 : .38) * (.55 + .45 * lift),
            ),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(rect),
    );
    if (flow > 0.01) {
      // 前沿亮斑：运动时滑向玻璃块前方，像液体被挤出的高光。
      canvas.drawRect(
        rect,
        Paint()
          ..shader = RadialGradient(
            center: Alignment(dir * .55, -.15),
            radius: .55,
            colors: [
              Colors.white.withValues(alpha: (light ? .75 : .3) * flow),
              Colors.white.withValues(alpha: 0),
            ],
          ).createShader(rect),
      );
    }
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
    canvas.restore();
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: light ? .95 : .45),
            colors.primary.withValues(alpha: .22 + .2 * lift),
            Colors.white.withValues(alpha: light ? .4 : .12),
          ],
        ).createShader(rect),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _GlassPillPainter oldDelegate) =>
      oldDelegate.lift != lift ||
      oldDelegate.flash != flash ||
      oldDelegate.flow != flow ||
      oldDelegate.dir != dir ||
      oldDelegate.light != light ||
      oldDelegate.colors.primary != colors.primary ||
      oldDelegate.colors.shadow != colors.shadow;
}

class _DockItem extends StatelessWidget {
  const _DockItem({
    required this.tab,
    required this.index,
    required this.proximity,
    required this.lift,
    required this.selected,
  });

  final WorkflowDockTab tab;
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
      label: tab.label,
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
                  eased > .5 ? tab.selectedIcon : tab.icon,
                  size: 24,
                  color: iconColor,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              tab.label,
              maxLines: 1,
              style: base.copyWith(
                color: labelColor,
                fontSize: 11.5,
                fontWeight: eased > .5 ? FontWeight.w700 : FontWeight.w500,
                height: 1.2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
