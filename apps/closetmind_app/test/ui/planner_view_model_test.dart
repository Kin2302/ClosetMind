import 'package:closetmind_app/data/services/closet_api_client.dart';
import 'package:closetmind_app/data/seed/sample_garments_seed.dart';
import 'package:closetmind_app/domain/models/garment_item.dart';
import 'package:closetmind_app/domain/models/planner_models.dart';
import 'package:closetmind_app/domain/models/travel_packing_models.dart';
import 'package:closetmind_app/ui/features/planner/view_models/planner_view_model.dart';
import 'package:closetmind_app/ui/features/try_on/view_models/try_on_view_model.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_repositories.dart';

const _tee = 'sample_top_white_tee';
const _trousers = 'sample_pants_black_trousers';
const _sneakers = 'sample_shoes_white_sneakers';
const _chinos = 'sample_pants_beige_chinos';
const _shirt = 'sample_top_cream_shirt';
const _dress = 'sample_dress_olive_midi';

Future<
  ({
    PlannerViewModel vm,
    InMemoryPlannerRepository repo,
    FakeOutfitPlannerService service,
  })
>
_setup({List<GarmentItem>? items, StyleMemory? memory}) async {
  final repo = InMemoryPlannerRepository(memory: memory ?? const StyleMemory());
  final service = FakeOutfitPlannerService();
  final vm = PlannerViewModel(repository: repo, service: service);
  vm.bindUser('uid-1');
  await Future<void>.delayed(Duration.zero);
  vm.updateItems(items ?? buildSampleGarments());
  addTearDown(vm.dispose);
  return (vm: vm, repo: repo, service: service);
}

