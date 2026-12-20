import 'dart:convert';

import 'package:closetmind_app/data/seed/sample_garments_seed.dart';
import 'package:closetmind_app/data/services/closet_api_client.dart';
import 'package:closetmind_app/data/services/outfit_planner_service.dart';
import 'package:closetmind_app/domain/models/planner_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

ApiOutfitPlannerService _service(
  Future<http.Response> Function(http.Request) handler,
) => ApiOutfitPlannerService(
  apiClient: ClosetApiClient(
    baseUrl: 'https://api.closetmind.test',
    httpClient: MockClient(handler),
    getIdToken: () async => 'jwt',
  ),
);

http.Response _json(Object body) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

PlannerContext _context({String preset = 'minimalist', CityOption? city}) => PlannerContext(
  items: buildSampleGarments(),
  stylePreset: preset,
  styleMemory: const StyleMemory(
    preferredColors: ['white', 'other'],
    likedOutfits: [
      ['sample_top_white_tee', 'sample_pants_black_trousers'],
      ['sample_top_white_tee', 'deleted_item'],
    ],
  ),
  location: city,
);

void main() {
  test('generateWeek gửi đúng hợp đồng JSON và đọc thời tiết từng ngày', () async {
    late Map<String, dynamic> body;
    late String path;
    final service = _service((request) async {
      path = request.url.path;
      body = jsonDecode(utf8.decode(request.bodyBytes)) as Map<String, dynamic>;
      return _json({
        'days': [
          {
            'date': '2026-11-23',
            'occasion': 'casual',
            'itemIds': ['sample_top_white_tee', 'sample_pants_black_trousers'],
            'explanation': 'Gọn gàng.',
            'styleBadges': ['Tối giản'],
            'weather': {
              'date': '2026-11-23',
              'tempMinC': 26.4,
              'tempMaxC': 33.2,
              'precipitationProbability': 60,
              'conditionCode': 'rain',
              'conditionVi': 'Có mưa',
            },
            'hasAdjacentRepeat': true,
          },
        ],
        'status': 'ok',
        'notice': 'Không lấy được thời tiết.',
      });
    });

    final result = await service.generateWeek(
      context: _context(city: PlannerCatalog.cities.first),
      days: [WeeklyDayRequest(date: DateTime(2026, 11, 23), occasion: 'casual')],
    );

    expect(path, '/api/weekly-outfits');
    expect(body['days'], [
      {'date': '2026-11-23', 'occasion': 'casual'},
    ]);
    expect(body['location'], {'latitude': 10.7769, 'longitude': 106.7009});
    expect(body['stylePreset'], 'minimalist');
    expect((body['items'] as List), hasLength(46));
    final memory = body['styleMemory'] as Map<String, dynamic>;
    expect(memory['preferredColors'], ['white']);
    expect(memory['likedOutfits'], [
      ['sample_top_white_tee', 'sample_pants_black_trousers'],
    ]);
    expect(result.notice, 'Không lấy được thời tiết.');
    final day = result.days.single;
    expect(day.hasAdjacentRepeat, isTrue);
    expect(day.weather!.conditionVi, 'Có mưa');
    expect(day.weather!.rangeText, '26–33°');
  });

  test('Không dùng thời tiết gửi location null', () async {
    late Map<String, dynamic> body;
    final service = _service((request) async {
      body = jsonDecode(utf8.decode(request.bodyBytes)) as Map<String, dynamic>;
      return _json({'days': [], 'status': 'ok'});
    });

    await service.generateWeek(
      context: _context(),
      days: [WeeklyDayRequest(date: DateTime(2026, 11, 23), occasion: 'work', note: 'Họp')],
    );

    expect(body.containsKey('location'), isTrue);
    expect(body['location'], isNull);
    expect((body['days'] as List).single['note'], 'Họp');
  });

  test('swapDay gửi bộ hiện tại, bộ loại trừ và ngày liền kề; no_new_outfits trả day null', () async {
    late Map<String, dynamic> body;
    final service = _service((request) async {
      body = jsonDecode(utf8.decode(request.bodyBytes)) as Map<String, dynamic>;
      return _json({'day': null, 'status': 'no_new_outfits', 'notice': 'Hết bộ mới.'});
    });
    final target = WeeklyDayPlan(
      date: '2026-11-24',
      occasion: 'study',
      look: const OutfitLook(itemIds: ['sample_top_white_tee', 'sample_pants_black_trousers']),
    );

    final result = await service.swapDay(
      context: _context(),
      target: target,
      excluded: [
        ['sample_top_cream_shirt', 'sample_pants_beige_chinos'],
      ],
      previousDayItemIds: ['sample_top_navy_polo', 'sample_pants_beige_chinos'],
    );

    expect(body['targetDay'], {'date': '2026-11-24', 'occasion': 'study'});
    expect(body['currentItemIds'], ['sample_top_white_tee', 'sample_pants_black_trousers']);
    expect(body['excludedOutfits'], hasLength(1));
    expect(body['previousDayItemIds'], hasLength(2));
    expect(body.containsKey('nextDayItemIds'), isFalse);
    expect(result.day, isNull);
    expect(result.notice, 'Hết bộ mới.');
  });

  test('luồng 1 bước: /api/outfit-suggestions trả outfits, understood, missingItems và lọc phụ kiện', () async {
    final bodies = <String, Map<String, dynamic>>{};
    final service = _service((request) async {
      bodies[request.url.path] = jsonDecode(utf8.decode(request.bodyBytes)) as Map<String, dynamic>;
      return _json({
        'outfits': [
          {
            'itemIds': ['sample_dress_olive_midi'],
            'explanation': 'Váy liền gọn nhẹ.',
            'styleBadges': ['Thanh lịch'],
          },
        ],
        'status': 'ok',
        'understood': ['Đi chơi', 'Trời nóng'],
        'missingItems': [
          {
            'targetCategory': 'outerwear',
            'reason': 'Thiếu áo khoác mỏng',
            'suggestedQueryEn': 'light cardigan',
          },
        ],
      });
    });

    final suggestion = await service.suggest(
      context: _context(city: PlannerCatalog.cities.first),
      occasion: 'date',
      preferences: 'trời nóng',
      anchorItemIds: const ['sample_top_white_tee', 'sample_acc_black_tote'],
      excluded: [
        ['sample_dress_black_slip'],
      ],
    );
    final sent = bodies['/api/outfit-suggestions']!;
    expect(sent.containsKey('confirmationToken'), isFalse);
    expect(sent['occasion'], 'date');
    expect(sent['location'], {'latitude': 10.7769, 'longitude': 106.7009});
    expect(sent['anchorItemIds'], ['sample_top_white_tee']);
    expect(sent['excludedOutfits'], hasLength(1));
    expect(sent['stylePreset'], 'minimalist');
    expect((sent['styleMemory'] as Map)['genderPreference'], 'any');
    expect(suggestion.outfits.single.itemIds, ['sample_dress_olive_midi']);
    expect(suggestion.understood, ['Đi chơi', 'Trời nóng']);
    expect(suggestion.missingItems.single.targetCategory, 'outerwear');
  });

  test('PlannerContext chỉ gửi tối đa 200 món, ưu tiên món không bị hạn chế', () {
    final base = buildSampleGarments().first;
    final items = [
      for (var i = 0; i < 230; i++)
        base.copyWith(id: 'item-$i', updatedAt: DateTime(2026, 1, 1).add(Duration(minutes: i))),
    ];
    final context = PlannerContext(
      items: items,
      stylePreset: 'auto',
      styleMemory: const StyleMemory(avoidedItemIds: ['item-229', 'item-228']),
    );
    expect(context.items, hasLength(PlannerContext.maxItems));
    expect(context.itemIds, isNot(contains('item-229')));
    expect(context.itemIds, isNot(contains('item-228')));
  });

  test('generateTravelPack và swapTravelDay gửi đúng đường dẫn & payload', () async {
    final calls = <String, Map<String, dynamic>>{};
    final service = _service((req) async {
      calls[req.url.path] = jsonDecode(req.body) as Map<String, dynamic>;
      if (req.url.path == '/api/stylist-agent/travel-pack') {
        return _json({
          'destination': {
            'resolvedName': 'Đà Lạt',
            'country': 'Việt Nam',
            'coordinates': {'latitude': 11.94, 'longitude': 108.45},
            'vibeSummary': 'Se lạnh buổi tối.',
            'usedLiveSearch': true,
          },
          'days': [
            {
              'date': '2026-12-10',
              'occasion': 'casual',
              'itemIds': ['sample_top_white_tee', 'sample_pants_black_trousers'],
              'explanation': 'Ấm áp.',
            },
          ],
          'packingSummary': {
            'packedItemIds': ['sample_top_white_tee', 'sample_pants_black_trousers'],
            'totalOutfitSlots': 2,
            'savedItemCount': 0,
            'packingTips': ['Mang áo khoác nhẹ'],
          },
        });
      }
      return _json({
        'day': {
          'date': '2026-12-10',
          'occasion': 'casual',
          'itemIds': ['sample_top_cream_shirt', 'sample_pants_beige_chinos'],
          'explanation': 'Đổi bộ mới.',
        },
        'status': 'ok',
      });
    });

    final packRes = await service.generateTravelPack(
      context: _context(),
      destination: 'Đà Lạt',
      days: [
        WeeklyDayRequest(
          date: DateTime(2026, 12, 10),
          occasion: 'casual',
          note: 'Uống cà phê',
        ),
      ],
      concepts: const ['Cà phê gỗ Vintage'],
      userNeeds: 'Tránh giày cao gót',
    );
    final pack = packRes.plan;
    expect(calls.containsKey('/api/stylist-agent/travel-pack'), isTrue);
    expect(calls['/api/stylist-agent/travel-pack']!['destination'], 'Đà Lạt');
    expect(pack.destination, 'Đà Lạt');
    expect(pack.days.single.note, 'Uống cà phê');

    final swapped = await service.swapTravelDay(
      context: _context(),
      plan: pack,
      dayIndex: 0,
    );
    expect(calls.containsKey('/api/stylist-agent/travel-pack/swap-day'), isTrue);
    expect(
      calls['/api/stylist-agent/travel-pack/swap-day']!['preferredPackedItemIds'],
      ['sample_top_white_tee', 'sample_pants_black_trousers'],
    );
    expect(swapped.day, isNotNull);
    expect(swapped.day!.itemIds.first, 'sample_top_cream_shirt');
  });
}
