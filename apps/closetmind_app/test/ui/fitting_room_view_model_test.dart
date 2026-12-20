import 'dart:typed_data';

import 'package:closetmind_app/data/repositories/auth_repository.dart';
import 'package:closetmind_app/data/seed/sample_garments_seed.dart';
import 'package:closetmind_app/data/services/garment_photo_picker.dart';
import 'package:closetmind_app/domain/models/fitting_room_models.dart';
import 'package:closetmind_app/ui/core/routing/app_router.dart';
import 'package:closetmind_app/ui/features/fitting_room/view_models/fitting_room_view_model.dart';
import 'package:closetmind_app/ui/features/try_on/view_models/try_on_view_model.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_repositories.dart';

void main() {
  const hostUser = AppUser(
    uid: 'host-1',
    email: 'host@closetmind.vn',
    displayName: 'Minh Anh',
  );
  const guestUser = AppUser(
    uid: 'guest-2',
    email: 'guest@closetmind.vn',
    displayName: 'Quốc Bảo',
  );

  group('FittingRoomCode', () {
    test('extracts 6-char code from raw input, #hash, Web URL, deep link, and invite text', () {
      expect(FittingRoomCode.extract('cm84k2'), 'CM84K2');
      expect(FittingRoomCode.extract('#CM84K2'), 'CM84K2');
      expect(
        FittingRoomCode.inviteUri('cm84k2'),
        'https://closetmind-9980c.web.app/app/rooms/CM84K2',
      );
      expect(
        FittingRoomCode.extract('https://closetmind-9980c.web.app/app/rooms/cm84k2'),
        'CM84K2',
      );
      expect(
        FittingRoomCode.extract('https://closetmind-9980c.web.app/app/rooms/cm84k2?ref=qr'),
        'CM84K2',
      );
      expect(
        FittingRoomCode.extract('closetmind://fitting-room/cm84k2'),
        'CM84K2',
      );
      expect(
        FittingRoomCode.extract(
          'Mời bạn vào phòng!\nMã phòng: CM84K2\nLink: https://closetmind-9980c.web.app/app/rooms/CM84K2',
        ),
        'CM84K2',
      );
      expect(FittingRoomCode.extract('abc'), isNull);
    });
  });

  group('FittingRoomViewModel', () {
    late InMemoryFittingRoomRepository repo;
    late FakeTryOnService tryOnService;
    late FakeTryOnImageLoader imageLoader;
    late FakeMediaUploadService mediaService;
    late FakeGarmentPhotoPicker photoPicker;
    late FittingRoomViewModel hostVm;
    late FittingRoomViewModel guestVm;

    setUp(() {
      repo = InMemoryFittingRoomRepository()..fixedNextRoomCode = 'CM84K2';
      tryOnService = FakeTryOnService();
      imageLoader = FakeTryOnImageLoader();
      mediaService = FakeMediaUploadService();
      photoPicker = FakeGarmentPhotoPicker();

      hostVm = FittingRoomViewModel(
        repository: repo,
        tryOnService: tryOnService,
        imageLoader: imageLoader,
        mediaUploadService: mediaService,
        photoPicker: photoPicker,
      )..bindUser(hostUser);
      hostVm.updateLocalItems(buildSampleGarments());

      guestVm = FittingRoomViewModel(
        repository: repo,
        tryOnService: tryOnService,
        imageLoader: imageLoader,
        mediaUploadService: mediaService,
        photoPicker: photoPicker,
      )..bindUser(guestUser);
      guestVm.updateLocalItems(buildSampleGarments());
    });

    tearDown(() {
      hostVm.dispose();
      guestVm.dispose();
      repo.dispose();
    });

    test('creates room, shares garment privacy-safely, and enforces guest contribute toggle', () async {
      final created = await hostVm.createRoom(title: 'Đồ đi cà phê');
      expect(created, isTrue);
      expect(hostVm.activeRoom?.roomCode, 'CM84K2');
      expect(hostVm.isHost, isTrue);
      expect(hostVm.activeRoom?.allowGuestContribute, isTrue);

      final joined = await guestVm.joinRoomByInput('cm84k2');
      expect(joined, isTrue);
      expect(guestVm.isHost, isFalse);
      expect(guestVm.canContributeFromOwnCloset, isTrue);
      await pumpEventQueue();

      final hostTop = hostVm.localItems.firstWhere((e) => e.category == 'top');
      await hostVm.toggleOwnGarmentOnBoard(hostTop);
      await pumpEventQueue();

      expect(hostVm.looks.length, 1);
      expect(hostVm.activeLook?.title, 'Bộ #1');
      expect(hostVm.boardItems.length, 1);
      expect(guestVm.boardItems.length, 1);
      expect(guestVm.rackItems.length, 1);

      // Tắt quyền góp đồ mới của khách -> khách không thêm được từ tủ riêng nhưng vẫn ghép đồ từ kệ phòng.
      await hostVm.toggleGuestContribute(false);
      await pumpEventQueue();
      expect(guestVm.canContributeFromOwnCloset, isFalse);

      final guestPants = guestVm.localItems.firstWhere((e) => e.category == 'pants');
      await guestVm.toggleOwnGarmentOnBoard(guestPants);
      expect(guestVm.errorMessage, isNotNull);
      expect(guestVm.boardItems.length, 1);

      // Khách vẫn gỡ/đặt lại món đã có trên kệ phòng.
      await guestVm.toggleRackItemOnBoard(guestVm.rackItems.first);
      await pumpEventQueue();
      expect(hostVm.boardItems, isEmpty);
    });

    test('votes are scoped per look and boardSignature, and leadingLookId tracks top look', () async {
      await hostVm.createRoom(title: 'Vote Test');
      await guestVm.joinRoomByInput('CM84K2');
      await pumpEventQueue();

      final items = hostVm.localItems;
      await hostVm.toggleOwnGarmentOnBoard(items[0]);
      await pumpEventQueue();

      await hostVm.toggleReaction('heart');
      await guestVm.toggleReaction('fire');
      await pumpEventQueue();

      expect(hostVm.heartCount, 1);
      expect(hostVm.fireCount, 1);
      expect(guestVm.myReaction, 'fire');
      expect(hostVm.leadingLookId, 'look_1');

      // Tạo Bộ #2 -> vote độc lập không mất vote của Bộ #1.
      final createdLook2 = await guestVm.createLook();
      expect(createdLook2, isTrue);
      await pumpEventQueue();
      expect(hostVm.looks.length, 2);
      expect(guestVm.activeLook?.id, 'look_2');
      expect(guestVm.heartCount, 0);

      // Khách không xóa được Bộ #1 của chủ phòng, nhưng xóa được Bộ #2 của mình.
      expect(guestVm.canDeleteLook(guestVm.looks.first), isFalse);
      expect(guestVm.canDeleteLook(guestVm.looks.last), isTrue);

      // Đổi món trên Bộ #1 -> vòng vote mới cho bộ mới.
      hostVm.selectLook('look_1');
      await hostVm.toggleOwnGarmentOnBoard(items.firstWhere((e) => e.category == 'pants'));
      await pumpEventQueue();

      expect(hostVm.heartCount, 0);
      expect(hostVm.fireCount, 0);
      expect(guestVm.myReaction, isNull);
    });

    test('Layer 2 Try-On: host-only, supports multi-item per look, uses room cache, enforces 2-layer consent, and cleans media on close', () async {
      await hostVm.createRoom(title: 'Try-On Room');
      await guestVm.joinRoomByInput('CM84K2');
      await pumpEventQueue();

      final top = hostVm.localItems.firstWhere((e) => e.category == 'top');
      final pants = hostVm.localItems.firstWhere((e) => e.category == 'pants');
      await hostVm.toggleOwnGarmentOnBoard(top);
      await hostVm.toggleOwnGarmentOnBoard(pants);
      await pumpEventQueue();

      final entryIds = hostVm.boardItems.map((e) => e.entryId).toList();

      // Khách bị chặn chạy Try-On.
      final guestRun = await guestVm.runSharedTryOn(entryIds);
      expect(guestRun, isFalse);
      expect(tryOnService.calls, 0);

      // Chủ phòng chạy cả bộ 2 món trên người mẫu chuẩn -> gọi tryOnOutfit + uploadTryOnResult.
      final ok = await hostVm.runSharedTryOn(entryIds);
      await pumpEventQueue();
      expect(ok, isTrue);
      expect(tryOnService.outfitCalls, 1);
      expect(mediaService.uploadedPurposes, ['tryon-results']);
      expect(guestVm.activeLook?.tryOnPreview?.garmentEntryId, contains(entryIds.first));

      // Chạy lại cùng bộ + cùng mẫu -> hit cache phòng, 0 gọi GPU.
      final cachedOk = await hostVm.runSharedTryOn(entryIds);
      expect(cachedOk, isTrue);
      expect(tryOnService.calls, 1);
      expect(hostVm.tryOnFromCache, isTrue);

      // Ảnh cá nhân: phải tick đủ cả 2 ô consent và tự reset khi đổi ảnh.
      await hostVm.pickPersonalPhoto(PhotoSource.gallery);
      expect(hostVm.consentAiTemp, isFalse);
      expect(hostVm.consentShareToRoom, isFalse);
      expect(hostVm.canRunSharedTryOn, isFalse);

      hostVm.setConsentAiTemp(true);
      expect(hostVm.canRunSharedTryOn, isFalse);
      hostVm.setConsentShareToRoom(true);
      expect(hostVm.canRunSharedTryOn, isTrue);

      final personalOk = await hostVm.runSharedTryOn(entryIds);
      expect(personalOk, isTrue);
      expect(tryOnService.calls, 2);

      // Đổi ảnh mới -> reset cả 2 consent.
      await hostVm.pickPersonalPhoto(PhotoSource.camera);
      expect(hostVm.consentAiTemp, isFalse);
      expect(hostVm.consentShareToRoom, isFalse);

      // Đóng phòng -> xóa ảnh tryon-results trên Cloudinary, chủ phòng thoát ra sảnh, khách tự thoát kèm thông báo.
      final closedOk = await hostVm.closeRoom(hostVm.activeRoom!);
      await pumpEventQueue();
      expect(closedOk, isTrue);
      expect(mediaService.deletedPublicIds, isNotEmpty);
      expect(hostVm.activeRoom, isNull);
      expect(hostVm.noticeMessage, contains('Đã đóng phòng #CM84K2'));
      expect(hostVm.hostedRooms, isEmpty);
      expect(guestVm.activeRoom, isNull);
      expect(guestVm.noticeMessage, contains('đã được chủ phòng đóng'));
    });

    test('Moodboard Canvas: default anatomical placement, frame move, sticker resize/layer, scratchpad transfer & per-frame comments', () async {
      await hostVm.createRoom(title: 'Figma Canvas Test');
      await guestVm.joinRoomByInput('CM84K2');
      await pumpEventQueue();

      final top = hostVm.localItems.firstWhere((e) => e.category == 'top');
      final pants = hostVm.localItems.firstWhere((e) => e.category == 'pants');
      await hostVm.toggleOwnGarmentOnBoard(top);
      await hostVm.toggleOwnGarmentOnBoard(pants);
      await pumpEventQueue();

      final look1 = hostVm.looks.first;
      expect(look1.items.length, 2);
      final topSnap = look1.items.firstWhere((e) => e.category == 'top');
      final pantsSnap = look1.items.firstWhere((e) => e.category == 'pants');
      expect(topSnap.posY, lessThan(pantsSnap.posY!));

      // Kéo khung Bộ #1 sang vị trí mới.
      await guestVm.moveLookFrame('look_1', 340, 220);
      await pumpEventQueue();
      expect(hostVm.looks.first.frameX, 340);
      expect(hostVm.looks.first.frameY, 220);

      // Chỉnh tọa độ, scale và đưa món lên lớp trên.
      await hostVm.updateStickerTransform(
        lookId: 'look_1',
        entryId: topSnap.entryId,
        posX: 0.42,
        posY: 0.31,
        scale: 1.25,
      );
      await hostVm.bringStickerToFront(lookId: 'look_1', entryId: pantsSnap.entryId);
      await pumpEventQueue();

      final updatedTop = hostVm.looks.first.items.firstWhere((e) => e.entryId == topSnap.entryId);
      final updatedPants = hostVm.looks.first.items.firstWhere((e) => e.entryId == pantsSnap.entryId);
      expect(updatedTop.posX, 0.42);
      expect(updatedTop.scale, 1.25);
      expect(updatedPants.zIndex!, greaterThan(updatedTop.zIndex!));

      // Chuyển món từ Khung Bộ #1 ra vùng nháp, rồi kéo lại vào Bộ #2.
      await hostVm.createLook();
      await pumpEventQueue();
      await hostVm.moveStickerAcrossContainers(
        entryId: topSnap.entryId,
        fromLookId: 'look_1',
        toLookId: null,
        destX: 520,
        destY: 310,
      );
      await pumpEventQueue();
      expect(hostVm.looks.first.items.length, 1);
      expect(hostVm.scratchpadItems.length, 1);
      expect(hostVm.scratchpadItems.first.posX, 520);

      await guestVm.moveStickerAcrossContainers(
        entryId: topSnap.entryId,
        fromLookId: null,
        toLookId: 'look_2',
        destX: 0.5,
        destY: 0.28,
      );
      await pumpEventQueue();
      expect(hostVm.scratchpadItems, isEmpty);
      expect(hostVm.looks.firstWhere((e) => e.id == 'look_2').items.length, 1);

      // Góp ý theo từng Khung.
      await hostVm.sendComment('Đẹp quá!', lookId: 'look_1');
      await guestVm.sendComment('Bộ 2 chất hơn!', lookId: 'look_2');
      await pumpEventQueue();
      expect(hostVm.commentsForLook('look_1').length, 1);
      expect(hostVm.commentsForLook('look_2').length, 1);
      expect(hostVm.comments.length, 2);
    });

    test('Fullscreen Try-On bridge: host can project with consent guard, guest cannot project', () async {
      await hostVm.createRoom(title: 'Try-On Bridge');
      await guestVm.joinRoomByInput('CM84K2');
      await pumpEventQueue();

      final top = hostVm.localItems.firstWhere((e) => e.category == 'top');
      await hostVm.toggleOwnGarmentOnBoard(top);
      await pumpEventQueue();

      final scopedVm = hostVm.createRoomTryOnViewModel(hostVm.looks.first);
      addTearDown(scopedVm.dispose);
      expect(scopedVm.selectedGarments.length, 1);

      // Guest không thể chiếu kết quả lên phòng chung.
      final guestProjected = await guestVm.publishTryOnResultToLook(
        lookId: 'look_1',
        garments: scopedVm.selectedGarments,
        personMode: TryOnPersonMode.standardModel,
        selectedModel: scopedVm.selectedModel,
        beforeBytes: Uint8List.fromList(kTestPngBytes),
        resultBytes: Uint8List.fromList(kTestPngBytes),
        shareConsentConfirmed: true,
      );
      expect(guestProjected, isFalse);

      // Host với ảnh cá nhân nhưng chưa tick consent chia sẻ -> bị chặn.
      final blockedPersonal = await hostVm.publishTryOnResultToLook(
        lookId: 'look_1',
        garments: scopedVm.selectedGarments,
        personMode: TryOnPersonMode.personalPhoto,
        selectedModel: scopedVm.selectedModel,
        beforeBytes: Uint8List.fromList(kTestPngBytes),
        resultBytes: Uint8List.fromList(kTestPngBytes),
        shareConsentConfirmed: false,
      );
      expect(blockedPersonal, isFalse);

      // Host với người mẫu chuẩn -> chiếu lên phòng thành công.
      final projected = await hostVm.publishTryOnResultToLook(
        lookId: 'look_1',
        garments: scopedVm.selectedGarments,
        personMode: TryOnPersonMode.standardModel,
        selectedModel: scopedVm.selectedModel,
        beforeBytes: Uint8List.fromList(kTestPngBytes),
        resultBytes: Uint8List.fromList(kTestPngBytes),
        shareConsentConfirmed: true,
      );
      await pumpEventQueue();
      expect(projected, isTrue);
      expect(hostVm.looks.first.tryOnPreview, isNotNull);
      expect(guestVm.looks.first.tryOnPreview, isNotNull);
    });

    test('toRackMap strips canvas coordinates and createLook picks first free slot after deletion', () async {
      final top = buildSampleGarments().firstWhere((e) => e.category == 'top');
      final snapWithCoords = RoomGarmentSnapshot.fromGarmentItem(
        top,
        ownerUid: hostUser.uid,
        ownerName: 'Minh Anh',
      ).copyWith(posX: 0.5, posY: 0.27, scale: 1.1, zIndex: 3);

      final rackMap = snapWithCoords.toRackMap();
      expect(rackMap.containsKey('posX'), isFalse);
      expect(rackMap.containsKey('posY'), isFalse);
      expect(rackMap.containsKey('scale'), isFalse);
      expect(rackMap.containsKey('zIndex'), isFalse);
      expect(rackMap.containsKey('addedAt'), isTrue);

      await hostVm.createRoom(title: 'Free Slot Test');
      await pumpEventQueue();
      await hostVm.createLook(); // look_2 at slot 1
      await pumpEventQueue();
      await hostVm.createLook(); // look_3 at slot 2
      await pumpEventQueue();
      expect(hostVm.looks.length, 3);

      await hostVm.deleteLook('look_2');
      await pumpEventQueue();
      expect(hostVm.looks.length, 2);

      // Tạo Bộ #4 -> phải lấy lại ô trống của slot 1, không đè lên slot 2 của Bộ #3.
      await hostVm.createLook();
      await pumpEventQueue();
      final slot1 = RoomOutfitLook.defaultFramePosition(1);
      final look4 = hostVm.looks.last;
      expect(look4.frameX, slot1.x);
      expect(look4.frameY, slot1.y);
    });

    test('detachRealtime cancels streams before signOut and stream errors do not throw unhandled exceptions', () async {
      await hostVm.createRoom(title: 'Logout Stream Safety');
      await pumpEventQueue();
      expect(hostVm.activeRoom?.roomCode, 'CM84K2');

      // Lỗi stream lúc đang trong phòng -> không văng unhandled exception, hiện thông báo thân thiện.
      repo.emitStreamError('CM84K2', StateError('permission-denied'));
      await pumpEventQueue();
      expect(
        hostVm.errorMessage,
        'Kết nối phòng thay đồ bị gián đoạn. Vui lòng kiểm tra mạng hoặc mở lại phòng.',
      );

      // Trước signOut gọi detachRealtime(), sau đó bindUser(null) -> không còn listener nào nhận lỗi.
      await hostVm.detachRealtime();
      hostVm.bindUser(null);
      repo.emitStreamError('CM84K2', StateError('permission-denied'));
      await pumpEventQueue();
      expect(hostVm.activeRoom, isNull);
      expect(hostVm.errorMessage, isNull);
    });

    test('pendingInviteCode survives bindUser login transition and extractInviteCodeFromUri parses Web & custom links', () {
      expect(
        extractInviteCodeFromUri(
          Uri.parse('https://closetmind-9980c.web.app/app/rooms/cm84k2'),
        ),
        'CM84K2',
      );
      expect(
        extractInviteCodeFromUri(
          Uri.parse('closetmind://fitting-room/DALA26'),
        ),
        'DALA26',
      );
      expect(extractInviteCodeFromUri(Uri.parse('/closet')), isNull);

      guestVm.bindUser(null);
      guestVm.queuePendingInviteCode('https://closetmind-9980c.web.app/app/rooms/CM84K2');
      expect(guestVm.pendingInviteCode, 'CM84K2');

      guestVm.bindUser(guestUser);
      expect(guestVm.pendingInviteCode, 'CM84K2');
      expect(guestVm.consumePendingInviteCode(), 'CM84K2');
      expect(guestVm.pendingInviteCode, isNull);
    });

    test('createRoomWithOutfits preloads up to 5 looks with 3+2 coordinates and sets pendingOpenInviteSheet', () async {
      final garments = buildSampleGarments();
      final outfits = [
        for (var i = 0; i < 6; i++)
          PreloadedRoomOutfit(
            title: 'Ngày ${i + 1}',
            garments: garments.take(2).toList(),
          ),
      ];

      final room = await hostVm.createRoomWithOutfits(
        title: 'Vali Đà Lạt',
        outfits: outfits,
        openInviteOnEnter: true,
      );
      await pumpEventQueue();

      expect(room, isNotNull);
      expect(hostVm.activeRoom?.roomCode, room!.roomCode);
      expect(hostVm.looks.length, 5);
      expect(hostVm.pendingOpenInviteSheet, isTrue);
      expect(hostVm.consumePendingOpenInviteSheet(), isTrue);
      expect(hostVm.pendingOpenInviteSheet, isFalse);

      final slot3 = RoomGarmentSnapshot.defaultFramePosition(3);
      expect(hostVm.looks[3].frameX, slot3.x);
      expect(hostVm.looks[3].frameY, slot3.y);
    });

    test('hostedRooms cập nhật tức thì qua stream và nối lại sau detachRealtime', () async {
      final initialCount = hostVm.hostedRooms.length;
      final created = await repo.createRoom(
        host: hostUser,
        title: 'Phòng mở từ Web',
        allowGuestContribute: true,
      );
      await pumpEventQueue();

      expect(hostVm.hostedRooms.length, initialCount + 1);
      expect(hostVm.hostedRooms.any((r) => r.roomCode == created.roomCode), isTrue);

      await repo.updateRoomSettings(roomCode: created.roomCode, status: 'closed');
      await pumpEventQueue();
      expect(hostVm.hostedRooms.any((r) => r.roomCode == created.roomCode), isFalse);

      await hostVm.detachRealtime();
      hostVm.bindUser(hostUser);
      await pumpEventQueue();
      final createdAfterRebind = await repo.createRoom(
        host: hostUser,
        title: 'Phòng sau khi nối lại',
        allowGuestContribute: true,
      );
      await pumpEventQueue();
      expect(
        hostVm.hostedRooms.any((r) => r.roomCode == createdAfterRebind.roomCode),
        isTrue,
      );
    });

    test('runSharedTryOn ghi garmentEntryId theo entryId đã sắp xếp khớp Web', () async {
      await hostVm.createRoom(title: 'Test Key', allowGuestContribute: true);
      await pumpEventQueue();
      final garments = buildSampleGarments();
      final pants = garments.firstWhere((e) => e.category == 'pants');
      final top = garments.firstWhere((e) => e.category == 'top');
      await hostVm.toggleOwnGarmentOnBoard(pants);
      await hostVm.toggleOwnGarmentOnBoard(top);
      await pumpEventQueue();

      final entryIds = hostVm.boardItems.map((e) => e.entryId).toList();
      final ok = await hostVm.runSharedTryOn(entryIds);
      expect(ok, isTrue);

      final expectedSorted = ['${hostUser.uid}_${pants.id}', '${hostUser.uid}_${top.id}']..sort();
      expect(
        hostVm.activeRoom?.tryOnPreview?.garmentEntryId,
        expectedSorted.join(','),
      );
    });
  });
}
