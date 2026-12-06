import 'package:material_ui/material_ui.dart';

import '../widgets/common.dart';

class ReportsScreen extends StatelessWidget {
  const ReportsScreen({super.key});
  @override
  Widget build(BuildContext context) => const SectionPage(title: 'Diagnostic Reports', children: [
        PlannedFeatureCard(phase: 'Phase 6', items: [
          'Professional PDF health reports',
          'Save, print and share',
          'Export to PDF, CSV and JSON',
          'Compare reports between scans',
        ]),
      ]);
}
