import 'dart:typed_data';

import 'package:closetmind_app/data/services/closet_api_client.dart';
import 'package:closetmind_app/data/services/garment_photo_picker.dart';
import 'package:closetmind_app/domain/models/garment_item.dart';
import 'package:closetmind_app/domain/models/garment_recognition_result.dart';
import 'package:closetmind_app/ui/features/closet/view_models/garment_editor_view_model.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_repositories.dart';

void main() {
  group('GarmentEditorViewModel', () {
    test(
      'auto-segments on-device, fills form from AI, lets user edit, and saves',
      () async {
        final repo = InMemoryWardrobeRepository();
        final media = FakeMediaUploadService();
        final recognition = FakeGarmentRecognitionService();
        final segmentation = FakeSubjectSegmentationService(
          cutoutBytes: Uint8List.fromList([9, 8, 7, 6]),
        );
        final picker = FakeGarmentPhotoPicker();

        final vm = GarmentEditorViewModel(
          uid: 'u-1',
          wardrobeRepository: repo,
          mediaUploadService: media,
          recognitionService: recognition,
          segmentationService: segmentation,
          photoPicker: picker,
        );
        addTearDown(() {
          vm.dispose();
          repo.dispose();
        });

        await vm.pickPhoto(PhotoSource.gallery);

        expect(segmentation.calls, 1);
        expect(vm.hasCutout, isTrue);
        expect(vm.useCutout, isTrue);
        // Sends cutout PNG to AI recognition.
        expect(recognition.receivedFilenames, ['garment_cutout.png']);
        expect(vm.name, 'Áo sơ mi linen trắng');
        expect(vm.category, 'top');
        expect(vm.colors, ['white', 'beige']);
        expect(vm.formality, 'smart_casual');
        expect(vm.weatherWeight, 'light');
        expect(vm.notice?.tone, EditorNoticeTone.success);

        // User edits AI-filled fields before saving.
        vm.setName('Áo sơ mi linen trắng tay dài');
        vm.toggleOccasion('work');
        vm.setPriceText('550000');

        final saved = await vm.save();

        expect(saved, isTrue);
        expect(media.uploadedFilenames, ['garment_cutout.png']);
        expect(repo.snapshot.length, 1);
        final created = repo.snapshot.single;
        expect(created.name, 'Áo sơ mi linen trắng tay dài');
        expect(created.occasions, ['work']);
        expect(created.price, 550000);
        expect(created.imagePublicId, media.nextPublicId);
      },
    );

    test(
      'falls back to original image when ML Kit returns null and handles non-single AI status',
      () async {
        final repo = InMemoryWardrobeRepository();
        final media = FakeMediaUploadService();
        final recognition = FakeGarmentRecognitionService(
          nextResult: const GarmentRecognitionResult(
            imageStatus: 'multiple',
            name: '',
            category: 'unknown',
          ),
        );
        final segmentation = FakeSubjectSegmentationService(cutoutBytes: null);
        final picker = FakeGarmentPhotoPicker();

        final vm = GarmentEditorViewModel(
          uid: 'u-1',
          wardrobeRepository: repo,
          mediaUploadService: media,
          recognitionService: recognition,
          segmentationService: segmentation,
          photoPicker: picker,
        );
        addTearDown(() {
          vm.dispose();
          repo.dispose();
        });

        await vm.pickPhoto(PhotoSource.camera);

        expect(vm.hasCutout, isFalse);
        expect(vm.useCutout, isFalse);
        expect(recognition.receivedFilenames, ['picked_garment.jpg']);
        expect(vm.notice?.tone, EditorNoticeTone.warning);
        expect(vm.notice?.message, contains('ảnh gốc'));
        expect(vm.notice?.message, contains('nhiều món đồ'));

        // User fills manually and saves with original image.
        vm.setName('Quần jeans xanh ống đứng');
        vm.setCategory('pants');
        final saved = await vm.save();

        expect(saved, isTrue);
        expect(media.uploadedFilenames, ['picked_garment.jpg']);
      },
    );

    test(
      'rolls back uploaded Cloudinary image when Firestore createGarment fails',
      () async {
        final repo = InMemoryWardrobeRepository()..shouldFailMutation = true;
        final media = FakeMediaUploadService(
          nextPublicId: 'closetmind/u-1/garments/orphan-99',
        );
        final recognition = FakeGarmentRecognitionService(
          failWith: const ClosetApiException('AI tạm bận', statusCode: 503),
        );
        final segmentation = FakeSubjectSegmentationService(
          cutoutBytes: kTestPngBytes,
        );
        final picker = FakeGarmentPhotoPicker();

        final vm = GarmentEditorViewModel(
          uid: 'u-1',
          wardrobeRepository: repo,
          mediaUploadService: media,
          recognitionService: recognition,
          segmentationService: segmentation,
          photoPicker: picker,
        );
        addTearDown(() {
          vm.dispose();
          repo.dispose();
        });

        await vm.pickPhoto(PhotoSource.gallery);
        expect(vm.notice?.tone, EditorNoticeTone.warning);

        vm.setName('Áo khoác kaki be');
        final saved = await vm.save();

        expect(saved, isFalse);
        expect(vm.errorMessage, isNotNull);
        expect(media.deletedPublicIds, ['closetmind/u-1/garments/orphan-99']);
      },
    );

    test(
      'edit mode deletes old Cloudinary image after successful photo replacement',
      () async {
        final existing = GarmentItem(
          id: 'real-1',
          name: 'Áo len be',
          category: 'top',
          colors: const ['beige'],
          imageUrl: 'https://res.cloudinary.com/demo/old.png',
          imagePublicId: 'closetmind/u-1/garments/old-1',
          createdAt: DateTime(2026, 11, 20),
          updatedAt: DateTime(2026, 11, 20),
        );
        final repo = InMemoryWardrobeRepository(initialItems: [existing]);
        final media = FakeMediaUploadService(
          nextPublicId: 'closetmind/u-1/garments/new-2',
          nextSecureUrl: 'https://res.cloudinary.com/demo/new.png',
        );
        final recognition = FakeGarmentRecognitionService();
        final segmentation = FakeSubjectSegmentationService(
          cutoutBytes: kTestPngBytes,
        );
        final picker = FakeGarmentPhotoPicker();

        final vm = GarmentEditorViewModel(
          uid: 'u-1',
          wardrobeRepository: repo,
          mediaUploadService: media,
          recognitionService: recognition,
          segmentationService: segmentation,
          photoPicker: picker,
          initialItem: existing,
        );
        addTearDown(() {
          vm.dispose();
          repo.dispose();
        });

        await vm.pickPhoto(PhotoSource.gallery);
        final saved = await vm.save();

        expect(saved, isTrue);
        expect(media.deletedPublicIds, ['closetmind/u-1/garments/old-1']);
        expect(
          repo.snapshot.single.imagePublicId,
          'closetmind/u-1/garments/new-2',
        );
      },
    );

    test(
      'background embed triggers on create, skips price-only edit, and clears on accessory change',
      () async {
        final existing = GarmentItem(
          id: 'real-2',
          name: 'Áo thun trắng',
          category: 'top',
          colors: const ['white'],
          imageUrl: 'https://res.cloudinary.com/demo/tee.png',
          imagePublicId: 'closetmind/u-1/garments/tee',
          enLabel: 'white tee',
          lifeTags: const ['unisex'],
          embeddingInt8Base64: 'AQID',
          scale: 0.0028,
          embeddingModelVersion: 'v1',
          createdAt: DateTime(2026, 11, 20),
          updatedAt: DateTime(2026, 11, 20),
        );
        final repo = InMemoryWardrobeRepository(initialItems: [existing]);
        final embed = FakeGarmentEmbedService();
        final media = FakeMediaUploadService();
        final recognition = FakeGarmentRecognitionService();
        final segmentation = FakeSubjectSegmentationService(
          cutoutBytes: kTestPngBytes,
        );
        final picker = FakeGarmentPhotoPicker();

        // 1. Price-only edit with existing vector -> skips embed.
        final priceVm = GarmentEditorViewModel(
          uid: 'u-1',
          wardrobeRepository: repo,
          mediaUploadService: media,
          recognitionService: recognition,
          segmentationService: segmentation,
          photoPicker: picker,
          embedService: embed,
          initialItem: existing,
        );
        priceVm.setPriceText('350000');
        expect(await priceVm.save(), isTrue);
        expect(embed.embedCalls, isEmpty);
        priceVm.dispose();

        // 2. Switching category to accessory -> cancels pending & clears 5 hidden fields.
        final accVm = GarmentEditorViewModel(
          uid: 'u-1',
          wardrobeRepository: repo,
          mediaUploadService: media,
          recognitionService: recognition,
          segmentationService: segmentation,
          photoPicker: picker,
          embedService: embed,
          initialItem: existing,
        );
        accVm.setCategory('accessory');
        expect(await accVm.save(), isTrue);
        expect(embed.cancelledIds, contains('real-2'));
        expect(repo.snapshot.single.embeddingInt8Base64, isNull);
        expect(repo.snapshot.single.enLabel, isNull);
        accVm.dispose();
        repo.dispose();
      },
    );

    test('rejects price above 1,000,000,000 VND to match Firestore rules', () async {
      final repo = InMemoryWardrobeRepository();
      final media = FakeMediaUploadService();
      final recognition = FakeGarmentRecognitionService();
      final segmentation = FakeSubjectSegmentationService(
        cutoutBytes: kTestPngBytes,
      );
      final picker = FakeGarmentPhotoPicker();

      final vm = GarmentEditorViewModel(
        uid: 'u-1',
        wardrobeRepository: repo,
        mediaUploadService: media,
        recognitionService: recognition,
        segmentationService: segmentation,
        photoPicker: picker,
      );
      addTearDown(() {
        vm.dispose();
        repo.dispose();
      });

      await vm.pickPhoto(PhotoSource.gallery);
      vm.setName('Áo khoác dạ');
      vm.setPriceText('1500000000');
      expect(await vm.save(), isFalse);
      expect(vm.errorMessage, contains('1.000.000.000'));
    });
  });
}
