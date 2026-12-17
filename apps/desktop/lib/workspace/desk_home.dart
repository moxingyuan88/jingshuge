import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../src/rust/api.dart' as bridge;
import 'book_inspection.dart';
import 'desk_chrome.dart';
import 'desk_drawer.dart';
import 'desk_pages.dart';
import 'desk_theme.dart';
import 'desktop_data.dart';
import 'outline_workspace.dart';
import 'review_flow.dart';
import 'update_check.dart';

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
  Timer? _sessionTimer;
  bool _sessionRestoring = false;
  Map<String, dynamic>? _restoreReview;

  late final AnimationController _settingsController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 230),
  );
  bool _settingsMounted = false;

  DesktopPreferences get _prefs => _localPreferences ?? widget.preferences;

  @override
  void initState() {
    super.initState();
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
    _sessionTimer?.cancel();
    _settingsController.dispose();
    super.dispose();
  }

  void _setPreferences(DesktopPreferences next) {
    setState(() => _localPreferences = next);
    widget.onPreferencesChanged?.call(next);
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
    setState(() {
      _step = 0;
      _reviewStarted = false;
      _restoreReview = null;
      _review = GlobalKey<ReviewFlowState>();
    });
    _scheduleSessionSave();
    _showNotice(message);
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
      _book = selected;
      _step = 0;
      _view = _DeskView.convert;
      _reviewStarted = false;
      _restoreReview = null;
      _sessionRestoring = false;
      _review = GlobalKey<ReviewFlowState>();
      _volumeStarts = <int, String>{};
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
      _scheduleSessionSave();
    } on Object catch (error) {
      if (!mounted || request != _inspectionRequest) return;
      debugPrint('Book inspection failed: ${error.runtimeType}');
      setState(() {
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
    unawaited(_acceptBook(files.first));
  }

  void _showNotice(String message) {
    if (!mounted) return;
    _toastTimer?.cancel();
    setState(() {
      _toastMessage = message;
      _toastOutput = null;
    });
    _toastTimer = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _toastMessage = null);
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
          engineConnected: widget.engineConnected,
        ),
        if (onConvert)
          _DeskStepper(step: _step, ready: stepperEnabled, onSelect: _goToStep),
        Expanded(
          child: IndexedStack(
            index: _view == _DeskView.convert ? 0 : 1,
            sizing: StackFit.expand,
            children: [
              // Keep the six-step workspace mounted while browsing history or
              // about so review selections and running exports are not lost.
              _convertBody(book, result),
              _view == _DeskView.convert
                  ? const SizedBox.shrink()
                  : _pageBody(),
            ],
          ),
        ),
        if (onConvert)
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
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (_toastMessage != null)
                    Positioned(
                      top: 62,
                      right: 22,
                      child: SafeArea(
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 240),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          transitionBuilder: (child, animation) =>
                              FadeTransition(
                                opacity: animation,
                                child: SlideTransition(
                                  position: Tween<Offset>(
                                    begin: const Offset(.08, -.15),
                                    end: Offset.zero,
                                  ).animate(animation),
                                  child: child,
                                ),
                              ),
                          child: Material(
                            key: ValueKey(_toastMessage),
                            color: Colors.transparent,
                            child: Container(
                              constraints: const BoxConstraints(maxWidth: 420),
                              padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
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
                                    _toastMessage!.startsWith('导出完成')
                                        ? Icons.check_circle_rounded
                                        : Icons.info_rounded,
                                    color: _toastMessage!.startsWith('导出完成')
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
                                  if (_toastOutput != null &&
                                      _toastMessage!.startsWith('导出完成'))
                                    TextButton(
                                      onPressed: _openToastOutput,
                                      child: const Text('打开位置'),
                                    ),
                                  IconButton(
                                    tooltip: '关闭提示',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () {
                                      _toastTimer?.cancel();
                                      setState(() => _toastMessage = null);
                                    },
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

  Widget _convertBody(XFile? book, BookInspection? result) {
    final outline = result?.outline;
    final children = <Widget>[
      _ChooseStep(
        book: book,
        state: _inspection,
        dragging: _isDragging,
        choosing: _isChoosingFile,
        onChoose: _chooseBook,
      ),
      if (outline != null)
        OutlineWorkspace(
          key: ObjectKey(result),
          inspection: result!,
          volumeStarts: _volumeStarts,
          onVolumeStartsChanged: _setVolumeStarts,
        )
      else
        const SizedBox.shrink(),
      if (_reviewStarted && result != null)
        ReviewFlow(
          key: _review,
          path: book!.path,
          fingerprint: result.fingerprint,
          inspection: result,
          initialTitle: result.suggestedTitle,
          initialAuthor: result.suggestedAuthor,
          preferences: _prefs,
          store: widget.store,
          load: widget.reviewLoader ?? bridge.reviewBook,
          loadLargeLines:
              widget.reviewLargeLinesLoader ?? bridge.previewLargeLines,
          write: widget.reviewWriter,
          onRestoreVolumes: _setVolumeStarts,
          volumeStarts: _volumeStarts,
          volumeCount: outline?.volumeCount,
          chapterCount: outline?.chapterCount,
          initialTabIndex: _step <= 2 ? 0 : _step - 2,
          startOnExport: _step == 5,
          initialSession: _restoreReview,
          onStateChanged: _scheduleSessionSave,
          onStepChanged: _reviewStepChanged,
          onExportComplete: _exportComplete,
          onExportLocation: _exportLocation,
        )
      else
        const SizedBox.shrink(),
    ];
    final margin = MediaQuery.sizeOf(context).width < 620 ? 12.0 : 18.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(margin, 10, margin, 8),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: IndexedStack(
            index: _step <= 1 ? _step : 2,
            sizing: StackFit.expand,
            children: children,
          ),
        ),
      ),
    );
  }

  void _setVolumeStarts(Map<int, String> starts) {
    if (!mounted) return;
    setState(() => _volumeStarts = Map<int, String>.of(starts));
    _review.currentState?.updateVolumeStarts(starts);
    _scheduleSessionSave();
  }

  void _scheduleSessionSave() {
    if (_sessionRestoring || widget.store == null) return;
    _sessionTimer?.cancel();
    _sessionTimer = Timer(const Duration(milliseconds: 400), () {
      _sessionTimer = null;
      unawaited(_saveSession());
    });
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

  Future<void> _saveSession() async {
    final store = widget.store;
    if (store == null || _sessionRestoring) return;
    final session = _sessionSnapshot();
    try {
      if (session == null) {
        await store.clearSession();
      } else {
        await store.writeSession(session);
      }
    } on FileSystemException catch (error) {
      debugPrint('无法保存工作流程：$error');
    }
  }

  /// Writes the current workflow immediately so the installer can stop the app
  /// without losing progress.
  Future<void> flushSession() async {
    _sessionTimer?.cancel();
    _sessionTimer = null;
    try {
      await _saveSession();
    } on Object catch (error) {
      debugPrint('无法保存工作流程：$error');
    }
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

  Widget _pageBody() {
    final margin = MediaQuery.sizeOf(context).width < 620 ? 12.0 : 22.0;
    if (_view == _DeskView.history) {
      return Padding(
        padding: EdgeInsets.fromLTRB(margin, 14, margin, 16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1040),
            child: DeskHistoryView(
              store: widget.store,
              outputDirectory: _prefs.effectiveOutputDirectory,
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(margin, 14, margin, 16),
      child: SingleChildScrollView(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: const DeskAboutView(),
          ),
        ),
      ),
    );
  }

  Widget _settingsOverlay(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final drawerWidth = math.min(435.0, size.width - 28);
    return AnimatedBuilder(
      animation: _settingsController,
      builder: (context, _) {
        final value = Curves.easeOutCubic.transform(_settingsController.value);
        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: IgnorePointer(
                ignoring: value == 0,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _closeSettings,
                  child: ColoredBox(
                    color: Colors.black.withValues(alpha: .34 * value),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 0,
              bottom: 0,
              right: 0,
              width: drawerWidth,
              child: Transform.translate(
                offset: Offset((1 - value) * drawerWidth, 0),
                child: DeskSettingsDrawer(
                  preferences: _prefs,
                  store: widget.store,
                  checker: widget.updateChecker,
                  onOpenUrl: widget.onOpenUpdateUrl,
                  customCleanupValidator: widget.customCleanupValidator,
                  onChanged: _setPreferences,
                  onClose: _closeSettings,
                  onAbout: () {
                    _switchView(_DeskView.about);
                    unawaited(_closeSettings());
                  },
                ),
              ),
            ),
          ],
        );
      },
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
    required this.engineConnected,
  });

  final _DeskView view;
  final ValueChanged<_DeskView> onView;
  final DesktopPreferences preferences;
  final VoidCallback onOpenSettings;
  final Future<void> Function() onToggleTheme;
  final bool engineConnected;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final compact = MediaQuery.sizeOf(context).width < 790;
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
                        fontSize: 18,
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
                          fontSize: 11.5,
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
                            fontSize: 10,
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
        foregroundColor: selected ? palette.paper : palette.inkSoft,
        backgroundColor: selected ? palette.ink : Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: const TextStyle(
          fontFamily: DeskType.sans,
          fontFamilyFallback: DeskType.fallback,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
      ),
      child: Text(label),
    );
  }
}

