import 'package:flutter/material.dart';

import '../platform.dart';
import '../theme.dart';
import 'neon.dart';
import '../../l10n/l10n.dart';

/// Opens a modal over a neon veil. Escape or a click outside closes it.
Future<T?> showNeonDialog<T>(BuildContext context, WidgetBuilder builder) {
  final neon = context.neon;
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: tr('Đóng'),
    barrierColor: neon.veil,
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (context, _, _) => builder(context),
    transitionBuilder: (context, animation, _, child) {
      final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(scale: Tween(begin: 0.96, end: 1.0).animate(curved), child: child),
      );
    },
  );
}

class DialogShell extends StatelessWidget {
  const DialogShell({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.eyebrow,
    this.color,
    this.width = 520,
    this.onClose,
  });

  final String title;
  final String? subtitle;
  final String? eyebrow;
  final Widget child;
  final Color? color;
  final double width;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    final tone = color ?? neon.cyan;
    // Phones: tighter margins, clear of the notch, and lifted above the keyboard.
    final margin = isMobile ? 12.0 : 24.0;
    final safe = MediaQuery.paddingOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final outer = EdgeInsets.fromLTRB(
      margin,
      margin + safe.top,
      margin,
      margin + (keyboard > safe.bottom ? keyboard : safe.bottom),
    );
    return AnimatedPadding(
      duration: const Duration(milliseconds: 120),
      padding: outer,
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: width,
            maxHeight: (MediaQuery.sizeOf(context).height - outer.vertical).clamp(160, double.infinity),
          ),
          child: Material(
            // Solid under the translucent panel so the screen behind does not show through.
            color: neon.glass ? neon.bgDeep.withValues(alpha: 0.45) : neon.bgDeep,
            borderRadius: BorderRadius.circular(20),
            child: NeonPanel(
              color: tone,
              glow: 0.9,
              padding: EdgeInsets.zero,
              radius: 20,
              child: SingleChildScrollView(
                padding: isMobile
                    ? const EdgeInsets.fromLTRB(20, 18, 20, 22)
                    : const EdgeInsets.fromLTRB(26, 22, 26, 26),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Eyebrow(eyebrow ?? tr('Bản sao'), color: tone),
                              const SizedBox(height: 8),
                              Text(
                                title,
                                style: TextStyle(
                                  fontFamily: displayFont,
                                  fontSize: 26,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.6,
                                  color: neon.ink,
                                  shadows: neon.textGlow(tone, radius: 16, intensity: 0.55),
                                ),
                              ),
                              if (subtitle != null) ...[const SizedBox(height: 6), HintText(subtitle!)],
                            ],
                          ),
                        ),
                        NeonButton(
                          label: tr('Đóng'),
                          kind: NeonButtonKind.text,
                          onPressed: onClose ?? () => Navigator.of(context).maybePop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    child,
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

/// Buttons laid out in a wrapping row.
class RowActions extends StatelessWidget {
  const RowActions({super.key, required this.children, this.end = true});
  final List<Widget> children;
  final bool end;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: end ? WrapAlignment.end : WrapAlignment.start,
      spacing: 10,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: children,
    );
  }
}

class Gap extends StatelessWidget {
  const Gap([this.size = 14, Key? key]) : super(key: key);
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(height: size, width: size);
}
