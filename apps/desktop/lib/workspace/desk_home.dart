import 'dart:async';
import 'dart:convert';

import 'package:jingshuge_cleanup_review/review_page_cache.dart';
import 'package:jingshuge_cleanup_review/cleanup_review.dart';

import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:jingshuge_cover_art/book_arrival.dart';
import 'package:jingshuge_cover_art/choice_controls.dart';
import 'package:jingshuge_cover_art/reader_profile_picker.dart';
import 'package:jingshuge_cover_art/mode_switch_slider.dart';
import 'package:jingshuge_cover_art/workflow_module.dart';
import 'package:material_ui/material_ui.dart';

import '../src/rust/api.dart' as bridge;
import 'book_inspection.dart';
import 'cover_art.dart';
import 'desk_chrome.dart';
import 'desk_drawer.dart';
import 'desk_pages.dart';
import 'desk_theme.dart';
import 'desk_workflow_chrome.dart';
import 'desktop_data.dart';
import 'outline_workspace.dart';
import 'review_flow.dart';
import 'rust_book_inspection.dart' show engineFailure;
import 'session_save_controller.dart';
import 'update_check.dart';

part 'desk_home_presentation.dart';
part 'desk_home_widgets.dart';
part 'simple_mode.dart';

const _bookTypes = XTypeGroup(
  label: '书籍文件',
  extensions: <String>['txt', 'epub', 'docx'],
);

const _stepLabels = DeskStepBar.defaultLabels;

enum _DeskView { convert, history }

class DeskHome extends StatefulWidget {
  const DeskHome({
    super.key,
    this.engineConnected = false,
    this.bookPicker,
    this.inspectionService,
    this.preferences = const DesktopPreferences(),
    this.onPreferencesChanged,
    this.store,
    this.reviewLoader,
    this.reviewWriter,
    this.reviewLargeLinesLoader,
    this.updateChecker,
    this.onOpenUpdateUrl,
    this.initialSession,
    this.customCleanupValidator,
  });

  final bool engineConnected;
  final BookPicker? bookPicker;
  final BookInspectionService? inspectionService;
  final DesktopPreferences preferences;
  final ValueChanged<DesktopPreferences>? onPreferencesChanged;
  final DesktopStore? store;
  final ReviewLoader? reviewLoader;
  final BookWriter? reviewWriter;
  final LargeLineLoader? reviewLargeLinesLoader;
  final UpdateChecker? updateChecker;
  final Future<bool> Function(String url)? onOpenUpdateUrl;

  /// Workflow snapshot supplied by the installer's `--resume-session` launch.
  final Map<String, dynamic>? initialSession;

  /// Optional Rust-backed validation for custom cleanup rules.
  final Future<String?> Function(DesktopPreferences preferences)?
  customCleanupValidator;

  @override
  State<DeskHome> createState() => DeskHomeState();
}

class DeskHomeState extends State<DeskHome> with TickerProviderStateMixin {
  XFile? _book;
  bool _isDragging = false;
  bool _isChoosingFile = false;
  int _inspectionRequest = 0;
  int _arrivalRequest = 0;
  Offset? _arrivalOrigin;
  bool _arrivalPlaying = false;
  Offset? _tapOrigin;
  BookInspectionState _inspection = const BookInspectionState.idle();
  Map<int, String> _volumeStarts = <int, String>{};
  int _step = 0;
  bool _reviewStarted = false;
  bool _structureWorkspaceOpen = false;
  String? _reviewCacheKey;
  ReviewPageCache<bridge.ReviewPage, bridge.ReviewRow>? _reviewCache;

  ReviewPageCache<bridge.ReviewPage, bridge.ReviewRow> _preparedReview(
    String path,
    String fingerprint,
    List<String> allowlist,
  ) {
    final key = jsonEncode([path, fingerprint, allowlist]);
    if (_reviewCacheKey != key) {
      _reviewCache?.dispose();
      _reviewCacheKey = key;
      final words = List<String>.of(allowlist);
      _reviewCache = ReviewPageCache(
        read: (offset) => (widget.reviewLoader ?? bridge.reviewBook)(
          path: path,
          fingerprint: fingerprint,
          allowlist: words,
          offset: offset,
        ),
        rowsOf: (page) => page.rows,
        totalOf: (page) => page.total,
        lineOf: (row) => row.line,
      );
    }
    return _reviewCache!;
  }

  Future<bridge.ReviewPage> _loadPreparedReview({
    required String path,
    required String fingerprint,
    required List<String> allowlist,
    required int offset,
  }) => _preparedReview(path, fingerprint, allowlist).load(offset);

  final Map<(String, String, int, int), Future<bridge.BodyRange>>
  _preparedSource = {};

