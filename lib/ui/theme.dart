import 'package:material_ui/material_ui.dart';

import '../core/track.dart';

/// Ranglar o'zbek koshinkorligidan: lojuvard, feruza, za'faron, qum.
abstract final class Palette {
  static const night = Color(0xFF0D1B3E);
  static const cobalt = Color(0xFF17306B);
  static const cobaltLight = Color(0xFF26479A);
  static const turquoise = Color(0xFF2EC4B6);
  static const saffron = Color(0xFFFFB627);
  static const sand = Color(0xFFF6EBD3);
  static const sandDim = Color(0xFFB9C0D6);
  static const red = Color(0xFFE5483B);
}

const carColors = [
  Color(0xFFE5383B),
  Color(0xFFFFB627),
  Color(0xFF2EC4B6),
  Color(0xFF3A86FF),
  Color(0xFFF4F1EA),
  Color(0xFF9B5DE5),
  Color(0xFF70C843),
  Color(0xFFFF7BAC),
];

class TrackColors {
  const TrackColors(this.ground, this.groundDetail, this.shoulder, this.road,
      this.wall, this.decor, this.decorTop);

  final Color ground, groundDetail, shoulder, road, wall, decor, decorTop;

  static TrackColors of(TrackTheme t) => switch (t) {
        TrackTheme.steppe => const TrackColors(
            Color(0xFFD9B777), Color(0xFFCBA562), Color(0xFFBF9A58),
            Color(0xFF4A4A50), Color(0xFF2A9D8F), Color(0xFF6E8F3C),
            Color(0xFF8DB04E)),
        TrackTheme.mountain => const TrackColors(
            Color(0xFF6FA35A), Color(0xFF62934F), Color(0xFF578547),
            Color(0xFF46484F), Color(0xFFE9E4D8), Color(0xFF24573A),
            Color(0xFF347A50)),
        TrackTheme.night => const TrackColors(
            Color(0xFF131A33), Color(0xFF1B2444), Color(0xFF222C50),
            Color(0xFF353A4C), Color(0xFF7B4DFF), Color(0xFF1F2B55),
            Color(0xFF2C3D78)),
      };
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: Palette.cobalt,
    brightness: Brightness.dark,
    primary: Palette.saffron,
    onPrimary: Palette.night,
    secondary: Palette.turquoise,
    surface: Palette.night,
    onSurface: Palette.sand,
    error: Palette.red,
  );
  final shape =
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
  const label = TextStyle(fontSize: 16, fontWeight: FontWeight.w700);
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: Palette.night,
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
          minimumSize: const Size(0, 50), shape: shape, textStyle: label),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 50),
        shape: shape,
        textStyle: label,
        foregroundColor: Palette.sand,
        side: const BorderSide(color: Palette.cobaltLight, width: 1.5),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Palette.cobalt,
      isDense: true,
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
    ),
  );
}

String formatMs(int? ms) {
  if (ms == null) return '—';
  final m = ms ~/ 60000, s = (ms ~/ 1000) % 60, cs = (ms ~/ 10) % 100;
  return '$m:${s.toString().padLeft(2, '0')}.${cs.toString().padLeft(2, '0')}';
}
