import 'package:material_ui/material_ui.dart';

/// 主色沿用 1.0 版的蓝绿色。
const brandColor = Color(0xFF2E6A86);

ThemeData buildTheme(Brightness b) {
  final scheme = ColorScheme.fromSeed(seedColor: brandColor, brightness: b);
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    fontFamilyFallback: const [
      'Microsoft YaHei UI',
      'Microsoft YaHei',
      'PingFang SC',
      'Noto Sans CJK SC',
      'sans-serif',
    ],
    visualDensity: VisualDensity.standard,
    cardTheme: const CardThemeData(margin: EdgeInsets.symmetric(vertical: 4), clipBehavior: Clip.antiAlias),
    inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder(), isDense: true),
    listTileTheme: const ListTileThemeData(contentPadding: EdgeInsets.symmetric(horizontal: 12)),
  );
}

/// 提示色：利好/完成用绿，利空/超标用红。
Color okColor(BuildContext c) =>
    Theme.of(c).brightness == Brightness.dark ? const Color(0xFF9CCC65) : const Color(0xFF5E7F45);

Color warnColor(BuildContext c) =>
    Theme.of(c).brightness == Brightness.dark ? const Color(0xFFEF9A9A) : const Color(0xFFA8433F);

Color mutedColor(BuildContext c) => Theme.of(c).colorScheme.onSurfaceVariant;

/// 日历热度色：专注时间越长越深。
Color heatColor(BuildContext c, double? hours) {
  final s = Theme.of(c).colorScheme;
  if (hours == null) return s.primaryContainer.withValues(alpha: 0.55);
  final t = (hours / 8).clamp(0.15, 1.0);
  return Color.lerp(s.primaryContainer, s.primary, t)!;
}

Color directionColor(BuildContext c, String d) => switch (d) {
  '利好' => okColor(c),
  '利空' => warnColor(c),
  _ => mutedColor(c),
};
