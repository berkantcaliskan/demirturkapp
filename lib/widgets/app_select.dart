import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'pill_shape.dart';
import 'website_blurred_background.dart';

// Same palette as the e-Demirtürk dropdown.
const _accent = Color(0xFFB99881);

class AppMenuOption<T> {
  const AppMenuOption(this.value, this.label, {this.menuLabel});

  final T value;
  final String label;

  /// Longer text shown only in the open menu.
  final String? menuLabel;
}

/// Opens the e-Demirtürk style menu next to the widget that owns [anchor].
/// Returns null when dismissed.
Future<AppMenuOption<T>?> showAppMenu<T>(
  BuildContext anchor, {
  required List<AppMenuOption<T>> options,
  T? selected,
}) {
  final navigator = Navigator.of(anchor);
  final box = anchor.findRenderObject()! as RenderBox;
  final overlay = navigator.overlay!.context.findRenderObject()! as RenderBox;
  return navigator.push(
    _AppMenuRoute<T>(
      anchor: box.localToGlobal(Offset.zero, ancestor: overlay) & box.size,
      options: options,
      selected: selected,
      barrierLabel: MaterialLocalizations.of(
        anchor,
      ).modalBarrierDismissLabel,
    ),
  );
}

class _AppMenuRoute<T> extends PopupRoute<AppMenuOption<T>> {
  _AppMenuRoute({
    required this.anchor,
    required this.options,
    required this.selected,
    required this.barrierLabel,
  });

  final Rect anchor;
  final List<AppMenuOption<T>> options;
  final T? selected;

  @override
  final String barrierLabel;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 200);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => CustomSingleChildLayout(
    delegate: _MenuLayout(anchor, MediaQuery.paddingOf(context)),
    child: FadeTransition(
      opacity: CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
      child: _MenuPanel<T>(options: options, selected: selected),
    ),
  );
}

class _MenuLayout extends SingleChildLayoutDelegate {
  const _MenuLayout(this.anchor, this.padding);

  static const _edge = 12.0, _gap = 6.0;

  final Rect anchor;
  final EdgeInsets padding;

  double _below(Size size) =>
      size.height - padding.bottom - _edge - anchor.bottom - _gap;
  double get _above => anchor.top - _gap - padding.top - _edge;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final size = constraints.biggest;
    final maxWidth = math.min(
      size.width - _edge * 2,
      math.max(anchor.width, 320.0),
    );
    return BoxConstraints(
      minWidth: math.min(math.max(anchor.width, 180), maxWidth),
      maxWidth: maxWidth,
      maxHeight: math.max(
        120,
        math.min(360, math.max(_above, _below(size))),
      ),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size child) {
    final openUp = _below(size) < child.height && _above > _below(size);
    final top = openUp
        ? anchor.top - _gap - child.height
        : anchor.bottom + _gap;
    final maxLeft = math.max(_edge, size.width - _edge - child.width);
    final maxTop = math.max(
      _edge,
      size.height - padding.bottom - _edge - child.height,
    );
    return Offset(
      anchor.left.clamp(_edge, maxLeft),
      top.clamp(_edge, maxTop),
    );
  }

  @override
  bool shouldRelayout(_MenuLayout old) =>
      old.anchor != anchor || old.padding != padding;
}

class _MenuPanel<T> extends StatelessWidget {
  const _MenuPanel({required this.options, required this.selected});

  final List<AppMenuOption<T>> options;
  final T? selected;

