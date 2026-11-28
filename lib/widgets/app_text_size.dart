import 'package:flutter/material.dart';

enum AppTextSize {
  small('Küçük', 1.0),
  medium('Orta', 1.2),
  large('Büyük', 1.4);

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
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(Icons.text_fields),
    title: const Text('Yazı boyutu'),
    subtitle: Text(
      value == AppTextSize.medium ? 'Orta · Varsayılan' : value.label,
    ),
    trailing: const Icon(Icons.chevron_right),
    onTap: onChanged == null
        ? null
        : () async {
            final selected = await showDialog<AppTextSize>(
              context: context,
              builder: (ctx) => SimpleDialog(
                title: const Text('Yazı boyutu'),
                children: [
                  for (final size in AppTextSize.values)
                    SimpleDialogOption(
                      onPressed: () => Navigator.pop(ctx, size),
                      child: Text(
                        size == AppTextSize.medium
                            ? 'Orta · Varsayılan'
                            : size.label,
                      ),
                    ),
                ],
              ),
            );
            if (selected != null) onChanged!(selected);
          },
  );
}
