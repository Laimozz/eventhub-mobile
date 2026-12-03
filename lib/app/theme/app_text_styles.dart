import 'package:flutter/material.dart';

/// DESIGN.md mobile typography. Explicit axes preserve variable-font weights.
abstract final class AppTextStyles {
  static const headlineFamily = 'Plus Jakarta Sans';
  static const bodyFamily = 'Inter';
  static const headlineXl = TextStyle(
      fontFamily: headlineFamily,
      fontSize: 32,
      height: 40 / 32,
      fontWeight: FontWeight.w800,
      fontVariations: [FontVariation('wght', 800)],
      letterSpacing: -.64);
  static const headlineLg = TextStyle(
      fontFamily: headlineFamily,
      fontSize: 26,
      height: 34 / 26,
      fontWeight: FontWeight.w700,
      fontVariations: [FontVariation('wght', 700)],
      letterSpacing: -.39);
  static const headlineMd = TextStyle(
      fontFamily: headlineFamily,
      fontSize: 24,
      height: 32 / 24,
      fontWeight: FontWeight.w700,
      fontVariations: [FontVariation('wght', 700)],
      letterSpacing: -.24);
  static const headlineSm = TextStyle(
      fontFamily: headlineFamily,
      fontSize: 20,
      height: 28 / 20,
      fontWeight: FontWeight.w600,
      fontVariations: [FontVariation('wght', 600)],
      letterSpacing: -.1);
  static const bodyLg = TextStyle(
      fontFamily: bodyFamily,
      fontSize: 18,
      height: 28 / 18,
      fontWeight: FontWeight.w400,
      fontVariations: [FontVariation('wght', 400)]);
  static const bodyMd = TextStyle(
      fontFamily: bodyFamily,
      fontSize: 15,
      height: 24 / 15,
      fontWeight: FontWeight.w400,
      fontVariations: [FontVariation('wght', 400)]);
  static const bodySm = TextStyle(
      fontFamily: bodyFamily,
      fontSize: 13,
      height: 20 / 13,
      fontWeight: FontWeight.w400,
      fontVariations: [FontVariation('wght', 400)]);
  static const labelLg = TextStyle(
      fontFamily: bodyFamily,
      fontSize: 14,
      height: 20 / 14,
      fontWeight: FontWeight.w600,
      fontVariations: [FontVariation('wght', 600)],
      letterSpacing: .14);
  static const labelMd = TextStyle(
      fontFamily: bodyFamily,
      fontSize: 12,
      height: 16 / 12,
      fontWeight: FontWeight.w600,
      fontVariations: [FontVariation('wght', 600)],
      letterSpacing: .24);
  static const labelSm = TextStyle(
      fontFamily: bodyFamily,
      fontSize: 11,
      height: 14 / 11,
      fontWeight: FontWeight.w700,
      fontVariations: [FontVariation('wght', 700)],
      letterSpacing: .44);
  static const textTheme = TextTheme(
    displayLarge: headlineXl,
    displayMedium: headlineLg,
    displaySmall: headlineMd,
    headlineLarge: headlineXl,
    headlineMedium: headlineLg,
    headlineSmall: headlineMd,
    titleLarge: headlineSm,
    titleMedium: labelLg,
    titleSmall: labelMd,
    bodyLarge: bodyLg,
    bodyMedium: bodyMd,
    bodySmall: bodySm,
    labelLarge: labelLg,
    labelMedium: labelMd,
    labelSmall: labelSm,
  );
}
