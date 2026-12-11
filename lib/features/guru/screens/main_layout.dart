import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../navigation/tab_navigation.dart';
import '../../../core/theme.dart';
import '../../../providers/app_providers.dart';
import 'attendance_screen.dart';
import 'class_screen.dart';
import 'home_screen.dart';
import 'lesson_schedule_screen.dart';
import '../theme/guru_design_tokens.dart';

class MainLayout extends ConsumerWidget {
  const MainLayout({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = ref.watch(activeTabProvider);
    final isWali = ref.watch(isWaliProvider);

    Widget buildLayout(BuildContext themedContext) {
      final c = themedContext.colors;
      final roots = isWali
          ? const <Widget>[
              HomeScreen(),
              AttendancePickerScreen(),
              ClassScreen(),
            ]
          : const <Widget>[
              HomeScreen(),
              LessonScheduleScreen(),
              AttendancePickerScreen(),
              ClassScreen(),
            ];
      final selectedIndex = index.clamp(0, roots.length - 1);
      final bottomNavigationBar = isWali
          ? DecoratedBox(
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: c.mi)),
              ),
              child: BottomNavigationBar(
                currentIndex: selectedIndex,
                onTap: (i) => goTab(ref, i, resetStack: i == selectedIndex),
                items: const [
                  BottomNavigationBarItem(
                    icon: Icon(Icons.home_outlined),
                    activeIcon: Icon(Icons.home),
                    label: 'Home',
                  ),
                  BottomNavigationBarItem(
                    icon: Icon(Icons.radio_button_checked),
                    label: 'Hadir',
                  ),
                  BottomNavigationBarItem(
                    icon: Icon(Icons.grid_view_outlined),
                    activeIcon: Icon(Icons.grid_view),
                    label: 'Kelas',
                  ),
                ],
              ),
            )
          : Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.paddingOf(themedContext).bottom,
              ),
              child: MediaQuery.removePadding(
                context: themedContext,
                removeBottom: true,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: c.mi)),
                  ),
                  child: NavigationBarTheme(
                    data: NavigationBarThemeData(
                      labelTextStyle: WidgetStateProperty.resolveWith(
                        (states) => TextStyle(
                          color: states.contains(WidgetState.selected)
                              ? c.accent
                              : c.st,
                          fontSize: 11,
                          fontWeight: states.contains(WidgetState.selected)
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                      iconTheme: WidgetStateProperty.resolveWith(
                        (states) => IconThemeData(
                          color: states.contains(WidgetState.selected)
                              ? c.accent
                              : c.st,
                          size: 22,
                        ),
                      ),
                    ),
                    child: NavigationBar(
                      height: GuruDesignTokens.navigationHeight,
                      selectedIndex: selectedIndex,
                      onDestinationSelected: (i) =>
                          goTab(ref, i, resetStack: i == selectedIndex),
                      backgroundColor: c.su,
                      indicatorColor: c.primarySoft,
                      indicatorShape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          GuruDesignTokens.navigationIndicatorRadius,
                        ),
                      ),
                      elevation: 0,
                      shadowColor: Colors.transparent,
                      surfaceTintColor: Colors.transparent,
                      labelBehavior:
                          NavigationDestinationLabelBehavior.alwaysShow,
                      destinations: [
                        const NavigationDestination(
                          icon: Icon(Icons.home_outlined),
                          selectedIcon: Icon(Icons.home_rounded),
                          label: 'Home',
                        ),
                        const NavigationDestination(
                          icon: Icon(Icons.calendar_month_outlined),
                          selectedIcon: Icon(Icons.calendar_month_rounded),
                          label: 'Jadwal',
                        ),
                        const NavigationDestination(
                          icon: Icon(Icons.fact_check_outlined),
                          selectedIcon: Icon(Icons.fact_check_rounded),
                          label: 'Absen',
                        ),
                        const NavigationDestination(
                          icon: Icon(Icons.grid_view_outlined),
                          selectedIcon: Icon(Icons.grid_view_rounded),
                          label: 'Kelas',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );

      return NavigatorPopHandler(
        onPopWithResult: (_) =>
            tabNavigatorKeys[selectedIndex].currentState?.maybePop(),
        child: Scaffold(
          body: IndexedStack(
            index: selectedIndex,
            children: [
              for (var i = 0; i < roots.length; i++)
                _TabNavigator(navKey: tabNavigatorKeys[i], root: roots[i]),
            ],
          ),
          bottomNavigationBar: bottomNavigationBar,
        ),
      );
    }

    return isWali
        ? buildLayout(context)
        : Theme(
            data: AppTheme.guruMapelDark,
            child: Builder(builder: buildLayout),
          );
  }
}

class _TabNavigator extends StatelessWidget {
  const _TabNavigator({required this.navKey, required this.root});

  final GlobalKey<NavigatorState> navKey;
  final Widget root;

  @override
  Widget build(BuildContext context) {
    return Navigator(
      key: navKey,
      onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => root),
    );
  }
}
