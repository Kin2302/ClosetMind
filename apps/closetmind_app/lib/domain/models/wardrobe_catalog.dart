import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// Canonical Vietnamese labels and color swatches matching Backend .NET 10 enums.
class WardrobeCatalog {
  const WardrobeCatalog._();

  static const String allCategory = 'all';

  static const List<String> filterCategories = [
    allCategory,
    'top',
    'pants',
    'skirt',
    'dress',
    'outerwear',
    'shoes',
    'accessory',
  ];

  static const List<String> editableCategories = [
    'top',
    'pants',
    'skirt',
    'dress',
    'outerwear',
    'shoes',
    'accessory',
  ];

  static const Map<String, String> categoryLabels = {
    allCategory: 'Tất cả',
    'top': 'Áo',
    'pants': 'Quần',
    'skirt': 'Chân váy',
    'dress': 'Váy liền',
    'outerwear': 'Áo khoác',
    'shoes': 'Giày',
    'accessory': 'Phụ kiện',
    'unknown': 'Khác',
  };

  static const Map<String, String> colorLabels = {
    'black': 'Đen',
    'white': 'Trắng',
    'gray': 'Xám',
    'beige': 'Be',
    'brown': 'Nâu',
    'red': 'Đỏ',
    'orange': 'Cam',
    'yellow': 'Vàng',
    'green': 'Xanh lá',
    'blue': 'Xanh dương',
    'purple': 'Tím',
    'pink': 'Hồng',
    'other': 'Khác',
  };

  static const Map<String, Color> colorSwatches = {
    'black': Color(0xFF1C1917),
    'white': Color(0xFFFAF8F5),
    'gray': Color(0xFF78716C),
    'beige': Color(0xFFD6C7B2),
    'brown': Color(0xFF7B4F32),
    'red': Color(0xFFB33A3A),
    'orange': Color(0xFFC67D4B),
    'yellow': Color(0xFFD4A745),
    'green': Color(0xFF4B6F50),
    'blue': Color(0xFF2D4A6A),
    'purple': Color(0xFF6B537B),
    'pink': Color(0xFFC98B96),
    'other': Color(0xFFA8A29E),
  };

  static const Map<String, String> patternLabels = {
    'solid': 'Trơn',
    'striped': 'Kẻ sọc',
    'plaid': 'Caro',
    'polka_dot': 'Chấm bi',
    'floral': 'Hoa',
    'graphic': 'Hình in',
    'other': 'Họa tiết khác',
  };

  static const Map<String, String> fitLabels = {
    'slim': 'Ôm gọn',
    'regular': 'Vừa vặn',
    'relaxed': 'Thoải mái',
    'oversized': 'Oversize',
  };

  static const Map<String, String> formalityLabels = {
    'casual': 'Thường ngày',
    'smart_casual': 'Lịch sự thoải mái',
    'formal': 'Trang trọng',
  };

  static const Map<String, String> weatherWeightLabels = {
    'light': 'Mỏng nhẹ / mát',
    'medium': 'Độ dày vừa',
    'heavy': 'Dày / giữ ấm',
  };

  static const Map<String, String> occasionLabels = {
    'study': 'Đi học',
    'work': 'Đi làm',
    'casual': 'Đi chơi',
    'date': 'Hẹn hò',
    'formal_event': 'Dự tiệc',
    'active': 'Thể thao',
    'cultural': 'Lễ chùa / Văn hóa',
  };

  static String categoryLabel(String code) => categoryLabels[code] ?? 'Khác';

  static String colorLabel(String code) => colorLabels[code] ?? 'Khác';

  static Color colorSwatch(String code) =>
      colorSwatches[code] ?? const Color(0xFFA8A29E);

  static String? patternLabel(String? code) =>
      code == null ? null : patternLabels[code];

  static String? fitLabel(String? code) =>
      code == null ? null : fitLabels[code];

  static String? formalityLabel(String? code) =>
      code == null ? null : formalityLabels[code];

  static String? weatherWeightLabel(String? code) =>
      code == null ? null : weatherWeightLabels[code];

  static String occasionLabel(String code) => occasionLabels[code] ?? code;

  static final NumberFormat _vndFormat = NumberFormat('#,###', 'vi_VN');

  static String formatVnd(int amount) => '${_vndFormat.format(amount)} ₫';

  static String formatLastWorn(DateTime? lastWornAt, {DateTime? now}) {
    if (lastWornAt == null) return 'Chưa mặc lần nào';
    final reference = now ?? DateTime.now();
    final diff = reference.difference(lastWornAt).inDays;
    if (diff <= 0) return 'Mặc hôm nay';
    if (diff == 1) return 'Mặc hôm qua';
    return 'Mặc $diff ngày trước';
  }
}