  Future<bridge.BodyRange> _loadPreparedLines({
    required String path,
    required String fingerprint,
    required int startLine,
    required int count,
  }) {
    final key = (path, fingerprint, startLine, count);
    final cached = _preparedSource[key];
    if (cached != null) return cached;
    if (_preparedSource.length >= 4) {
      _preparedSource.remove(_preparedSource.keys.first);
    }
    late final Future<bridge.BodyRange> request;
    request =
        Future<bridge.BodyRange>.sync(
          () => (widget.reviewLargeLinesLoader ?? bridge.previewLargeLines)(
            path: path,
            fingerprint: fingerprint,
            startLine: startLine,
            count: count,
          ),
        ).catchError((Object error, StackTrace stack) {
          if (identical(_preparedSource[key], request)) {
            _preparedSource.remove(key);
          }
          Error.throwWithStackTrace(error, stack);
        });
    _preparedSource[key] = request;
    return request;
  }

  Future<void> _warmReviewSource(
    String path,
    String fingerprint,
    int line,
  ) async {
    try {
      await _loadPreparedLines(
        path: path,
        fingerprint: fingerprint,
        startLine: math.max(1, line - 4),
        count: desktopReviewWindowSpan,
      );
    } on Object {
      // Reading a first-screen window is optional; foreground can retry.
    }
  }

  void _preloadReview() {
    final book = _book;
    final result = _inspection.inspection;
    if (book == null ||
        result == null ||
        (!widget.engineConnected && widget.reviewLoader == null)) {
      return;
    }
    final cache = _preparedReview(book.path, result.fingerprint, [
      ..._prefs.protectedWords,
      ..._prefs.customCleanupEntries,
    ]);
    // Background only: the arrival animation never waits for a long book.
    unawaited(() async {
      try {
        await cache.preload();
        if (!mounted || !identical(cache, _reviewCache)) return;
        final rows = cache.cachedRows;
        final first = rows.firstOrNull;
        final pending = rows
            .where(
              (row) =>
                  CleanupReviewCategory.defaultDecisionForReason(
                    row.reason,
                    categoryCode: row.categoryCode,
                  ) ==
                  null,
            )
            .firstOrNull;
        // At most two first-screen windows, never the complete book body.
        await Future.wait([
          if (first != null)
            _warmReviewSource(book.path, result.fingerprint, first.line),
          if (pending != null)
            _warmReviewSource(book.path, result.fingerprint, pending.line),
        ]);
      } on Object {
        // Failed pages are evicted; foreground/retry can load them again.
      }
    }());
  }

  void _clearPreparedReview() {
    _reviewCache?.dispose();
    _reviewCache = null;
    _reviewCacheKey = null;
    _preparedSource.clear();
  }

  GlobalKey<ReviewFlowState> _review = GlobalKey<ReviewFlowState>();
  _DeskView _view = _DeskView.convert;
  DesktopPreferences? _localPreferences;
  String? _toastMessage;
  String? _toastOutput;
  Timer? _toastTimer;
  final _sessionController = SessionSaveController();
  bool _sessionRestoring = false;
  bool _hasRecoverableSession = false;
  Map<String, dynamic>? _restoreReview;
  int _simpleRevision = 0;
  int _reviewContentRevision = 0;
  final GlobalKey<_SimpleModeWorkspaceState> _simpleWorkspaceKey =
      GlobalKey<_SimpleModeWorkspaceState>();
  String? _simpleDraftTitle;
  String? _simpleDraftAuthor;
  String? _simpleDraftFormat;

