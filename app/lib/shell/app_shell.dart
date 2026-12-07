import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obd_engine/obd_engine.dart';

import '../state/connection.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'sections.dart';

/// Adaptive navigation: a rail on desktop and tablets; on phones a bottom
/// bar for the everyday sections and a drawer with all of them.
final _phoneScaffold = GlobalKey<ScaffoldState>();

class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.location, required this.child});
  final String location;
  final Widget child;

  int get _index {
    final i = sections.indexWhere((s) => location.startsWith(s.path));
    return i < 0 ? 0 : i;
  }

  /// Sections on the phone's bottom bar, by index into [sections]: the
  /// everyday path from connecting to reading codes. Everything else is
  /// under More.
  static const _quickSections = [0, 1, 4, 5];
  static const _shortLabels = {0: 'Home', 1: 'Connect', 4: 'Scan', 5: 'Codes'};

  int get _quickIndex {
    final i = _quickSections.indexOf(_index);
    return i < 0 ? _quickSections.length : i;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final width = MediaQuery.sizeOf(context).width;
    final conn = ref.watch(connectionProvider);
    final status = _ConnectionBadge(conn);
    void go(int i) => context.go(sections[i].path);

    if (width < compactWidth) {
      final quick = _quickIndex;
      return PopScope(
        // Android back: close the menu if it is open, otherwise go to the
        // dashboard, and only leave the app from the dashboard.
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          final scaffold = _phoneScaffold.currentState;
          if (scaffold?.isDrawerOpen ?? false) {
            scaffold!.closeDrawer();
          } else if (_index != 0) {
            go(0);
          } else {
            SystemNavigator.pop();
          }
        },
        child: Scaffold(
          key: _phoneScaffold,
          appBar: AppBar(
            title: Text(sections[_index].label, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600)),
            actions: [_ConnectionDot(conn, onTap: () => go(1)), const SizedBox(width: 8)],
          ),
          drawer: Drawer(
            backgroundColor: AppColors.surface,
            child: SafeArea(
              child: ListView(children: [
                const _Brand(),
                Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 12), child: Align(alignment: Alignment.centerLeft, child: status)),
                for (var i = 0; i < sections.length; i++)
                  ListTile(
                    leading: Icon(sections[i].icon, color: i == _index ? AppColors.accent : AppColors.textSecondary),
                    title: Text(sections[i].label),
                    selected: i == _index,
                    onTap: () {
                      Navigator.of(context).pop();
                      go(i);
                    },
                  ),
              ]),
            ),
          ),
          body: child,
          bottomNavigationBar: NavigationBar(
            selectedIndex: quick,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            onDestinationSelected: (i) {
              if (i == _quickSections.length) {
                _phoneScaffold.currentState?.openDrawer();
              } else {
                go(_quickSections[i]);
              }
            },
            destinations: [
              for (final i in _quickSections)
                NavigationDestination(icon: Icon(sections[i].icon), label: _shortLabels[i] ?? sections[i].label, tooltip: sections[i].label),
              const NavigationDestination(icon: Icon(Icons.menu), label: 'More', tooltip: 'All sections'),
            ],
          ),
        ),
      );
    }
    final extended = width >= 1100;
    return Scaffold(
      body: Row(children: [
        NavigationRail(
          extended: extended,
          minExtendedWidth: 230,
          leading: extended ? const _Brand() : const Padding(padding: EdgeInsets.all(12), child: Icon(Icons.car_repair, color: AppColors.accent)),
          selectedIndex: _index,
          onDestinationSelected: go,
          labelType: extended ? NavigationRailLabelType.none : NavigationRailLabelType.none,
          destinations: [
            for (final s in sections) NavigationRailDestination(icon: Icon(s.icon), label: Text(s.label)),
          ],
        ),
        const VerticalDivider(width: 1),
        Expanded(
          child: Column(children: [
            Container(
              height: 52,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              alignment: Alignment.centerRight,
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.outline))),
              child: status,
            ),
            Expanded(child: child),
          ]),
        ),
      ]),
    );
  }
}

class _Brand extends StatelessWidget {
  const _Brand();
  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.fromLTRB(16, 20, 16, 16),
        child: Row(children: [
          Icon(Icons.car_repair, color: AppColors.accent),
          SizedBox(width: 10),
          SizedBox(
            width: 150,
            child: Text('Rogue OBD2 Diagnostic Tool', maxLines: 2, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
          ),
        ]),
      );
}

class _ConnectionBadge extends StatelessWidget {
  const _ConnectionBadge(this.c);
  final ConnectionInfo c;
  @override
  Widget build(BuildContext context) {
    final (label, level) = _describe(c);
    return StatusPill(label, level);
  }
}

/// Phones: the connection state as a coloured dot, which opens Connect.
class _ConnectionDot extends StatelessWidget {
  const _ConnectionDot(this.c, {required this.onTap});
  final ConnectionInfo c;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final (label, level) = _describe(c);
    final color = statusColor(level);
    return IconButton(
      tooltip: label,
      onPressed: onTap,
      icon: Icon(c.simulated && c.state == SessionState.ready ? Icons.science_outlined : Icons.circle, color: color, size: c.simulated ? 22 : 14),
    );
  }
}

(String, StatusLevel) _describe(ConnectionInfo c) => switch (c.state) {
      SessionState.ready => (c.simulated ? 'Simulator connected' : 'Vehicle connected', c.simulated ? StatusLevel.info : StatusLevel.ok),
      SessionState.connectingAdapter => ('Connecting adapter', StatusLevel.warning),
      SessionState.detectingProtocol => ('Detecting protocol', StatusLevel.warning),
      SessionState.reconnecting => ('Reconnecting', StatusLevel.warning),
      SessionState.failed => ('Connection failed', StatusLevel.critical),
      _ => ('Not connected', StatusLevel.idle),
    };
