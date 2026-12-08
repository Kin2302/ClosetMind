import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../domain/models/fitting_room_models.dart';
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
import '../theme/atelier_motion.dart';
import '../widgets/floating_nav_dock.dart';

/// Extracts a 6-character room invite code from deep links such as
/// `https://closetmind-9980c.web.app/app/rooms/CM84K2` or
/// `closetmind://fitting-room/CM84K2`.
String? extractInviteCodeFromUri(Uri uri) {
  final segments = uri.pathSegments
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList(growable: false);

  if (uri.scheme.toLowerCase() == 'closetmind' &&
      uri.host.toLowerCase() == 'fitting-room') {
    if (segments.isNotEmpty) {
      return FittingRoomCode.extract(segments.first);
    }
    return null;
  }

  if (segments.length >= 3 &&
      segments[0].toLowerCase() == 'app' &&
      segments[1].toLowerCase() == 'rooms') {
    return FittingRoomCode.extract(segments[2]);
  }

  return null;
}

GoRouter buildAppRouter(
  AuthViewModel authViewModel, [
  FittingRoomViewModel? fittingRoomViewModel,
]) {
  return GoRouter(
    initialLocation: '/closet',
    refreshListenable: authViewModel,
    onException: (context, state, router) {
      final inviteCode = extractInviteCodeFromUri(state.uri);
      if (inviteCode != null) {
        fittingRoomViewModel?.queuePendingInviteCode(inviteCode);
        router.go(authViewModel.isAuthenticated ? '/fitting-room' : '/login');
        return;
      }
      router.go(authViewModel.isAuthenticated ? '/closet' : '/login');
    },
    redirect: (context, state) {
      final isLoggedIn = authViewModel.isAuthenticated;
      final onLoginRoute = state.matchedLocation == '/login';
      final inviteCode = extractInviteCodeFromUri(state.uri);

      if (inviteCode != null) {
        fittingRoomViewModel?.queuePendingInviteCode(inviteCode);
        return isLoggedIn ? '/fitting-room' : '/login';
      }

      if (!isLoggedIn && !onLoginRoute) {
        return '/login';
      }
      if (isLoggedIn && onLoginRoute) {
        if (fittingRoomViewModel?.pendingInviteCode != null) {
          return '/fitting-room';
        }
        return '/closet';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/app/rooms/:code',
        redirect: (context, state) {
          final code = state.pathParameters['code'];
          if (code != null) {
            fittingRoomViewModel?.queuePendingInviteCode(code);
          }
          return authViewModel.isAuthenticated ? '/fitting-room' : '/login';
        },
      ),
      GoRoute(
        path: '/login',
        pageBuilder: (context, state) => AtelierPageTransitions.fadeScalePage(
          context: context,
          key: state.pageKey,
          beginScale: 0.96,
          child: const LoginScreen(),
        ),
      ),
      StatefulShellRoute(
        navigatorContainerBuilder: (context, navigationShell, children) {
          return _AnimatedBranchContainer(
            currentIndex: navigationShell.currentIndex,
            children: children,
          );
        },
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
          return AtelierPageTransitions.fadeScalePage(
            context: context,
            key: state.pageKey,
            beginScale: 0.88,
            child: CabinetInsideScreen(category: category),
          );
        },
      ),
      GoRoute(
        path: '/closet/add',
        pageBuilder: (context, state) {
          final category = state.uri.queryParameters['category'];
          return AtelierPageTransitions.modalRisePage(
            context: context,
            key: state.pageKey,
            child: GarmentEditorScreen(initialCategory: category),
          );
        },
      ),
      GoRoute(
        path: '/closet/item/:id',
        pageBuilder: (context, state) {
          final id = state.pathParameters['id'] ?? '';
          return AtelierPageTransitions.fadeSlidePage(
            context: context,
            key: state.pageKey,
            child: GarmentDetailScreen(garmentId: id),
          );
        },
      ),
      GoRoute(
        path: '/closet/item/:id/edit',
        pageBuilder: (context, state) {
          final id = state.pathParameters['id'] ?? '';
          return AtelierPageTransitions.modalRisePage(
            context: context,
            key: state.pageKey,
            child: GarmentEditorScreen(garmentId: id),
          );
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
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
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
      bottomNavigationBar: AnimatedSwitcher(
        duration: disableAnimations ? Duration.zero : AtelierMotion.fast,
        switchInCurve: AtelierMotion.easeOut,
        switchOutCurve: AtelierMotion.easeIn,
        transitionBuilder: (child, animation) {
          if (disableAnimations) return child;
          return FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.35),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          );
        },
        child: hideNavDock
            ? const SizedBox.shrink(key: ValueKey('dock_hidden'))
            : FloatingNavDock(
                key: const ValueKey('dock_visible'),
                currentIndex: navigationShell.currentIndex,
                onSelect: (index) {
                  navigationShell.goBranch(
                    index,
                    initialLocation: index == navigationShell.currentIndex,
                  );
                },
              ),
      ),
    );
  }
}

class _AnimatedBranchContainer extends StatefulWidget {
  const _AnimatedBranchContainer({
    required this.currentIndex,
    required this.children,
  });

  final int currentIndex;
  final List<Widget> children;

  @override
  State<_AnimatedBranchContainer> createState() =>
      _AnimatedBranchContainerState();
}

class _AnimatedBranchContainerState extends State<_AnimatedBranchContainer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _curved;
  int? _previousIndex;
  double _direction = 1.0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: AtelierMotion.fast,
      value: 1.0,
    );
    _curved = CurvedAnimation(
      parent: _controller,
      curve: AtelierMotion.easeOut,
    );
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed && _previousIndex != null) {
        if (mounted) {
          setState(() => _previousIndex = null);
        }
      }
    });
  }

  @override
  void didUpdateWidget(covariant _AnimatedBranchContainer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.currentIndex != oldWidget.currentIndex) {
      final disableAnimations = MediaQuery.disableAnimationsOf(context);
      if (disableAnimations) {
        _previousIndex = null;
        _controller.value = 1.0;
        return;
      }
      _previousIndex = oldWidget.currentIndex;
      _direction = widget.currentIndex > oldWidget.currentIndex ? 1.0 : -1.0;
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _curved.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        for (var i = 0; i < widget.children.length; i++)
          _buildBranch(i, widget.children[i]),
      ],
    );
  }

  Widget _buildBranch(int index, Widget child) {
    final isActive = index == widget.currentIndex;
    final isOutgoing = index == _previousIndex;

    if (!isActive && !isOutgoing) {
      return Offstage(
        offstage: true,
        child: TickerMode(enabled: false, child: child),
      );
    }

    if (isOutgoing) {
      return IgnorePointer(
        child: TickerMode(
          enabled: false,
          child: AnimatedBuilder(
            animation: _curved,
            builder: (context, inner) {
              final t = _curved.value;
              return Opacity(
                opacity: (1.0 - t).clamp(0.0, 1.0),
                child: FractionalTranslation(
                  translation: Offset(-0.04 * _direction * t, 0),
                  child: inner,
                ),
              );
            },
            child: child,
          ),
        ),
      );
    }

    if (_previousIndex == null) {
      return TickerMode(enabled: true, child: child);
    }

    return TickerMode(
      enabled: true,
      child: AnimatedBuilder(
        animation: _curved,
        builder: (context, inner) {
          final t = _curved.value;
          return Opacity(
            opacity: t.clamp(0.0, 1.0),
            child: FractionalTranslation(
              translation: Offset(0.05 * _direction * (1.0 - t), 0),
              child: inner,
            ),
          );
        },
        child: child,
      ),
    );
  }
}
