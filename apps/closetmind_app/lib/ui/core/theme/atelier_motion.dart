import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

/// Nhịp chuyển động chuẩn Editorial Atelier (nhanh lúc bắt đầu, dừng êm ~0.2-0.26s).
abstract final class AtelierMotion {
  static const Duration tap = Duration(milliseconds: 120);
  static const Duration fast = Duration(milliseconds: 210);
  static const Duration standard = Duration(milliseconds: 260);
  static const Duration tabSwitch = Duration(milliseconds: 300);
  static const Duration medium = Duration(milliseconds: 340);

  static const Curve easeOut = Cubic(0.22, 1.0, 0.36, 1.0);
  static const Curve tabCurve = Cubic(0.20, 0.90, 0.25, 1.0);
  static const Curve easeIn = Curves.easeInCubic;
}

/// Rung phản hồi nhẹ tay, an toàn trên mọi nền tảng.
abstract final class AtelierHaptics {
  static void selection() => unawaited(HapticFeedback.selectionClick());
  static void light() => unawaited(HapticFeedback.lightImpact());
  static void medium() => unawaited(HapticFeedback.mediumImpact());
}

/// Bộ tạo hiệu ứng chuyển trang dùng chung cho toàn bộ route GoRouter.
abstract final class AtelierPageTransitions {
  static CustomTransitionPage<T> fadeSlidePage<T>({
    required BuildContext context,
    required LocalKey key,
    required Widget child,
  }) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return CustomTransitionPage<T>(
      key: key,
      transitionDuration: disableAnimations
          ? Duration.zero
          : AtelierMotion.standard,
      reverseTransitionDuration: disableAnimations
          ? Duration.zero
          : AtelierMotion.fast,
      child: child,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        if (disableAnimations) return child;
        final curved = CurvedAnimation(
          parent: animation,
          curve: AtelierMotion.easeOut,
          reverseCurve: AtelierMotion.easeIn,
        );
        final fadeCurved = CurvedAnimation(
          parent: animation,
          curve: const Interval(0.0, 0.72, curve: Curves.easeOut),
          reverseCurve: Curves.easeIn,
        );
        return FadeTransition(
          opacity: fadeCurved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0.06, 0),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  static CustomTransitionPage<T> modalRisePage<T>({
    required BuildContext context,
    required LocalKey key,
    required Widget child,
  }) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return CustomTransitionPage<T>(
      key: key,
      transitionDuration: disableAnimations
          ? Duration.zero
          : AtelierMotion.standard,
      reverseTransitionDuration: disableAnimations
          ? Duration.zero
          : AtelierMotion.fast,
      child: child,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        if (disableAnimations) return child;
        final curved = CurvedAnimation(
          parent: animation,
          curve: AtelierMotion.easeOut,
          reverseCurve: AtelierMotion.easeIn,
        );
        final fadeCurved = CurvedAnimation(
          parent: animation,
          curve: const Interval(0.0, 0.70, curve: Curves.easeOut),
          reverseCurve: Curves.easeIn,
        );
        return FadeTransition(
          opacity: fadeCurved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.08),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  static CustomTransitionPage<T> fadeScalePage<T>({
    required BuildContext context,
    required LocalKey key,
    required Widget child,
    double beginScale = 0.94,
  }) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return CustomTransitionPage<T>(
      key: key,
      transitionDuration: disableAnimations
          ? Duration.zero
          : AtelierMotion.standard,
      reverseTransitionDuration: disableAnimations
          ? Duration.zero
          : AtelierMotion.fast,
      child: child,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        if (disableAnimations) return child;
        final curved = CurvedAnimation(
          parent: animation,
          curve: AtelierMotion.easeOut,
          reverseCurve: AtelierMotion.easeIn,
        );
        final fadeCurved = CurvedAnimation(
          parent: animation,
          curve: const Interval(0.0, 0.65, curve: Curves.easeOut),
          reverseCurve: Curves.easeIn,
        );
        return FadeTransition(
          opacity: fadeCurved,
          child: ScaleTransition(
            scale: Tween<double>(begin: beginScale, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
  }
}

/// Chuyển trang thống nhất cho các route đẩy bằng `Navigator.push(MaterialPageRoute(...))`.
class AtelierPageTransitionsBuilder extends PageTransitionsBuilder {
  const AtelierPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final curved = CurvedAnimation(
      parent: animation,
      curve: AtelierMotion.easeOut,
      reverseCurve: AtelierMotion.easeIn,
    );
    final fadeCurved = CurvedAnimation(
      parent: animation,
      curve: const Interval(0.0, 0.72, curve: Curves.easeOut),
      reverseCurve: Curves.easeIn,
    );
    return FadeTransition(
      opacity: fadeCurved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0.06, 0),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }
}
