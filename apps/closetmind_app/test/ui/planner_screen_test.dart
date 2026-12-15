import 'dart:async';

import 'package:closetmind_app/app.dart';
import 'package:closetmind_app/data/repositories/auth_repository.dart';
import 'package:closetmind_app/data/seed/sample_garments_seed.dart';
import 'package:closetmind_app/data/services/outfit_planner_service.dart';
import 'package:closetmind_app/domain/models/fashion_ai_models.dart';
import 'package:closetmind_app/domain/models/planner_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import '../helpers/fake_repositories.dart';

class _DelayedGeneratePlannerService extends FakeOutfitPlannerService {
  final Completer<
    ({
      List<WeeklyDayPlan> days,
      String status,
      String? notice,
      List<String> understood,
      List<MissingItemAlert> missingItems,
    })
  >
  completer =
      Completer<
        ({
          List<WeeklyDayPlan> days,
          String status,
          String? notice,
          List<String> understood,
          List<MissingItemAlert> missingItems,
        })
      >();

  @override
  Future<
    ({
      List<WeeklyDayPlan> days,
      String status,
      String? notice,
      List<String> understood,
      List<MissingItemAlert> missingItems,
    })
  >
  generateWeek({
    required PlannerContext context,
    required List<WeeklyDayRequest> days,
  }) => completer.future;
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  Future<void> tapKey(WidgetTester tester, String key) async {
    final finder = find.byKey(Key(key));
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<
    ({
      InMemoryPlannerRepository repo,
      FakeOutfitPlannerService service,
      InMemoryWardrobeRepository wardrobe,
      InMemoryFittingRoomRepository fittingRoomRepo,
    })
  >
  pumpPlanner(
    WidgetTester tester, {
    bool withGarments = true,
    FakeOutfitPlannerService? customService,
  }) async {
    tester.view.physicalSize = const Size(412, 915);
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
      initialItems: withGarments ? buildSampleGarments() : const [],
    );
    final repo = InMemoryPlannerRepository();
    final service = customService ?? FakeOutfitPlannerService();
    final fittingRoomRepo = InMemoryFittingRoomRepository();
    addTearDown(() {
      auth.dispose();
      wardrobe.dispose();
      repo.dispose();
    });

    await tester.pumpWidget(
      ClosetMindApp(
        authRepository: auth,
        wardrobeRepository: wardrobe,
        weatherClient: FakeWeatherClient(),
        plannerRepository: repo,
        plannerService: service,
        fittingRoomRepository: fittingRoomRepo,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Lịch tuần'));
    await tester.pumpAndSettle();
    return (
      repo: repo,
      service: service,
      wardrobe: wardrobe,
      fittingRoomRepo: fittingRoomRepo,
    );
  }

  testWidgets('Tủ chưa đủ đồ: hướng dẫn thêm đồ thay vì cho tạo lịch', (
    tester,
  ) async {
    await pumpPlanner(tester, withGarments: false);

    expect(find.text('Lịch tuần'), findsWidgets);
    expect(find.text('Tủ đồ chưa đủ để phối'), findsOneWidget);
    expect(find.byKey(const Key('planner_add_garment_button')), findsOneWidget);
    expect(find.byKey(const Key('generate_week_button')), findsNothing);
  });

  testWidgets(
    'Auto-open sheet cấu hình, tạo lịch, 💡 giải thích, inline edit & a11y',
    (tester) async {
      final env = await pumpPlanner(tester);

      // Sheet cấu hình tự động mở 1 lần khi chưa có lịch.
      expect(find.text('Cấu hình lịch tuần'), findsOneWidget);
      for (final key in PlannerCatalog.stylePresets.keys) {
        expect(find.byKey(Key('preset_chip_$key')), findsOneWidget);
      }
      await tapKey(tester, 'preset_chip_old_money');
      expect(env.repo.memory.stylePreset, 'old_money');

      await tapKey(tester, 'day_count_3');
      await tapKey(tester, 'generate_week_button');

      expect(env.service.lastDays, hasLength(3));
      expect(env.service.lastContext!.stylePreset, 'old_money');
      // Giải thích AI được ẩn sau nút 💡.
      expect(find.text('Phối ngày 1 gọn gàng, dễ mặc.'), findsNothing);
      expect(find.byKey(const Key('outfit_rationale_button')), findsOneWidget);

      await tapKey(tester, 'outfit_rationale_button');
      expect(find.text('Phối ngày 1 gọn gàng, dễ mặc.'), findsOneWidget);
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();

      // Bản nháp chưa lưu lên repo.
      expect(find.byKey(const Key('draft_plan_banner')), findsOneWidget);
      expect(env.repo.plan, isNull);
      expect(find.byKey(const Key('worn_day_button')), findsNothing);

      final handle = tester.ensureSemantics();
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();

      // Đổi ngày AI trên bản nháp, sau đó Lưu lịch này.
      env.service.swapResult = const OutfitLook(
        itemIds: ['sample_top_cream_shirt', 'sample_pants_beige_chinos'],
        explanation: 'Sơ mi kem phối chinos be.',
      );
      await tapKey(tester, 'swap_day_button');
      await tapKey(tester, 'confirm_draft_plan_button');
      expect(find.byKey(const Key('draft_plan_banner')), findsNothing);
      expect(env.repo.plan!.days, hasLength(3));

      // Chạm trực tiếp vào món -> mở khay móc treo & ẩn FloatingNavDock.
      await tapKey(tester, 'outfit_tile_sample_top_cream_shirt');
      expect(find.byKey(const Key('inline_hanger_tray')), findsOneWidget);
      expect(find.byTooltip('Tủ đồ'), findsNothing);

      final trayHandle = tester.ensureSemantics();
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      trayHandle.dispose();

      // Thử đổi rồi bấm Hủy -> khôi phục món cũ.
      await tapKey(tester, 'hanger_candidate_sample_top_white_tee');
      await tapKey(tester, 'inline_edit_cancel_button');
      expect(
        env.repo.plan!.days[0].itemIds,
        contains('sample_top_cream_shirt'),
      );

      // Đổi thật và bấm Xong -> lưu Firestore & xóa lời giải thích AI cũ.
      await tapKey(tester, 'outfit_tile_sample_top_cream_shirt');
      await tapKey(tester, 'hanger_candidate_sample_top_white_tee');
      await tapKey(tester, 'inline_edit_done_button');
      expect(find.text('Đã chỉnh tay'), findsOneWidget);
      expect(
        env.repo.plan!.days[0].itemIds,
        contains('sample_top_white_tee'),
      );

      await tapKey(tester, 'outfit_rationale_button');
      expect(find.text('Bộ phối do bạn tự chỉnh'), findsOneWidget);
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();

      // Thêm áo khoác qua nút + rồi bấm × bỏ bớt.
      await tapKey(tester, 'outfit_add_item_button');
      await tapKey(tester, 'inline_add_cat_outerwear');
      await tapKey(tester, 'hanger_candidate_sample_outer_beige_trench');
      await tapKey(tester, 'remove_garment_sample_outer_beige_trench');
      await tapKey(tester, 'inline_edit_done_button');

      // Đã mặc hôm nay chỉ ghi nhận 1 lần sau khi đã lưu.
      await tapKey(tester, 'worn_day_button');
      expect(env.repo.commits, hasLength(1));
      expect(find.byKey(const Key('worn_day_done')), findsOneWidget);

      expect(find.text('Phòng phối đồ chung'), findsOneWidget);
    },
  );

  testWidgets('Loading kể chuyện hiển thị khi đang tạo lịch', (tester) async {
    final delayed = _DelayedGeneratePlannerService();
    await pumpPlanner(tester, customService: delayed);

    await tapKey(tester, 'day_count_3');
    await tester.tap(find.byKey(const Key('generate_week_button')));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byKey(const Key('planner_loading_stage')), findsOneWidget);
    expect(find.text('Đang soạn đồ cho tuần mới...'), findsOneWidget);

    delayed.completer.complete((
      days: const <WeeklyDayPlan>[],
      status: 'ok',
      notice: null,
      understood: const <String>[],
      missingItems: const <MissingItemAlert>[],
    ));
    await tester.pumpAndSettle();
  });

  testWidgets('Phối nhanh 1 bước: AI đã hiểu + gợi ý bộ đồ; sheet đạt chuẩn a11y', (
    tester,
  ) async {
    final env = await pumpPlanner(tester);
    env.service.understood = const ['Đi chơi', 'Trời nóng'];
    // Đóng sheet cấu hình tự mở để bấm nút ✨ trên header.
    Navigator.of(tester.element(find.text('Cấu hình lịch tuần'))).pop();
    await tester.pumpAndSettle();

    await tapKey(tester, 'quick_suggest_open_button');
    await tester.enterText(
      find.byKey(const Key('quick_preferences_field')),
      'trời nóng',
    );
    await tester.pumpAndSettle();
    await tapKey(tester, 'quick_suggest_button');

    expect(env.service.suggestCalls, hasLength(1));
    expect(find.byKey(const Key('ai_understood_bar')), findsOneWidget);
    expect(find.text('Trời nóng'), findsOneWidget);
    expect(
      find.text('Váy xanh rêu nhẹ nhàng, hợp trời nóng.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('quick_try_on_button_0')), findsOneWidget);

    final handle = tester.ensureSemantics();
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();

    // Bấm "Thử AI" đóng sheet Phối nhanh và chuyển sang /try-on với bộ quần áo đã chọn.
    await tapKey(tester, 'quick_try_on_button_0');
    expect(find.byKey(const Key('quick_try_on_button_0')), findsNothing);
    expect(find.byKey(const Key('tryon_stage_card')), findsOneWidget);
  });

  testWidgets('Sheet Gu thời trang hiển thị và đạt chuẩn a11y', (tester) async {
    final env = await pumpPlanner(tester);
    env.repo.memory = const StyleMemory(
      preferredStyleTags: ['Tối giản'],
      avoidedItemIds: ['sample_top_white_tee'],
    );
    await tapKey(tester, 'style_memory_button');

    expect(find.text('Gu thời trang'), findsWidgets);
    expect(find.textContaining('Bộ đã thích'), findsOneWidget);

    final handle = tester.ensureSemantics();
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });

  testWidgets(
    'Vali du lịch AI: chuyển tab, cẩm nang + quy trình AI, tích xếp đồ & mở Phòng chung kèm mã QR',
    (tester) async {
      final env = await pumpPlanner(tester);
      // Mở mục gấp gọn tùy chỉnh riêng từng ngày trong cấu hình tuần.
      await tapKey(tester, 'weekly_per_day_toggle');
      expect(find.byKey(const Key('weekly_day_occasion_0')), findsOneWidget);
      expect(find.byKey(const Key('weekly_day_note_0')), findsOneWidget);

      // Đóng sheet cấu hình tuần tự mở.
      Navigator.of(tester.element(find.text('Cấu hình lịch tuần'))).pop();
      await tester.pumpAndSettle();

      await tapKey(tester, 'planner_mode_travel');
      expect(find.byKey(const Key('empty_open_travel_config_button')), findsOneWidget);

      await tapKey(tester, 'empty_open_travel_config_button');
      expect(find.text('Thiết lập Vali Du lịch'), findsOneWidget);
      expect(find.text('Dịp mặc mặc định'), findsNothing);
      expect(find.text('Đi học'), findsNothing);

      await tapKey(tester, 'travel_per_day_toggle');
      await tapKey(tester, 'travel_day_occasion_0');
      expect(find.text('Đi học'), findsNothing);
      await tester.tap(find.text('Dạo chơi').last);
      await tester.pumpAndSettle();

      await tapKey(tester, 'generate_travel_pack_button');
      expect(env.service.travelPackCalls, hasLength(1));
      expect(find.byKey(const Key('travel_postcard_card')), findsOneWidget);

      // Mở phần gấp gọn quy trình AI trong Cẩm nang.
      await tapKey(tester, 'travel_agent_trace_toggle');
      expect(find.textContaining('Tìm hiểu điểm đến'), findsOneWidget);

      // Chuyển sang Lịch ngày và thấy thẻ phối đồ.
      await tapKey(tester, 'travel_tab_days');
      expect(find.byKey(const Key('travel_swap_day_button')), findsOneWidget);

      // Chuyển sang Xếp đồ và tích 1 món.
      await tapKey(tester, 'travel_tab_packing');
      final firstId = env.repo.packingPlan!.packedItemIds.first;
      await tapKey(tester, 'packing_item_$firstId');
      expect(env.repo.packingPlan!.checkedItemIds, contains(firstId));

      final travelHandle = tester.ensureSemantics();
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      travelHandle.dispose();

      // Bấm Phòng phối đồ chung -> chuyển sang Phòng chung và tự mở sheet Mã QR.
      expect(find.text('Phòng phối đồ chung'), findsOneWidget);
      await tapKey(tester, 'travel_open_room_button');
      expect(find.text('Mời bạn vào phòng'), findsOneWidget);
    },
  );
}
