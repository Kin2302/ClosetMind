import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../features/auth/view_models/auth_view_model.dart';
import '../../features/auth/views/login_screen.dart';
import '../../features/closet/views/cabinet_inside_screen.dart';
import '../../features/closet/views/closet_screen.dart';
import '../../features/closet/views/garment_detail_screen.dart';
import '../../features/closet/views/garment_editor_screen.dart';
import '../../features/fitting_room/view_models/fitting_room_view_model.dart';
import '../../features/fitting_room/views/fitting_room_screen.dart';
import '../../features/insights/views/insights_screen.dart';
import '../../features/planner/view_models/planner_view_model.dart';
import '../../features/planner/views/planner_screen.dart';
import '../../features/try_on/views/try_on_screen.dart';
import '../widgets/floating_nav_dock.dart';

GoRouter buildAppRouter(AuthViewModel authViewModel) {
  return GoRouter(
    initialLocation: '/closet',
    refreshListenable: authViewModel,
    redirect: (context, state) {
      final isLoggedIn = authViewModel.isAuthenticated;
      final onLoginRoute = state.matchedLocation == '/login';

      if (!isLoggedIn && !onLoginRoute) {
        return '/login';
      }
      if (isLoggedIn && onLoginRoute) {
        return '/closet';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/login',
        builder: (context, state) => const LoginScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return _ClosetShellScaffold(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/closet',
                builder: (context, state) => const ClosetScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/planner',
                builder: (context, state) => const PlannerScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/try-on',
                builder: (context, state) => const TryOnScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/fitting-room',
                builder: (context, state) => const FittingRoomScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/insights',
                builder: (context, state) => const InsightsScreen(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/closet/cabinet/:category',
        pageBuilder: (context, state) {
          final category = state.pathParameters['category'] ?? 'top';
          final disableAnimations = MediaQuery.disableAnimationsOf(context);
          final duration = disableAnimations
              ? Duration.zero
              : const Duration(milliseconds: 260);
          return CustomTransitionPage<void>(
            key: state.pageKey,
            transitionDuration: duration,
            reverseTransitionDuration: disableAnimations
                ? Duration.zero
                : const Duration(milliseconds: 220),
            child: CabinetInsideScreen(category: category),
            transitionsBuilder: (context, animation, secondaryAnimation, child) {
              if (disableAnimations) return child;
              final curved = CurvedAnimation(
                parent: animation,
                curve: Curves.easeOutCubic,
                reverseCurve: Curves.easeInCubic,
              );
              final fadeCurved = CurvedAnimation(
                parent: animation,
                curve: const Interval(0.0, 0.65, curve: Curves.easeOut),
                reverseCurve: Curves.easeIn,
              );
              return FadeTransition(
                opacity: fadeCurved,
                child: ScaleTransition(
                  scale: Tween<double>(begin: 0.86, end: 1.0).animate(curved),
                  child: child,
                ),
              );
            },
          );
        },
      ),
      GoRoute(
        path: '/closet/add',
        builder: (context, state) {
          final category = state.uri.queryParameters['category'];
          return GarmentEditorScreen(initialCategory: category);
        },
      ),
      GoRoute(
        path: '/closet/item/:id',
        builder: (context, state) {
          final id = state.pathParameters['id'] ?? '';
          return GarmentDetailScreen(garmentId: id);
        },
      ),
      GoRoute(
        path: '/closet/item/:id/edit',
        builder: (context, state) {
          final id = state.pathParameters['id'] ?? '';
          return GarmentEditorScreen(garmentId: id);
        },
      ),
    ],
  );
}

class _ClosetShellScaffold extends StatelessWidget {
  const _ClosetShellScaffold({required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context) {
    final hideNavDock =
        (navigationShell.currentIndex == 3 &&
            context.select<FittingRoomViewModel, bool>(
              (vm) => vm.activeRoom != null,
            )) ||
        (navigationShell.currentIndex == 1 &&
            context.select<PlannerViewModel, bool>(
              (vm) => vm.isInlineEditing,
            ));

    return Scaffold(
      extendBody: true,
      body: navigationShell,
      bottomNavigationBar: hideNavDock
          ? null
          : FloatingNavDock(
              currentIndex: navigationShell.currentIndex,
              onSelect: (index) {
                navigationShell.goBranch(
                  index,
                  initialLocation: index == navigationShell.currentIndex,
                );
              },
            ),
    );
  }
}