  @override
  Widget build(BuildContext context) {
    final dark = AppGlass.isDark(context);
    final radius = BorderRadius.circular(22);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? .28 : .12),
            blurRadius: 28,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Material(
        color: dark ? const Color(0xFF1E1B18) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: dark
                ? const Color(0xFF4A443F)
                : const Color(0xFF292D2B).withValues(alpha: .14),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(8),
          child: IntrinsicWidth(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final option in options)
                  _item(context, option, option.value == selected, dark),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _item(
    BuildContext context,
    AppMenuOption<T> option,
    bool active,
    bool dark,
  ) {
    final strong = dark ? const Color(0xFFF3EFE9) : const Color(0xFF292D2B);
    final quiet = dark ? const Color(0xFFA69F99) : const Color(0xFF5F6562);
    return Semantics(
      button: true,
      selected: active,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: Ink(
          decoration: ShapeDecoration(
            shape: const Pill75Border(),
            color: active ? _accent.withValues(alpha: .22) : null,
          ),
          child: InkWell(
            customBorder: const Pill75Border(),
            onTap: () => Navigator.pop(context, option),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        option.menuLabel ?? option.label,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: active
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: active ? strong : quiet,
                        ),
                      ),
                    ),
                    if (active) ...[
                      const SizedBox(width: 10),
                      const Icon(Icons.check, size: 16, color: _accent),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Settings row with the current choice in a pill; the whole row opens the menu.
class SelectTile<T> extends StatefulWidget {
  const SelectTile({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final T value;
  final List<AppMenuOption<T>> options;
  final ValueChanged<T>? onChanged;

  @override
  State<SelectTile<T>> createState() => _SelectTileState<T>();
}

class _SelectTileState<T> extends State<SelectTile<T>> {
  final _pill = GlobalKey();
  bool _open = false;

  Future<void> _choose() async {
    setState(() => _open = true);
    final choice = await showAppMenu<T>(
      _pill.currentContext!,
      options: widget.options,
      selected: widget.value,
    );
    if (!mounted) return;
    setState(() => _open = false);
    if (choice != null && choice.value != widget.value) {
      widget.onChanged?.call(choice.value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.options.firstWhere(
      (option) => option.value == widget.value,
    );
    return ListTile(
      leading: Icon(widget.icon),
      title: Text(widget.title),
      onTap: widget.onChanged == null ? null : _choose,
      trailing: DecoratedBox(
        key: _pill,
        decoration: ShapeDecoration(
          color: AppGlass.subtleSurface(context),
          shape: Pill75Border(
            side: BorderSide(
              color: _open
                  ? _accent.withValues(alpha: .6)
                  : AppGlass.dividerColor(context),
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                current.label,
                style: TextStyle(
                  color: AppGlass.textPrimary(context),
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 6),
              _Chevron(open: _open),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full-width pill that opens the same menu, for forms.
class SelectField<T> extends StatefulWidget {
  const SelectField({
    super.key,
    required this.placeholder,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String placeholder;
  final T? value;
  final List<AppMenuOption<T>> options;
  final ValueChanged<T>? onChanged;

  @override
  State<SelectField<T>> createState() => _SelectFieldState<T>();
}

class _SelectFieldState<T> extends State<SelectField<T>> {
  bool _open = false;

  Future<void> _choose() async {
    setState(() => _open = true);
    final choice = await showAppMenu<T>(
      context,
      options: widget.options,
      selected: widget.value,
    );
    if (!mounted) return;
    setState(() => _open = false);
    if (choice != null) widget.onChanged?.call(choice.value);
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.options
        .where((option) => option.value == widget.value)
        .firstOrNull;
    final enabled = widget.onChanged != null && widget.options.isNotEmpty;
    return Semantics(
      button: true,
      child: Material(
        color: AppGlass.subtleSurface(context),
        shape: Pill75Border(
          side: BorderSide(
            color: _open
                ? _accent.withValues(alpha: .6)
                : AppGlass.dividerColor(context),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? _choose : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    current?.label ?? widget.placeholder,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: current == null
                          ? AppGlass.textMuted(context)
                          : AppGlass.textPrimary(context),
                    ),
                  ),
                ),
                _Chevron(open: _open),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Chevron extends StatelessWidget {
  const _Chevron({required this.open});

  final bool open;

  @override
  Widget build(BuildContext context) => AnimatedRotation(
    turns: open ? .5 : 0,
    duration: const Duration(milliseconds: 200),
    child: Icon(
      Icons.keyboard_arrow_down,
      size: 18,
      color: open ? _accent : AppGlass.textMuted(context),
    ),
  );
}

class ThemeModeSetting extends StatelessWidget {
  const ThemeModeSetting({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final ThemeMode value;
  final ValueChanged<ThemeMode>? onChanged;

  @override
  Widget build(BuildContext context) => SelectTile<ThemeMode>(
    icon: Icons.palette_outlined,
    title: 'Görünüm',
    value: value,
    options: const [
      AppMenuOption(ThemeMode.system, 'Sistem'),
      AppMenuOption(ThemeMode.light, 'Aydınlık'),
      AppMenuOption(ThemeMode.dark, 'Koyu'),
    ],
    onChanged: onChanged,
  );
}

/// One text field inside its own pill, with optional help below it.
class PillField extends StatefulWidget {
  const PillField({
    super.key,
    required this.controller,
    required this.label,
    this.keyboardType,
    this.inputFormatters,
    this.maxLength,
    this.enabled = true,
    this.readOnly = false,
    this.help,
  });

  final TextEditingController controller;
  final String label;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final int? maxLength;
  final bool enabled;
  final bool readOnly;
  final String? help;

  @override
  State<PillField> createState() => _PillFieldState();
}

class _PillFieldState extends State<PillField> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_refresh);
  }

  void _refresh() => setState(() {});

  @override
  void dispose() {
    _focus
      ..removeListener(_refresh)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      DecoratedBox(
        decoration: ShapeDecoration(
          color: AppGlass.isDark(context)
              ? const Color(0xFF211F1D).withValues(alpha: .9)
              : Colors.white.withValues(alpha: .74),
          shape: Pill75Border(
            side: BorderSide(
              color: _focus.hasFocus
                  ? _accent.withValues(alpha: .7)
                  : AppGlass.dividerColor(context),
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 5),
          child: TextField(
            controller: widget.controller,
            focusNode: _focus,
            keyboardType: widget.keyboardType,
            inputFormatters: widget.inputFormatters,
            maxLength: widget.maxLength,
            enabled: widget.enabled,
            readOnly: widget.readOnly,
            decoration: InputDecoration(
              labelText: widget.label,
              floatingLabelStyle: TextStyle(
                color: AppGlass.textSecondary(context),
              ),
              border: InputBorder.none,
              counterText: '',
            ),
          ),
        ),
      ),
      if (widget.help != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
          child: Text(
            widget.help!,
            style: TextStyle(color: AppGlass.textMuted(context), fontSize: 11),
          ),
        ),
    ],
  );
}
