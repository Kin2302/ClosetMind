import 'package:flutter/material.dart';

/// Semantic color tokens for the Editorial Lookbook design system.
///
/// Mirrors docs/DESIGN.md: warm alabaster surfaces, espresso charcoal inks,
/// burnished terracotta for discreet AI accents, and deep sage for sustainability.
/// Pure #000000 is intentionally excluded.
@immutable
class ClosetColors extends ThemeExtension<ClosetColors> {
  const ClosetColors({
    required this.runway,
    required this.canvas,
    required this.softStone,
    required this.warmPebble,
    required this.hairlineSand,
    required this.parchmentOutline,
    required this.charcoalInk,
    required this.espressoBlack,
    required this.warmUmber,
    required this.terracotta,
    required this.deepTerracottaInk,
    required this.terracottaWash,
    required this.deepSage,
    required this.sageMist,
    required this.crimson,
    required this.crimsonContainer,
    required this.honeyOak,
    required this.oakShade,
    required this.oakInterior,
    required this.brushedBrass,
    required this.cabinetInk,
  });

  static const ClosetColors light = ClosetColors(
    runway: Color(0xFFFAF8F5),
    canvas: Color(0xFFFFFFFF),
    softStone: Color(0xFFF3EFE9),
    warmPebble: Color(0xFFEAE8E5),
    hairlineSand: Color(0xFFEAE5DC),
    parchmentOutline: Color(0xFF7E7570),
    charcoalInk: Color(0xFF181715),
    espressoBlack: Color(0xFF1C1917),
    warmUmber: Color(0xFF5C564F),
    terracotta: Color(0xFFC67D4B),
    deepTerracottaInk: Color(0xFF8D4E20),
    terracottaWash: Color(0xFFFFF4EC),
    deepSage: Color(0xFF36704D),
    sageMist: Color(0xFFEDF5F0),
    crimson: Color(0xFFBA1A1A),
    crimsonContainer: Color(0xFFFFDAD6),
    honeyOak: Color(0xFFD9B382),
    oakShade: Color(0xFFB68454),
    oakInterior: Color(0xFFEFE4D4),
    brushedBrass: Color(0xFFB8955A),
    cabinetInk: Color(0xFF2D241E),
  );

  final Color runway;
  final Color canvas;
  final Color softStone;
  final Color warmPebble;
  final Color hairlineSand;
  final Color parchmentOutline;
  final Color charcoalInk;
  final Color espressoBlack;
  final Color warmUmber;
  final Color terracotta;
  final Color deepTerracottaInk;
  final Color terracottaWash;
  final Color deepSage;
  final Color sageMist;
  final Color crimson;
  final Color crimsonContainer;
  final Color honeyOak;
  final Color oakShade;
  final Color oakInterior;
  final Color brushedBrass;
  final Color cabinetInk;

  @override
  ClosetColors copyWith({
    Color? runway,
    Color? canvas,
    Color? softStone,
    Color? warmPebble,
    Color? hairlineSand,
    Color? parchmentOutline,
    Color? charcoalInk,
    Color? espressoBlack,
    Color? warmUmber,
    Color? terracotta,
    Color? deepTerracottaInk,
    Color? terracottaWash,
    Color? deepSage,
    Color? sageMist,
    Color? crimson,
    Color? crimsonContainer,
    Color? honeyOak,
    Color? oakShade,
    Color? oakInterior,
    Color? brushedBrass,
    Color? cabinetInk,
  }) {
    return ClosetColors(
      runway: runway ?? this.runway,
      canvas: canvas ?? this.canvas,
      softStone: softStone ?? this.softStone,
      warmPebble: warmPebble ?? this.warmPebble,
      hairlineSand: hairlineSand ?? this.hairlineSand,
      parchmentOutline: parchmentOutline ?? this.parchmentOutline,
      charcoalInk: charcoalInk ?? this.charcoalInk,
      espressoBlack: espressoBlack ?? this.espressoBlack,
      warmUmber: warmUmber ?? this.warmUmber,
      terracotta: terracotta ?? this.terracotta,
      deepTerracottaInk: deepTerracottaInk ?? this.deepTerracottaInk,
      terracottaWash: terracottaWash ?? this.terracottaWash,
      deepSage: deepSage ?? this.deepSage,
      sageMist: sageMist ?? this.sageMist,
      crimson: crimson ?? this.crimson,
      crimsonContainer: crimsonContainer ?? this.crimsonContainer,
      honeyOak: honeyOak ?? this.honeyOak,
      oakShade: oakShade ?? this.oakShade,
      oakInterior: oakInterior ?? this.oakInterior,
      brushedBrass: brushedBrass ?? this.brushedBrass,
      cabinetInk: cabinetInk ?? this.cabinetInk,
    );
  }

  @override
  ClosetColors lerp(ThemeExtension<ClosetColors>? other, double t) {
    if (other is! ClosetColors) return this;
    return ClosetColors(
      runway: Color.lerp(runway, other.runway, t)!,
      canvas: Color.lerp(canvas, other.canvas, t)!,
      softStone: Color.lerp(softStone, other.softStone, t)!,
      warmPebble: Color.lerp(warmPebble, other.warmPebble, t)!,
      hairlineSand: Color.lerp(hairlineSand, other.hairlineSand, t)!,
      parchmentOutline: Color.lerp(parchmentOutline, other.parchmentOutline, t)!,
      charcoalInk: Color.lerp(charcoalInk, other.charcoalInk, t)!,
      espressoBlack: Color.lerp(espressoBlack, other.espressoBlack, t)!,
      warmUmber: Color.lerp(warmUmber, other.warmUmber, t)!,
      terracotta: Color.lerp(terracotta, other.terracotta, t)!,
      deepTerracottaInk: Color.lerp(deepTerracottaInk, other.deepTerracottaInk, t)!,
      terracottaWash: Color.lerp(terracottaWash, other.terracottaWash, t)!,
      deepSage: Color.lerp(deepSage, other.deepSage, t)!,
      sageMist: Color.lerp(sageMist, other.sageMist, t)!,
      crimson: Color.lerp(crimson, other.crimson, t)!,
      crimsonContainer: Color.lerp(crimsonContainer, other.crimsonContainer, t)!,
      honeyOak: Color.lerp(honeyOak, other.honeyOak, t)!,
      oakShade: Color.lerp(oakShade, other.oakShade, t)!,
      oakInterior: Color.lerp(oakInterior, other.oakInterior, t)!,
      brushedBrass: Color.lerp(brushedBrass, other.brushedBrass, t)!,
      cabinetInk: Color.lerp(cabinetInk, other.cabinetInk, t)!,
    );
  }
}

extension ClosetThemeContext on BuildContext {
  ClosetColors get closetColors =>
      Theme.of(this).extension<ClosetColors>() ?? ClosetColors.light;
}
