part of 'desk_home.dart';

extension DeskHomePresentation on DeskHomeState {
  Widget _convertBody(XFile? book, BookInspection? result) {
    if (book == null) {
      return _WelcomePanel(
        simple: false,
        style: _prefs.themeStyle.shared,
        dragging: _isDragging,
        choosing: _isChoosingFile,
        onChoose: _chooseBook,
        hasRecoverableSession: _hasRecoverableSession,
        onRecover: widget.store == null || _sessionRestoring
            ? null
            : _recoverLastSession,
      );
    }
    final outline = result?.outline;
    final children = <Widget>[
      _LoadedPanel(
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
          pendingLargeCount: _review.currentState?.pendingLargeCount,
          onStructureCheck: _openStructureWorkspace,
        )
      else
        const SizedBox.shrink(),
      if (_reviewStarted && result != null)
        _ModeStableReview(
          revision: _reviewContentRevision,
          child: ReviewFlow(
            key: _review,
            path: book.path,
            fingerprint: result.fingerprint,
            inspection: result,
            structureWorkspace: _structureWorkspaceOpen && _step == 1,
            onReturnToOutline: _returnToOutline,
            onOpenStructureWorkspace: _openStructureWorkspace,
            initialTitle: _simpleDraftTitle ?? result.suggestedTitle,
            initialAuthor: _simpleDraftAuthor ?? result.suggestedAuthor,
            preferences: _prefs,
            store: widget.store,
            load: _loadPreparedReview,
            loadLargeLines: _loadPreparedLines,
            write: widget.reviewWriter,
            onRestoreVolumes: _setVolumeStarts,
            volumeStarts: _volumeStarts,
            volumeCount: outline?.volumeCount,
            chapterCount: outline?.chapterCount,
            initialTabIndex: _step <= 2 ? 0 : _step - 2,
            startOnExport: _step == 5,
            initialSession: _restoreReview,
            onStateChanged: _scheduleSessionSave,
            onPreferencesChanged: _setPreferences,
            onStepChanged: _reviewStepChanged,
            onExportComplete: _exportComplete,
            onExportLocation: _exportLocation,
          ),
        )
      else
        const SizedBox.shrink(),
    ];
    final margin = DeskGrid.gutter(MediaQuery.sizeOf(context).width);
    final vertical = MediaQuery.sizeOf(context).height < 720 ? 8.0 : 12.0;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: margin, vertical: vertical),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: DeskGrid.width),
          child: IndexedStack(
            index: _step == 1 && _structureWorkspaceOpen
                ? 2
                : (_step <= 1 ? _step : 2),
            sizing: StackFit.expand,
            children: children,
          ),
        ),
      ),
    );
  }

  Widget _pageBody() {
    final margin = MediaQuery.sizeOf(context).width < 620 ? 12.0 : 22.0;
    return Padding(
      padding: EdgeInsets.all(margin),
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

  Future<void> _showSettingsAbout() => showDialog<void>(
    context: context,
    builder: (context) => Dialog(
      key: const ValueKey('settings-about-dialog'),
      child: SizedBox(
        width: 720,
        height: math.min(740, MediaQuery.sizeOf(context).height - 80),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      '关于与致谢',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('settings-about-close'),
                    tooltip: '返回设置',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Expanded(child: DeskAboutView()),
            ],
          ),
        ),
      ),
    ),
  );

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
                  onAbout: () => unawaited(_showSettingsAbout()),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
