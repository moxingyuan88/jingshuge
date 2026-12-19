import 'package:material_ui/material_ui.dart';

import '../../core/engine/engine_gateway.dart';
import '../../core/files/book_picker.dart';
import '../../core/platform/app_platform.dart';
import 'home_controller.dart';
import 'widgets/probe_card.dart';
import 'widgets/scope_card.dart';
import 'widgets/status_card.dart';

/// Compact home page used by the Android base framework.
class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.platform,
    this.engine,
    this.pickBook,
  });

  final AppPlatform platform;
  final EngineGateway? engine;
  final BookPicker? pickBook;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final HomeController _controller;

  @override
  void initState() {
    super.initState();
    _controller = HomeController(
      platform: widget.platform,
      engine: widget.engine,
      pickBook: widget.pickBook,
    );
    _controller.start();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('净书阁')),
      body: SafeArea(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              const HomeHeader(),
              StatusCard(
                icon: Icons.memory_outlined,
                title: 'Rust 引擎',
                status: _controller.engineReady ? '已连接' : '未连接',
                statusColor: _controller.engineReady
                    ? colors.primary
                    : colors.error,
                lines: [
                  _controller.engineMessage,
                  '运行库：${_controller.engineLibrary}',
                ],
              ),
              StatusCard(
                icon: Icons.folder_shared_outlined,
                title: '应用数据目录',
                status: _controller.platformId,
                statusColor: colors.primary,
                lines: [_controller.storageMessage],
              ),
              ProbeCard(
                busy: _controller.probing,
                onPick: _controller.pickAndProbe,
                result: _controller.probe,
                error: _controller.probeError,
              ),
              const ScopeCard(),
            ],
          ),
        ),
      ),
    );
  }
}
