import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import '../version.dart';
import '../widgets/common.dart';

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  static const _name = 'Rogue OBD2 Diagnostic Tool';

  @override
  Widget build(BuildContext context) {
    return SectionPage(title: 'About', children: [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            Image.asset('assets/icon/app_icon.png', width: 64, height: 64, semanticLabel: 'App icon'),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text(_name, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
                const SizedBox(height: 4),
                Text('Version $appVersion (build $appBuildNumber)', style: const TextStyle(color: AppColors.textSecondary)),
                const Text('For Windows 10/11 and Android', style: TextStyle(color: AppColors.textSecondary)),
              ]),
            ),
          ]),
        ),
      ),
      const InfoCard(
        title: 'Safety',
        icon: Icons.shield_outlined,
        child: _Paragraphs([
          'The app reads information from the vehicle. It runs read-only by default: clearing fault codes, and any other '
              'action that changes the vehicle, asks for your confirmation every time and is never run automatically. '
              'It does not reprogram or flash control modules.',
          'Health findings and drive advice are suggestions from fixed rules applied to what the vehicle reported. '
              'They are not a confirmed diagnosis. Have a qualified technician confirm a fault before parts are replaced, '
              'and do not operate the app while driving.',
        ]),
      ),
      const InfoCard(
        title: 'What has been tested',
        icon: Icons.fact_check_outlined,
        child: _Paragraphs([
          'This version has been tested against the built-in simulator only. Bluetooth Classic, Bluetooth LE, Wi-Fi and '
              'USB adapters are supported in the code but have not yet been confirmed on real adapters or vehicles, so no '
              'adapter, vehicle or control module is claimed as verified.',
          'Simulator data is always labelled SIMULATED on screen and in every report.',
        ]),
      ),
      const InfoCard(
        title: 'Fault code descriptions',
        icon: Icons.menu_book_outlined,
        child: _Paragraphs([
          'Descriptions are the app\'s own wording for generic codes. Each one says whether it is a generic interpretation '
              'or a verified manufacturer definition. A code that is not in the library is shown as unknown; the app never '
              'guesses its meaning.',
        ]),
      ),
      const InfoCard(
        title: 'Privacy',
        icon: Icons.lock_outline,
        child: _Paragraphs([
          'Vehicles, scans and notes are kept on this device in an encrypted database. The app has no account, no '
              'analytics and no online service. It uses the network only to reach a Wi-Fi OBD adapter on the local network. '
              'Reports leave the device only when you save, share or print them.',
        ]),
      ),
      InfoCard(
        title: 'Open-source licences',
        icon: Icons.gavel_outlined,
        child: Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () => showLicensePage(
              context: context,
              applicationName: _name,
              applicationVersion: '$appVersion ($appBuildNumber)',
            ),
            icon: const Icon(Icons.description_outlined),
            label: const Text('Show licences'),
          ),
        ),
      ),
    ]);
  }
}

class _Paragraphs extends StatelessWidget {
  const _Paragraphs(this.items);
  final List<String> items;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          Text(items[i], style: const TextStyle(color: AppColors.textSecondary)),
        ],
      ]);
}
