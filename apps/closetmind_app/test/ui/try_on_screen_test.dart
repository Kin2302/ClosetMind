import 'dart:async';

import 'package:closetmind_app/app.dart';
import 'package:closetmind_app/data/repositories/auth_repository.dart';
import 'package:closetmind_app/data/seed/sample_garments_seed.dart';
import 'package:closetmind_app/data/services/garment_photo_picker.dart';
import 'package:closetmind_app/data/services/try_on_service.dart';
import 'package:closetmind_app/domain/models/garment_recognition_result.dart';
import 'package:closetmind_app/ui/core/theme/closet_theme.dart';
import 'package:closetmind_app/ui/core/widgets/atelier_illustration_slot.dart';
import 'package:closetmind_app/ui/features/try_on/view_models/try_on_view_model.dart';
import 'package:closetmind_app/ui/features/try_on/views/try_on_screen.dart';
import 'package:closetmind_app/ui/features/try_on/widgets/try_on_stage_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http_parser/http_parser.dart';
import 'package:provider/provider.dart';

import '../helpers/fake_repositories.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  Future<({FakeTryOnService service, FakeGarmentPhotoPicker picker})>
  pumpTryOn(
    WidgetTester tester, {
    Size size = const Size(412, 915),
    double textScale = 1.0,
    FakeTryOnService? customService,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final auth = FakeAuthRepository(
      initialUser: const AppUser(
        uid: 'uid-test',
        email: 'an@closetmind.vn',
        displayName: 'Trần An',
      ),
    );
    final wardrobe = InMemoryWardrobeRepository(
      initialItems: buildSampleGarments(),
    );
    final tryOnService =
        customService ??
        (FakeTryOnService()
          ..nextResult = TryOnRunResult(
            imageBytes: kTestPngBytes,
            contentType: 'image/png',
            fromCache: true,
          ));
    final picker = FakeGarmentPhotoPicker();

    addTearDown(() {
      auth.dispose();
      wardrobe.dispose();
    });

    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: ClosetMindApp(
          authRepository: auth,
          wardrobeRepository: wardrobe,
          weatherClient: FakeWeatherClient(),
          plannerRepository: InMemoryPlannerRepository(),
          plannerService: FakeOutfitPlannerService(),
          tryOnService: tryOnService,
          tryOnImageLoader: FakeTryOnImageLoader(),
          photoPicker: picker,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Thử đồ AI'));
    await tester.pumpAndSettle();
    return (service: tryOnService, picker: picker);
  }

  testWidgets(
    'Thử đồ AI Editorial: khung chữ nhật bo góc, lọc AtelierCategoryGlyph, Before/After 1:1, Consent Sheet & a11y',
    (tester) async {
      final env = await pumpTryOn(tester);

      expect(find.text('Thử đồ AI'), findsWidgets);
      expect(find.byType(TryOnStageCard), findsOneWidget);
      expect(find.byKey(const Key('mode_standard_model')), findsOneWidget);
      expect(find.byKey(const Key('mode_personal_photo')), findsOneWidget);
      expect(find.byKey(const Key('tryon_cat_all')), findsOneWidget);
      expect(find.byKey(const Key('tryon_cat_top')), findsOneWidget);
      expect(find.byKey(const Key('tryon_cat_pants')), findsOneWidget);
      expect(find.byKey(const Key('tryon_cat_skirt')), findsOneWidget);
      expect(find.byKey(const Key('tryon_cat_dress')), findsOneWidget);
      expect(find.byKey(const Key('tryon_cat_outerwear')), findsOneWidget);
      expect(find.byKey(const Key('tryon_cat_shoes')), findsNothing);
      expect(find.byKey(const Key('tryon_cat_accessory')), findsNothing);

      // Lọc theo danh mục Quần và chọn thêm 1 món.
      await tester.tap(find.byKey(const Key('tryon_cat_pants')));
      await tester.pumpAndSettle();
      final pants = buildSampleGarments().firstWhere(
        (e) => e.category == 'pants',
      );
      await tester.tap(find.byTooltip(pants.name));
      await tester.pumpAndSettle();
      expect(
        find.byKey(Key('tryon_selected_chip_${pants.id}')),
        findsOneWidget,
      );

      // Chạy thử đồ trên người mẫu chuẩn.
      final runBtn = find.byKey(const Key('run_tryon_button'));
      await tester.tap(runBtn);
      await tester.pumpAndSettle();

      expect(env.service.outfitCalls, 1);
      expect(find.byKey(const Key('before_after_slider')), findsOneWidget);
      expect(find.byKey(const Key('tryon_cache_badge')), findsOneWidget);

      // Kéo thanh Before/After 1:1 ngay trong gương.
      await tester.drag(
        find.byKey(const Key('before_after_slider')),
        const Offset(60, 0),
      );
      await tester.pumpAndSettle();

      final handle = tester.ensureSemantics();
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();

      // Đóng kết quả để xem ảnh gốc.
      await tester.tap(find.byKey(const Key('close_tryon_result_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('before_after_slider')), findsNothing);

      // Chuyển sang Ảnh tôi -> không bày hộp consent trên màn chính.
      await tester.tap(find.byKey(const Key('mode_personal_photo')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('tryon_consent_checkbox')), findsNothing);

      // Chọn ảnh cá nhân -> bấm Mặc thử AI mở Consent Sheet.
      await tester.tap(find.byKey(const Key('pick_personal_gallery')));
      await tester.pumpAndSettle();

      await tester.tap(runBtn);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('tryon_consent_checkbox')), findsOneWidget);
      expect(
        find.byKey(const Key('tryon_consent_confirm_button')),
        findsOneWidget,
      );

      final sheetHandle = tester.ensureSemantics();
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      sheetHandle.dispose();

      // Tick đồng ý và bấm "Đồng ý & Thử ngay" -> chạy thử đồ.
      await tester.tap(find.byKey(const Key('tryon_consent_checkbox')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('tryon_consent_confirm_button')));
      await tester.pumpAndSettle();

      expect(env.service.outfitCalls, 2);

      // Quay lại ảnh gốc rồi đổi sang ảnh cá nhân mới -> reset consent và hỏi lại.
      await tester.tap(find.byKey(const Key('close_tryon_result_button')));
      await tester.pumpAndSettle();

      env.picker.nextPhoto = PickedPhoto(
        path: '/tmp/other_person.jpg',
        bytes: kTestPngBytes,
        filename: 'other_person.jpg',
        contentType: MediaType('image', 'png'),
      );
      await tester.tap(find.byKey(const Key('pick_personal_camera')));
      await tester.pumpAndSettle();
      await tester.tap(runBtn);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('tryon_consent_checkbox')), findsOneWidget);
    },
  );

  testWidgets(
    'Thử đồ AI: cảnh Loading (loading_tryon_mirror.png) & nút Hủy',
    (tester) async {
      final completer = Completer<TryOnRunResult>();
      final service = FakeTryOnService()..pendingCompleter = completer;
      await pumpTryOn(tester, customService: service);

      await tester.tap(find.byKey(const Key('run_tryon_button')));
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.byType(AtelierIllustrationSlot), findsOneWidget);
      expect(find.text('Bước 2/3: Đang ướm trang phục...'), findsOneWidget);
      expect(find.byKey(const Key('cancel_tryon_button')), findsOneWidget);

      await tester.tap(find.byKey(const Key('cancel_tryon_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('cancel_tryon_button')), findsNothing);
      completer.complete(
        TryOnRunResult(
          imageBytes: kTestPngBytes,
          contentType: 'image/png',
          fromCache: false,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('before_after_slider')), findsNothing);
    },
  );

  testWidgets(
    'Thử đồ AI: không tràn bố cục trên màn hình nhỏ và cỡ chữ lớn',
    (tester) async {
      tester.view.physicalSize = const Size(360, 620);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(() {
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final vm = TryOnViewModel(
        tryOnService: FakeTryOnService(),
        imageLoader: FakeTryOnImageLoader(),
        photoPicker: FakeGarmentPhotoPicker(),
      );
      vm.bindUser('uid-test');
      vm.updateItems(buildSampleGarments());
      addTearDown(vm.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: ClosetTheme.light(),
          home: ChangeNotifierProvider<TryOnViewModel>.value(
            value: vm,
            child: const Scaffold(body: TryOnScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(TryOnStageCard), findsOneWidget);
      expect(find.byKey(const Key('run_tryon_button')), findsOneWidget);
    },
  );

  testWidgets(
    'Thử đồ AI: hiện nút Lưu ảnh và dải lịch sử phiên sau khi có kết quả, không tràn ở 390x844',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(() {
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final vm = TryOnViewModel(
        tryOnService: FakeTryOnService(),
        imageLoader: FakeTryOnImageLoader(),
        photoPicker: FakeGarmentPhotoPicker(),
      );
      vm.bindUser('uid-test');
      vm.updateItems(buildSampleGarments());
      addTearDown(vm.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: ClosetTheme.light(),
          home: ChangeNotifierProvider<TryOnViewModel>.value(
            value: vm,
            child: const Scaffold(body: TryOnScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('run_tryon_button')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('save_tryon_result_button')), findsOneWidget);
      expect(find.byKey(const Key('tryon_session_history_strip')), findsOneWidget);
    },
  );

  testWidgets(
    'Chụp ướm nhanh: bấm Chụp ướm -> AI gợi ý -> đổi kiểu Trên người -> Ướm thử ngay',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final tryOnService = FakeTryOnService();
      final recognitionService = FakeGarmentRecognitionService(
        nextResult: const GarmentRecognitionResult(
          imageStatus: 'single',
          name: 'Đầm đỏ rượu vang',
          category: 'dress',
        ),
      );
      final vm = TryOnViewModel(
        tryOnService: tryOnService,
        imageLoader: FakeTryOnImageLoader(),
        photoPicker: FakeGarmentPhotoPicker(),
        recognitionService: recognitionService,
      );
      vm.bindUser('uid-test');
      vm.updateItems(buildSampleGarments());
      addTearDown(vm.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: ClosetTheme.light(),
          home: ChangeNotifierProvider<TryOnViewModel>.value(
            value: vm,
            child: const Scaffold(body: TryOnScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('tryon_quick_snap_button')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('quick_snap_source_gallery')));
      await tester.pumpAndSettle();

      expect(find.textContaining('Đầm đỏ rượu vang'), findsOneWidget);

      await tester.tap(find.byKey(const Key('quick_snap_type_model')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('quick_snap_confirm_button')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(tryOnService.calls, 1);
      expect(tryOnService.lastCategory, 'one-pieces');
      expect(tryOnService.lastGarmentPhotoType, 'model');
      expect(find.byKey(const Key('tryon_quick_snap_chip')), findsOneWidget);
      expect(find.byKey(const Key('save_tryon_result_button')), findsOneWidget);
    },
  );
}
