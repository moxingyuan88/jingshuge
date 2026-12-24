import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:material_ui/material_ui.dart';

/// Soft cross-theme transition shared by desktop and Android.
///
/// `material_ui`'s `ThemeData.lerp` snaps `inputDecorationTheme` and
/// `buttonTheme` at t=0.5 while text/card colors lerp, and several painters
/// (theme prints, ink paper, glass dock) pick colors from `brightness`. Lerping
/// fields therefore flashes mid-transition, and a zero-duration cut feels harsh.
///
/// Instead this widget snapshots the whole current UI as a bitmap, switches the
/// live app underneath to the target theme immediately (so state, semantics and
/// hit-testing are already on the new theme and never duplicated), and cross-fades
/// the old screenshot out above it with an [IgnorePointer] overlay. Every page,
/// dialog, drawer and custom painter crossfades pixel-for-pixel together.
class ThemeCrossfade extends StatefulWidget {
  const ThemeCrossfade({
    super.key,
    required this.themeMode,
    required this.builder,
    this.transitionKey,
    this.duration = const Duration(milliseconds: 300),
    this.curve = Curves.easeInOutCubic,
  });

  final ThemeMode themeMode;

  /// Optional palette/style discriminator so theme-style changes also crossfade
  /// alongside brightness changes.
  final Object? transitionKey;
  final Duration duration;
  final Curve curve;
  final Widget Function(BuildContext context, Brightness brightness) builder;

  @override
  State<ThemeCrossfade> createState() => _ThemeCrossfadeState();
}

typedef _ThemeTarget = (Brightness brightness, Object? styleKey);

class _ThemeCrossfadeState extends State<ThemeCrossfade>
    with SingleTickerProviderStateMixin {
  final GlobalKey _captureKey = GlobalKey();
  late final AnimationController _fade = AnimationController(
    vsync: this,
    value: 1,
  );

  late _ThemeTarget _shownKey;
  late _ThemeTarget _targetKey;
  _ThemeTarget? _pendingKey;
  ui.Image? _oldImage;
  double _imagePixelRatio = 1;
  int _generation = 0;
  bool _postFrameScheduled = false;
  bool _reduceMotion = false;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _fade.addStatusListener((status) {
      if (status != AnimationStatus.completed || _oldImage == null) return;
      if (!mounted) return;
      setState(() {
        _oldImage?.dispose();
        _oldImage = null;
      });
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (!_initialized) {
      _initialized = true;
      final initial = _desiredKey(context);
      _shownKey = initial;
      _targetKey = initial;
    }
  }

  _ThemeTarget _desiredKey(BuildContext context) {
    final platform =
        MediaQuery.maybePlatformBrightnessOf(context) ?? Brightness.light;
    final brightness = switch (widget.themeMode) {
      ThemeMode.light => Brightness.light,
      ThemeMode.dark => Brightness.dark,
      ThemeMode.system => platform,
    };
    return (brightness, widget.transitionKey);
  }

  void _syncTransition() {
    final desired = _desiredKey(context);
    _targetKey = desired;
    if (desired == _shownKey) {
      // Returned to the theme already rendered underneath: cancel any capture
      // still in flight and let any overlay fade away quickly.
      if (_pendingKey != null) {
        _pendingKey = null;
        _generation++;
      }
      if (_oldImage != null && _fade.value < 1) {
        _fade.animateTo(1, duration: const Duration(milliseconds: 160));
      }
      return;
    }
    if (_pendingKey == desired) return;
    _beginTransition(desired);
  }

  void _applyImmediately(_ThemeTarget next) {
    _generation++;
    _pendingKey = null;
    _fade.stop();
    _oldImage?.dispose();
    if (!mounted) {
      _oldImage = null;
      _shownKey = next;
      return;
    }
    setState(() {
      _oldImage = null;
      _shownKey = next;
    });
  }

  Future<void> _beginTransition(_ThemeTarget next) async {
    if (_reduceMotion || widget.duration == Duration.zero) {
      _applyImmediately(next);
      return;
    }
    final gen = ++_generation;
    _pendingKey = next;
    final renderObject = _captureKey.currentContext?.findRenderObject();
    if (renderObject is! RenderRepaintBoundary || !renderObject.attached) {
      _applyImmediately(next);
      return;
    }
    final ratio = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    try {
      final image = await renderObject.toImage(pixelRatio: ratio);
      if (!mounted || gen != _generation || _targetKey != next) {
        image.dispose();
        return;
      }
      final previous = _oldImage;
      _pendingKey = null;
      setState(() {
        _oldImage = image;
        _imagePixelRatio = ratio;
        _shownKey = next;
        _fade.duration = widget.duration;
        _fade.forward(from: 0);
      });
      previous?.dispose();
    } on Object {
      if (!mounted || gen != _generation) return;
      _applyImmediately(next);
    }
  }

  @override
  void dispose() {
    _generation++;
    _fade.dispose();
    _oldImage?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_initialized) {
      final desired = _desiredKey(context);
      if (desired != _shownKey || desired != _targetKey) {
        _targetKey = desired;
        if (!_postFrameScheduled) {
          _postFrameScheduled = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _postFrameScheduled = false;
            if (mounted) _syncTransition();
          });
        }
      }
    }

    return Stack(
      alignment: Alignment.topLeft,
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          key: _captureKey,
          child: widget.builder(context, _shownKey.$1),
        ),
        if (_oldImage != null)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _fade,
                builder: (context, _) {
                  final t = widget.curve.transform(_fade.value.clamp(0.0, 1.0));
                  final opacity = (1 - t).clamp(0.0, 1.0);
                  if (opacity <= 0.001) return const SizedBox.shrink();
                  final logicalWidth = _oldImage!.width / _imagePixelRatio;
                  final logicalHeight = _oldImage!.height / _imagePixelRatio;
                  return Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: logicalWidth,
                      height: logicalHeight,
                      child: Opacity(
                        opacity: opacity,
                        child: RawImage(
                          image: _oldImage,
                          fit: BoxFit.fill,
                          filterQuality: FilterQuality.none,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }
}
