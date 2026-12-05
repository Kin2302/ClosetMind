import 'package:flutter/foundation.dart';

import 'garment_item.dart';

@immutable
class ForgottenGarmentEntry {
  const ForgottenGarmentEntry({
    required this.item,
    required this.isNeverWorn,
    this.daysSinceLastWorn,
  });

  final GarmentItem item;
  final bool isNeverWorn;
  final int? daysSinceLastWorn;
}

@immutable
class ColorShareEntry {
  const ColorShareEntry({
    required this.colorCode,
    required this.count,
    required this.ratio,
  });

  final String colorCode;
  final int count;
  final double ratio;
}

@immutable
class CategoryShareEntry {
  const CategoryShareEntry({
    required this.categoryCode,
    required this.count,
    required this.ratio,
  });

  final String categoryCode;
  final int count;
  final double ratio;
}

@immutable
class CostPerWearEntry {
  const CostPerWearEntry({
    required this.item,
    required this.price,
    required this.costPerWear,
    required this.isUnworn,
  });

  final GarmentItem item;
  final int price;
  final int costPerWear;
  final bool isUnworn;
}

@immutable
class WardrobeInsights {
  const WardrobeInsights({
    required this.totalItems,
    required this.wornLast30DaysCount,
    required this.utilizationRate,
    required this.totalWears,
    required this.averageWears,
    required this.forgottenItems,
    required this.staleOver30DaysCount,
    required this.neverWornCount,
    required this.colorShares,
    required this.categoryShares,
    this.costPerWearItems = const [],
    this.averageCostPerWear,
    this.pricedItemsCount = 0,
  });

  final int totalItems;
  final int wornLast30DaysCount;
  final double utilizationRate;
  final int totalWears;
  final double averageWears;
  final List<ForgottenGarmentEntry> forgottenItems;
  final int staleOver30DaysCount;
  final int neverWornCount;
  final List<ColorShareEntry> colorShares;
  final List<CategoryShareEntry> categoryShares;
  final List<CostPerWearEntry> costPerWearItems;
  final int? averageCostPerWear;
  final int pricedItemsCount;

  factory WardrobeInsights.compute(
    List<GarmentItem> items, {
    DateTime? now,
  }) {
    final reference = now ?? DateTime.now();
    if (items.isEmpty) {
      return const WardrobeInsights(
        totalItems: 0,
        wornLast30DaysCount: 0,
        utilizationRate: 0,
        totalWears: 0,
        averageWears: 0,
        forgottenItems: [],
        staleOver30DaysCount: 0,
        neverWornCount: 0,
        colorShares: [],
        categoryShares: [],
      );
    }

    var wornLast30Days = 0;
    var totalWears = 0;
    var pricedItemsCount = 0;
    var totalPricedWornValue = 0;
    var totalPricedWears = 0;

    final staleEntries = <ForgottenGarmentEntry>[];
    final neverWornEntries = <ForgottenGarmentEntry>[];
    final costPerWearItems = <CostPerWearEntry>[];
    final colorCounts = <String, int>{};
    final categoryCounts = <String, int>{};

    for (final item in items) {
      totalWears += item.wearCount;
      categoryCounts[item.category] = (categoryCounts[item.category] ?? 0) + 1;

      final price = item.price;
      if (price != null && price > 0) {
        pricedItemsCount++;
        if (item.wearCount > 0) {
          totalPricedWornValue += price;
          totalPricedWears += item.wearCount;
          costPerWearItems.add(
            CostPerWearEntry(
              item: item,
              price: price,
              costPerWear: (price / item.wearCount).round(),
              isUnworn: false,
            ),
          );
        } else {
          costPerWearItems.add(
            CostPerWearEntry(
              item: item,
              price: price,
              costPerWear: price,
              isUnworn: true,
            ),
          );
        }
      }

      for (final color in item.colors) {
        final code = color.trim().toLowerCase();
        if (code.isNotEmpty) {
          colorCounts[code] = (colorCounts[code] ?? 0) + 1;
        }
      }

      if (item.lastWornAt != null) {
        final diffDays = reference.difference(item.lastWornAt!).inDays;
        if (diffDays < 30) {
          wornLast30Days++;
        } else {
          staleEntries.add(
            ForgottenGarmentEntry(
              item: item,
              isNeverWorn: false,
              daysSinceLastWorn: diffDays,
            ),
          );
        }
      } else if (item.wearCount == 0) {
        neverWornEntries.add(
          ForgottenGarmentEntry(
            item: item,
            isNeverWorn: true,
          ),
        );
      }
    }

    staleEntries.sort(
      (a, b) => (b.daysSinceLastWorn ?? 0).compareTo(a.daysSinceLastWorn ?? 0),
    );
    neverWornEntries.sort((a, b) => a.item.createdAt.compareTo(b.item.createdAt));

    final totalColorHits = colorCounts.values.fold<int>(0, (sum, c) => sum + c);
    final colorShares = colorCounts.entries
        .map(
          (e) => ColorShareEntry(
            colorCode: e.key,
            count: e.value,
            ratio: totalColorHits == 0 ? 0 : e.value / totalColorHits,
          ),
        )
        .toList()
      ..sort((a, b) => b.count.compareTo(a.count));

    final categoryShares = categoryCounts.entries
        .map(
          (e) => CategoryShareEntry(
            categoryCode: e.key,
            count: e.value,
            ratio: e.value / items.length,
          ),
        )
        .toList()
      ..sort((a, b) => b.count.compareTo(a.count));

    costPerWearItems.sort((a, b) {
      if (a.isUnworn != b.isUnworn) {
        return a.isUnworn ? 1 : -1;
      }
      if (!a.isUnworn) {
        final byCpw = a.costPerWear.compareTo(b.costPerWear);
        if (byCpw != 0) return byCpw;
        return b.item.wearCount.compareTo(a.item.wearCount);
      }
      return b.price.compareTo(a.price);
    });

    final averageCostPerWear = totalPricedWears > 0
        ? (totalPricedWornValue / totalPricedWears).round()
        : null;

    return WardrobeInsights(
      totalItems: items.length,
      wornLast30DaysCount: wornLast30Days,
      utilizationRate: wornLast30Days / items.length,
      totalWears: totalWears,
      averageWears: totalWears / items.length,
      forgottenItems: [...staleEntries, ...neverWornEntries],
      staleOver30DaysCount: staleEntries.length,
      neverWornCount: neverWornEntries.length,
      colorShares: colorShares,
      categoryShares: categoryShares,
      costPerWearItems: costPerWearItems,
      averageCostPerWear: averageCostPerWear,
      pricedItemsCount: pricedItemsCount,
    );
  }
}
