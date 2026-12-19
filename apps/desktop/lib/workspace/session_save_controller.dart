import 'dart:async';

/// Coalesces edits. The workspace supplies a fresh snapshot at save time.
class SessionSaveController {
  Timer? _pending;

  void schedule(Future<void> Function() save) {
    cancel();
    _pending = Timer(const Duration(milliseconds: 400), () {
      _pending = null;
      unawaited(save());
    });
  }

  void cancel() {
    _pending?.cancel();
    _pending = null;
  }

  void dispose() => cancel();
}
