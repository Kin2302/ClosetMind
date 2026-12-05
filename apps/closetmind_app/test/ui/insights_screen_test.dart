import 'package:closetmind_app/app.dart';
import 'package:closetmind_app/data/repositories/auth_repository.dart';
import 'package:closetmind_app/data/seed/sample_garments_seed.dart';
import 'package:closetmind_app/domain/models/garment_item.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import '../helpers/fake_repositories.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  Future<void> pumpInsights(
    WidgetTester tester, {
    bool withItems = true,
    bool withPrices = true,
    double textScale = 1.0,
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
    final items = withItems
        ? buildSampleGarments().asMap().entries.map((entry) {
            final item = withPrices
                ? entry.value
                : GarmentItem(
                    id: entry.value.id,
                    name: entry.value.name,
                    category: entry.value.category,
                    subcategory: entry.value.subcategory,
                    colors: entry.value.colors,
                    pattern: entry.value.pattern,
                    fit: entry.value.fit,
                    formality: entry.value.formality,
                    weatherWeight: entry.value.weatherWeight,
                    details: entry.value.details,
                    styleTags: entry.value.styleTags,
                    occasions: entry.value.occasions,
                    imageUrl: entry.value.imageUrl,
                    imagePublicId: entry.value.imagePublicId,
                    localAssetPath: entry.value.localAssetPath,
                    isFavorite: entry.value.isFavorite,
                    isSample: entry.value.isSample,
                    wearCount: entry.value.wearCount,
                    lastWornAt: entry.value.lastWornAt,
                    price: null,
                    createdAt: entry.value.createdAt,
                    updatedAt: entry.value.updatedAt,
                  );
            if (withPrices && entry.key == 0) {
              return item.copyWith(
                wearCount: 4,
                lastWornAt: DateTime.now().subtract(const Duration(days: 2)),
                price: 400000,
              );
            }
            return item;
          }).toList()
        : const <GarmentItem>[];

    final wardrobe = InMemoryWardrobeRepository(initialItems: items);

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
          tryOnService: FakeTryOnService(),
          tryOnImageLoader: FakeTryOnImageLoader(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Thống kê'));
    await tester.pumpAndSettle();
  }

  testWidgets('Thống kê tủ đồ hiển thị vòng khai thác, CPW khi có giá, Phối ngay sang Lịch tuần và đạt chuẩn a11y', (tester) async {
    await pumpInsights(tester);

    expect(find.text('Thống kê tủ đồ'), findsOneWidget);
    expect(find.text('Điểm khai thác tủ đồ'), findsOneWidget);
    expect(find.text('Món ít dùng / bị lãng quên'), findsOneWidget);
    expect(find.text('Chi phí mỗi lần mặc'), findsOneWidget);
    expect(find.text('100.000 ₫ / lần'), findsOneWidget);

    final handle = tester.ensureSemantics();
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();

    // Bấm Phối ngay trên món chưa mặc -> chuyển sang Lịch tuần và mở Phối nhanh điền sẵn tên món.
    final planNowFinder = find.text('Phối ngay').first;
    await tester.ensureVisible(planNowFinder);
    await tester.pumpAndSettle();
    await tester.tap(planNowFinder);
    await tester.pumpAndSettle();

    expect(find.text('Phối nhanh hôm nay'), findsWidgets);
    expect(find.textContaining('Ưu tiên phối chiếc'), findsOneWidget);
  });

  testWidgets('Ẩn Chi phí mỗi lần mặc khi không có món nào ghi giá mua', (tester) async {
    await pumpInsights(tester, withPrices: false);

    expect(find.text('Điểm khai thác tủ đồ'), findsOneWidget);
    expect(find.text('Chi phí mỗi lần mặc'), findsNothing);
  });

  testWidgets('CPW hiển thị không bị tràn chữ ở cỡ chữ lớn 1.6x', (tester) async {
    await pumpInsights(tester, textScale: 1.6);

    expect(find.text('Chi phí mỗi lần mặc'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Tủ rỗng hiển thị trạng thái trống và nút Mở tủ đồ', (tester) async {
    await pumpInsights(tester, withItems: false);

    expect(find.text('Chưa có dữ liệu thống kê'), findsOneWidget);
    expect(find.byKey(const Key('insights_empty_go_closet')), findsOneWidget);
  });
}
