import 'package:closetmind_app/app.dart';
import 'package:closetmind_app/data/repositories/auth_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import '../helpers/fake_repositories.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets(
    'Adds a real garment via ML Kit + AI fill, lets user edit fields, saves, and edits again from detail',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final authRepo = FakeAuthRepository(
        initialUser: const AppUser(
          uid: 'uid-real',
          email: 'user@closetmind.vn',
          displayName: 'Minh Khang',
        ),
      );
      final wardrobeRepo = InMemoryWardrobeRepository();
      final mediaService = FakeMediaUploadService();
      final recognitionService = FakeGarmentRecognitionService();
      final segmentationService = FakeSubjectSegmentationService(
        cutoutBytes: kTestPngBytes,
      );
      final photoPicker = FakeGarmentPhotoPicker();
      final embedService = FakeGarmentEmbedService();

      addTearDown(() {
        authRepo.dispose();
        wardrobeRepo.dispose();
      });

      await tester.pumpWidget(
        ClosetMindApp(
          authRepository: authRepo,
          wardrobeRepository: wardrobeRepo,
          weatherClient: FakeWeatherClient(),
          mediaUploadService: mediaService,
          recognitionService: recognitionService,
          embedService: embedService,
          segmentationService: segmentationService,
          photoPicker: photoPicker,
        ),
      );
      await tester.pumpAndSettle();

      // Open Add Garment screen from FAB.
      await tester.tap(find.byKey(const Key('closet_add_fab')));
      await tester.pumpAndSettle();
      expect(find.text('Thêm món đồ'), findsOneWidget);

      // Pick photo from gallery -> auto ML Kit cutout + AI auto-fill.
      await tester.tap(find.byKey(const Key('editor_pick_gallery_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('editor_toggle_cutout')), findsOneWidget);
      expect(find.byKey(const Key('editor_toggle_original')), findsOneWidget);
      expect(
        find.textContaining('AI đã tự điền thông tin'),
        findsOneWidget,
      );
      expect(find.text('Áo sơ mi linen trắng'), findsOneWidget);

      // Accessibility guidelines on GarmentEditorScreen.
      final semanticsHandle = tester.ensureSemantics();
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semanticsHandle.dispose();

      // User adjusts AI-filled name and selects occasion before saving.
      await tester.enterText(
        find.byKey(const Key('editor_name_field')),
        'Áo sơ mi linen trắng công sở',
      );
      final workChip = find.byKey(const Key('editor_occasion_work'));
      await tester.scrollUntilVisible(
        workChip,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(workChip);
      await tester.pumpAndSettle();

      // Scroll to collapsed advanced section and verify AI summary chips.
      final advancedToggle = find.byKey(const Key('editor_advanced_toggle'));
      await tester.scrollUntilVisible(
        advancedToggle,
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Áo sơ mi'), findsOneWidget);
      expect(find.text('Lịch sự thoải mái'), findsOneWidget);

      // Expand advanced section to verify fields & tag chips meet a11y guidelines.
      await tester.tap(advancedToggle);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('editor_price_field')),
        240,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const Key('editor_price_field')), findsOneWidget);

      final expandedSemantics = tester.ensureSemantics();
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      expandedSemantics.dispose();

      // Save new garment.
      await tester.tap(find.byKey(const Key('editor_save_button')));
      await tester.pumpAndSettle();

      // Switch to Search & All-Grid mode to inspect the newly saved garment card.
      await tester.tap(find.byKey(const Key('closet_search_toggle_button')));
      await tester.pumpAndSettle();

      expect(find.text('Áo sơ mi linen trắng công sở'), findsOneWidget);
      expect(mediaService.uploadedFilenames, ['garment_cutout.png']);

      // Open detail screen for real garment -> Edit button is visible.
      await tester.tap(find.text('Áo sơ mi linen trắng công sở'));
      await tester.pumpAndSettle();

      final editButton = find.byKey(const Key('edit_garment_button'));
      expect(editButton, findsOneWidget);
      await tester.tap(editButton);
      await tester.pumpAndSettle();

      expect(find.text('Chỉnh sửa món đồ'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('editor_name_field')),
        'Áo sơ mi linen trắng cao cấp',
      );
      await tester.tap(find.byKey(const Key('editor_save_button')));
      await tester.pumpAndSettle();

      expect(find.text('Áo sơ mi linen trắng cao cấp'), findsOneWidget);
      // No redundant re-upload when user only edited text fields.
      expect(mediaService.uploadedFilenames.length, 1);
    },
  );
}
