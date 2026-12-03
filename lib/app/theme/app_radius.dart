import 'package:flutter/material.dart';

/// HTML 4/8/12; DESIGN.md and card exports 16/24. Pills use StadiumBorder.
abstract final class AppRadius {
  static const small = BorderRadius.all(Radius.circular(4));
  static const field = BorderRadius.all(Radius.circular(8));
  static const button = BorderRadius.all(Radius.circular(12));
  static const card = BorderRadius.all(Radius.circular(16));
  static const dialog = BorderRadius.all(Radius.circular(24));
  static const pill = StadiumBorder();
}
