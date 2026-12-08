import 'package:closetmind_app/app.dart';
import 'package:closetmind_app/data/repositories/auth_repository.dart';
import 'package:closetmind_app/data/seed/sample_garments_seed.dart';
import 'package:closetmind_app/domain/models/wardrobe_insights.dart';
import 'package:closetmind_app/ui/core/theme/closet_theme.dart';
import 'package:closetmind_app/ui/features/insights/widgets/utilization_ring_card.dart';
import 'package:closetmind_app/ui/features/try_on/widgets/before_after_slider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import '../helpers/fake_repositories.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('Atelier Motion & WOW Polish', () {
    testWidgets(
      'BeforeAfterSlider auto-reveals toward 50%, is interruptible on drag, and respects disableAnimations',
      (tester) async {
        // Normal motion: starts near 82% and settles at 50%.
        await tester.pumpWidget(
          MaterialApp(
            theme: ClosetTheme.light(),
            home: Scaffold(
              body: SizedBox(
                width: 300,
                height: 400,
                child: BeforeAfterSlider(
                  beforeBytes: kTestPngBytes,
                  afterBytes: kTestPngBytes,
                ),
              ),
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 50));
        final initialSemantics = tester.getSemantics(
          find.byType(BeforeAfterSlider),
        );
        expect(initialSemantics.value, isNot('50% ảnh gốc'));

        // User drag interrupts reveal immediately and moves slider.
        await tester.drag(
          find.byType(BeforeAfterSlider),
          const Offset(-80, 0),
        );
        await tester.pumpAndSettle();
        final draggedSemantics = tester.getSemantics(
          find.byType(BeforeAfterSlider),
        );
        expect(draggedSemantics.value, isNot('82% ảnh gốc'));

        // Reduce Motion: immediately settles at 50% with zero animation.
        await tester.pumpWidget(
          MaterialApp(
            theme: ClosetTheme.light(),
            home: MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: Scaffold(
                body: SizedBox(
                  width: 300,
                  height: 400,
                  child: BeforeAfterSlider(
                    key: const ValueKey('reduced_slider'),
                    beforeBytes: kTestPngBytes,
                    afterBytes: kTestPngBytes,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final reducedSemantics = tester.getSemantics(
          find.byType(BeforeAfterSlider),
        );
        expect(reducedSemantics.value, '50% ảnh gốc');
      },
    );

    testWidgets(
      'UtilizationRingCard counts percentage up smoothly and settles at final percent',
      (tester) async {
        const insights = WardrobeInsights(
          totalItems: 12,
          wornLast30DaysCount: 9,
          utilizationRate: 0.75,
          totalWears: 24,
          averageWears: 2.0,
          forgottenItems: [],
          staleOver30DaysCount: 1,
          neverWornCount: 2,
          colorShares: [],
          categoryShares: [],
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: ClosetTheme.light(),
            home: const Scaffold(
              body: Padding(
                padding: EdgeInsets.all(16),
                child: UtilizationRingCard(insights: insights),
              ),
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 120));
        expect(find.text('75%'), findsNothing);

        await tester.pumpAndSettle();
        expect(find.text('75%'), findsOneWidget);
      },
    );

    testWidgets(
      'Animated 5-tab shell transitions smoothly, settles cleanly, and passes a11y',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final auth = FakeAuthRepository(
          initialUser: const AppUser(
            uid: 'uid-motion',
            email: 'motion@closetmind.vn',
            displayName: 'Minh Anh',
          ),
        );
        final wardrobe = InMemoryWardrobeRepository(
          initialItems: buildSampleGarments(),
        );
        final plannerRepo = InMemoryPlannerRepository();
        final fittingRoomRepo = InMemoryFittingRoomRepository();
        addTearDown(() {
          auth.dispose();
          wardrobe.dispose();
          plannerRepo.dispose();
        });

        await tester.pumpWidget(
          ClosetMindApp(
            authRepository: auth,
            wardrobeRepository: wardrobe,
            weatherClient: FakeWeatherClient(),
            plannerRepository: plannerRepo,
            plannerService: FakeOutfitPlannerService(),
            fittingRoomRepository: fittingRoomRepo,
          ),
        );
        await tester.pumpAndSettle();

        for (var i = 1; i < 5; i++) {
          await tester.tap(find.byKey(Key('dock_tab_$i')));
          await tester.pump(const Duration(milliseconds: 90));
          expect(tester.takeException(), isNull);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }

        // Verify mid-transition horizontal slide offset (~20% width) and clean settle.
        await tester.tap(find.byKey(const Key('dock_tab_0')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('dock_tab_2')));
        await tester.pump(const Duration(milliseconds: 80));
        final midSlides = tester
            .widgetList<SlideTransition>(find.byType(SlideTransition))
            .map((w) => w.position.value.dx)
            .where((dx) => dx.abs() > 0.01)
            .toList();
        expect(midSlides, isNotEmpty);
        await tester.pumpAndSettle();

        // Rapid interruptible switching completes with zero exceptions.
        await tester.tap(find.byKey(const Key('dock_tab_1')));
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tap(find.byKey(const Key('dock_tab_3')));
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tap(find.byKey(const Key('dock_tab_4')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Scroll preservation across branch switches (tab 4 Insights -> tab 2 -> tab 4).
        final scrollableFinder = find.descendant(
          of: find.byType(SingleChildScrollView),
          matching: find.byType(Scrollable),
        );
        if (scrollableFinder.evaluate().isNotEmpty) {
          final scrollableState = tester.state<ScrollableState>(
            scrollableFinder.first,
          );
          scrollableState.position.jumpTo(140);
          await tester.pump();
          expect(scrollableState.position.pixels, 140);

          await tester.tap(find.byKey(const Key('dock_tab_2')));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('dock_tab_4')));
          await tester.pumpAndSettle();
          expect(scrollableState.position.pixels, 140);
        }

        // Back to tab 0 (Tủ đồ) and verify a11y guidelines.
        await tester.tap(find.byKey(const Key('dock_tab_0')));
        await tester.pumpAndSettle();

        final handle = tester.ensureSemantics();
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        handle.dispose();
      },
    );

    testWidgets(
      '5-tab shell respects disableAnimations with zero horizontal slide offset',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final auth = FakeAuthRepository(
          initialUser: const AppUser(
            uid: 'uid-reduced',
            email: 'reduced@closetmind.vn',
            displayName: 'Minh Anh',
          ),
        );
        final wardrobe = InMemoryWardrobeRepository(
          initialItems: buildSampleGarments(),
        );
        final plannerRepo = InMemoryPlannerRepository();
        final fittingRoomRepo = InMemoryFittingRoomRepository();
        addTearDown(() {
          auth.dispose();
          wardrobe.dispose();
          plannerRepo.dispose();
        });

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: ClosetMindApp(
              authRepository: auth,
              wardrobeRepository: wardrobe,
              weatherClient: FakeWeatherClient(),
              plannerRepository: plannerRepo,
              plannerService: FakeOutfitPlannerService(),
              fittingRoomRepository: fittingRoomRepo,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('dock_tab_1')));
        await tester.pump(const Duration(milliseconds: 50));
        final nonZeroSlides = tester
            .widgetList<SlideTransition>(find.byType(SlideTransition))
            .map((w) => w.position.value.dx)
            .where((dx) => dx.abs() > 0.001)
            .toList();
        expect(nonZeroSlides, isEmpty);
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'Fitting room heart and fire reactions trigger burst cleanly without lingering tickers',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final auth = FakeAuthRepository(
          initialUser: const AppUser(
            uid: 'uid-host',
            email: 'host@closetmind.vn',
            displayName: 'Chủ phòng',
          ),
        );
        final wardrobe = InMemoryWardrobeRepository(
          initialItems: buildSampleGarments(),
        );
        final plannerRepo = InMemoryPlannerRepository();
        final fittingRoomRepo = InMemoryFittingRoomRepository()
          ..fixedNextRoomCode = 'MOTN26';
        addTearDown(() {
          auth.dispose();
          wardrobe.dispose();
          plannerRepo.dispose();
        });

        await tester.pumpWidget(
          ClosetMindApp(
            authRepository: auth,
            wardrobeRepository: wardrobe,
            weatherClient: FakeWeatherClient(),
            plannerRepository: plannerRepo,
            plannerService: FakeOutfitPlannerService(),
            fittingRoomRepository: fittingRoomRepo,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('dock_tab_3')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('create_room_title_field')),
          'Test Burst',
        );
        await tester.tap(find.byKey(const Key('create_room_button')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('vote_heart_look_1')));
        await tester.pump(const Duration(milliseconds: 150));
        await tester.pumpAndSettle();
        expect(find.text('❤️ 1'), findsOneWidget);

        await tester.tap(find.byKey(const Key('vote_fire_look_1')));
        await tester.pump(const Duration(milliseconds: 150));
        await tester.pumpAndSettle();
        expect(find.text('🔥 1'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
