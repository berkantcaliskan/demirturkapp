import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Rounded shape whose corners are 75% of a full pill. Tall boxes stop at
/// [maxRadius] so they stay cards instead of ovals.
class Pill75Border extends OutlinedBorder {
  const Pill75Border({super.side, this.inset = EdgeInsets.zero});

  static const maxRadius = 28.0;

  final EdgeInsets inset;

  RRect _shape(Rect rect) {
    final box = inset.deflateRect(rect);
    final radius = math.min(math.max(box.shortestSide, 0) / 2 * .75, maxRadius);
    return RRect.fromRectAndRadius(box, Radius.circular(radius));
  }

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRRect(_shape(rect));

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRRect(_shape(rect).deflate(side.strokeInset));

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none || side.width == 0) return;
    canvas.drawRRect(_shape(rect).deflate(side.width / 2), side.toPaint());
  }

  @override
  Pill75Border copyWith({BorderSide? side}) =>
      Pill75Border(side: side ?? this.side, inset: inset);

  @override
  ShapeBorder scale(double t) =>
      Pill75Border(side: side.scale(t), inset: inset * t);

  @override
  bool operator ==(Object other) =>
      other is Pill75Border && other.side == side && other.inset == inset;

  @override
  int get hashCode => Object.hash(side, inset);
}

/// Replaces Material's spreading ripple and grey rectangles with one quiet
/// grey pill on touch and hover.
ThemeData withQuietTouch(ThemeData base) {
  final grey = base.brightness == Brightness.dark
      ? Colors.white.withValues(alpha: .08)
      : const Color(0xFF292D2B).withValues(alpha: .07);
  final overlay = WidgetStateProperty.resolveWith<Color?>(
    (states) =>
        states.contains(WidgetState.pressed) ||
            states.contains(WidgetState.hovered) ||
            states.contains(WidgetState.focused)
        ? grey
        : Colors.transparent,
  );
  final button = ButtonStyle(
    overlayColor: overlay,
    shape: const WidgetStatePropertyAll(Pill75Border()),
  );
  final dark = base.brightness == Brightness.dark;
  const light = Color(0xFFF5F3F0);
  return base.copyWith(
    splashFactory: NoSplash.splashFactory,
    splashColor: Colors.transparent,
    highlightColor: grey,
    hoverColor: grey,
    focusColor: grey,
    listTileTheme: base.listTileTheme.copyWith(
      shape: const Pill75Border(
        inset: EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 22),
      horizontalTitleGap: 14,
      minTileHeight: 58,
      minVerticalPadding: 14,
      titleTextStyle: base.textTheme.bodyLarge?.copyWith(
        fontSize: 15,
        letterSpacing: 0,
      ),
      subtitleTextStyle: base.textTheme.bodyMedium?.copyWith(
        color: base.colorScheme.onSurfaceVariant,
        fontSize: 12.5,
        letterSpacing: 0,
        height: 1.35,
      ),
    ),
    // The dark primary is nearly the background colour, so text buttons,
    // spinners and cursors need a light one.
    textButtonTheme: TextButtonThemeData(
      style: dark
          ? button.copyWith(
              foregroundColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.disabled)
                    ? light.withValues(alpha: .38)
                    : light,
              ),
            )
          : button,
    ),
    progressIndicatorTheme: dark
        ? base.progressIndicatorTheme.copyWith(color: light)
        : null,
    textSelectionTheme: dark
        ? base.textSelectionTheme.copyWith(cursorColor: light)
        : null,
    iconButtonTheme: IconButtonThemeData(style: button),
    filledButtonTheme: dark
        ? FilledButtonThemeData(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF3A3531),
              foregroundColor: light,
            ),
          )
        : null,
    checkboxTheme: base.checkboxTheme.copyWith(
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
  );
}