  late final AnimationController _settingsController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 230),
  );

  /// Single continuous master progress for the mode switch: 0 = 快速, 1 = 详细.
  /// Driven directly by the slider thumb position (both during finger drags
  /// and spring settles), so bars, frame and pages all move in lockstep and
  /// can be reversed mid-motion by simply moving the thumb back.
  late final AnimationController _modeProgress;
  double _modeAnimationTarget = 1;
  bool _modeDragging = false;
  bool _settingsMounted = false;

  DesktopPreferences get _prefs => _localPreferences ?? widget.preferences;

  @override
  void initState() {
    super.initState();
    _modeProgress = AnimationController(
      vsync: this,
      value: _prefs.simpleMode ? 0 : 1,
    );
    _modeAnimationTarget = _modeProgress.value;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.store?.recoveredCorruptData == true) {
        _showNotice('本地数据损坏，已尝试备份，部分设置可能需要重新填写。');
      }
      if (widget.store != null &&
          _prefs.autoCheckUpdates &&
          automaticUpdateDue(_prefs.lastUpdateCheckAt)) {
        _setPreferences(
          _prefs.copyWith(
            lastUpdateCheckAt: DateTime.now().toUtc().toIso8601String(),
          ),
        );
        unawaited(_checkWeekly());
      }
    });
    final session = widget.initialSession;
    if (session != null) {
      unawaited(_restoreSession(session));
    } else if (widget.store != null) {
      unawaited(_probeRecoverableSession());
    }
  }

  Future<void> _probeRecoverableSession() async {
    final request = _inspectionRequest;
    try {
      final session = await widget.store?.readSession();
      if (!mounted || _book != null || request != _inspectionRequest) return;
      final path = session?['path'];
      final fingerprint = session?['fingerprint'];
      final available =
          path is String &&
          path.isNotEmpty &&
          _isSupported(path) &&
          fingerprint is String &&
          fingerprint.isNotEmpty &&
          await File(path).exists();
      if (!available && session != null) {
        await widget.store?.clearSession();
      }
      if (mounted && _book == null && request == _inspectionRequest) {
        setState(() => _hasRecoverableSession = available);
      }
    } on FileSystemException {
      // Keep the import page quiet if the optional recovery probe cannot read.
    }
  }

  @override
  void didUpdateWidget(covariant DeskHome oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.preferences != widget.preferences) {
      _localPreferences = null;
    }
    _ensureModeProgressTarget();
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    _sessionController.dispose();
    _clearPreparedReview();
    _settingsController.dispose();
    _modeProgress.dispose();
    super.dispose();
  }

  void _handleModePosition(double position) {
    if (!_modeDragging) return;
    final next = position.clamp(0.0, 1.0);
    if ((_modeProgress.value - next).abs() < 0.0004) return;
    _modeProgress.value = next;
  }

  void _handleModeDraggingChanged(bool dragging) {
    if (!mounted || _modeDragging == dragging) return;
    setState(() => _modeDragging = dragging);
    if (dragging) {
      // Finger takes over immediately; stop any settling curve mid-flight.
      _modeProgress.stop();
    } else {
      // Let the gesture handler finish dispatching any final live change first.
      Future<void>.microtask(() => _ensureModeProgressTarget());
    }
  }

  /// Keeps the body progress converged to [_prefs.simpleMode] so the mode
  /// button, bars and page can never settle on different modes.
  void _ensureModeProgressTarget() {
    if (!mounted || _modeDragging) return;
    final target = _prefs.simpleMode ? 0.0 : 1.0;
    if ((_modeProgress.value - target).abs() < 0.001) {
      if (_modeProgress.isAnimating) _modeProgress.stop();
      if (_modeProgress.value != target) _modeProgress.value = target;
      return;
    }
    if (!_modeProgress.isAnimating || _modeAnimationTarget != target) {
      _animateModeProgressTo(target);
    }
  }

  /// Smoothly finishes the transition from the *current* progress value to
  /// [target] (interruptible by a new drag or tap at any moment).
  void _animateModeProgressTo(double target) {
    _modeAnimationTarget = target;
    final distance = (target - _modeProgress.value).abs();
    if (MediaQuery.disableAnimationsOf(context) || distance < 0.001) {
      _modeProgress.stop();
      _modeProgress.value = target;
      return;
    }
    final baseMs = _step == 3 ? 150 : 320;
    final ms = (baseMs * distance).round().clamp(70, baseMs);
    _modeProgress.animateTo(
      target,
      duration: Duration(milliseconds: ms),
      curve: Curves.easeInOutCubic,
    );
  }

  void _setPreferences(DesktopPreferences next) {
    final previous = _prefs;
    if (next.simpleMode == previous.simpleMode && next != previous) {
      _reviewContentRevision++;
    }
    setState(() => _localPreferences = next);
    if (next.simpleMode != previous.simpleMode) {
      _ensureModeProgressTarget();
    }
    if (next.readerProfile != previous.readerProfile) {
      _review.currentState?.applyReaderProfile(next.readerProfile);
    }
    if (_step < 2 &&
        (jsonEncode(previous.protectedWords) !=
                jsonEncode(next.protectedWords) ||
            jsonEncode(previous.customCleanupEntries) !=
                jsonEncode(next.customCleanupEntries))) {
      _preloadReview();
    }
    widget.onPreferencesChanged?.call(next);
  }

  Future<void> _checkWeekly() async {
    final result = await (widget.updateChecker ?? const UpdateChecker())
        .check();
    if (mounted &&
        _prefs.autoCheckUpdates &&
        result.state == UpdateCheckState.newer) {
      _showNotice('发现新版本 ${result.latest}，可在设置中查看。');
    }
  }

  Future<void> _recoverLastSession() async {
    if (_sessionRestoring || _book != null) return;
    try {
      final saved = await widget.store?.readSession();
      if (!mounted || _book != null) return;
      if (saved == null) {
        _showNotice('没有可恢复的工作流程。');
      } else {
        await _restoreSession(saved);
      }
    } on FileSystemException {
      if (mounted) _showNotice('暂时无法读取上次的工作流程。');
    }
  }

  void _openSettings() {
    if (_settingsMounted) return;
    setState(() => _settingsMounted = true);
    _settingsController.forward(from: 0);
  }

  Future<void> _closeSettings() async {
    if (!_settingsMounted) return;
    await _settingsController.reverse();
    if (mounted) setState(() => _settingsMounted = false);
  }

  void _openStructureWorkspace() {
    if (_book == null ||
        _inspection.inspection == null ||
        _review.currentState?.busy == true) {
      return;
    }
    if (_review.currentState?.hasUnconfirmedEdit == true) {
      _showNotice('请先保存当前正文修订。');
      return;
    }
    setState(() {
      _reviewStarted = true;
      _step = 1;
      _structureWorkspaceOpen = true;
      _reviewContentRevision++;
    });
    _scheduleSessionSave();
  }

  void _returnToOutline() {
    setState(() {
      _structureWorkspaceOpen = false;
      _step = 1;
      _reviewContentRevision++;
    });
    _scheduleSessionSave();
  }

  void _goToStep(int step, {bool largeChecked = false}) {
    if (step < 0 || step >= _stepLabels.length || step == _step) return;
    final result = _inspection.inspection;
    final outline = result?.outline;
    if (_book == null && step != 0) return;
    if (step >= 1 && outline == null) return;
    final review = _review.currentState;
    if (review?.saving == true) return;
    if (!largeChecked && _step == 2 && step > 2 && review != null) {
      unawaited(_advanceAfterLargeChapterCheck(review, step));
      return;
    }
    if (step < 2) {
      if (review?.hasPendingDecision == true) return;
      if (review?.hasUnconfirmedEdit == true) {
        _showNotice('当前行修订尚未采纳，请先在「清理正文」中处理。');
        return;
      }
      setState(() {
        _step = step;
        _structureWorkspaceOpen = false;
        _reviewContentRevision++;
      });
      _scheduleSessionSave();
      return;
    }
    if (result == null) return;
    if (!_reviewStarted) {
      setState(() {
        _reviewStarted = true;
        _step = step;
      });
      _scheduleSessionSave();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _review.currentState?.selectWorkflowStep(step);
      });
      return;
    }
    review?.selectWorkflowStep(step);
  }

  Future<void> _advanceAfterLargeChapterCheck(
    ReviewFlowState review,
    int step,
  ) async {
    if (!await review.confirmLargeBeforeNext() || !mounted) return;
    _goToStep(step, largeChecked: true);
  }

  void _reviewStepChanged(int step) {
    if (!mounted || step < 0 || step >= _stepLabels.length) return;
    setState(() {
      _step = step;
      _structureWorkspaceOpen = false;
      _reviewContentRevision++;
    });
    _scheduleSessionSave();
  }

  void _exportComplete(String message) {
    if (!mounted) return;
    _resetWorkbench();
    _showNotice(message);
  }

  /// Returns to the empty first screen after an export without an extra toast.
  void _returnHome() {
    if (!mounted) return;
    _resetWorkbench();
  }

  void _resetWorkbench() {
    _sessionController.cancel();
    ++_inspectionRequest;
    _clearPreparedReview();
    _reviewContentRevision++;
    setState(() {
      _book = null;
      _hasRecoverableSession = false;
      _arrivalOrigin = null;
      _inspection = const BookInspectionState.idle();
      _volumeStarts = <int, String>{};
      _step = 0;
      _reviewStarted = false;
      _structureWorkspaceOpen = false;
      _restoreReview = null;
      _review = GlobalKey<ReviewFlowState>();
      _simpleDraftTitle = null;
      _simpleDraftAuthor = null;
      _simpleDraftFormat = null;
      _simpleRevision++;
      _isDragging = false;
    });
    unawaited(widget.store?.clearSession());
    _scheduleSessionSave();
  }

  void _exportLocation(String output) {
    if (!mounted) return;
    setState(() => _toastOutput = output);
  }

  Future<void> _openToastOutput() async {
    final output = _toastOutput;
    if (output == null || !Platform.isWindows) return;
    try {
      final file = File(output);
      if (file.existsSync()) {
        await Process.start('explorer.exe', ['/select,$output']);
      } else if (file.parent.existsSync()) {
        await Process.start('explorer.exe', [file.parent.path]);
      }
    } on Object {
      _showNotice('无法打开导出位置，请在文件管理器中查找。');
    }
  }

  // InkWell and TextButton activate during pointer-up dispatch. Never keep a
  // last click for a subsequent keyboard or accessibility action.
  void _rememberTap(PointerUpEvent event) {
    _tapOrigin = event.localPosition;
    scheduleMicrotask(() => _tapOrigin = null);
  }

  Future<void> _chooseBook() async {
    if (_isChoosingFile || _review.currentState?.saving == true) return;
    final origin = _tapOrigin;
    setState(() => _isChoosingFile = true);
    XFile? selected;
    try {
      final picker = widget.bookPicker;
      selected = picker == null
          ? await openFile(acceptedTypeGroups: <XTypeGroup>[_bookTypes])
          : await picker();
    } on Exception {
      if (mounted) _showNotice('打开文件时遇到问题，请稍后重试。');
    } finally {
      if (mounted) setState(() => _isChoosingFile = false);
    }
    if (mounted && selected != null) await _acceptBook(selected, origin);
  }

  Future<void> _acceptBook(XFile selected, Offset? origin) async {
    if (_review.currentState?.saving == true) return;
    if (!_isSupported(selected.name)) {
      _showNotice('暂时支持 TXT、EPUB 和 DOCX 文件。');
      return;
    }
    if (_review.currentState?.unsaved == true) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('更换书稿？'),
          content: const Text('当前书稿还有未导出的修订，更换后将丢失这些修订和保留选择。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('继续整理'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('放弃并更换'),
            ),
          ],
        ),
      );
      if (!mounted || replace != true) return;
    }
    final request = ++_inspectionRequest;
    _clearPreparedReview();
    _reviewContentRevision++;
    final service = widget.inspectionService;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    setState(() {
      _arrivalRequest++;
      _arrivalOrigin = origin;
      // Match BookArrival._playing from the very first frame so workflow bars
      // never open a frame before the ink overlay is playing. Cleared by
      // BookArrival.onPlayingChanged when the overlay actually finishes.
      _arrivalPlaying = service != null && !reduceMotion;
      _book = selected;
      _hasRecoverableSession = false;
      _step = 0;
      _view = _DeskView.convert;
      _reviewStarted = false;
      _structureWorkspaceOpen = false;
      _restoreReview = null;
      _sessionRestoring = false;
      _review = GlobalKey<ReviewFlowState>();
      _volumeStarts = <int, String>{};
      _simpleRevision++;
      _simpleDraftTitle = null;
      _simpleDraftAuthor = null;
      _simpleDraftFormat = null;
      _inspection = service == null
          ? BookInspectionState.notice(
              BookInspectionStatus.unavailable,
              widget.engineConnected
                  ? '书稿解析接口尚未接入，书稿已保留在当前案卷。'
                  : 'Rust 引擎尚未连接，书稿解析暂不可用。',
            )
          : const BookInspectionState.loading();
    });
    if (service == null) return;
    try {
      final result = await service(selected.path);
      if (!mounted || request != _inspectionRequest) return;
      setState(() => _inspection = BookInspectionState.ready(result));
      _preloadReview();
      _scheduleSessionSave();
    } on Object catch (error) {
      if (!mounted || request != _inspectionRequest) return;
      debugPrint('Book inspection failed: ${error.runtimeType}');
      setState(() {
        _arrivalOrigin = null;
        _inspection = BookInspectionState.failed(
          error is BookInspectionException
              ? error.message
              : '书稿解析未完成。请检查文件是否可读取，然后重新选择书稿。',
        );
      });
      _scheduleSessionSave();
    }
  }

  bool _isSupported(String name) {
    final dot = name.lastIndexOf('.');
    if (dot < 0) return false;
    final extension = name.substring(dot + 1).toLowerCase();
    return const <String>{'txt', 'epub', 'docx'}.contains(extension);
  }

  void _onDropDone(DropDoneDetails details) {
    setState(() => _isDragging = false);
    final files = details.files
        .where((file) => _isSupported(file.name))
        .toList();
    if (files.isEmpty) {
      _showNotice('请拖入 TXT、EPUB 或 DOCX 书籍文件。');
      return;
    }
    if (details.files.length > 1) {
      _showNotice('桌面工作台一次处理一本书，已选取第一本支持的文件。');
    }
    unawaited(_acceptBook(files.first, details.localPosition));
  }

  void _showNotice(String message) {
    if (!mounted) return;
    _toastTimer?.cancel();
    setState(() {
      _toastMessage = message;
      _toastOutput = null;
    });
    _toastTimer = Timer(const Duration(seconds: 6), _dismissNotice);
  }

  void _dismissNotice() {
    _toastTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _toastMessage = null;
      _toastOutput = null;
    });
  }

  void _switchView(_DeskView view) {
    if (_view == view) return;
    setState(() => _view = view);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final prefs = _prefs;
    final book = _book;
    final result = _inspection.inspection;
    final outline = result?.outline;
    final onConvert = _view == _DeskView.convert;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final destination = _review.currentState?.exported == true;
    final saving = _review.currentState?.saving == true;
    final canGoForward =
        onConvert &&
        (book == null
            ? _step == 0
            : _step == 0
            ? outline != null
            : _step == 1
            ? outline != null
            : _step == 5
            ? _reviewStarted && !saving && !destination
            : _reviewStarted);
    final nextLabel = !onConvert
        ? '下一步'
        : _step != 5
        ? '下一步'
        : destination
        ? '已导出'
        : '导出并完成';
    final next = !onConvert
        ? null
        : !canGoForward
        ? null
        : _step == 0 && book == null
        ? _chooseBook
        : _step == 5
        ? () => _review.currentState?.exportNow()
        : () => _goToStep(_step + 1);
    final stepperEnabled = book != null && outline != null;
    // Empty import page hides top/bottom workflow bars in BOTH modes so the
    // drop frame size is identical. Bars appear only for a loaded detailed
    // workspace after the import ink animation finishes, and fade/slide in.
    final barsVisible =
        onConvert && book != null && !prefs.simpleMode && !_arrivalPlaying;
    final scrubBars =
        _modeDragging && book != null && onConvert && !reduceMotion;
    final content = Column(
      children: [
        _DeskTopBar(
          view: _view,
          onView: _switchView,
          preferences: prefs,
          onOpenSettings: _openSettings,
          onToggleTheme: _toggleTheme,
          onModeChanged: _setMode,
          onModePositionChanged: _handleModePosition,
          onModeDraggingChanged: _handleModeDraggingChanged,
          engineConnected: widget.engineConnected,
        ),
        DeskSlideBar(
          visible: barsVisible,
          progress: scrubBars ? _modeProgress : null,
          transitionTag: (prefs.simpleMode, barsVisible),
          edge: DeskBarEdge.top,
          child: DeskStepBar(
            step: _step,
            labels: _stepLabels,
            ready: stepperEnabled,
            onSelect: _goToStep,
          ),
        ),
        Expanded(
          child: IndexedStack(
            key: const ValueKey('desk-body-indexed-stack'),
            index: _view == _DeskView.convert ? 0 : 1,
            sizing: StackFit.expand,
            children: [
              // Keep both workspaces mounted in fixed slots so switching
              // modes never loses filled-in state. Empty picker swaps text
              // directly while the frame stretches with the bars; a loaded
              // book fades out the old page and floats in the new one.
              _LoadedModeTransition(
                simple: prefs.simpleMode,
                animate: book != null && onConvert && !reduceMotion,
                singleSurface: _step == 3,
                progress: _modeProgress,
                detailed: _convertBody(book, result),
                fast: _ModeStableReview(
                  revision: Object.hash(
                    _reviewContentRevision,
                    _isDragging,
                    _isChoosingFile,
                    _inspection.status,
                    _hasRecoverableSession,
                    _sessionRestoring,
                  ),
                  child: SimpleModeWorkspace(
                    key: _simpleWorkspaceKey,
                    book: book,
                    state: _inspection,
                    dragging: _isDragging,
                    choosing: _isChoosingFile,
                    preferences: prefs,
                    store: widget.store,
                    write: widget.reviewWriter,
                    initialTitle: _simpleDraftTitle,
                    initialAuthor: _simpleDraftAuthor,
                    initialFormat: _simpleDraftFormat,
                    hasRecoverableSession: _hasRecoverableSession,
                    onChoose: _chooseBook,
                    onRecover: widget.store == null || _sessionRestoring
                        ? null
                        : _recoverLastSession,
                    onSwitchToDetailed: _toggleMode,
                    onHome: _returnHome,
                    onDraftChanged: _updateSimpleDraft,
                    onPreferencesChanged: _setPreferences,
                    onExported: _onSimpleExported,
                  ),
                ),
              ),
              _view == _DeskView.convert
                  ? const SizedBox.shrink()
                  : _pageBody(),
            ],
          ),
        ),
        DeskSlideBar(
          visible: barsVisible,
          progress: scrubBars ? _modeProgress : null,
          transitionTag: (prefs.simpleMode, barsVisible),
          edge: DeskBarEdge.bottom,
          child: DeskActionBar(
            step: _step,
            canGoBack: _step > 0 && !saving,
            onBack: _step > 0 ? () => _goToStep(_step - 1) : null,
            nextLabel: nextLabel,
            onNext: next,
          ),
        ),
      ],
    );
    return BookArrival(
      request: _arrivalRequest,
      origin: _arrivalOrigin,
      reading: _inspection.status == BookInspectionStatus.loading,
      ready: result != null,
      style: prefs.themeStyle.shared,
      onPlayingChanged: (playing) {
        if (!mounted || _arrivalPlaying == playing) return;
        setState(() => _arrivalPlaying = playing);
      },
      child: Listener(
        onPointerUp: _rememberTap,
        child: _buildWindow(content, palette, book, reduceMotion),
      ),
    );
  }

  Widget _buildWindow(
    Widget content,
    DeskPalette palette,
    XFile? book,
    bool reduceMotion,
  ) {
    return Shortcuts(
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.keyO, control: true):
            _OpenBookIntent(),
        SingleActivator(LogicalKeyboardKey.comma, control: true):
            _OpenSettingsIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _OpenBookIntent: CallbackAction<_OpenBookIntent>(
            onInvoke: (_) {
              unawaited(_chooseBook());
              return null;
            },
          ),
          _OpenSettingsIntent: CallbackAction<_OpenSettingsIntent>(
            onInvoke: (_) {
              _openSettings();
              return null;
            },
          ),
        },
        child: Scaffold(
          backgroundColor: palette.paper,
          body: DropTarget(
            onDragEntered: (_) => setState(() => _isDragging = true),
            onDragExited: (_) => setState(() => _isDragging = false),
            onDragDone: _onDropDone,
            child: PaperBackdrop(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  content,
                  if (_isDragging)
                    Positioned(
                      top: 56,
                      left: 0,
                      right: 0,
                      child: IgnorePointer(
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: palette.cinnabar,
                              borderRadius: BorderRadius.circular(999),
                              boxShadow: [
                                BoxShadow(
                                  color: palette.shadowStrong,
                                  blurRadius: 22,
                                  offset: const Offset(0, 8),
                                ),
                              ],
                            ),
                            child: Text(
                              book == null ? '松开即可载入这本书' : '松开即可更换这本书',
                              style: TextStyle(
                                color: palette.onAccent,
                                fontSize: DeskType.body,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    top: 62,
                    right: 22,
                    child: SafeArea(
                      child: AnimatedSwitcher(
                        duration: reduceMotion
                            ? Duration.zero
                            : const Duration(milliseconds: 280),
                        reverseDuration: reduceMotion
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeOutQuad,
                        layoutBuilder: (current, outgoing) => Stack(
                          alignment: Alignment.topRight,
                          clipBehavior: Clip.none,
                          children: [
                            for (final old in outgoing)
                              ExcludeFocus(
                                child: ExcludeSemantics(
                                  child: IgnorePointer(child: old),
                                ),
                              ),
                            current ?? const SizedBox.shrink(),
                          ],
                        ),
                        transitionBuilder: (child, animation) => FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(.07, -.22),
                              end: Offset.zero,
                            ).animate(animation),
                            child: ScaleTransition(
                              alignment: Alignment.topRight,
                              scale: Tween<double>(
                                begin: .96,
                                end: 1,
                              ).animate(animation),
                              child: child,
                            ),
                          ),
                        ),
                        child: _toastMessage == null
                            ? null
                            : Material(
                                key: ValueKey(_toastMessage),
                                color: Colors.transparent,
                                child: Container(
                                  constraints: const BoxConstraints(
                                    maxWidth: 420,
                                  ),
                                  padding: const EdgeInsets.fromLTRB(
                                    14,
                                    8,
                                    6,
                                    8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: palette.cardRaised,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: palette.line),
                                    boxShadow: [
                                      BoxShadow(
                                        color: palette.shadowStrong.withValues(
                                          alpha: .22,
                                        ),
                                        blurRadius: 18,
                                        offset: const Offset(0, 6),
                                      ),
                                    ],
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        _toastOutput != null
                                            ? Icons.check_circle_rounded
                                            : Icons.info_rounded,
                                        color: _toastOutput != null
                                            ? palette.jade
                                            : palette.cinnabar,
                                        size: 21,
                                      ),
                                      const SizedBox(width: 9),
                                      Flexible(
                                        child: Text(
                                          _toastMessage!,
                                          style: TextStyle(
                                            color: palette.ink,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      if (_toastOutput != null)
                                        TextButton(
                                          onPressed: _openToastOutput,
                                          child: const Text('打开位置'),
                                        ),
                                      IconButton(
                                        tooltip: '关闭提示',
                                        visualDensity: VisualDensity.compact,
                                        onPressed: _dismissNotice,
                                        icon: const Icon(
                                          Icons.close_rounded,
                                          size: 16,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                      ),
                    ),
                  ),
                  if (_settingsMounted) _settingsOverlay(context),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _toggleTheme() async {
    final prefs = _prefs;
    final dark = context.palette.isDark;
    final next = prefs.copyWith(
      themeMode: dark ? DeskThemeMode.light : DeskThemeMode.dark,
    );
    _setPreferences(next);
  }

  /// Fast and detailed share the loaded book; only the interface changes.
  /// Do not bump [_simpleRevision] here so the fast workspace keeps its state
  /// instead of recreating controllers and covers on every switch.
  void _setMode(bool simple) {
    final target = simple ? 0.0 : 1.0;
    if (_prefs.simpleMode == simple) {
      if (!_modeDragging && _modeProgress.value != target) {
        _animateModeProgressTo(target);
      }
      return;
    }
    if (simple) {
      _seedSimpleFromReview();
    } else if (_review.currentState?.usesReaderProfile(_prefs.readerProfile) !=
        true) {
      _review.currentState?.applyReaderProfile(_prefs.readerProfile);
    }
    _setPreferences(_prefs.copyWith(simpleMode: simple));
    if (!_modeDragging) _animateModeProgressTo(target);
  }

  void _toggleMode() => _setMode(!_prefs.simpleMode);

  void _seedSimpleFromReview() {
    final draft = _review.currentState?.simpleDraft;
    if (draft == null) return;
    final title = draft.title;
    final author = draft.author;
    final format = draft.format;
    if (title.trim().isNotEmpty) _simpleDraftTitle = title.trim();
    if (author.trim().isNotEmpty) _simpleDraftAuthor = author.trim();
    if (deskExportFormats.contains(format)) _simpleDraftFormat = format;
    _simpleWorkspaceKey.currentState?.seedFromDetailed(
      title: title,
      author: author,
      format: format,
    );
  }

  void _updateSimpleDraft(String title, String author, String format) {
    _simpleDraftTitle = title;
    _simpleDraftAuthor = author;
    _simpleDraftFormat = format;
  }

  void _onSimpleExported(String message, String output) {
    if (!mounted) return;
    _showNotice(message);
    _exportLocation(output);
  }

  void _setVolumeStarts(Map<int, String> starts) {
    if (!mounted) return;
    setState(() => _volumeStarts = Map<int, String>.of(starts));
    _review.currentState?.updateVolumeStarts(starts);
    _scheduleSessionSave();
  }

  void _scheduleSessionSave() {
    if (_sessionRestoring || widget.store == null) return;
    _sessionController.schedule(_saveSession);
  }

  Map<String, Object?>? _sessionSnapshot() {
    final book = _book;
    final result = _inspection.inspection;
    if (book == null || result == null) return null;
    final review = _reviewStarted
        ? _review.currentState?.exportSession()
        : null;
    final step = review != null || _step < 2 ? _step : math.min(_step, 1);
    return <String, Object?>{
      'version': 1,
      'savedAt': DateTime.now().toUtc().toIso8601String(),
      'path': book.path,
      'fingerprint': result.fingerprint,
      'step': step,
      'volumeStarts': {
        for (final entry in _volumeStarts.entries) '${entry.key}': entry.value,
      },
      'review': ?review,
    };
  }

  Future<void> _saveSession({bool strict = false}) async {
    final store = widget.store;
    if (store == null) return;
    if (_sessionRestoring && strict) throw StateError('恢复尚未完成');
    if (_sessionRestoring) return;
    final session = _sessionSnapshot();
    try {
      if (session == null) {
        await store.clearSession();
      } else {
        await store.writeSession(session);
      }
    } on Object catch (error) {
      if (strict) rethrow;
      debugPrint('无法保存工作流程：${error.runtimeType}');
    }
  }

  /// Writes the current workflow immediately so the installer can stop the app
  /// without losing progress.
  Future<void> flushSession() async {
    _sessionController.cancel();
    if (_book != null && _inspection.inspection == null) {
      throw StateError('书稿仍在载入或尚未完成检查。');
    }
    if (_book != null) await _saveSession(strict: true);
    await widget.store?.flush();
  }

  Map<int, String> _decodeVolumeStarts(Object? raw) {
    if (raw is! Map) return <int, String>{};
    final result = <int, String>{};
    for (final entry in raw.entries) {
      final index = int.tryParse('${entry.key}');
      final value = entry.value;
      if (index != null &&
          index >= 0 &&
          index <= 0xffffffff &&
          value is String &&
          value.trim().isNotEmpty) {
        result[index] = value;
      }
    }
    return result;
  }

  Future<void> _restoreSession(Map<String, dynamic> session) async {
    final path = session['path'];
    final fingerprint = session['fingerprint'];
    if (path is! String ||
        path.isEmpty ||
        !_isSupported(path) ||
        fingerprint is! String ||
        fingerprint.isEmpty) {
      await widget.store?.clearSession();
      return;
    }
    final savedStep = session['step'] is int
        ? (session['step'] as int).clamp(0, 5).toInt()
        : 0;
    final volumes = _decodeVolumeStarts(session['volumeStarts']);
    final review = session['review'] is Map
        ? Map<String, dynamic>.from(session['review'] as Map)
        : null;
    final service = widget.inspectionService;
    final request = ++_inspectionRequest;
    _clearPreparedReview();
    _reviewContentRevision++;
    _sessionRestoring = true;
    setState(() {
      _book = XFile(path);
      _hasRecoverableSession = false;
      _step = 0;
      _view = _DeskView.convert;
      _reviewStarted = false;
      _structureWorkspaceOpen = false;
      _restoreReview = null;
      _review = GlobalKey<ReviewFlowState>();
      _volumeStarts = volumes;
      _inspection = service == null
          ? BookInspectionState.notice(
              BookInspectionStatus.unavailable,
              widget.engineConnected
                  ? '书稿解析接口尚未接入，书稿已保留在当前案卷。'
                  : 'Rust 引擎尚未连接，书稿解析暂不可用。',
            )
          : const BookInspectionState.loading();
    });
    if (service == null) {
      _sessionRestoring = false;
      _showNotice('未能恢复更新前的工作流程：Rust 引擎尚未连接。');
      return;
    }
    try {
      final result = await service(path);
      if (!mounted || request != _inspectionRequest) return;
      final matches = result.fingerprint == fingerprint;
      final canReview = matches && review != null && savedStep >= 2;
      setState(() {
        _inspection = BookInspectionState.ready(result);
        if (matches) {
          _step = canReview ? savedStep : math.min(savedStep, 1);
          _restoreReview = canReview ? review : null;
          _reviewStarted = canReview;
        } else {
          _step = 0;
          _reviewStarted = false;
          _structureWorkspaceOpen = false;
          _restoreReview = null;
          _volumeStarts = <int, String>{};
        }
      });
      _sessionRestoring = false;
      if (!matches) {
        _showNotice('书稿内容已变化，未能恢复更新前的工作流程。');
      } else if (review != null) {
        final title = review['title'];
        final author = review['author'];
        final format = review['format'];
        _simpleDraftTitle = title is String && title.trim().isNotEmpty
            ? title.trim()
            : _simpleDraftTitle;
        _simpleDraftAuthor = author is String && author.trim().isNotEmpty
            ? author.trim()
            : _simpleDraftAuthor;
        _simpleDraftFormat =
            format is String && deskExportFormats.contains(format)
            ? format
            : _simpleDraftFormat;
        setState(() => _simpleRevision++);
      }
      _scheduleSessionSave();
    } on Object catch (error) {
      if (!mounted || request != _inspectionRequest) return;
      debugPrint('Session restore failed: ${error.runtimeType}');
      setState(() {
        _book = null;
        _step = 0;
        _reviewStarted = false;
        _structureWorkspaceOpen = false;
        _restoreReview = null;
        _volumeStarts = <int, String>{};
        _inspection = BookInspectionState.failed(
          error is BookInspectionException
              ? error.message
              : '上次的书稿无法读取，请检查文件后重新选择书稿。',
        );
      });
      _sessionRestoring = false;
      _showNotice('未能恢复更新前的工作流程，请重新选择书稿。');
      await widget.store?.clearSession();
    }
  }
}
