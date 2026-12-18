import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import 'theme.dart';

/// The K53 Guru cartoon with the "K53 GURU" number-plate tag.
class GuruPortrait extends StatelessWidget {
  const GuruPortrait({super.key, this.size = 96});
  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
        'assets/brand/k53-guru-logo.png',
        width: size,
        height: size,
        semanticLabel: 'The K53 Guru',
      );
}

/// Yellow road-sign diamond with "K53" and a red GURU tag.
class K53Logo extends StatelessWidget {
  const K53Logo({super.key, this.size = 44});
  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
        'assets/brand/k53-guru-logo.png',
        width: size,
        height: size,
        semanticLabel: 'K53 Guru logo',
      );
}

/// White card with thick outline and hard shadow. Becomes a button if [onTap] is set.
class K53Card extends StatelessWidget {
  const K53Card({
    super.key,
    required this.child,
    this.onTap,
    this.color = K53Colors.white,
    this.padding = const EdgeInsets.all(14),
    this.radius = K53Style.radius,
    this.semanticLabel,
  });

  final Widget child;
  final VoidCallback? onTap;
  final Color color;
  final EdgeInsets padding;
  final double radius;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final body = Container(
      decoration: K53Style.card(color: color, radius: radius),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(radius),
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
    return Semantics(
      button: onTap != null,
      label: semanticLabel,
      container: true,
      child: body,
    );
  }
}

/// Big chunky button in Bebas Neue.
class K53Button extends StatelessWidget {
  const K53Button({
    super.key,
    required this.label,
    required this.onPressed,
    this.background = K53Colors.ink,
    this.foreground = K53Colors.yellow,
    this.shadow = K53Colors.yellow,
    this.busy = false,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final Color background;
  final Color foreground;
  final Color shadow;
  final bool busy;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      child: Opacity(
        opacity: enabled ? 1 : 0.6,
        child: Container(
          height: 56,
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: K53Colors.ink, width: K53Style.border),
            boxShadow: K53Style.shadow(shadow),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: enabled ? onPressed : null,
              child: Center(
                child: busy
                    ? SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 3, color: foreground),
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (icon != null) ...[
                            Icon(icon, color: foreground),
                            const SizedBox(width: 8),
                          ],
                          Text(label.toUpperCase(),
                              style: K53Style.display(24, color: foreground)),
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

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.action, this.onAction});
  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(text.toUpperCase(), style: K53Style.display(24)),
              ),
            ),
            if (action != null)
              TextButton(
                onPressed: onAction,
                child: Text(action!,
                    style: const TextStyle(fontWeight: FontWeight.w800, color: K53Colors.ink)),
              ),
          ],
        ),
      );
}

/// Outlined progress bar. Colour shows status but the label carries the meaning.
class K53Progress extends StatelessWidget {
  const K53Progress(this.value, {super.key, this.height = 10, this.label});
  final double value;
  final double height;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final v = value.clamp(0.0, 1.0);
    final color = v >= 0.8
        ? K53Colors.green
        : v >= 0.5
            ? K53Colors.yellow
            : K53Colors.red;
    return Semantics(
      label: label,
      value: '${(v * 100).round()} percent',
      child: Container(
        height: height,
        decoration: BoxDecoration(
          border: Border.all(color: K53Colors.ink, width: 2),
          borderRadius: BorderRadius.circular(6),
        ),
        clipBehavior: Clip.antiAlias,
        child: Align(
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: v,
            heightFactor: 1,
            child: ColoredBox(color: color),
          ),
        ),
      ),
    );
  }
}

/// Small black pill label, like "FREE" or "NEW".
class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.color = K53Colors.ink, this.textColor = K53Colors.yellow});
  final String text;
  final Color color;
  final Color textColor;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(6)),
        child: Text(text,
            style: TextStyle(
                fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1.2, color: textColor)),
      );
}

/// Renders an AsyncValue with consistent loading and error states.
class AsyncBody<T> extends StatelessWidget {
  const AsyncBody({super.key, required this.value, required this.data});
  final AsyncValue<T> value;
  final Widget Function(T data) data;

  @override
  Widget build(BuildContext context) => value.when(
        data: data,
        loading: () => const Center(
          child: Padding(
            padding: EdgeInsets.all(32),
            child: CircularProgressIndicator(color: K53Colors.ink),
          ),
        ),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('Something went wrong. Pull down to try again.\n$e',
                textAlign: TextAlign.center),
          ),
        ),
      );
}

/// Simple top bar with a square back button, matching the designs.
class K53TopBar extends StatelessWidget implements PreferredSizeWidget {
  const K53TopBar({super.key, required this.title, this.subtitle, this.actions = const []});
  final String title;
  final String? subtitle;
  final List<Widget> actions;

  @override
  Size get preferredSize => const Size.fromHeight(72);

  @override
  Widget build(BuildContext context) => SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: Row(
            children: [
              if (context.canPop())
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: SquareIconButton(
                    icon: Icons.chevron_left,
                    label: 'Back',
                    onTap: () => context.pop(),
                  ),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(title.toUpperCase(),
                          style: K53Style.display(32), overflow: TextOverflow.ellipsis),
                    ),
                    if (subtitle != null)
                      Text(subtitle!,
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w700, color: K53Colors.muted)),
                  ],
                ),
              ),
              ...actions,
            ],
          ),
        ),
      );
}

class SquareIconButton extends StatelessWidget {
  const SquareIconButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.color = K53Colors.white,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: K53Colors.ink, width: K53Style.border),
            ),
            child: Icon(icon, color: K53Colors.ink, size: 26),
          ),
        ),
      );
}

void showSnack(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Wraps a provider read for widgets that only need the ref.
typedef RefBuilder = Widget Function(BuildContext context, WidgetRef ref);

/// Shows a sign, diagram or photo from any of the places we keep them:
/// `asset:signs/stop.svg` (bundled), `data:` (just picked, preview builds) or a web URL.
class K53Image extends StatelessWidget {
  const K53Image(this.src, {super.key, this.height = 120, this.label});
  final String src;
  final double height;
  final String? label;

  @override
  Widget build(BuildContext context) {
    if (src.startsWith('asset:')) {
      final path = 'assets/${src.substring(6)}';
      return path.endsWith('.svg')
          ? SvgPicture.asset(path, height: height, semanticsLabel: label)
          : Image.asset(path, height: height, semanticLabel: label);
    }
    if (src.startsWith('data:')) {
      final bytes = UriData.parse(src).contentAsBytes();
      return Image.memory(bytes, height: height, semanticLabel: label);
    }
    return Image.network(
      src,
      height: height,
      semanticLabel: label,
      errorBuilder: (_, __, ___) => Icon(Icons.broken_image, size: height * 0.5),
    );
  }
}
