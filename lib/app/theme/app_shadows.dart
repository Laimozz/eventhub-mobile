import 'package:flutter/material.dart';
import 'app_colors.dart';

abstract final class AppShadows {
  static const header = [
    BoxShadow(offset: Offset(0, 1), blurRadius: 8, color: Color(0x0A000000))
  ];
  static const bottomNavigation = [
    BoxShadow(offset: Offset(0, -2), blurRadius: 12, color: Color(0x0A000000))
  ];
  static const checkoutFooter = [
    BoxShadow(offset: Offset(0, -4), blurRadius: 16, color: Color(0x14000000))
  ];
  static const card = [
    BoxShadow(
        offset: Offset(0, 2),
        blurRadius: 8,
        spreadRadius: -2,
        color: Color(0x0F121517)),
    BoxShadow(
        offset: Offset(0, 1),
        blurRadius: 4,
        spreadRadius: -1,
        color: Color(0x0A121517)),
  ];
  static const scannerGlow = [
    BoxShadow(blurRadius: 12, color: AppColors.primaryContainer)
  ];
}
