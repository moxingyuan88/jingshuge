import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:jingshuge_cover_art/book_arrival.dart';
import 'package:jingshuge_cover_art/ink_excerpt.dart';
import 'package:material_ui/material_ui.dart';

import '../src/rust/api.dart' as bridge;
import 'book_inspection.dart';
import 'cover_art.dart';
import 'desk_chrome.dart';
import 'desk_drawer.dart';
import 'desk_pages.dart';
import 'desk_theme.dart';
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

const _stepLabels = <String>['选择文件', '章节分卷', '清理正文', '书籍信息', '排版', '导出'];
const _stepNumerals = <String>['一', '二', '三', '四', '五', '六'];

enum _DeskView { convert, history, about }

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

class DeskHomeState extends State<DeskHome>
    with SingleTickerProviderStateMixin {
  XFile? _book;
  bool _isDragging = false;
  bool _isChoosingFile = false;
  int _inspectionRequest = 0;
  int _arrivalRequest = 0;
  String? _arrivalExcerpt;
  BookInspectionState _inspection = const BookInspectionState.idle();
  Map<int, String> _volumeStarts = <int, String>{};
  int _step = 0;
  bool _reviewStarted = false;
  GlobalKey<ReviewFlowState> _review = GlobalKey<ReviewFlowState>();
  _DeskView _view = _DeskView.convert;
  DesktopPreferences? _localPreferences;
  String? _toastMessage;
  String? _toastOutput;
  Timer? _toastTimer;
  final _sessionController = SessionSaveController();
  bool _sessionRestoring = false;
  Map<String, dynamic>? _restoreReview;
  int _simpleRevision = 0;
  String? _simpleDraftTitle;
  String? _simpleDraftAuthor;
  String? _simpleDraftFormat;

  late final AnimationController _settingsController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 230),
  );
  bool _settingsMounted = false;

  DesktopPreferences get _prefs => _localPreferences ?? widget.preferences;

  @override
  void initState() {
    super.initState();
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
    }
  }

  @override
  void didUpdateWidget(covariant DeskHome oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.preferences != widget.preferences) {
      _localPreferences = null;
    }
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    _sessionController.dispose();
    _settingsController.dispose();
    super.dispose();
  }

  void _setPreferences(DesktopPreferences next) {
    setState(() => _localPreferences = next);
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
      setState(() => _step = step);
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
    setState(() => _step = step);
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
    setState(() {
      _book = null;
      _arrivalExcerpt = null;
      _inspection = const BookInspectionState.idle();
      _volumeStarts = <int, String>{};
      _step = 0;
      _reviewStarted = false;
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

  Future<void> _chooseBook() async {
    if (_isChoosingFile || _review.currentState?.saving == true) return;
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
    if (mounted && selected != null) await _acceptBook(selected);
  }

  Future<void> _acceptBook(XFile selected) async {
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
    final service = widget.inspectionService;
    setState(() {
      _arrivalRequest++;
      _arrivalExcerpt = null;
      _book = selected;
      _step = 0;
      _view = _DeskView.convert;
      _reviewStarted = false;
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
    final animate =
        _prefs.simpleMode && !MediaQuery.disableAnimationsOf(context);
    if (animate && selected.name.toLowerCase().endsWith('.txt')) {
      unawaited(_sampleArrival(request, selected.path));
    }
    try {
      final result = await service(selected.path);
      if (!mounted || request != _inspectionRequest) return;
      if (animate && result.sourceFormat != 'txt') {
        _arrivalExcerpt = inkExcerpt(result.suggestedDescription);
      }
      setState(() => _inspection = BookInspectionState.ready(result));
      _scheduleSessionSave();
    } on Object catch (error) {
      if (!mounted || request != _inspectionRequest) return;
      debugPrint('Book inspection failed: ${error.runtimeType}');
      setState(() {
        _arrivalExcerpt = null;
        _inspection = BookInspectionState.failed(
          error is BookInspectionException
              ? error.message
              : '书稿解析未完成。请检查文件是否可读取，然后重新选择书稿。',
        );
      });
      _scheduleSessionSave();
    }
  }

  Future<void> _sampleArrival(int request, String path) async {
    final excerpt = await readInkExcerpt(path);
    if (!mounted ||
        request != _inspectionRequest ||
        !_prefs.simpleMode ||
        _inspection.status == BookInspectionStatus.failed ||
        excerpt == null) {
      return;
    }
    setState(() => _arrivalExcerpt = excerpt);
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
    unawaited(_acceptBook(files.first));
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
        ? (book == null ? '选择书稿' : '下一步')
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
    final content = Column(
      children: [
        _DeskTopBar(
          view: _view,
          onView: _switchView,
          preferences: prefs,
          onOpenSettings: _openSettings,
          onToggleTheme: _toggleTheme,
          onToggleMode: _toggleMode,
          engineConnected: widget.engineConnected,
        ),
        if (onConvert && !prefs.simpleMode)
          _DeskStepper(step: _step, ready: stepperEnabled, onSelect: _goToStep),
        Expanded(
          child: IndexedStack(
            index: _view == _DeskView.convert ? 0 : 1,
            sizing: StackFit.expand,
            children: [
              // Keep both workspaces mounted so switching modes keeps the
              // loaded book and everything already filled in.
              _ModeFade(
                simple: prefs.simpleMode,
                child: IndexedStack(
                  index: prefs.simpleMode ? 1 : 0,
                  sizing: StackFit.expand,
                  children: [
                    _convertBody(book, result),
                    BookArrival(
                      request: _arrivalRequest,
                      excerpt: _arrivalExcerpt,
                      reading:
                          prefs.simpleMode &&
                          _inspection.status == BookInspectionStatus.loading,
                      ready: prefs.simpleMode && result != null,
                      style: prefs.themeStyle.shared,
                      child: SimpleModeWorkspace(
                        key: ValueKey('simple-$_simpleRevision'),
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
                        onChoose: _chooseBook,
                        onSwitchToDetailed: _toggleMode,
                        onHome: _returnHome,
                        onDraftChanged: _updateSimpleDraft,
                        onPreferencesChanged: _setPreferences,
                        onExported: _onSimpleExported,
                      ),
                    ),
                  ],
                ),
              ),
              _view == _DeskView.convert
                  ? const SizedBox.shrink()
                  : _pageBody(),
            ],
          ),
        ),
        if (onConvert && !prefs.simpleMode)
          _DeskFooter(
            step: _step,
            canGoBack: _step > 0 && !saving,
            onBack: _step > 0 ? () => _goToStep(_step - 1) : null,
            nextLabel: nextLabel,
            onNext: next,
          ),
      ],
    );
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

  /// Simple and detailed share the loaded book; only the interface changes.
  void _toggleMode() {
    final next = !_prefs.simpleMode;
    if (next) {
      _seedSimpleFromReview();
    } else {
      _review.currentState?.applyReaderProfile(_prefs.readerProfile);
    }
    setState(() => _simpleRevision++);
    _setPreferences(_prefs.copyWith(simpleMode: next));
  }

  void _seedSimpleFromReview() {
    final session = _review.currentState?.exportSession();
    if (session == null) return;
    final title = session['title'];
    final author = session['author'];
    final format = session['format'];
    if (title is String && title.trim().isNotEmpty) {
      _simpleDraftTitle = title.trim();
    }
    if (author is String && author.trim().isNotEmpty) {
      _simpleDraftAuthor = author.trim();
    }
    if (format is String && deskExportFormats.contains(format)) {
      _simpleDraftFormat = format;
    }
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
    _sessionRestoring = true;
    setState(() {
      _book = XFile(path);
      _step = 0;
      _view = _DeskView.convert;
      _reviewStarted = false;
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