class _DeskStepper extends StatelessWidget {
  const _DeskStepper({
    required this.step,
    required this.ready,
    required this.onSelect,
  });

  final int step;
  final bool ready;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: palette.lineSoft)),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100),
          child: Row(
            children: [
              for (var i = 0; i < _stepLabels.length; i++) ...[
                if (i > 0)
                  Expanded(
                    child: Container(
                      height: 1,
                      margin: const EdgeInsets.symmetric(horizontal: 9),
                      color: i < step && ready ? palette.jade : palette.line,
                    ),
                  ),
                _StepNode(
                  key: ValueKey('workflow-step-${i + 1}'),
                  index: i,
                  label: _stepLabels[i],
                  active: i == step,
                  done: ready && i < step,
                  enabled: i == 0 || ready || i == step,
                  onTap: () => onSelect(i),
                ),
              ],
            ],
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
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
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
                    fontSize: 10.5,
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
                  fontSize: 12.5,
                  height: 1.2,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                  color: active ? palette.ink : textColor,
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
    final wideNext = nextLabel.length > 3;
    return Container(
      height: 58,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: BoxDecoration(
        color: palette.paper.withValues(alpha: palette.isDark ? .72 : .72),
        border: Border(top: BorderSide(color: palette.lineSoft)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 116,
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
                  fontSize: 12,
                  color: palette.inkFaint,
                  decoration: TextDecoration.none,
                ),
              ),
            ),
          ),
          SizedBox(
            width: wideNext ? 148 : 116,
            height: 38,
            child: FilledButton(
              onPressed: onNext,
              style: FilledButton.styleFrom(padding: EdgeInsets.zero),
              child: Text(nextLabel),
            ),
          ),
        ],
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
                fontSize: 10.5,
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
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: palette.inkSoft,
              decoration: TextDecoration.none,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            note,
            style: TextStyle(
              fontSize: 10.5,
              color: palette.inkFaint,
              decoration: TextDecoration.none,
            ),
          ),
        ],
      ),
    );
  }
}

