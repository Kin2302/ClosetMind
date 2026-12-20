import 'package:closetmind_app/data/seed/sample_garments_seed.dart';
import 'package:closetmind_app/domain/models/garment_item.dart';
import 'package:closetmind_app/domain/models/weather_snapshot.dart';
import 'package:closetmind_app/ui/features/closet/view_models/closet_view_model.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_repositories.dart';

void main() {
  group('ClosetViewModel', () {
    late InMemoryWardrobeRepository repo;
    late ClosetViewModel vm;

    setUp(() {
      repo = InMemoryWardrobeRepository();
      vm = ClosetViewModel(
        wardrobeRepository: repo,
        weatherClient: FakeWeatherClient(
          snapshot: const WeatherSnapshot(
            temperatureC: 28.4,
            weatherCode: 61,
            conditionLabel: 'Mưa nhẹ',
          ),
        ),
      );
    });

    tearDown(() {
      vm.dispose();
      repo.dispose();
    });

    test('seeds and clears sample wardrobe while keeping real garments', () async {
      final realItem = GarmentItem(
        id: 'real-1',
        name: 'Áo khoác denim thật',
        category: 'outerwear',
        colors: const ['blue'],
        isSample: false,
        createdAt: DateTime(2026, 11, 20),
        updatedAt: DateTime(2026, 11, 20),
      );
      repo = InMemoryWardrobeRepository(initialItems: [realItem]);
      vm.dispose();
      vm = ClosetViewModel(
        wardrobeRepository: repo,
        weatherClient: FakeWeatherClient(),
      );

      vm.bindUser('u-1');
      await Future<void>.delayed(Duration.zero);

      expect(vm.items.length, 1);
      expect(vm.hasSampleItems, isFalse);

      final seeded = await vm.seedSampleWardrobe();
      await Future<void>.delayed(Duration.zero);

      expect(seeded, isTrue);
      expect(vm.items.length, 47);
      expect(vm.hasSampleItems, isTrue);
      expect(vm.loadedSamplePack, SampleWardrobePack.women);

      final switchedMen = await vm.seedSampleWardrobe(pack: SampleWardrobePack.men);
      await Future<void>.delayed(Duration.zero);
      expect(switchedMen, isTrue);
      expect(vm.items.length, 37);
      expect(vm.loadedSamplePack, SampleWardrobePack.men);

      final switchedBoth = await vm.seedSampleWardrobe(pack: SampleWardrobePack.both);
      await Future<void>.delayed(Duration.zero);
      expect(switchedBoth, isTrue);
      expect(vm.items.length, 67);
      expect(vm.loadedSamplePack, SampleWardrobePack.both);

      final cleared = await vm.clearSampleWardrobe();
      await Future<void>.delayed(Duration.zero);

      expect(cleared, isTrue);
      expect(vm.items.length, 1);
      expect(vm.items.single.id, 'real-1');
      expect(vm.hasSampleItems, isFalse);
      expect(vm.loadedSamplePack, isNull);
    });

    test('filters by category and Vietnamese color/name search', () async {
      vm.bindUser('u-1');
      await vm.seedSampleWardrobe();
      await Future<void>.delayed(Duration.zero);

      vm.setCategory('dress');
      expect(vm.filteredItems.length, 6);
      expect(vm.filteredItems.every((e) => e.category == 'dress'), isTrue);

      vm.setCategory('all');
      vm.setSearchQuery('xanh rêu');
      expect(vm.filteredItems.length, 3);
      expect(
        vm.filteredItems.map((e) => e.id),
        contains('sample_dress_olive_midi'),
      );

      vm.resetFilters();
      expect(vm.filteredItems.length, 46);
    });

    test('toggleFavorite and markWornToday update garment state', () async {
      vm.bindUser('u-1');
      await vm.seedSampleWardrobe();
      await Future<void>.delayed(Duration.zero);

      final target = vm.itemById('sample_top_navy_polo')!;
      expect(target.isFavorite, isFalse);
      final initialWear = target.wearCount;

      await vm.toggleFavorite(target);
      await vm.markWornToday(target);
      await Future<void>.delayed(Duration.zero);

      final updated = vm.itemById('sample_top_navy_polo')!;
      expect(updated.isFavorite, isTrue);
      expect(updated.wearCount, initialWear + 1);
      expect(updated.lastWornAt, isNotNull);
    });

    test('canSeedSampleFor allows any signed-in email by default or restricts when sampleSeedEmail is set', () {
      final restrictedVm = ClosetViewModel(
        wardrobeRepository: repo,
        weatherClient: FakeWeatherClient(),
        sampleSeedEmail: 'demo@closetmind.vn',
      );
      addTearDown(restrictedVm.dispose);

      expect(restrictedVm.canSeedSampleFor('DEMO@closetmind.vn'), isTrue);
      expect(restrictedVm.canSeedSampleFor('other@closetmind.vn'), isFalse);
      expect(restrictedVm.canSeedSampleFor(null), isFalse);

      // Default (no SAMPLE_SEED_EMAIL configured): any signed-in user can seed.
      expect(vm.canSeedSampleFor('demo@closetmind.vn'), isTrue);
      expect(vm.canSeedSampleFor('judge@example.com'), isTrue);
      expect(vm.canSeedSampleFor(null), isFalse);
      expect(vm.canSeedSampleFor('   '), isFalse);
    });

    test('deleteGarment deletes Cloudinary image only for real garments', () async {
      final media = FakeMediaUploadService();
      final realItem = GarmentItem(
        id: 'real-1',
        name: 'Áo khoác denim thật',
        category: 'outerwear',
        imageUrl: 'https://res.cloudinary.com/demo/real-1.png',
        imagePublicId: 'closetmind/u-1/garments/real-1',
        isSample: false,
        createdAt: DateTime(2026, 11, 20),
        updatedAt: DateTime(2026, 11, 20),
      );
      final sampleItem = GarmentItem(
        id: 'sample-1',
        name: 'Áo thun mẫu',
        category: 'top',
        imagePublicId: 'closetmind/u-1/garments/should-not-delete',
        isSample: true,
        createdAt: DateTime(2026, 11, 20),
        updatedAt: DateTime(2026, 11, 20),
      );

      final localRepo = InMemoryWardrobeRepository(
        initialItems: [realItem, sampleItem],
      );
      final localVm = ClosetViewModel(
        wardrobeRepository: localRepo,
        weatherClient: FakeWeatherClient(),
        mediaUploadService: media,
      );
      addTearDown(() {
        localVm.dispose();
        localRepo.dispose();
      });

      localVm.bindUser('u-1');
      await Future<void>.delayed(Duration.zero);

      expect(await localVm.deleteGarment(sampleItem), isTrue);
      expect(media.deletedPublicIds, isEmpty);

      expect(await localVm.deleteGarment(realItem), isTrue);
      expect(media.deletedPublicIds, ['closetmind/u-1/garments/real-1']);
    });
  });
}
