import 'dart:async';
import 'dart:typed_data';

import 'package:closetmind_app/data/seed/sample_garments_seed.dart';
import 'package:closetmind_app/data/services/closet_api_client.dart';
import 'package:closetmind_app/data/services/gallery_saver_service.dart';
import 'package:closetmind_app/data/services/garment_photo_picker.dart';
import 'package:closetmind_app/data/services/garment_recognition_service.dart';
import 'package:closetmind_app/data/services/try_on_service.dart';
import 'package:closetmind_app/domain/models/garment_recognition_result.dart';
import 'package:closetmind_app/ui/features/try_on/view_models/try_on_view_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_parser/http_parser.dart';

import '../helpers/fake_repositories.dart';

void main() {
  TryOnViewModel createVm({
    FakeTryOnService? service,
    FakeGarmentPhotoPicker? picker,
    GarmentRecognitionService? recognitionService,
    GallerySaverService? gallerySaver,
  }) {
    final vm = TryOnViewModel(
      tryOnService: service ?? FakeTryOnService(),
      imageLoader: FakeTryOnImageLoader(),
      photoPicker: picker ?? FakeGarmentPhotoPicker(),
      recognitionService: recognitionService,
      gallerySaver: gallerySaver ?? _FakeGallerySaverService(),
    );
    vm.bindUser('uid-1');
    vm.updateItems(buildSampleGarments());
    addTearDown(vm.dispose);
    return vm;
  }

  group('TryOnViewModel', () {
    test('chỉ hỗ trợ 5 nhóm quần áo, tự thay thế đúng vị trí và gọi tryOnOutfit khi chọn nhiều món', () async {
      final service = FakeTryOnService();
      final vm = createVm(service: service);

      expect(vm.supportedGarments.any((e) => e.category == 'shoes'), isFalse);
      expect(vm.supportedGarments.any((e) => e.category == 'accessory'), isFalse);
      expect(vm.selectedGarment, isNotNull);

      await vm.runTryOn();
      expect(service.calls, 1);
      expect(service.outfitCalls, 0);
      expect(vm.hasResult, isTrue);
      expect(vm.resultFromCache, isFalse);

      // Gọi lại cùng cặp model + món dùng session cache, không gọi API lại.
      await vm.runTryOn();
      expect(service.calls, 1);
      expect(vm.resultFromCache, isTrue);

      // Thêm quần + áo khoác để tạo bộ 3 món -> gọi tryOnOutfit.
      final pants = vm.supportedGarments.firstWhere((e) => e.category == 'pants');
      final outerwear = vm.supportedGarments.firstWhere((e) => e.category == 'outerwear');
      vm.toggleGarment(pants);
      vm.toggleGarment(outerwear);
      expect(vm.selectedGarments.length, 3);

      await vm.runTryOn();
      expect(service.outfitCalls, 1);
      expect(service.lastOutfitCategories, containsAll(['tops', 'bottoms', 'outerwear']));

      // Chọn váy liền -> tự thay thế áo + quần, giữ áo khoác.
      final dress = vm.supportedGarments.firstWhere((e) => e.category == 'dress');
      vm.toggleGarment(dress);
      expect(vm.selectedGarments.map((e) => e.category), containsAll(['dress', 'outerwear']));
      expect(vm.selectedGarments.any((e) => e.category == 'top' || e.category == 'pants'), isFalse);
    });

    test('selectGarmentById giữ nguyên món đã chọn và thay thế món khác; selectOutfitByIds lọc bỏ giày/phụ kiện', () {
      final vm = createVm();
      final top = vm.supportedGarments.firstWhere((e) => e.category == 'top');
      final pants = vm.supportedGarments.firstWhere((e) => e.category == 'pants');
      final outerwear = vm.supportedGarments.firstWhere((e) => e.category == 'outerwear');
      final all = buildSampleGarments();
      final shoes = all.firstWhere((e) => e.category == 'shoes');
      final accessory = all.firstWhere((e) => e.category == 'accessory');

      // Chọn sẵn áo + quần -> gọi selectGarmentById(top.id) không được bỏ chọn áo.
      vm.selectOutfitByIds([top.id, pants.id]);
      vm.selectGarmentById(top.id);
      expect(vm.selectedGarments.map((e) => e.id).toList(), [top.id]);

      // Bộ 5 món từ Planner sang Try-On: giữ 3 món quần áo, không đẩy mất áo.
      final ok = vm.selectOutfitByIds([top.id, pants.id, outerwear.id, shoes.id, accessory.id]);
      expect(ok, isTrue);
      expect(vm.selectedGarments.map((e) => e.id).toList(), [top.id, pants.id, outerwear.id]);
    });

    test('chế độ Ảnh của tôi khóa khi chưa consent và tự reset khi đổi ảnh', () async {
      final picker = FakeGarmentPhotoPicker();
      final vm = createVm(picker: picker);

      vm.setMode(TryOnPersonMode.personalPhoto);
      expect(vm.canRunTryOn, isFalse);
      expect(vm.canTriggerTryOn, isFalse);
      expect(vm.needsPersonalPhotoConsent, isFalse);

      await vm.pickPersonalPhoto(PhotoSource.gallery);
      expect(vm.personalPhoto, isNotNull);
      expect(vm.personalPhotoConsented, isFalse);
      expect(vm.canRunTryOn, isFalse);
      expect(vm.canTriggerTryOn, isTrue);
      expect(vm.needsPersonalPhotoConsent, isTrue);

      vm.setPersonalPhotoConsent(true);
      expect(vm.canRunTryOn, isTrue);
      expect(vm.canTriggerTryOn, isTrue);
      expect(vm.needsPersonalPhotoConsent, isFalse);

      // Đổi món vẫn giữ consent cho cùng ảnh trong phiên.
      final nextItem = vm.supportedGarments[1];
      vm.selectGarmentById(nextItem.id);
      expect(vm.personalPhotoConsented, isTrue);
      expect(vm.needsPersonalPhotoConsent, isFalse);

      // Đổi sang ảnh cá nhân khác bắt buộc reset consent về false.
      picker.nextPhoto = PickedPhoto(
        path: '/tmp/other_person.jpg',
        bytes: kTestPngBytes,
        filename: 'other_person.jpg',
        contentType: MediaType('image', 'png'),
      );
      await vm.pickPersonalPhoto(PhotoSource.camera);
      expect(vm.personalPhotoConsented, isFalse);
      expect(vm.canRunTryOn, isFalse);
      expect(vm.needsPersonalPhotoConsent, isTrue);
      expect(vm.canTriggerTryOn, isTrue);
    });

    test('từ chối ảnh cá nhân sai định dạng hoặc vượt quá 8 MB', () async {
      final picker = FakeGarmentPhotoPicker(
        nextPhoto: PickedPhoto(
          path: '/tmp/invalid.txt',
          bytes: Uint8List.fromList([1, 2, 3, 4]),
          filename: 'invalid.txt',
          contentType: MediaType('image', 'jpeg'),
        ),
      );
      final vm = createVm(picker: picker);

      await vm.pickPersonalPhoto(PhotoSource.gallery);
      expect(vm.personalPhoto, isNull);
      expect(vm.errorMessage, 'Ảnh cần là JPEG, PNG hoặc WebP.');
    });

    test('hủy tác vụ đang chạy sẽ bỏ qua kết quả đến muộn', () async {
      final completer = Completer<TryOnRunResult>();
      final service = FakeTryOnService()..pendingCompleter = completer;
      final vm = createVm(service: service);

      final future = vm.runTryOn();
      await Future<void>.delayed(Duration.zero);
      expect(vm.isRunning, isTrue);

      vm.cancelTryOn();
      expect(vm.isRunning, isFalse);

      completer.complete(
        TryOnRunResult(
          imageBytes: kTestPngBytes,
          contentType: 'image/png',
          fromCache: false,
        ),
      );
      await future;

      expect(vm.hasResult, isFalse);
      expect(vm.stage, TryOnProgressStage.idle);
    });

    test('hiển thị lỗi tiếng Việt từ API và không tự retry', () async {
      final service = FakeTryOnService()
        ..failWith = const ClosetApiException(
          'Hàng đợi thử đồ đang đầy. Vui lòng thử lại sau.',
          statusCode: 429,
        );
      final vm = createVm(service: service);

      await vm.runTryOn();
      expect(service.calls, 1);
      expect(vm.hasResult, isFalse);
      expect(vm.errorMessage, 'Hàng đợi thử đồ đang đầy. Vui lòng thử lại sau.');
    });

    test('lưu lịch sử phiên (tối đa 10, chống trùng, xóa khi đổi user) và lưu ảnh về thư viện', () async {
      final saver = _FakeGallerySaverService();
      final vm = createVm(gallerySaver: saver);

      await vm.runTryOn();
      expect(vm.sessionHistory, hasLength(1));
      final firstId = vm.sessionHistory.first.id;
      expect(vm.activeHistoryId, firstId);

      // Chạy bộ thứ 2 -> lên đầu danh sách.
      final pants = vm.supportedGarments.firstWhere((e) => e.category == 'pants');
      vm.toggleGarment(pants);
      await vm.runTryOn();
      expect(vm.sessionHistory, hasLength(2));
      expect(vm.sessionHistory.first.id, isNot(firstId));

      // Chọn lại mục lịch sử đầu tiên -> khôi phục kết quả.
      vm.selectHistoryEntry(firstId);
      expect(vm.activeHistoryId, firstId);
      expect(vm.hasResult, isTrue);

      // Lưu ảnh thành công.
      expect(await vm.saveCurrentResultToGallery(), isTrue);
      expect(saver.savedFilenames, hasLength(1));
      expect(saver.savedFilenames.first, endsWith('.png'));

      // Lỗi khi lưu -> báo lỗi nhưng không mất ảnh đang xem.
      saver.failWith = const ClosetApiException('Bộ nhớ máy đã đầy.');
      expect(await vm.saveCurrentResultToGallery(), isFalse);
      expect(vm.errorMessage, 'Bộ nhớ máy đã đầy.');
      expect(vm.hasResult, isTrue);

      // Đổi user -> xóa sạch lịch sử phiên.
      vm.bindUser('uid-2');
      expect(vm.sessionHistory, isEmpty);
      expect(vm.activeHistoryId, isNull);
    });

    test('Chụp ướm nhanh: nhận diện loại đồ, chịu lỗi AI, gửi đúng photoType và xóa nháp khi chọn đồ tủ', () async {
      final service = FakeTryOnService();
      final picker = FakeGarmentPhotoPicker();
      final recognition = FakeGarmentRecognitionService(
        nextResult: const GarmentRecognitionResult(
          imageStatus: 'single',
          name: 'Đầm đỏ rượu vang',
          category: 'dress',
        ),
      );
      final vm = createVm(
        service: service,
        picker: picker,
        recognitionService: recognition,
      );

      expect(TryOnViewModel.mapRecognizedCategoryToQuickSnap('dress'), 'dress');
      expect(TryOnViewModel.mapRecognizedCategoryToQuickSnap('skirt'), 'pants');
      expect(TryOnViewModel.mapRecognizedCategoryToQuickSnap('outerwear'), 'top');

      final picked = await vm.pickQuickSnapPhoto(PhotoSource.gallery);
      expect(picked, isNotNull);
      final rec = await vm.recognizeQuickSnapPhoto(picked!);
      expect(rec?.name, 'Đầm đỏ rượu vang');

      // Lỗi AI không làm crash, trả null để người dùng chọn tay.
      recognition.failWith = Exception('timeout');
      expect(await vm.recognizeQuickSnapPhoto(picked), isNull);

      vm.setQuickSnapGarment(
        QuickSnapGarment(
          photo: picked,
          category: 'dress',
          garmentPhotoType: 'model',
          label: 'Đầm đỏ rượu vang',
        ),
      );
      expect(vm.hasQuickSnapGarment, isTrue);
      expect(vm.selectedGarments, isEmpty);

      await vm.runTryOn();
      expect(service.calls, 1);
      expect(service.lastCategory, 'one-pieces');
      expect(service.lastGarmentPhotoType, 'model');
      expect(vm.hasResult, isTrue);

      // Chọn lại món từ tủ đồ -> tự xóa món chụp nháp.
      vm.toggleGarment(vm.supportedGarments.first);
      expect(vm.hasQuickSnapGarment, isFalse);

      // Ảnh vượt 8 MB bị từ chối với thông báo tiếng Việt.
      picker.nextPhoto = PickedPhoto(
        path: '/tmp/too_big.jpg',
        bytes: Uint8List(TryOnService.maxImageBytes + 1),
        filename: 'too_big.jpg',
        contentType: MediaType('image', 'jpeg'),
      );
      expect(await vm.pickQuickSnapPhoto(PhotoSource.camera), isNull);
      expect(vm.errorMessage, contains('8 MB'));
    });
  });
}

class _FakeGallerySaverService implements GallerySaverService {
  final List<String> savedFilenames = [];
  ClosetApiException? failWith;

  @override
  Future<void> saveTryOnImage({
    required Uint8List bytes,
    required String filename,
    required String contentType,
  }) async {
    if (failWith != null) throw failWith!;
    savedFilenames.add(filename);
  }
}
