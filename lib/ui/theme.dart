import 'dart:io';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum ThemeChoice { light, dark, system }

const _themeKey = 'authenticator.theme';

Future<ThemeChoice> readThemeChoice() async {
  final prefs = await SharedPreferences.getInstance();
  return switch (prefs.getString(_themeKey)) {
    'light' => ThemeChoice.light,
    'dark' => ThemeChoice.dark,
    _ => ThemeChoice.system,
  };
}

Future<void> writeThemeChoice(ThemeChoice choice) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(_themeKey, choice.name);
}

/// The look: neon tubes, or frosted glass over colour blobs.
enum Skin { neon, glass }

const _skinKey = 'authenticator.skin';

Future<Skin> readSkin() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getString(_skinKey) == 'glass' ? Skin.glass : Skin.neon;
}

Future<void> writeSkin(Skin skin) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(_skinKey, skin.name);
}

/// Neon palette. Dark is the "night city" look; light keeps the same tubes on paper.
@immutable
class Neon extends ThemeExtension<Neon> {
  const Neon({
    required this.dark,
    required this.bg,
    required this.bgDeep,
    required this.panel,
    required this.panelEdge,
    required this.ink,
    required this.inkSoft,
    required this.inkDim,
    required this.inkFaint,
    required this.cyan,
    required this.magenta,
    required this.violet,
    required this.lime,
    required this.amber,
    required this.danger,
    required this.field,
    required this.grid,
    required this.veil,
    required this.glowStrength,
    this.glass = false,
  });

  final bool dark;
  final Color bg;
  final Color bgDeep;
  final Color panel;
  final Color panelEdge;
  final Color ink;
  final Color inkSoft;
  final Color inkDim;
  final Color inkFaint;
  final Color cyan;
  final Color magenta;
  final Color violet;
  final Color lime;
  final Color amber;
  final Color danger;
  final Color field;
  final Color grid;
  final Color veil;
  final double glowStrength;

  /// Glassmorphism: frosted white cards over muted plum / night-blue / dark-amber blobs, Inter, no glow.
  final bool glass;

  /// Glass card fill rgba(255,255,255,0.08) and its 1px edge rgba(255,255,255,0.18).
  static const glassFill = Color(0x14FFFFFF);
  static const glassEdge = Color(0x2EFFFFFF);
  static const blobPlum = Color(0xFF8A2F6B);
  static const blobNight = Color(0xFF2C3F8F);
  static const blobAmber = Color(0xFF6B4A1E);

  static const night = Neon(
    dark: true,
    bg: Color(0xFF07040F),
    bgDeep: Color(0xFF030208),
    panel: Color(0xFF0E0A1C),
    panelEdge: Color(0x3300F0FF),
    ink: Color(0xFFEFFBFF),
    inkSoft: Color(0xFFC6D4E8),
    inkDim: Color(0xFF8C8AB0),
    inkFaint: Color(0xFF55537A),
    cyan: Color(0xFF00F0FF),
    magenta: Color(0xFFFF2BD6),
    violet: Color(0xFF9D4DFF),
    lime: Color(0xFF7CFF6B),
    amber: Color(0xFFFFC94A),
    danger: Color(0xFFFF4D6D),
    field: Color(0xFF0A0716),
    grid: Color(0x1400F0FF),
    veil: Color(0xC205030D),
    glowStrength: 1,
  );

  static const day = Neon(
    dark: false,
    bg: Color(0xFFF3F1FA),
    bgDeep: Color(0xFFE7E3F5),
    panel: Color(0xFFFFFFFF),
    panelEdge: Color(0x400097A7),
    ink: Color(0xFF130E26),
    inkSoft: Color(0xFF2F2A48),
    inkDim: Color(0xFF615C7E),
    inkFaint: Color(0xFF9A96B4),
    cyan: Color(0xFF0097B2),
    magenta: Color(0xFFD1009E),
    violet: Color(0xFF6A1BDB),
    lime: Color(0xFF1E9E3A),
    amber: Color(0xFFB57600),
    danger: Color(0xFFD3173D),
    field: Color(0xFFFAF9FF),
    grid: Color(0x140097B2),
    veil: Color(0xCCF3F1FA),
    glowStrength: 0.45,
  );

