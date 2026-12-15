import 'package:closetmind_app/data/seed/sample_garments_seed.dart';
import 'package:closetmind_app/domain/models/planner_models.dart';
import 'package:closetmind_app/domain/models/travel_packing_models.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TravelPackingPlan & recomputePackingStats', () {
    test('toFirestoreMap emits exact 22 keys within firestore.rules bounds', () {
      final plan = TravelPackingPlan(
        destination: 'Đà Lạt',
        country: 'Việt Nam',
        latitude: 11.9404,
        longitude: 108.4583,
        vibeSummary: 'Mát mẻ quanh năm, cần áo khoác nhẹ.',
        dressEtiquette: 'Lịch sự khi vào thiền viện.',
        usedLiveSearch: true,
        sources: const [
          DestinationSource(
            title: 'Cẩm nang Đà Lạt',
            url: 'https://example.com/dalat',
          ),
          DestinationSource(
            title: 'Invalid HTTP',
            url: 'http://insecure.example.com',
          ),
        ],
        concepts: const ['Cà phê gỗ Vintage', 'Cà phê gỗ Vintage'],
        userNeeds: 'Tránh giày cao gót',
        days: const [
          WeeklyDayPlan(
            date: '2026-12-10',
            occasion: 'casual',
            note: 'Đi dạo hồ Xuân Hương',
            look: OutfitLook(
              itemIds: ['sample_top_white_tee', 'sample_pants_black_trousers'],
              explanation: 'Thoải mái đi bộ.',
              styleBadges: ['Gọn nhẹ'],
            ),
            weather: DailyWeather(
              tempMinC: 15,
              tempMaxC: 23,
              conditionCode: 'partly_cloudy',
              conditionVi: 'Mát mẻ',
            ),
          ),
        ],
        packedItemIds: const [
          'sample_top_white_tee',
          'sample_pants_black_trousers',
          'sample_top_white_tee',
        ],
        checkedItemIds: const ['sample_top_white_tee', 'not_in_packed'],
        totalOutfitSlots: 2,
        savedItemCount: 0,
        packingTips: const ['Mang áo gió mỏng'],
        agentSteps: const [
          AgentStepTrace(
            toolName: 'search_destination_context',
            titleVi: 'Tìm hiểu điểm đến',
            summaryVi: 'Đã tra cứu khí hậu.',
            status: 'ok',
            latencyMs: 120,
          ),
        ],
        packingMode: 'minimal',
        travelProfile: const DestinationTravelProfile(
          climateNuance: 'Se lạnh sáng tối',
          terrainAndFootwear: 'Nhiều dốc, ưu tiên sneaker',
          culturalDressCode: 'Kín đáo khi vào thiền viện',
          photoPalette: ['Kem', 'Nâu đất'],
          essentialHints: ['Áo khoác gió'],
        ),
        notice: null,
        createdAt: DateTime.utc(2026, 12, 8, 9, 0),
      );

      final map = plan.toFirestoreMap(updatedAt: Timestamp.fromMillisecondsSinceEpoch(1000));
      expect(map.keys.toSet(), {
        'destination',
        'country',
        'latitude',
        'longitude',
        'vibeSummary',
        'dressEtiquette',
        'usedLiveSearch',
        'sources',
        'concepts',
        'userNeeds',
        'days',
        'packedItemIds',
        'checkedItemIds',
        'totalOutfitSlots',
        'savedItemCount',
        'packingTips',
        'agentSteps',
        'packingMode',
        'travelProfile',
        'notice',
        'createdAt',
        'updatedAt',
      });
      expect((map['sources'] as List).length, 1);
      expect(map['concepts'], ['Cà phê gỗ Vintage']);
      expect(map['packedItemIds'], [
        'sample_top_white_tee',
        'sample_pants_black_trousers',
      ]);
      expect(map['checkedItemIds'], ['sample_top_white_tee']);
      expect(map['packingMode'], 'minimal');
      expect((map['travelProfile'] as Map)['climateNuance'], 'Se lạnh sáng tối');

      final parsed = TravelPackingPlan.tryParseFirestore(map);
      expect(parsed, isNotNull);
      expect(parsed!.destination, 'Đà Lạt');
      expect(parsed.days.length, 1);
      expect(parsed.checkedItemIds, ['sample_top_white_tee']);
      expect(parsed.agentSteps.single.toolName, 'search_destination_context');
      expect(parsed.packingMode, 'minimal');
      expect(parsed.travelProfile?.photoPalette, ['Kem', 'Nâu đất']);
    });

    test('fromBackendJson preserves per-day notes and parses summary', () {
      final parsed = TravelPackingPlan.fromBackendJson(
        {
          'destination': {
            'resolvedName': 'Hội An',
            'country': 'Việt Nam',
            'coordinates': {'latitude': 15.8801, 'longitude': 108.338},
            'vibeSummary': 'Phố cổ ấm áp.',
            'dressEtiquette': 'Mặc kín đáo khi vào chùa.',
            'usedLiveSearch': true,
            'sources': [
              {'title': 'Hội An Guide', 'url': 'https://example.com/hoian'},
            ],
          },
          'days': [
            {
              'date': '2026-12-10',
              'occasion': 'casual',
              'itemIds': ['a', 'b'],
              'explanation': 'Nhẹ nhàng.',
              'styleBadges': ['Phố cổ'],
            },
          ],
          'packingSummary': {
            'packedItemIds': ['a', 'b'],
            'totalOutfitSlots': 2,
            'savedItemCount': 0,
            'packingTips': ['Mang mũ rộng vành'],
          },
          'agentSteps': [
            {
              'toolName': 'compose_travel_capsule',
              'titleVi': 'Gom đồ capsule',
              'summaryVi': 'Chọn 2 món',
              'status': 'ok',
              'latencyMs': 90,
            },
          ],
        },
        fallbackDestination: 'hoi an',
        concepts: const ['Phố cổ / Chùa chiền'],
        userNeeds: 'Không đi giày cao gót',
        notesByDate: const {'2026-12-10': 'Thả đèn hoa đăng'},
      );

      expect(parsed.destination, 'Hội An');
      expect(parsed.days.single.note, 'Thả đèn hoa đăng');
      expect(parsed.packingTips, ['Mang mũ rộng vành']);
      expect(parsed.agentSteps.single.titleVi, 'Gom đồ capsule');
    });

    test('recomputePackingStats deduplicates, sorts by category, and computes savings', () {
      final items = buildSampleGarments();
      final byId = {for (final g in items) g.id: g};
      final days = [
        const WeeklyDayPlan(
          date: '2026-12-10',
          occasion: 'casual',
          look: OutfitLook(
            itemIds: [
              'sample_top_white_tee',
              'sample_pants_black_trousers',
              'sample_shoes_white_sneakers',
            ],
          ),
        ),
        const WeeklyDayPlan(
          date: '2026-12-11',
          occasion: 'casual',
          look: OutfitLook(
            itemIds: [
              'sample_top_cream_shirt',
              'sample_pants_black_trousers',
              'sample_shoes_white_sneakers',
            ],
          ),
        ),
      ];

      final stats = recomputePackingStats(
        days: days,
        checkedItemIds: const ['sample_pants_black_trousers', 'missing_id'],
        itemsById: byId,
      );

      expect(stats.totalOutfitSlots, 6);
      expect(stats.packedItemIds.length, 4);
      expect(stats.savedItemCount, 2);
      expect(stats.checkedItemIds, ['sample_pants_black_trousers']);
      expect(stats.wearDaysById['sample_pants_black_trousers'], 2);
      expect(stats.packedItemIds.first, 'sample_top_cream_shirt');
    });

    test('kTravelOccasionLabels excludes study and normalizes safely', () {
      expect(kTravelOccasionLabels, hasLength(6));
      expect(kTravelOccasionLabels.containsKey('study'), isFalse);
      expect(normalizeTravelOccasion('study'), 'casual');
      expect(normalizeTravelOccasion('unknown_occ'), 'casual');
      expect(normalizeTravelOccasion('cultural'), 'cultural');
      expect(travelOccasionLabel('study'), 'Dạo chơi');
      expect(travelOccasionLabel('cultural'), 'Chùa chiền / Văn hóa');
    });
  });
}
