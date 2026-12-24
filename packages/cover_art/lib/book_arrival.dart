import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'import_art.dart';
import 'interface_art.dart';
import 'xuan_paper.dart';

/// Only an accepted file changes [request]. Restoring a session or returning
/// to this workspace must not replay an earlier import.
class BookArrival extends StatefulWidget {
  const BookArrival({
    super.key,
    required this.request,
    required this.reading,
    required this.ready,
    required this.style,
    this.origin,
    this.onPlayingChanged,
    required this.child,
  });
  final int request;
  final bool reading;
  final bool ready;
  final AppThemeStyle style;
  final Offset? origin;
  final ValueChanged<bool>? onPlayingChanged;
  final Widget child;

  @override
  State<BookArrival> createState() => _BookArrivalState();
}

class _BookArrivalState extends State<BookArrival>
    with TickerProviderStateMixin {
  // Hold the last picker frame under the expanding ink, so a fast import
  // cannot flash the editor before the ink has reached the corners.
  final _surface = GlobalKey();
  ui.Image? _previous;

  void _releaseFrame() {
    _previous?.dispose();
    _previous = null;
  }

  void _holdFrame() {
    _releaseFrame();
    final box = _surface.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary || !box.hasSize || box.size.isEmpty)
      return;
    final ratio = math.min(
      MediaQuery.devicePixelRatioOf(context),
      1920 / box.size.longestSide,
    );
    try {
      _previous = box.toImageSync(pixelRatio: ratio);
    } on StateError {
      // A detached view can still play the wash without a retained frame.
    }
  }

  late final _gather =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1600),
      )..addStatusListener((status) {
        if (status == AnimationStatus.completed) _bind();
      });
  late final _idle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );
  late final _finish =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 3000),
      )..addStatusListener((status) {
        if (status == AnimationStatus.completed) setState(_stop);
      });
  late final _skip =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 260),
      )..addStatusListener((status) {
        if (status == AnimationStatus.completed) setState(_stop);
      });
  late final _frames = Listenable.merge([_gather, _idle, _finish, _skip]);
  void _dismiss() {
    if (_skip.isAnimating) return;
    _gather.stop();
    _idle.stop();
    _finish.stop();
    _skip.forward();
  }

  bool _playing = false;
  bool _reduce = false;
  bool _notifiedPlaying = false;

  void _schedulePlayingNotification() {
    if (_playing == _notifiedPlaying) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _playing == _notifiedPlaying) return;
      _notifiedPlaying = _playing;
      widget.onPlayingChanged?.call(_playing);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduce = MediaQuery.disableAnimationsOf(context);
    if (_reduce) {
      _stop();
      _schedulePlayingNotification();
    }
  }

  @override
  void didUpdateWidget(BookArrival oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_reduce || (!widget.reading && !widget.ready)) {
      _stop();
      _schedulePlayingNotification();
    } else if (widget.request != oldWidget.request) {
      _holdFrame();
      _playing = true;
      _schedulePlayingNotification();
      _skip.reset();
      _finish.reset();
      _idle.reset();
      _gather.forward(from: 0);
    } else if (_playing &&
        _gather.isCompleted &&
        widget.ready &&
        !_skip.isAnimating &&
        !_finish.isAnimating) {
      _bind();
    }
  }

  void _bind() {
    _releaseFrame();
    if (widget.ready) {
      _idle.stop();
      _finish.forward();
    } else {
      _idle.repeat();
    }
  }

  void _stop() {
    if (!_playing) return;
    _playing = false;
    _schedulePlayingNotification();
    _releaseFrame();
    _skip.stop();
    _gather.stop();
    _idle.stop();
    _finish.stop();
  }

  @override
  void dispose() {
    _releaseFrame();
    _skip.dispose();
    _gather.dispose();
    _idle.dispose();
    _finish.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(
          excluding: _playing,
          child: ExcludeSemantics(
            excluding: _playing,
            child: IgnorePointer(
              ignoring: _playing,
              child: RepaintBoundary(key: _surface, child: widget.child),
            ),
          ),
        ),
        if (_playing)
          GestureDetector(
            key: const ValueKey('book-arrival'),
            behavior: HitTestBehavior.opaque,
            onTap: widget.ready ? _dismiss : null,
            child: Semantics(
              liveRegion: true,
              label: widget.ready ? '书稿已载入' : '正在读取书稿',
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _frames,
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: XuanPaper(widget.style, theme.brightness),
                    ),
                  ),
                  builder: (context, child) {
                    final t = _finish.value;
                    final spread = _gather.value;
                    final natural = const Interval(.71, 1).transform(t);
                    final leave = natural + (1 - natural) * _skip.value;
                    final fade = Curves.easeInOut.transform(leave);
                    // Exchange the underlying view for paper only after the
                    // farthest corner is under ink. Never scale the touch point.
                    final paper = const Interval(
                      .89,
                      1,
                      curve: Curves.easeInOut,
                    ).transform(spread);
                    return ClipRect(
                      child: Opacity(
                        opacity: 1 - fade,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (_previous != null)
                              RawImage(image: _previous, fit: BoxFit.cover),
                            Opacity(opacity: paper, child: child),
                            Opacity(
                              opacity:
                                  1 -
                                  const Interval(
                                    0,
                                    .82,
                                    curve: Curves.easeInOut,
                                  ).transform(leave),
                              child: FractionalTranslation(
                                translation: Offset(
                                  0,
                                  spread == 1 ? -.034 * fade : 0,
                                ),
                                child: CustomPaint(
                                  painter: ImportArt(
                                    style: widget.style,
                                    origin: widget.origin,
                                    insets: MediaQuery.paddingOf(context),
                                    gather: spread,
                                    idle: _idle.value,
                                    finish: t,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
      ],
    );
  }
}