  static const frosted = Neon(
    dark: true,
    glass: true,
    bg: Color(0xFF0E0C1F),
    bgDeep: Color(0xFF090814),
    // Opaque stand-in where a solid surface is needed (tooltips, pull-to-refresh).
    panel: Color(0xFF1D1A33),
    panelEdge: glassEdge,
    ink: Color(0xFFFFFFFF),
    inkSoft: Color(0xF2FFFFFF),
    inkDim: Color(0xC2FFFFFF),
    inkFaint: Color(0x85FFFFFF),
    cyan: Color(0xFFA9BBFF),
    magenta: Color(0xFFFF9AD8),
    violet: Color(0xFFCDBDFF),
    lime: Color(0xFF9AF2CC),
    amber: Color(0xFFF2CB7E),
    danger: Color(0xFFFF8597),
    field: Color(0x0FFFFFFF),
    grid: Color(0x00000000),
    veil: Color(0xB3090814),
    glowStrength: 0,
  );

  /// Soft multi-layer bloom used on tubes, borders and text.
  List<BoxShadow> glow(Color color, {double radius = 14, double intensity = 1}) {
    final k = glowStrength * intensity;
    return [
      BoxShadow(
        color: color.withValues(alpha: 0.55 * k),
        blurRadius: radius * 0.45,
      ),
      BoxShadow(
        color: color.withValues(alpha: 0.30 * k),
        blurRadius: radius * 1.4,
        spreadRadius: radius * 0.05,
      ),
    ];
  }

  List<Shadow> textGlow(Color color, {double radius = 12, double intensity = 1}) {
    final k = glowStrength * intensity;
    return [
      Shadow(
        color: color.withValues(alpha: 0.85 * k),
        blurRadius: radius * 0.35,
      ),
      Shadow(
        color: color.withValues(alpha: 0.55 * k),
        blurRadius: radius,
      ),
    ];
  }

  @override
  Neon copyWith() => this;

  @override
  Neon lerp(ThemeExtension<Neon>? other, double t) {
    if (other is! Neon) return this;
    return t < 0.5 ? this : other;
  }
}

extension NeonContext on BuildContext {
  Neon get neon => Theme.of(this).extension<Neon>()!;
}

/// Set by [buildTheme]: the glass look uses the bundled Inter everywhere.
bool _interFonts = false;
const _inter = 'Inter';

/// System fonts with a technical feel for the neon look; Inter (bundled) for glass.
String get displayFont => _interFonts
    ? _inter
    : Platform.isWindows
    ? 'Bahnschrift'
    : Platform.isAndroid
    ? 'sans-serif-condensed'
    : 'Avenir Next Condensed';
String get bodyFont => _interFonts
    ? _inter
    : Platform.isWindows
    ? 'Segoe UI'
    : Platform.isAndroid
    ? 'sans-serif'
    : '.AppleSystemUIFont';
String get monoFont => _interFonts
    ? _inter
    : Platform.isWindows
    ? 'Consolas'
    : Platform.isAndroid
    ? 'monospace'
    : 'Menlo';
const monoFallback = ['SF Mono', 'Menlo', 'Consolas', 'Courier New', 'monospace'];

ThemeData buildTheme(Neon neon) {
  _interFonts = neon.glass;
  final scheme = ColorScheme(
    brightness: neon.dark ? Brightness.dark : Brightness.light,
    primary: neon.cyan,
    onPrimary: neon.dark ? const Color(0xFF001014) : Colors.white,
    secondary: neon.magenta,
    onSecondary: Colors.white,
    error: neon.danger,
    onError: Colors.white,
    surface: neon.panel,
    onSurface: neon.ink,
  );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    brightness: scheme.brightness,
    scaffoldBackgroundColor: neon.bg,
    fontFamily: bodyFont,
    extensions: [neon],
    splashFactory: InkSparkle.splashFactory,
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: neon.cyan,
      selectionColor: neon.cyan.withValues(alpha: 0.3),
      selectionHandleColor: neon.cyan,
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStatePropertyAll(neon.cyan.withValues(alpha: 0.35)),
      radius: const Radius.circular(8),
      thickness: const WidgetStatePropertyAll(6),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: neon.panel,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: neon.cyan.withValues(alpha: 0.6)),
        boxShadow: neon.glow(neon.cyan, radius: 10, intensity: 0.6),
      ),
      textStyle: TextStyle(color: neon.ink, fontSize: 12),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? neon.cyan : Colors.transparent,
      ),
      checkColor: WidgetStatePropertyAll(neon.dark ? neon.bgDeep : Colors.white),
      side: BorderSide(color: neon.cyan.withValues(alpha: 0.7), width: 1.4),
    ),
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: neon.ink, displayColor: neon.ink, fontFamily: bodyFont),
  );
}