void main() {
  group('Lịch tuần', () {
    test('gửi các ngày liên tiếp, thành phố, preset và giữ bản nháp trước khi lưu', () async {
      final s = await _setup();
      s.vm
        ..setDayCount(3)
        ..setOccasion('work')
        ..setNote('Có thuyết trình');

      await s.vm.generateWeek(now: DateTime(2026, 11, 23, 9));

      expect(s.service.lastDays!.map((d) => dateKey(d.date)), [
        '2026-11-23',
        '2026-11-24',
        '2026-11-25',
      ]);
      expect(s.service.lastDays!.first.occasion, 'work');
      expect(s.service.lastDays!.first.note, 'Có thuyết trình');
      expect(s.service.lastContext!.location!.id, 'hcm');
      expect(s.service.lastContext!.stylePreset, 'auto');
      expect(s.vm.hasUnsavedDraft, isTrue);
      expect(s.vm.plan!.days, hasLength(3));
      expect(s.repo.plan, isNull);
      expect(s.repo.savePlanCalls, 0);
      expect(s.vm.selectedDay, 0);
      expect(s.vm.errorMessage, isNull);

      final saved = await s.vm.confirmDraftPlan();
      expect(saved, isTrue);
      expect(s.vm.hasUnsavedDraft, isFalse);
      expect(s.repo.plan!.days, hasLength(3));
      expect(s.repo.savePlanCalls, 1);
    });

    test('hủy bản nháp khôi phục lịch đã lưu trước đó và lỗi lưu giữ nguyên nháp', () async {
      final s = await _setup();
      s.vm.setDayCount(3);
      await s.vm.generateWeek(now: DateTime(2026, 11, 23));
      expect(await s.vm.confirmDraftPlan(), isTrue);
      final oldPlan = s.repo.plan!;

      s.service.weekOutfits = [
        [_shirt, _chinos],
      ];
      await s.vm.generateWeek(now: DateTime(2026, 11, 24));
      expect(s.vm.hasUnsavedDraft, isTrue);
      expect(s.repo.plan!.days.first.itemIds, oldPlan.days.first.itemIds);

      s.repo.failSavePlan = true;
      expect(await s.vm.confirmDraftPlan(), isFalse);
      expect(s.vm.hasUnsavedDraft, isTrue);
      expect(s.vm.errorMessage, contains('Chưa lưu được lịch'));

      s.vm.discardDraftPlan();
      expect(s.vm.hasUnsavedDraft, isFalse);
      expect(s.vm.plan!.days.first.itemIds, oldPlan.days.first.itemIds);
    });

    test('giới hạn số ngày trong khoảng 3–7', () async {
      final s = await _setup();
      s.vm.setDayCount(1);
      expect(s.vm.dayCount, 3);
      s.vm.setDayCount(99);
      expect(s.vm.dayCount, 7);
    });

    test('không gọi AI khi tủ chưa đủ nhóm để phối', () async {
      final tops = buildSampleGarments().where((e) => e.category == 'top').toList();
      final s = await _setup(items: tops);

      await s.vm.generateWeek();

      expect(s.vm.canMakeOutfit, isFalse);
      expect(s.vm.errorMessage, PlannerViewModel.missingItemsMessage);
      expect(s.service.lastDays, isNull);
    });

    test('hiển thị lỗi tiếng Việt từ Backend và giữ nguyên cấu hình', () async {
      final s = await _setup();
      s.service.generateFailure = const ClosetApiException(
        'Dịch vụ AI đang tạm bận. Vui lòng thử lại sau.',
        statusCode: 503,
      );
      s.vm.setDayCount(5);

      await s.vm.generateWeek();

      expect(s.vm.errorMessage, 'Dịch vụ AI đang tạm bận. Vui lòng thử lại sau.');
      expect(s.vm.dayCount, 5);
      expect(s.vm.plan, isNull);
    });

    test('lưu stylePreset và thành phố; "Không dùng thời tiết" bỏ location', () async {
      final s = await _setup();
      await s.vm.setStylePreset('old_money');
      await s.vm.setCity(PlannerCatalog.noWeatherCityId);
      expect(s.repo.memory.stylePreset, 'old_money');
      expect(s.repo.memory.cityId, 'none');

      await s.vm.generateWeek();

      expect(s.service.lastContext!.stylePreset, 'old_money');
      expect(s.service.lastContext!.location, isNull);
    });

    test('đổi ngày gửi bộ liền kề, lưu bộ đã bỏ qua (tối đa 10)', () async {
      final s = await _setup();
      s.vm.setDayCount(3);
      await s.vm.generateWeek(now: DateTime(2026, 11, 23));
      final before = s.vm.plan!.days[1].itemIds;
      s.service.swapResult = const OutfitLook(
        itemIds: [_shirt, _trousers, _sneakers],
        explanation: 'Sơ mi kem phối quần đen.',
      );

      await s.vm.swapDay(1);

      final call = s.service.swapCalls.single;
      expect(call.current, before);
      expect(call.previous, s.vm.plan!.days[0].itemIds);
      expect(call.next, s.vm.plan!.days[2].itemIds);
      expect(s.vm.plan!.days[1].itemIds, [_shirt, _trousers, _sneakers]);
      expect(s.vm.plan!.days[1].skippedOutfits, [before]);
      // Đổi ngày trên nháp chưa ghi Firestore cho tới khi xác nhận lưu.
      expect(s.repo.plan, isNull);

      await s.vm.confirmDraftPlan();
      expect(s.repo.plan!.days[1].itemIds, [_shirt, _trousers, _sneakers]);

      for (var i = 0; i < 12; i++) {
        s.service.swapResult = OutfitLook(
          itemIds: i.isEven ? [_tee, _chinos] : [_shirt, _chinos],
        );
        await s.vm.swapDay(1);
      }
      expect(s.vm.plan!.days[1].skippedOutfits.length, WeeklyDayPlan.maxSkipped);
      expect(
        s.service.swapCalls.last.excluded.length,
        lessThanOrEqualTo(WeeklyDayPlan.maxSkipped),
      );
    });

    test('đổi ngày khi hết bộ mới giữ nguyên ngày và báo nhẹ nhàng', () async {
      final s = await _setup();
      s.vm.setDayCount(3);
      await s.vm.generateWeek(now: DateTime(2026, 11, 23));
      final before = s.vm.plan!.days[0].itemIds;
      s.service.swapResult = null;

      await s.vm.swapDay(0);

      expect(s.vm.plan!.days[0].itemIds, before);
      expect(s.vm.noticeMessage, 'Không còn bộ mới phù hợp cho ngày này.');
      expect(s.vm.errorMessage, isNull);
    });

    test('bộ có món đã bị xóa khỏi tủ không được gửi lại cho AI', () async {
      final s = await _setup();
      s.vm.setDayCount(3);
      await s.vm.generateWeek(now: DateTime(2026, 11, 23));
      s.vm.updateItems(
        buildSampleGarments().where((e) => e.id != _tee).toList(),
      );

      await s.vm.swapDay(0);

      expect(s.service.swapCalls, isEmpty);
      expect(s.vm.errorMessage, contains('đã bị xóa khỏi tủ'));
    });
  });

  group('Đã mặc', () {
    test('ghi nhận 1 lần: wearCount các món, thích bộ, gỡ hạn chế, chống đếm đôi', () async {
      final s = await _setup();
      s.vm.setDayCount(3);
      await s.vm.generateWeek(now: DateTime(2026, 11, 23));
      await s.vm.confirmDraftPlan();
      await s.vm.setAvoided(_tee, true);
      final ids = s.vm.plan!.days[0].itemIds;

      await s.vm.markDayWorn(0);
      await s.vm.markDayWorn(0);

      expect(s.repo.commits, hasLength(1));
      expect(s.repo.commits.single.garmentIds, ids);
      expect(s.repo.commits.single.plan!.days[0].wornAt, isNotNull);
      expect(s.vm.memory.likedOutfits.first, ids);
      expect(s.vm.memory.avoidedItemIds, isNot(contains(_tee)));
      expect(s.vm.isDayWorn(0), isTrue);
    });

    test('lỗi ghi nhận không đánh dấu ngày đã mặc', () async {
      final s = await _setup();
      s.vm.setDayCount(3);
      await s.vm.generateWeek(now: DateTime(2026, 11, 23));
      await s.vm.confirmDraftPlan();
      s.repo.failCommit = true;

      await s.vm.markDayWorn(0);

      expect(s.vm.isDayWorn(0), isFalse);
      expect(s.vm.errorMessage, contains('Không thể ghi nhận'));
    });

    test('thích / bỏ thích một bộ và tối đa 10 bộ gần nhất', () async {
      final s = await _setup();
      await s.vm.toggleLike([_tee, _trousers]);
      expect(s.vm.isLiked([_trousers, _tee]), isTrue);
      await s.vm.toggleLike([_trousers, _tee]);
      expect(s.vm.memory.likedOutfits, isEmpty);

      final ids = buildSampleGarments().map((e) => e.id).toList();
      for (var i = 0; i < 12; i++) {
        await s.vm.toggleLike([ids[i], ids[i + 1]]);
      }
      expect(s.vm.memory.likedOutfits, hasLength(StyleMemory.maxLikedOutfits));
      expect(s.vm.memory.likedOutfits.first, [ids[11], ids[12]]);
    });
  });

  group('Phối nhanh', () {
    test('gọi thẳng 1 bước qua Lõi AI, cập nhật understood và missingItems', () async {
      final s = await _setup();
      s.service.understood = const ['Đi chơi', 'Trời nóng'];
      s.vm.setQuickPreferences('trời nóng, không mặc áo đen');

      await s.vm.suggestQuick();

      expect(s.service.suggestCalls, hasLength(1));
      expect(s.service.suggestCalls.single.preferences, 'trời nóng, không mặc áo đen');
      expect(s.vm.quickOutfits, hasLength(1));
      expect(s.vm.quickUnderstood, ['Đi chơi', 'Trời nóng']);
    });

    test('đổi mong muốn hoặc dịp mặc tự động làm mới kết quả cũ', () async {
      final s = await _setup();
      s.service.understood = const ['Đi chơi'];
      await s.vm.suggestQuick();
      expect(s.vm.quickOutfits, hasLength(1));

      s.vm.setQuickPreferences('ấm áp');
      expect(s.vm.quickOutfits, isEmpty);
      expect(s.vm.quickUnderstood, isEmpty);

      await s.vm.suggestQuick();
      s.vm.setQuickOccasion('work');
      expect(s.vm.quickOutfits, isEmpty);
    });

    test('trạng thái exhausted cho phép xem lại từ đầu', () async {
      final s = await _setup();
      await s.vm.suggestQuick();
      s.service.suggestStatus = 'exhausted';
      s.service.suggestOutfits = const [];

      await s.vm.suggestQuick(more: true);
      expect(s.vm.quickExhausted, isTrue);
      expect(s.vm.quickOutfits, isEmpty);

      s.service.suggestStatus = 'ok';
      s.service.suggestOutfits = const [
        OutfitLook(
          itemIds: [_dress],
          explanation: 'Váy liền đứng riêng 1 món.',
          styleBadges: ['Gọn gàng'],
        ),
      ];
      await s.vm.suggestQuick(more: false);
      expect(s.vm.quickExhausted, isFalse);
      expect(s.vm.quickOutfits.single.itemIds, [_dress]);
    });

    test('"Gợi ý bộ khác" loại trừ bằng món chính hợp lệ của bộ đang hiển thị', () async {
      final s = await _setup();
      await s.vm.suggestQuick();
      await s.vm.suggestQuick(more: true);

      final excluded = s.service.suggestCalls.last.excluded;
      expect(excluded, hasLength(1));
      expect(sameIdSet(excluded.single, [_dress, _sneakers]), isTrue);
    });

    test('áp dụng bộ gợi ý vào ngày đang chọn và lưu lịch', () async {
      final s = await _setup();
      s.vm.setDayCount(3);
      await s.vm.generateWeek(now: DateTime(2026, 11, 23));
      await s.vm.confirmDraftPlan();
      s.vm.selectDay(2);
      await s.vm.suggestQuick();

      await s.vm.applyQuickToSelectedDay(s.vm.quickOutfits.first);

      expect(s.vm.plan!.days[2].itemIds, [_dress, _sneakers]);
      expect(s.repo.plan!.days[2].itemIds, [_dress, _sneakers]);
    });

    test('đánh dấu đã mặc bộ gợi ý chỉ tính một lần trong phiên', () async {
      final s = await _setup();
      await s.vm.suggestQuick();
      final look = s.vm.quickOutfits.first;

      await s.vm.markQuickWorn(look);
      await s.vm.markQuickWorn(look);

      expect(s.repo.commits, hasLength(1));
      expect(s.repo.commits.single.plan, isNull);
      expect(s.vm.isQuickWorn(look), isTrue);
    });
  });

  group('StyleMemory', () {
    test('sanitized giữ váy 1 món cho Firestore, toRequestJson lọc >= 2 món cho Backend', () {
      final memory = StyleMemory(
        likedOutfits: [
          ['a', 'b'],
          ['a', 'gone'],
          ['b', 'a'],
          ['solo'],
        ],
        preferredColors: ['black', 'other', 'red', 'xyz', 'blue', 'green', 'pink', 'white'],
        preferredStyleTags: ['  Tối giản ', '', 'x' * 41, 'Tối giản'],
        avoidedItemIds: ['a', 'gone', 'b'],
      ).sanitized({'a', 'b', 'solo'});

      expect(memory.likedOutfits, [
        ['a', 'b'],
        ['solo'],
      ]);
      expect(memory.toRequestJson({'a', 'b', 'solo'})['likedOutfits'], [
        ['a', 'b'],
      ]);
      expect(memory.preferredColors, ['black', 'red', 'blue', 'green', 'pink']);
      expect(memory.preferredStyleTags, ['Tối giản']);
      expect(memory.avoidedItemIds, ['a', 'b']);
    });

    test('toMap/fromMap giữ nguyên dữ liệu và dùng map bọc cho mảng lồng', () {
      const original = StyleMemory(
        stylePreset: 'korean_soft',
        cityId: 'hanoi',
        likedOutfits: [
          ['a', 'b'],
        ],
        preferredColors: ['beige'],
        preferredStyleTags: ['Nhẹ nhàng'],
        avoidedItemIds: ['c'],
      );
      final map = original.toMap();
      expect(map['likedOutfits'], [
        {
          'ids': ['a', 'b'],
        },
      ]);
      final restored = StyleMemory.fromMap(map);
      expect(restored.stylePreset, 'korean_soft');
      expect(restored.cityId, 'hanoi');
      expect(restored.likedOutfits, [
        ['a', 'b'],
      ]);
    });

    test('preset và thành phố lạ rơi về mặc định khi sanitize', () {
      final memory = const StyleMemory(stylePreset: 'xyz', cityId: 'mars').sanitized({});
      expect(memory.stylePreset, 'auto');
      expect(memory.cityId, 'hcm');
    });
  });

  group('Inline Tap-to-Swap', () {
    const blazer = 'sample_outer_charcoal_blazer';

    test('WeeklyDayPlan.isManuallyEdited giữ qua toMap/fromMap', () {
      const day = WeeklyDayPlan(
        date: '2026-11-27',
        occasion: 'casual',
        look: OutfitLook(itemIds: [_tee, _trousers]),
        isManuallyEdited: true,
      );
      final restored = WeeklyDayPlan.fromMap(day.toMap());
      expect(restored.isManuallyEdited, isTrue);
    });

    test('đổi món xóa giải thích cũ, Hủy khôi phục snapshot, Xong lưu Firestore 1 lần', () async {
      final s = await _setup();
      s.vm.setDayCount(3);
      await s.vm.generateWeek(now: DateTime(2026, 11, 23));
      await s.vm.confirmDraftPlan();
      final saveCountBefore = s.repo.savePlanCalls;
      final originalIds = List<String>.from(s.vm.plan!.days[0].itemIds);

      s.vm.startEditingGarment(_tee);
      expect(s.vm.isInlineEditing, isTrue);
      s.vm.replaceGarmentInSelectedDay(_tee, _shirt);
      expect(s.vm.plan!.days[0].itemIds.first, _shirt);
      expect(s.vm.plan!.days[0].look.explanation, isEmpty);
      expect(s.vm.plan!.days[0].isManuallyEdited, isTrue);
      expect(s.repo.savePlanCalls, saveCountBefore);

      // Hủy khôi phục lại bộ ban đầu.
      s.vm.cancelInlineEdit();
      expect(s.vm.isInlineEditing, isFalse);
      expect(s.vm.plan!.days[0].itemIds, originalIds);
      expect(s.vm.plan!.days[0].isManuallyEdited, isFalse);
      expect(s.repo.savePlanCalls, saveCountBefore);

      // Đổi lại và bấm Xong -> lưu Firestore 1 lần.
      s.vm.startEditingGarment(_tee);
      s.vm.replaceGarmentInSelectedDay(_tee, _shirt);
      final saved = await s.vm.finishInlineEdit();
      expect(saved, isTrue);
      expect(s.vm.isInlineEditing, isFalse);
      expect(s.repo.savePlanCalls, saveCountBefore + 1);
      expect(s.repo.plan!.days[0].itemIds.first, _shirt);
      expect(s.repo.plan!.days[0].isManuallyEdited, isTrue);
    });

    test('thêm món phụ và chỉ cho bỏ món phụ khi bộ còn lại hợp lệ', () async {
      final s = await _setup();
      s.vm.setDayCount(3);
      await s.vm.generateWeek(now: DateTime(2026, 11, 23));

      // Không cho bỏ món chính nếu làm bộ thiếu Áo hoặc Quần/Váy.
      expect(s.vm.canRemoveGarmentFromSelectedDay(_tee), isFalse);
      expect(s.vm.canRemoveGarmentFromSelectedDay(_trousers), isFalse);
      // Bộ mặc định ngày 0 có thêm giày nên vẫn bỏ được giày.
      expect(s.vm.canRemoveGarmentFromSelectedDay(_sneakers), isTrue);

      s.vm.startAddingGarment(category: 'outerwear');
      expect(s.vm.isAddingGarment, isTrue);
      s.vm.addGarmentToSelectedDay(blazer);
      expect(s.vm.plan!.days[0].itemIds, contains(blazer));
      expect(s.vm.canRemoveGarmentFromSelectedDay(blazer), isTrue);

      s.vm.removeGarmentFromSelectedDay(blazer);
      expect(s.vm.plan!.days[0].itemIds, isNot(contains(blazer)));
      // Đang ở bản nháp nên finishInlineEdit không ghi Firestore.
      expect(await s.vm.finishInlineEdit(), isTrue);
      expect(s.repo.savePlanCalls, 0);
    });

    test('lỗi lưu Firestore giữ nguyên chỉnh sửa trên bộ nhớ và báo lỗi', () async {
      final s = await _setup();
      s.vm.setDayCount(3);
      await s.vm.generateWeek(now: DateTime(2026, 11, 23));
      await s.vm.confirmDraftPlan();

      s.vm.startEditingGarment(_tee);
      s.vm.replaceGarmentInSelectedDay(_tee, _shirt);
      s.repo.failSavePlan = true;

      final saved = await s.vm.finishInlineEdit();
      expect(saved, isFalse);
      expect(s.vm.plan!.days[0].itemIds.first, _shirt);
      expect(s.vm.errorMessage, contains('Chưa lưu được'));
    });

    test('TryOnViewModel.selectOutfitByIds nạp đúng các món hỗ trợ Try-On', () {
      final tryOnVm = TryOnViewModel(
        tryOnService: FakeTryOnService(),
        imageLoader: FakeTryOnImageLoader(),
        photoPicker: FakeGarmentPhotoPicker(),
      );
      addTearDown(tryOnVm.dispose);
      tryOnVm.updateItems(buildSampleGarments());

      final ok = tryOnVm.selectOutfitByIds([_shirt, _chinos, _sneakers]);
      expect(ok, isTrue);
      expect(tryOnVm.selectedGarments.map((e) => e.id), containsAll([_shirt, _chinos]));
    });
  });

  group('Per-day overrides & Travel Packing', () {
    test('setDayOverride gửi đúng dịp và ghi chú riêng từng ngày khi generateWeek', () async {
      final s = await _setup();
      s.vm.setDayCount(3);
      s.vm.setDayOverride(0, occasion: 'work', note: 'Họp đầu tuần');
      s.vm.setDayOverride(1, occasion: 'party', note: 'Tiệc tối');
      await s.vm.generateWeek(now: DateTime(2026, 12, 8));

      expect(s.service.lastDays, hasLength(3));
      expect(s.service.lastDays![0].occasion, 'work');
      expect(s.service.lastDays![0].note, 'Họp đầu tuần');
      expect(s.service.lastDays![1].occasion, 'party');
      expect(s.service.lastDays![1].note, 'Tiệc tối');
    });

    test('generateTravelPack, swapTravelDay, optimistic check & rollback, inline edit và detachRealtime', () async {
      final s = await _setup();
      s.vm.setMode(PlannerMode.travel);
      s.vm.setTravelDestination('Đà Lạt');
      s.vm.setTravelDayCount(3);
      await s.vm.generateTravelPack(now: DateTime(2026, 12, 8));

      expect(s.vm.travelPlan, isNotNull);
      expect(s.vm.travelPlan!.destination, 'Đà Lạt');
      expect(s.repo.savePackingCalls, 1);

      final firstItem = s.vm.travelPlan!.packedItemIds.first;
      await s.vm.toggleTravelCheckedItem(firstItem);
      expect(s.vm.travelPlan!.checkedItemIds, contains(firstItem));

      // Lỗi mạng -> hoàn lại trạng thái tích đồ cũ.
      s.repo.failPackingMutation = true;
      await s.vm.toggleTravelCheckedItem(firstItem);
      expect(s.vm.travelPlan!.checkedItemIds, contains(firstItem));
      expect(s.vm.errorMessage, isNotNull);
      s.repo.failPackingMutation = false;

      // Đổi riêng 1 ngày trong vali.
      s.service.travelSwapResult = const WeeklyDayPlan(
        date: '2026-12-08',
        occasion: 'casual',
        look: OutfitLook(
          itemIds: [_shirt, _chinos],
          explanation: 'Bộ mới',
        ),
      );
      await s.vm.swapTravelDay(0);
      expect(s.vm.travelPlan!.days[0].itemIds, [_shirt, _chinos]);

      // Inline edit trong chế độ Vali du lịch cập nhật lại danh sách đồ cần xếp.
      s.vm.startEditingGarment(_shirt);
      s.vm.replaceGarmentInSelectedDay(_shirt, _tee);
      expect(await s.vm.finishInlineEdit(), isTrue);
      expect(s.vm.travelPlan!.days[0].itemIds, [_tee, _chinos]);
      expect(s.vm.travelPlan!.packedItemIds, contains(_tee));

      // buildRoomOutfitsForCurrentMode tạo danh sách tối đa 5 bộ.
      final roomOutfits = s.vm.buildRoomOutfitsForCurrentMode();
      expect(roomOutfits.length, 3);

      // Stream realtime từ Web cập nhật xuống Android và dừng khi detachRealtime.
      s.repo.pushPackingPlan(
        TravelPackingPlan(
          destination: 'Hội An',
          days: s.vm.travelPlan!.days,
          packedItemIds: s.vm.travelPlan!.packedItemIds,
          createdAt: DateTime(2026, 12, 8),
        ),
      );
      await pumpEventQueue();
      expect(s.vm.travelPlan!.destination, 'Hội An');

      await s.vm.detachRealtime();
      s.repo.pushPackingPlan(
        TravelPackingPlan(
          destination: 'Sa Pa',
          days: s.vm.travelPlan!.days,
          packedItemIds: s.vm.travelPlan!.packedItemIds,
          createdAt: DateTime(2026, 12, 8),
        ),
      );
      await pumpEventQueue();
      expect(s.vm.travelPlan!.destination, 'Hội An');
    });

    test('hỗ trợ genderPreference, quickAnchorItemIds, packingMode và travelStartDate >14 ngày', () async {
      final s = await _setup();
      await s.vm.setGenderPreference('men');
      expect(s.vm.memory.genderPreference, 'men');
      expect(s.repo.memory.genderPreference, 'men');

      s.vm.requestQuickSuggestionForGarment(
        s.vm.items.firstWhere((e) => e.id == _tee),
      );
      expect(s.vm.quickAnchorItemIds, [_tee]);
      expect(s.vm.quickPreferences, isEmpty);

      final farFuture = DateTime.now().add(const Duration(days: 30));
      s.vm
        ..setTravelStartDate(farFuture)
        ..setTravelPackingMode('minimal')
        ..setTravelDayOverride(0, occasion: 'cultural', anchorItemIds: [_tee]);
      await s.vm.generateTravelPack();

      expect(s.vm.travelPlan!.packingMode, 'minimal');
      expect(s.service.travelPackCalls.single.days.first.occasion, 'cultural');
      expect(s.service.travelPackCalls.single.days.first.anchorItemIds, [_tee]);
      expect(
        s.service.travelPackCalls.single.days.first.date.year,
        farFuture.year,
      );
    });
  });

  group('Realtime sync & conflict protection', () {
    test('cập nhật StyleMemory và WeeklyPlan tức thì khi đang xem bình thường', () async {
      final s = await _setup();
      await pumpEventQueue();

      s.repo.pushStyleMemory(
        const StyleMemory(stylePreset: 'old_money', cityId: 'dalat'),
      );
      final remotePlan = WeeklyPlan(
        createdAt: DateTime(2026, 12, 16),
        days: const [
          WeeklyDayPlan(
            date: '2026-12-16',
            occasion: 'party',
            look: OutfitLook(itemIds: [_shirt, _chinos], explanation: 'Từ Web'),
          ),
        ],
      );
      s.repo.pushPlan(remotePlan);
      await pumpEventQueue();

      expect(s.vm.memory.stylePreset, 'old_money');
      expect(s.vm.memory.cityId, 'dalat');
      expect(s.vm.plan?.days.single.occasion, 'party');
      expect(s.vm.noticeMessage, isNull);
    });

    test('giữ bản nháp, hiện dòng nhắc nhẹ và tự hiện bản mới khi hủy nháp', () async {
      final s = await _setup();
      await pumpEventQueue();

      s.vm.setDayCount(3);
      await s.vm.generateWeek(now: DateTime(2026, 12, 16));
      expect(s.vm.hasUnsavedDraft, isTrue);

      final remotePlan = WeeklyPlan(
        createdAt: DateTime(2026, 12, 16),
        days: const [
          WeeklyDayPlan(
            date: '2026-12-16',
            occasion: 'work',
            look: OutfitLook(itemIds: [_shirt, _chinos], explanation: 'Từ Web'),
          ),
        ],
      );
      s.repo.pushPlan(remotePlan);
      await pumpEventQueue();

      expect(s.vm.hasUnsavedDraft, isTrue);
      expect(s.vm.plan!.days.length, 3);
      expect(
        s.vm.noticeMessage,
        'Lịch tuần vừa được cập nhật từ thiết bị khác.',
      );

      s.vm.discardDraftPlan();
      expect(s.vm.hasUnsavedDraft, isFalse);
      expect(s.vm.plan?.days.single.look.explanation, 'Từ Web');
    });

    test('bảo vệ chỉnh tay inline và áp dụng bản mới khi hủy chỉnh', () async {
      final s = await _setup();
      await pumpEventQueue();
      s.vm.setDayCount(3);
      await s.vm.generateWeek(now: DateTime(2026, 12, 16));
      await s.vm.confirmDraftPlan();

      s.vm.startEditingGarment(_tee);
      s.vm.replaceGarmentInSelectedDay(_tee, _shirt);

      final remotePlan = WeeklyPlan(
        createdAt: DateTime(2026, 12, 16),
        days: const [
          WeeklyDayPlan(
            date: '2026-12-16',
            occasion: 'party',
            look: OutfitLook(itemIds: [_shirt, _chinos], explanation: 'Từ Web'),
          ),
        ],
      );
      s.repo.pushPlan(remotePlan);
      await pumpEventQueue();

      expect(s.vm.isInlineEditing, isTrue);
      expect(s.vm.plan!.days.length, 3);
      expect(
        s.vm.noticeMessage,
        'Lịch tuần vừa được cập nhật từ thiết bị khác.',
      );

      s.vm.cancelInlineEdit();
      expect(s.vm.isInlineEditing, isFalse);
      expect(s.vm.plan?.days.single.occasion, 'party');
    });

    test('nối lại toàn bộ kênh lắng nghe nếu bindUser lại cùng uid sau detachRealtime', () async {
      final s = await _setup();
      await pumpEventQueue();

      await s.vm.detachRealtime();
      s.vm.bindUser('u1');
      await pumpEventQueue();

      s.repo.pushStyleMemory(const StyleMemory(stylePreset: 'streetwear'));
      await pumpEventQueue();
      expect(s.vm.memory.stylePreset, 'streetwear');
    });
  });
}
