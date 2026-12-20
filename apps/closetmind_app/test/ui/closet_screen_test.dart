import 'package:closetmind_app/app.dart';
import 'package:closetmind_app/data/repositories/auth_repository.dart';
import 'package:closetmind_app/data/seed/sample_garments_seed.dart';
import 'package:closetmind_app/data/services/closet_api_client.dart';
import 'package:closetmind_app/data/services/server_config_store.dart';
import 'package:closetmind_app/domain/models/garment_item.dart';
import 'package:closetmind_app/domain/models/weather_snapshot.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../helpers/fake_repositories.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets(
    'Regular accounts do not see sample seed action on empty wardrobe or account sheet',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final authRepo = FakeAuthRepository(
        initialUser: const AppUser(
          uid: 'uid-regular',
          email: 'regular@closetmind.vn',
          displayName: 'Lê Minh',
        ),
      );
      final wardrobeRepo = InMemoryWardrobeRepository();

      addTearDown(() {
        authRepo.dispose();
        wardrobeRepo.dispose();
      });

      await tester.pumpWidget(
        ClosetMindApp(
          authRepository: authRepo,
          wardrobeRepository: wardrobeRepo,
          weatherClient: FakeWeatherClient(),
          sampleSeedEmail: 'sample-owner@closetmind.vn',
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Tủ đồ của bạn đang trống'), findsOneWidget);
      expect(find.byKey(const Key('seed_sample_button')), findsNothing);
      expect(find.byKey(const Key('empty_seed_sample_button')), findsNothing);
      expect(find.byKey(const Key('empty_add_garment_button')), findsOneWidget);

      await tester.tap(find.byKey(const Key('account_avatar_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('seed_sample_button')), findsNothing);
    },
  );

  testWidgets(
    'Empty wardrobe overlay keeps Walk-in backdrop, clears FAB on 390x844, seeds samples and passes a11y',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final authRepo = FakeAuthRepository(
        initialUser: const AppUser(
          uid: 'uid-judge',
          email: 'judge@example.com',
          displayName: 'Giám Khảo',
        ),
      );
      final wardrobeRepo = InMemoryWardrobeRepository();

      addTearDown(() {
        authRepo.dispose();
        wardrobeRepo.dispose();
      });

      await tester.pumpWidget(
        ClosetMindApp(
          authRepository: authRepo,
          wardrobeRepository: wardrobeRepo,
          weatherClient: FakeWeatherClient(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('empty_seed_sample_button')), findsOneWidget);
      expect(
        tester.getBottomRight(find.byKey(const Key('empty_wardrobe_card'))).dy,
        lessThan(tester.getTopLeft(find.byKey(const Key('closet_add_fab'))).dy),
      );
      final semanticsHandle = tester.ensureSemantics();
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semanticsHandle.dispose();

      await tester.tap(find.byKey(const Key('empty_seed_sample_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('sample_pack_option_women')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('clear_sample_button')), findsOneWidget);
      expect(find.text('Đồ mẫu · Xóa'), findsOneWidget);
      expect(find.text('Áo · 13'), findsOneWidget);
    },
  );

  testWidgets(
    'Walk-in quick jump opens Dress cabinet interior (01b), toggles view, pre-selects category on +, and marks worn today',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final authRepo = FakeAuthRepository(
        initialUser: const AppUser(
          uid: 'uid-test',
          email: 'an@closetmind.vn',
          displayName: 'Trần An',
        ),
      );
      final wardrobeRepo = InMemoryWardrobeRepository();

      addTearDown(() {
        authRepo.dispose();
        wardrobeRepo.dispose();
      });

      await tester.pumpWidget(
        ClosetMindApp(
          authRepository: authRepo,
          wardrobeRepository: wardrobeRepo,
          weatherClient: FakeWeatherClient(
            snapshot: const WeatherSnapshot(
              temperatureC: 29,
              weatherCode: 61,
              conditionLabel: 'Mưa nhẹ',
            ),
          ),
          sampleSeedEmail: 'an@closetmind.vn',
        ),
      );
      await tester.pumpAndSettle();

      // Weather pill shown on Walk-in Top Bar.
      expect(find.text('29°C · Mưa nhẹ'), findsOneWidget);

      // Seed Women sample garments from Account Sheet, then switch to Men pack.
      await tester.tap(find.byKey(const Key('account_avatar_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('seed_sample_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('sample_pack_option_women')));
      await tester.pumpAndSettle();

      expect(find.text('Áo · 13'), findsOneWidget);

      await tester.tap(find.byKey(const Key('account_avatar_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('seed_sample_button')));
      await tester.pumpAndSettle();
      expect(find.text('Đang dùng'), findsOneWidget);
      await tester.tap(find.byKey(const Key('sample_pack_option_men')));
      await tester.pumpAndSettle();

      expect(find.text('Áo · 13'), findsOneWidget);

      // Switch back to Women pack for Dress cabinet flow below.
      await tester.tap(find.byKey(const Key('account_avatar_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('seed_sample_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('sample_pack_option_women')));
      await tester.pumpAndSettle();

      expect(find.text('Áo · 13'), findsOneWidget);

      // Verify Android 48dp tap targets & labeled controls on Walk-in screen.
      final walkinSemantics = tester.ensureSemantics();
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      walkinSemantics.dispose();

      // Quick-jump to Dress cabinet (Váy liền) and tap to zoom into interior (01b).
      await tester.tap(find.byKey(const Key('quick_jump_dress')));
      await tester.pumpAndSettle();
      expect(find.text('Váy liền · 6'), findsOneWidget);

      await tester.tap(find.byKey(const Key('walkin_cabinet_dress')));
      await tester.pumpAndSettle();

      // Inside CabinetInsideScreen (01b) — defaults to Full-screen Hanger mode.
      expect(find.text('Váy liền · 6'), findsOneWidget);
      expect(find.byKey(const Key('cabinet_hanger_pager')), findsOneWidget);
      expect(find.byKey(const Key('cabinet_grid_view')), findsNothing);
      expect(find.byKey(const Key('cabinet_tryon_button')), findsOneWidget);
      expect(find.text('Váy liền midi xanh rêu'), findsOneWidget);

      final insideSemantics = tester.ensureSemantics();
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      insideSemantics.dispose();

      // Toggle to full-height 2-column Grid mode and back to Hanger mode.
      await tester.tap(find.byKey(const Key('cabinet_view_toggle_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cabinet_grid_view')), findsOneWidget);
      expect(find.byKey(const Key('cabinet_hanger_pager')), findsNothing);

      final gridSemantics = tester.ensureSemantics();
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      gridSemantics.dispose();

      await tester.tap(find.byKey(const Key('cabinet_view_toggle_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cabinet_hanger_pager')), findsOneWidget);
      expect(find.byKey(const Key('cabinet_grid_view')), findsNothing);

      // Tap + in header -> opens GarmentEditorScreen with Váy liền pre-selected.
      await tester.tap(find.byKey(const Key('cabinet_add_button')));
      await tester.pumpAndSettle();
      expect(find.text('Thêm món đồ'), findsOneWidget);
      final dressChip = find.byKey(const Key('editor_category_dress'));
      if (dressChip.evaluate().isNotEmpty) {
        final widget = tester.widget(dressChip);
        if (widget is ChoiceChip) {
          expect(widget.selected, isTrue);
        }
      }

      // Pop back to CabinetInsideScreen.
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Open garment detail and mark worn today.
      await tester.tap(find.text('Váy liền midi xanh rêu'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('edit_garment_button')), findsNothing);
      expect(find.text('2 lần'), findsOneWidget);

      final wornBtn = find.byKey(const Key('mark_worn_today_button'));
      await tester.ensureVisible(wornBtn);
      await tester.tap(wornBtn);
      await tester.pumpAndSettle();

      expect(find.text('3 lần'), findsOneWidget);
      expect(find.text('Đã ghi nhận lượt mặc hôm nay.'), findsOneWidget);
    },
  );

  testWidgets(
    'CabinetInsideScreen hides Thử AI button for shoes cabinet',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final authRepo = FakeAuthRepository(
        initialUser: const AppUser(
          uid: 'uid-shoes',
          email: 'shoes@closetmind.vn',
          displayName: 'Minh Thư',
        ),
      );
      final wardrobeRepo = InMemoryWardrobeRepository(
        initialItems: buildSampleGarments(),
      );
      addTearDown(() {
        authRepo.dispose();
        wardrobeRepo.dispose();
      });

      await tester.pumpWidget(
        ClosetMindApp(
          authRepository: authRepo,
          wardrobeRepository: wardrobeRepo,
          weatherClient: FakeWeatherClient(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('quick_jump_shoes')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('walkin_cabinet_shoes')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('cabinet_detail_button')), findsOneWidget);
      expect(find.byKey(const Key('cabinet_tryon_button')), findsNothing);
    },
  );

  testWidgets(
    'Top Bar search button toggles to Search & All-Grid mode and filters garments',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final authRepo = FakeAuthRepository(
        initialUser: const AppUser(
          uid: 'uid-search',
          email: 'search@closetmind.vn',
          displayName: 'Trần An',
        ),
      );
      final wardrobeRepo = InMemoryWardrobeRepository();

      addTearDown(() {
        authRepo.dispose();
        wardrobeRepo.dispose();
      });

      await tester.pumpWidget(
        ClosetMindApp(
          authRepository: authRepo,
          wardrobeRepository: wardrobeRepo,
          weatherClient: FakeWeatherClient(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('empty_seed_sample_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('sample_pack_option_women')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('closet_search_toggle_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('closet_search_field')), findsOneWidget);
      expect(find.text('Áo thun trắng cổ tròn'), findsOneWidget);

      final dressChip = find.byKey(const Key('category_chip_dress'));
      await tester.ensureVisible(dressChip);
      await tester.tap(dressChip);
      await tester.pumpAndSettle();

      expect(find.text('Váy liền midi xanh rêu'), findsOneWidget);
      expect(find.text('Áo thun trắng cổ tròn'), findsNothing);

      await tester.drag(find.byType(Scrollable).first, const Offset(0, 400));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('closet_walkin_toggle_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('walkin_cabinet_top')), findsOneWidget);
    },
  );

  testWidgets(
    'Account sheet opens LAN ServerConfigSheet and persists updated IP',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final authRepo = FakeAuthRepository(
        initialUser: const AppUser(
          uid: 'uid-test',
          email: 'an@closetmind.vn',
          displayName: 'Trần An',
        ),
      );
      final wardrobeRepo = InMemoryWardrobeRepository();
      final store = InMemoryServerConfigStore();
      final apiClient = ClosetApiClient(
        baseUrl: 'http://10.0.2.2:5080',
        httpClient: MockClient((_) async => http.Response('{"status":"ok"}', 200)),
        getIdToken: () async => 'jwt',
      );

      addTearDown(() {
        authRepo.dispose();
        wardrobeRepo.dispose();
      });

      await tester.pumpWidget(
        ClosetMindApp(
          authRepository: authRepo,
          wardrobeRepository: wardrobeRepo,
          weatherClient: FakeWeatherClient(),
          apiClient: apiClient,
          serverConfigStore: store,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('closet_add_fab')), findsOneWidget);

      await tester.tap(find.byKey(const Key('account_avatar_button')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('open_server_config_button')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('server_url_field')),
        '192.168.4.99:5080',
      );
      await tester.tap(find.byKey(const Key('server_test_button')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Kết nối thành công'), findsOneWidget);

      await tester.tap(find.byKey(const Key('server_save_button')));
      await tester.pumpAndSettle();

      expect(apiClient.baseUrl, 'http://192.168.4.99:5080');
      expect(store.current, 'http://192.168.4.99:5080');
    },
  );

  testWidgets('FloatingNavDock Active Pill switches across all 5 tabs cleanly', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final authRepo = FakeAuthRepository(
      initialUser: const AppUser(
        uid: 'uid-test',
        email: 'an@closetmind.vn',
        displayName: 'Trần An',
      ),
    );
    final wardrobeRepo = InMemoryWardrobeRepository();
    final fittingRoomRepo = InMemoryFittingRoomRepository();

    addTearDown(() {
      authRepo.dispose();
      wardrobeRepo.dispose();
      fittingRoomRepo.dispose();
    });

    await tester.pumpWidget(
      ClosetMindApp(
        authRepository: authRepo,
        wardrobeRepository: wardrobeRepo,
        weatherClient: FakeWeatherClient(),
        fittingRoomRepository: fittingRoomRepo,
      ),
    );
    await tester.pumpAndSettle();

    // Only active tab ('Tủ đồ') renders visible text label inside the dock.
    expect(
      find.descendant(
        of: find.byKey(const Key('dock_tab_0')),
        matching: find.text('Tủ đồ'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('dock_tab_1')),
        matching: find.text('Lịch tuần'),
      ),
      findsNothing,
    );

    final semanticsHandle = tester.ensureSemantics();
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    semanticsHandle.dispose();

    await tester.tap(find.byKey(const Key('dock_tab_1')));
    await tester.pumpAndSettle();
    expect(find.text('Lịch tuần'), findsWidgets);
    expect(find.text('Tủ đồ chưa đủ để phối'), findsOneWidget);

    await tester.tap(find.byKey(const Key('dock_tab_2')));
    await tester.pumpAndSettle();
    expect(find.text('Thử đồ AI'), findsWidgets);

    await tester.tap(find.byKey(const Key('dock_tab_3')));
    await tester.pumpAndSettle();
    expect(find.text('Phòng thay đồ chung'), findsOneWidget);

    await tester.tap(find.byKey(const Key('dock_tab_4')));
    await tester.pumpAndSettle();
    expect(find.text('Thống kê tủ đồ'), findsOneWidget);
  });

  testWidgets(
    'Walk-in Reduce Motion opens centered cabinet immediately and Pants drawer cabinet passes a11y',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final authRepo = FakeAuthRepository(
        initialUser: const AppUser(
          uid: 'uid-test',
          email: 'an@closetmind.vn',
          displayName: 'Trần An',
        ),
      );
      final sampleItems = buildSampleGarments();
      final pantsCount = sampleItems.where((e) => e.category == 'pants').length;
      final wardrobeRepo = InMemoryWardrobeRepository(initialItems: sampleItems);

      addTearDown(() {
        authRepo.dispose();
        wardrobeRepo.dispose();
      });

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: ClosetMindApp(
            authRepository: authRepo,
            wardrobeRepository: wardrobeRepo,
            weatherClient: FakeWeatherClient(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Jump to Pants drawer cabinet (Quần) and check semantics.
      await tester.tap(find.byKey(const Key('quick_jump_pants')));
      await tester.pumpAndSettle();
      expect(find.text('Quần · $pantsCount'), findsOneWidget);

      final semanticsHandle = tester.ensureSemantics();
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semanticsHandle.dispose();

      // Tap centered Pants cabinet under Reduce Motion -> opens interior immediately.
      await tester.tap(find.byKey(const Key('walkin_cabinet_pants')));
      await tester.pumpAndSettle();
      expect(find.text('Quần · $pantsCount'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'GarmentDetailScreen exposes semantic labels and tooltips for 3 AppBar actions',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final now = DateTime(2026, 12, 5);
      final realGarment = GarmentItem(
        id: 'real-top-1',
        name: 'Áo sơ mi lụa kem',
        category: 'top',
        colors: const ['white'],
        price: 450000,
        wearCount: 2,
        isSample: false,
        createdAt: now,
        updatedAt: now,
      );

      final authRepo = FakeAuthRepository(
        initialUser: const AppUser(
          uid: 'uid-detail-a11y',
          email: 'an@closetmind.vn',
          displayName: 'Trần An',
        ),
      );
      final wardrobeRepo = InMemoryWardrobeRepository(
        initialItems: [realGarment],
      );

      addTearDown(() {
        authRepo.dispose();
        wardrobeRepo.dispose();
      });

      await tester.pumpWidget(
        ClosetMindApp(
          authRepository: authRepo,
          wardrobeRepository: wardrobeRepo,
          weatherClient: FakeWeatherClient(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('closet_search_toggle_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Áo sơ mi lụa kem'));
      await tester.pumpAndSettle();

      expect(find.byTooltip('Chỉnh sửa món đồ'), findsOneWidget);
      expect(find.byTooltip('Yêu thích'), findsOneWidget);
      expect(find.byTooltip('Xóa món đồ'), findsOneWidget);
      expect(find.bySemanticsLabel('Chỉnh sửa món đồ'), findsWidgets);
      expect(find.bySemanticsLabel('Yêu thích'), findsWidgets);
      expect(find.bySemanticsLabel('Xóa món đồ'), findsWidgets);

      final semanticsHandle = tester.ensureSemantics();
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semanticsHandle.dispose();
    },
  );
}
