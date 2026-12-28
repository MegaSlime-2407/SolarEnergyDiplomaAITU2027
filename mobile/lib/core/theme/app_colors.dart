import 'package:flutter/material.dart';

@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.solar,
    required this.load,
    required this.battery,
    required this.alert,
    required this.alertSoft,
    required this.soft,
    required this.line,
    required this.muted,
    required this.faint,
  });

  final Color solar;
  final Color load;
  final Color battery;
  final Color alert;
  final Color alertSoft;
  final Color soft;
  final Color line;
  final Color muted;
  final Color faint;

  static const light = AppColors(
    solar: Color(0xFF13783B),
    load: Color(0xFF2357D9),
    battery: Color(0xFF965900),
    alert: Color(0xFFB42318),
    alertSoft: Color(0xFFFDE8E7),
    soft: Color(0xFFEEF2F7),
    line: Color(0xFFE2E6EE),
    muted: Color(0xFF5B6472),
    faint: Color(0xFF586579),
  );

  static const dark = AppColors(
    solar: Color(0xFF4CC27A),
    load: Color(0xFF7AA2FF),
    battery: Color(0xFFF0B04A),
    alert: Color(0xFFFF7F74),
    alertSoft: Color(0xFF3D1A17),
    soft: Color(0xFF1E2733),
    line: Color(0xFF283241),
    muted: Color(0xFF9AA6B6),
    faint: Color(0xFF8591A1),
  );

  @override
  AppColors copyWith({
    Color? solar,
    Color? load,
    Color? battery,
    Color? alert,
    Color? alertSoft,
    Color? soft,
    Color? line,
    Color? muted,
    Color? faint,
  }) {
    return AppColors(
      solar: solar ?? this.solar,
      load: load ?? this.load,
      battery: battery ?? this.battery,
      alert: alert ?? this.alert,
      alertSoft: alertSoft ?? this.alertSoft,
      soft: soft ?? this.soft,
      line: line ?? this.line,
      muted: muted ?? this.muted,
      faint: faint ?? this.faint,
    );
  }

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    return AppColors(
      solar: Color.lerp(solar, other.solar, t)!,
      load: Color.lerp(load, other.load, t)!,
      battery: Color.lerp(battery, other.battery, t)!,
      alert: Color.lerp(alert, other.alert, t)!,
      alertSoft: Color.lerp(alertSoft, other.alertSoft, t)!,
      soft: Color.lerp(soft, other.soft, t)!,
      line: Color.lerp(line, other.line, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      faint: Color.lerp(faint, other.faint, t)!,
    );
  }
}

extension AppColorsContext on BuildContext {
  AppColors get colors => Theme.of(this).extension<AppColors>()!;
}
