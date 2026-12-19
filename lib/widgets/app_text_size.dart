import 'package:flutter/material.dart';

import 'app_select.dart';

enum AppTextSize {
  small('Küçük', 1.0),
  medium('Orta', 1.1),
  large('Büyük', 1.25);

  const AppTextSize(this.label, this.factor);
  final String label;
  final double factor;
  static AppTextSize fromSetting(Object? value) =>
      values.where((size) => size.name == value).firstOrNull ?? medium;
}

class AppTextScale extends StatelessWidget {
  const AppTextScale({super.key, required this.size, required this.child});
  final AppTextSize size;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
        textScaler: _CombinedTextScaler(media.textScaler, size.factor),
      ),
      child: child,
    );
  }
}

class _CombinedTextScaler extends TextScaler {
  const _CombinedTextScaler(this.system, this.factor);
  final TextScaler system;
  final double factor;
  @override
  double scale(double fontSize) => system.scale(fontSize) * factor;
  @override
  double get textScaleFactor => scale(14) / 14;
}

class TextSizeSetting extends StatelessWidget {
  const TextSizeSetting({
    super.key,
    required this.value,
    required this.onChanged,
  });
  final AppTextSize value;
  final ValueChanged<AppTextSize>? onChanged;
  @override
  Widget build(BuildContext context) => SelectTile<AppTextSize>(
    icon: Icons.text_fields,
    title: 'Yazı boyutu',
    value: value,
    options: [
      for (final size in AppTextSize.values)
        AppMenuOption(
          size,
          size.label,
          menuLabel: size == AppTextSize.medium ? 'Orta · Varsayılan' : null,
        ),
    ],
    onChanged: onChanged,
  );
}
