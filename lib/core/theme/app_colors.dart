import 'package:flutter/material.dart';

/// Kotobana palette, taken from the Sakura HTML UI kit (Splash page for now).
abstract final class AppColors {
  static const lavender = Color(0xFFCFC2E0); // page background
  static const ink = Color(0xFF2E2742); // body text
  static const plum = Color(0xFF3A3052); // titles, primary button text
  static const plumSoft = Color(0xFF4F4470); // secondary text
  static const petal = Color(0xFFA794CF); // sakura fill
  static const petalStroke = Color(0xFF5A4885); // sakura outline
  static const blush = Color(0xFFF7DCE8); // link hover / pressed

  // Home page
  static const plumMid = Color(0xFF4A4262); // card labels
  static const muted = Color(0xFF6F6588); // captions, links
  static const navIdle = Color(0xFF8A80A2); // inactive tab icons
  static const rose = Color(0xFFD2689C); // active tab bubble
  static const roseDeep = Color(0xFFB9507F); // active tab label
  static const mistTop = Color(0xFFF8F3F9); // page gradient
  static const mistBottom = Color(0xFFF3EDF6);
  static const lilacCard = Color(0xE6EFE7F5); // recommended cards
}
