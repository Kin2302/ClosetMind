import 'package:closetmind_app/app.dart';
import 'package:closetmind_app/data/repositories/auth_repository.dart';
import 'package:closetmind_app/data/seed/sample_garments_seed.dart';
import 'package:closetmind_app/domain/models/fitting_room_models.dart';
import 'package:closetmind_app/ui/core/theme/closet_theme.dart';
import 'package:closetmind_app/ui/core/widgets/floating_nav_dock.dart';
import 'package:closetmind_app/ui/features/fitting_room/view_models/fitting_room_view_model.dart';
import 'package:closetmind_app/ui/features/fitting_room/views/fitting_room_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../helpers/fake_repositories.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  Future<({
    InMemoryFittingRoomRepository roomRepo,
    FakeTryOnService tryOnService,
    FakeMediaUploadService mediaService,
  })> pumpFittingRoom(
    WidgetTester tester, {
    required AppUser user,
    InMemoryFittingRoomRepository? existingRepo,
  }) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final auth = FakeAuthRepository(initialUser: user);
    final wardrobe = InMemoryWardrobeRepository(
      initialItems: buildSampleGarments(),
    );
    final roomRepo =
        existingRepo ??
        (InMemoryFittingRoomRepository()..fixedNextRoomCode = 'CM84K2');
    final tryOnService = FakeTryOnService();
    final mediaService = FakeMediaUploadService();

    addTearDown(() {
      auth.dispose();
      wardrobe.dispose();
      if (existingRepo == null) {
        roomRepo.dispose();
      }
    });

    await tester.pumpWidget(
      ClosetMindApp(
        authRepository: auth,
        wardrobeRepository: wardrobe,
        weatherClient: FakeWeatherClient(),
        plannerRepository: InMemoryPlannerRepository(),
        plannerService: FakeOutfitPlannerService(),
        tryOnService: tryOnService,
        tryOnImageLoader: FakeTryOnImageLoader(),
        mediaUploadService: mediaService,
        photoPicker: FakeGarmentPhotoPicker(),
        fittingRoomRepository: roomRepo,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Phòng chung'));
    await tester.pumpAndSettle();
    return (
      roomRepo: roomRepo,
      tryOnService: tryOnService,
      mediaService: mediaService,
    );
  }

  testWidgets(
    'Phòng chung Figma Canvas: ẩn nav bar, mở khay đồ, thêm món, tạo Khung, vote, góp ý theo Khung, thử đồ toàn màn hình & a11y',
    (tester) async {
      const host = AppUser(
        uid: 'host-1',
        email: 'host@closetmind.vn',
        displayName: 'Minh Anh',
      );
      final env = await pumpFittingRoom(tester, user: host);

      expect(find.text('Phòng thay đồ chung'), findsOneWidget);
      expect(find.byType(FloatingNavDock), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('create_room_title_field')),
        'Đồ đi cà phê',
      );
      await tester.tap(find.byKey(const Key('create_room_button')));
      await tester.pumpAndSettle();

      // Vào phòng -> ẩn FloatingNavDock để bảng vẽ chiếm toàn màn hình.
      expect(find.byType(FloatingNavDock), findsNothing);
      expect(find.text('Đồ đi cà phê'), findsOneWidget);
      expect(find.text('#CM84K2'), findsOneWidget);
      expect(find.text('Bộ #1'), findsWidgets);

      // Mở khay đồ trượt ở đáy và chạm món đầu tiên để thêm vào Bộ #1.
      await tester.tap(find.byKey(const Key('toggle_garment_dock_button')));
      await tester.pumpAndSettle();

      final firstGarment = buildSampleGarments().first;
      await tester.tap(find.byKey(Key('dock_own_${firstGarment.id}')));
      await tester.pumpAndSettle();

      expect(find.text('1/6 món'), findsOneWidget);

      // Chuyển sang tab "Đồ trong phòng".
      await tester.tap(find.byKey(const Key('tray_tab_room')));
      await tester.pumpAndSettle();
      expect(find.text('Đồ trong phòng (1)'), findsOneWidget);

      // Thu gọn khay đồ để thấy lại floating toolbar.
      await tester.tap(find.byKey(const Key('close_garment_dock_button')));
      await tester.pumpAndSettle();

      // Tạo Bộ #2 trên bảng vẽ.
      await tester.tap(find.byKey(const Key('create_look_button')));
      await tester.pumpAndSettle();
      expect(find.text('Bộ #2'), findsWidgets);

      // Thả tim cho Bộ #1 -> hiện huy hiệu Dẫn đầu.
      await tester.tap(find.byKey(const Key('vote_heart_look_1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('leading_badge_look_1')), findsOneWidget);

      // Kiểm tra a11y trên bảng vẽ live.
      final handle = tester.ensureSemantics();
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();

      // Mở sheet QR mời bạn từ floating toolbar.
      await tester.tap(find.byKey(const Key('open_invite_sheet_button')));
      await tester.pumpAndSettle();
      expect(find.text('Mời bạn vào phòng'), findsOneWidget);
      expect(find.text('CM84K2'), findsOneWidget);
      expect(
        FittingRoomCode.inviteShareText('CM84K2', 'Đồ đi cà phê'),
        contains('https://closetmind-9980c.web.app/app/rooms/CM84K2'),
      );
      Navigator.of(tester.element(find.text('Mời bạn vào phòng'))).pop();
      await tester.pumpAndSettle();

      // Mở góp ý riêng của Bộ #1 và gửi nhận xét.
      await tester.tap(find.byKey(const Key('open_comments_look_1')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('room_comment_input')),
        'Bộ này hợp đi cà phê!',
      );
      await tester.tap(find.byKey(const Key('send_room_comment_button')));
      await tester.pumpAndSettle();
      expect(find.text('Bộ này hợp đi cà phê!'), findsOneWidget);
      Navigator.of(tester.element(find.text('Góp ý trong phòng'))).pop();
      await tester.pumpAndSettle();

      // Chủ phòng bấm "Mặc thử" trên Bộ #1 -> vào màn Thử đồ AI toàn màn hình.
      await tester.tap(find.byKey(const Key('open_tryon_look_1')));
      await tester.pumpAndSettle();
      expect(find.text('Thử đồ · Bộ #1'), findsOneWidget);

      final runBtn = find.byKey(const Key('run_tryon_button'));
      await tester.ensureVisible(runBtn);
      await tester.pumpAndSettle();
      await tester.tap(runBtn);
      await tester.pumpAndSettle();

      expect(env.tryOnService.calls, 1);

      // Chủ phòng chiếu kết quả lên Bộ #1 trong phòng chung.
      final projectBtn = find.byKey(const Key('project_result_to_room_button'));
      await tester.ensureVisible(projectBtn);
      await tester.pumpAndSettle();
      await tester.tap(projectBtn);
      await tester.pumpAndSettle();

      expect(env.mediaService.uploadedPurposes, ['tryon-results']);

      // Quay lại bảng vẽ và chuyển sang chế độ Ảnh AI trên Bộ #1.
      await tester.tap(find.byKey(const Key('stage_tab_ai_look_1')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Đang mặc thử:'), findsOneWidget);

      // Rời phòng -> FloatingNavDock hiện trở lại và Lobby hiển thị đúng số bộ/món.
      await tester.tap(find.byKey(const Key('leave_room_button')));
      await tester.pumpAndSettle();
      expect(find.byType(FloatingNavDock), findsOneWidget);
      expect(find.text('Mã #CM84K2 · 2 bộ · 1 món'), findsOneWidget);
    },
  );

  testWidgets(
    'Khách vào phòng bằng mã: mở được màn Thử đồ AI riêng cho Bộ #1 nhưng không có nút chiếu lên phòng',
    (tester) async {
      final sharedRepo = InMemoryFittingRoomRepository()
        ..fixedNextRoomCode = 'CM84K2';
      addTearDown(sharedRepo.dispose);

      const host = AppUser(
        uid: 'host-1',
        email: 'host@closetmind.vn',
        displayName: 'Minh Anh',
      );
      const guest = AppUser(
        uid: 'guest-2',
        email: 'guest@closetmind.vn',
        displayName: 'Quốc Bảo',
      );
      await sharedRepo.createRoom(
        host: host,
        title: 'Phòng của Minh Anh',
        allowGuestContribute: true,
      );
      final sampleTop = buildSampleGarments().firstWhere((e) => e.category == 'top');
      final snap = RoomGarmentSnapshot.fromGarmentItem(
        sampleTop,
        ownerUid: host.uid,
        ownerName: 'Minh Anh',
      );
      await sharedRepo.putItemOnLook(
        roomCode: 'CM84K2',
        lookId: 'look_1',
        item: snap,
        nextItems: [snap],
        saveToRack: true,
      );

      final env = await pumpFittingRoom(
        tester,
        user: guest,
        existingRepo: sharedRepo,
      );

      await tester.enterText(
        find.byKey(const Key('join_room_code_field')),
        'CM84K2',
      );
      await tester.tap(find.byKey(const Key('join_room_button')));
      await tester.pumpAndSettle();

      expect(find.text('Phòng của Minh Anh'), findsOneWidget);
      expect(find.byType(FloatingNavDock), findsNothing);
      expect(find.text('Thử riêng'), findsOneWidget);

      // Khách chuyển sang tab AI khi chưa có ảnh: thấy giải thích chỉ chủ phòng chiếu, không có nút "Mặc thử ngay".
      await tester.tap(find.byKey(const Key('stage_tab_ai_look_1')));
      await tester.pumpAndSettle();
      expect(find.text('Mặc thử ngay'), findsNothing);
      expect(find.textContaining('Chỉ chủ phòng mới chiếu ảnh AI lên khung này'), findsOneWidget);

      await tester.tap(find.byKey(const Key('stage_tab_ai_look_1')));
      await tester.pumpAndSettle();

      // Khách bấm Thử riêng -> vào màn Thử đồ AI riêng tư với subtitle rõ ràng.
      await tester.tap(find.byKey(const Key('open_tryon_look_1')));
      await tester.pumpAndSettle();
      expect(find.text('Thử đồ · Bộ #1'), findsOneWidget);
      expect(
        find.text('Phòng của Minh Anh · Thử riêng (không chiếu lên phòng)'),
        findsOneWidget,
      );

      final runBtn = find.byKey(const Key('run_tryon_button'));
      await tester.ensureVisible(runBtn);
      await tester.pumpAndSettle();
      await tester.tap(runBtn);
      await tester.pumpAndSettle();

      expect(env.tryOnService.calls, 1);
      expect(find.byKey(const Key('project_result_to_room_button')), findsNothing);
      expect(
        find.text(
          'Chế độ thử riêng cho bạn — ảnh không tự động chiếu lên phòng chung.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Đóng phòng có hộp xác nhận 2 bước: từ Cài đặt phòng và từ nút Đóng ngoài sảnh đều thoát về sảnh kèm thông báo',
    (tester) async {
      const host = AppUser(
        uid: 'host-1',
        email: 'host@closetmind.vn',
        displayName: 'Minh Anh',
      );
      final env = await pumpFittingRoom(tester, user: host);

      await tester.enterText(
        find.byKey(const Key('create_room_title_field')),
        'Phòng test đóng',
      );
      await tester.tap(find.byKey(const Key('create_room_button')));
      await tester.pumpAndSettle();

      // Mở Cài đặt phòng -> bấm Đóng phòng -> bấm Hủy ở hộp xác nhận -> vẫn ở trong phòng.
      await tester.tap(find.byKey(const Key('open_room_settings_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('close_room_button')));
      await tester.pumpAndSettle();
      expect(find.text('Đóng phòng #CM84K2?'), findsOneWidget);

      await tester.tap(find.byKey(const Key('cancel_close_room_dialog_button')));
      await tester.pumpAndSettle();
      expect(find.text('Phòng test đóng'), findsOneWidget);
      expect(find.byType(FloatingNavDock), findsNothing);

      // Mở lại Cài đặt -> xác nhận đóng -> thoát về sảnh và hiện thông báo.
      await tester.tap(find.byKey(const Key('open_room_settings_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('close_room_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm_close_room_dialog_button')));
      await tester.pumpAndSettle();

      expect(find.byType(FloatingNavDock), findsOneWidget);
      expect(find.byKey(const Key('fitting_room_notice_banner')), findsOneWidget);
      expect(find.byKey(const Key('lobby_close_room_CM84K2')), findsNothing);

      // Tạo phòng thứ 2 -> rời ra sảnh -> bấm nút Đóng ngoài sảnh -> xác nhận đóng.
      env.roomRepo.fixedNextRoomCode = 'DALA26';
      await tester.enterText(
        find.byKey(const Key('create_room_title_field')),
        'Chọn đồ đi Đà Lạt',
      );
      await tester.tap(find.byKey(const Key('create_room_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('leave_room_button')));
      await tester.pumpAndSettle();

      final lobbyCloseBtn = find.byKey(const Key('lobby_close_room_DALA26'));
      expect(lobbyCloseBtn, findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, -250));
      await tester.pumpAndSettle();
      await tester.tap(lobbyCloseBtn);
      await tester.pumpAndSettle();
      expect(find.text('Đóng phòng #DALA26?'), findsOneWidget);

      await tester.tap(find.byKey(const Key('confirm_close_room_dialog_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('fitting_room_notice_banner')), findsOneWidget);
      expect(find.byKey(const Key('lobby_close_room_DALA26')), findsNothing);
    },
  );

  testWidgets(
    'Bấm nút Quét QR ở sảnh Phòng chung sẽ nhận mã từ scanner và tự động vào phòng',
    (tester) async {
      final repo = InMemoryFittingRoomRepository()..fixedNextRoomCode = 'CM84K2';
      await repo.createRoom(
        host: const AppUser(
          uid: 'uid-host',
          email: 'host@closetmind.vn',
          displayName: 'Minh Anh',
        ),
        title: 'Phòng QR Test',
        allowGuestContribute: true,
      );

      final vm = FittingRoomViewModel(
        repository: repo,
        tryOnService: FakeTryOnService(),
        imageLoader: FakeTryOnImageLoader(),
        mediaUploadService: FakeMediaUploadService(),
        photoPicker: FakeGarmentPhotoPicker(),
      );
      vm.bindUser(
        const AppUser(
          uid: 'uid-guest',
          email: 'guest@closetmind.vn',
          displayName: 'Khách Mời',
        ),
      );
      addTearDown(vm.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: ClosetTheme.light(),
          home: ChangeNotifierProvider<FittingRoomViewModel>.value(
            value: vm,
            child: FittingRoomScreen(
              qrScannerOverride: (_) async => 'CM84K2',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('scan_room_qr_button')));
      await tester.pumpAndSettle();

      expect(vm.activeRoom?.roomCode, 'CM84K2');
      expect(find.text('Phòng QR Test'), findsOneWidget);
    },
  );
}
