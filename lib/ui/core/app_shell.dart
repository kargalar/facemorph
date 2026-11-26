import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../config/app_constants.dart';
import '../../core/l10n/app_strings.dart';
import 'studio_widgets.dart';

class AppShell extends StatelessWidget {
  const AppShell({
    required this.navigationShell,
    this.offlineMode = false,
    super.key,
  });

  final StatefulNavigationShell navigationShell;
  final bool offlineMode;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final colors = AppColors.of(context);
    final destinations = [
      if (!offlineMode)
        NavigationDestination(
          icon: const Icon(Icons.explore_outlined),
          selectedIcon: const Icon(Icons.explore_rounded),
          label: strings.explore,
        ),
      NavigationDestination(
        icon: const Icon(Icons.circle_outlined),
        selectedIcon: const Icon(Icons.circle),
        label: strings.today,
      ),
      NavigationDestination(
        icon: const Icon(Icons.person_outline_rounded),
        selectedIcon: const Icon(Icons.person_rounded),
        label: strings.profile,
      ),
    ];
    final selectedIndex = offlineMode
        ? (navigationShell.currentIndex - 1).clamp(0, destinations.length - 1)
        : navigationShell.currentIndex;
    return LayoutBuilder(
      builder: (context, constraints) {
        final useRail =
            constraints.maxWidth >= AppConstants.largeScreenBreakpoint;
        if (useRail) {
          return Scaffold(
            body: Row(
              children: [
                ColoredBox(
                  color: colors.surface,
                  child: SafeArea(
                    child: NavigationRail(
                      backgroundColor: colors.surface,
                      selectedIndex: selectedIndex,
                      onDestinationSelected: _goBranch,
                      labelType: NavigationRailLabelType.all,
                      leading: Padding(
                        padding: const EdgeInsets.only(top: 8, bottom: 22),
                        child: Column(
                          children: [
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: colors.borderStrong),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(11),
                                child: Image.asset(
                                  'assets/branding/oneframe_icon.png',
                                  fit: BoxFit.cover,
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              strings.appName,
                              style: Theme.of(context).textTheme.labelLarge
                                  ?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.4,
                                  ),
                            ),
                          ],
                        ),
                      ),
                      destinations: destinations
                          .map(
                            (item) => NavigationRailDestination(
                              icon: item.icon,
                              selectedIcon: item.selectedIcon,
                              label: Text(item.label),
                            ),
                          )
                          .toList(),
                    ),
                  ),
                ),
                VerticalDivider(width: 1, color: colors.border),
                Expanded(child: navigationShell),
              ],
            ),
          );
        }
        return Scaffold(
          body: navigationShell,
          bottomNavigationBar: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: colors.border)),
            ),
            child: NavigationBar(
              selectedIndex: selectedIndex,
              onDestinationSelected: _goBranch,
              destinations: destinations,
            ),
          ),
        );
      },
    );
  }

  void _goBranch(int index) {
    final branchIndex = offlineMode ? index + 1 : index;
    navigationShell.goBranch(
      branchIndex,
      initialLocation: branchIndex == navigationShell.currentIndex,
    );
  }
}

class ConstrainedPage extends StatelessWidget {
  const ConstrainedPage({
    required this.child,
    this.padding = const EdgeInsets.all(20),
    super.key,
  });

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: AppConstants.maxContentWidth,
        ),
        child: Padding(padding: padding, child: child),
      ),
    ),
  );
}
