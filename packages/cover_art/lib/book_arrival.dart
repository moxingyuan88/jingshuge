import 'package:material_ui/material_ui.dart';

import 'import_art.dart';
import 'interface_art.dart';

/// Only an accepted file changes [request]. Restoring a session or returning
/// to this workspace must not replay an earlier import.
class BookArrival extends StatefulWidget {
  const BookArrival({
    super.key,
    required this.request,
    required this.reading,
    required this.ready,
    required this.style,
    this.excerpt,
    required this.child,
  });
  final int request;
  final bool reading;
  final bool ready;
  final AppThemeStyle style;
  final String? excerpt;
  final Widget child;

  @override
  State<BookArrival> createState() => _BookArrivalState();
}

class _BookArrivalState extends State<BookArrival>
    with TickerProviderStateMixin {
  late final _gather =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 560),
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
        duration: const Duration(milliseconds: 3040),
      )..addStatusListener((status) {
        if (status == AnimationStatus.completed) setState(_stop);
      });
  late final _frames = Listenable.merge([_gather, _idle, _finish]);
  bool _playing = false;
  bool _reduce = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduce = MediaQuery.disableAnimationsOf(context);
    if (_reduce) _stop();
  }

  @override
  void didUpdateWidget(BookArrival oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_reduce || (!widget.reading && !widget.ready)) {
      _stop();
    } else if (widget.request != oldWidget.request) {
      _playing = true;
      _finish.reset();
      _idle.reset();
      _gather.forward(from: 0);
    } else if (_playing &&
        _gather.isCompleted &&
        widget.ready &&
        !_finish.isAnimating) {
      _bind();
    }
  }

  void _bind() {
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
    _gather.stop();
    _idle.stop();
    _finish.stop();
  }

  @override
  void dispose() {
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
            child: IgnorePointer(ignoring: _playing, child: widget.child),
          ),
        ),
        if (_playing)
          GestureDetector(
            key: const ValueKey('book-arrival'),
            behavior: HitTestBehavior.opaque,
            onTap: widget.ready ? () => setState(_stop) : null,
            child: Semantics(
              liveRegion: true,
              label: widget.ready ? '书稿已载入' : '正在读取书稿',
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _frames,
                  builder: (context, child) {
                    final t = _finish.value;
                    final reveal = const Interval(
                      .89,
                      1,
                      curve: Curves.easeInOut,
                    ).transform(t);
                    final enter = const Interval(
                      0,
                      .25,
                      curve: Curves.easeOut,
                    ).transform(_gather.value);
                    return Opacity(
                      opacity: 1 - reveal,
                      child: ColoredBox(
                        color: theme.scaffoldBackgroundColor,
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Transform.scale(
                                    scale: 1 - .025 * reveal,
                                    child: CustomPaint(
                                      size: const Size(650, 520),
                                      painter: ImportArt(
                                        style: widget.style,
                                        brightness: theme.brightness,
                                        gather: _gather.value,
                                        idle: _idle.value,
                                        excerpt: widget.excerpt,
                                        finish: (t * 1.64).clamp(0.0, 1.0),
                                      ),
                                    ),
                                  ),
                                  Opacity(
                                    opacity: widget.reading ? enter : 0,
                                    child: Text(
                                      '正在读取书稿…',
                                      style: theme.textTheme.titleMedium,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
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