class _ChooseStep extends StatelessWidget {
  const _ChooseStep({
    required this.book,
    required this.state,
    required this.dragging,
    required this.choosing,
    required this.onChoose,
  });

  final XFile? book;
  final BookInspectionState state;
  final bool dragging;
  final bool choosing;
  final VoidCallback onChoose;

  @override
  Widget build(BuildContext context) {
    final currentBook = book;
    if (currentBook == null) {
      return _WelcomePanel(
        dragging: dragging,
        choosing: choosing,
        onChoose: onChoose,
      );
    }
    return _LoadedPanel(
      book: currentBook,
      state: state,
      dragging: dragging,
      choosing: choosing,
      onChoose: onChoose,
    );
  }
}

class _WelcomePanel extends StatelessWidget {
  const _WelcomePanel({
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
    return LayoutBuilder(
      builder: (context, box) {
        final tight = box.maxHeight < 430;
        return Semantics(
          button: true,
          label: '选择书稿文件，支持 TXT、EPUB 和 DOCX',
          child: MouseRegion(
            cursor: choosing
                ? SystemMouseCursors.progress
                : SystemMouseCursors.click,
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: choosing ? null : onChoose,
                child: CustomPaint(
                  foregroundPainter: _DashedBorderPainter(
                    color: dragging
                        ? palette.cinnabar
                        : palette.inkFaint.withValues(alpha: .55),
                    radius: 12,
                    dashed: true,
                  ),
                  child: Container(
                    decoration: BoxDecoration(
                      color: dragging
                          ? palette.cinnabar.withValues(alpha: .055)
                          : palette.card.withValues(
                              alpha: palette.isDark ? .12 : .20,
                            ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: SingleChildScrollView(
                      physics: tight
                          ? null
                          : const NeverScrollableScrollPhysics(),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: tight ? 0 : box.maxHeight,
                        ),
                        child: Center(
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: tight ? 16 : 26,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  choosing ? '载' : '卷',
                                  style: TextStyle(
                                    fontFamily: DeskType.kai,
                                    fontFamilyFallback: const ['KaiTi'],
                                    fontSize: tight ? 40 : 56,
                                    height: 1.1,
                                    fontWeight: FontWeight.w600,
                                    color: palette.cinnabar,
                                    decoration: TextDecoration.none,
                                  ),
                                ),
                                SizedBox(height: tight ? 4 : 10),
                                Text(
                                  dragging
                                      ? '松开，把书稿放进净书阁'
                                      : '把 TXT、EPUB 或 DOCX 拖到这里',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontFamily: DeskType.serif,
                                    fontFamilyFallback: const ['SimSun'],
                                    fontSize: tight ? 21 : 26,
                                    height: 1.35,
                                    fontWeight: FontWeight.w600,
                                    color: palette.ink,
                                    decoration: TextDecoration.none,
                                  ),
                                ),
                                SizedBox(height: tight ? 5 : 8),
                                Text(
                                  choosing
                                      ? '正在打开文件选择器…'
                                      : dragging
                                      ? '文件只在本机处理'
                                      : '点这里选文件 · 只在本机处理',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: palette.inkFaint,
                                    decoration: TextDecoration.none,
                                  ),
                                ),
                                SizedBox(height: tight ? 10 : 16),
                                Wrap(
                                  alignment: WrapAlignment.center,
                                  spacing: 9,
                                  runSpacing: 8,
                                  children: const [
                                    _FormatChip(
                                      letter: 'T',
                                      name: 'TXT',
                                      note: '自动认编码',
                                    ),
                                    _FormatChip(
                                      letter: 'E',
                                      name: 'EPUB',
                                      note: '按自带目录还原',
                                    ),
                                    _FormatChip(
                                      letter: 'D',
                                      name: 'DOCX',
                                      note: 'Word 2007+',
                                    ),
                                  ],
                                ),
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
        constraints: const BoxConstraints(maxWidth: 820),
        child: SingleChildScrollView(
          child: DeskCard(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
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
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const DeskSeal(size: 36, glyph: '卷'),
                    const SizedBox(width: 12),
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
                                fontSize: 17,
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
                              fontSize: 12,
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
                    fontSize: 11.5,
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
                              fontSize: 12.5,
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
                              fontSize: 10.5,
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
      ('字符数', _formatCount(inspection.characterCount)),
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
      height: 55,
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
              fontSize: 10.5,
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
              fontSize: 15,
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
