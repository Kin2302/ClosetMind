import 'package:closetmind_app/domain/models/garment_item.dart';
import 'package:closetmind_app/domain/models/wardrobe_insights.dart';
import 'package:flutter_test/flutter_test.dart';

GarmentItem _item({
  required String id,
  required String name,
  String category = 'top',
  List<String> colors = const ['white'],
  int wearCount = 0,
  DateTime? lastWornAt,
  int? price,
  DateTime? createdAt,
}) {
  final now = DateTime(2026, 11, 24);
  return GarmentItem(
    id: id,
    name: name,
    category: category,
    colors: colors,
    wearCount: wearCount,
    lastWornAt: lastWornAt,
    price: price,
    createdAt: createdAt ?? now,
    updatedAt: now,
  );
}

void main() {
  group('WardrobeInsights', () {
    test('trả về toàn bộ chỉ số 0 khi tủ rỗng', () {
      final insights = WardrobeInsights.compute(const []);
      expect(insights.totalItems, 0);
      expect(insights.utilizationRate, 0);
      expect(insights.forgottenItems, isEmpty);
      expect(insights.colorShares, isEmpty);
      expect(insights.categoryShares, isEmpty);
    });

    test('tính đúng tỉ lệ khai thác 30 ngày, món lãng quên, màu sắc và nhóm đồ', () {
      final now = DateTime(2026, 11, 24, 12);
      final items = [
        _item(
          id: '1',
          name: 'Áo sơ mi trắng',
          category: 'top',
          colors: ['white', 'blue'],
          wearCount: 5,
          lastWornAt: now.subtract(const Duration(days: 4)),
          price: 500000,
        ),
        _item(
          id: '2',
          name: 'Quần tây đen',
          category: 'pants',
          colors: ['black'],
          wearCount: 2,
          lastWornAt: now.subtract(const Duration(days: 45)),
          price: 800000,
        ),
        _item(
          id: '3',
          name: 'Váy linen',
          category: 'dress',
          colors: ['white'],
          wearCount: 0,
          lastWornAt: null,
          price: 600000,
        ),
      ];

      final insights = WardrobeInsights.compute(items, now: now);

      expect(insights.totalItems, 3);
      expect(insights.wornLast30DaysCount, 1);
      expect(insights.utilizationRate, closeTo(1 / 3, 0.001));
      expect(insights.totalWears, 7);
      expect(insights.averageWears, closeTo(7 / 3, 0.001));

      expect(insights.staleOver30DaysCount, 1);
      expect(insights.neverWornCount, 1);
      expect(insights.forgottenItems, hasLength(2));
      expect(insights.forgottenItems[0].item.id, '2');
      expect(insights.forgottenItems[0].daysSinceLastWorn, 45);
      expect(insights.forgottenItems[1].item.id, '3');
      expect(insights.forgottenItems[1].isNeverWorn, isTrue);

      expect(insights.colorShares.first.colorCode, 'white');
      expect(insights.colorShares.first.count, 2);
      expect(insights.categoryShares, hasLength(3));
    });
  });
}
