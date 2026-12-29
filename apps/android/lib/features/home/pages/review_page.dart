import 'package:material_ui/material_ui.dart';

import '../home_controller.dart';
import '../manual_revision_controller.dart';
import '../widgets/cleanup_review_module.dart';

/// Optional full-window host; the detailed home embeds the very same panel.
class ReviewPage extends StatelessWidget {
  const ReviewPage({super.key, required this.controller, required this.manual});
  final HomeController controller;
  final ManualRevisionController manual;

  @override
  Widget build(BuildContext context) => Scaffold(
    key: const ValueKey('review-page'),
    appBar: AppBar(title: const Text('清理正文复核')),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: CleanupReviewModule(
        controller: controller,
        manual: manual,
        onFinished: () {
          if (Navigator.of(context).canPop()) Navigator.of(context).pop();
        },
      ),
    ),
  );
}
