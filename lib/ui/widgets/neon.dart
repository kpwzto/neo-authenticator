import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';
import '../../l10n/l10n.dart';

enum NeonButtonKind { primary, ghost, text, danger }

class NeonButton extends StatefulWidget {
  const NeonButton({
    super.key,
    required this.label,
    this.onPressed,
    this.kind = NeonButtonKind.ghost,
    this.small = false,
    this.icon,
    this.color,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final NeonButtonKind kind;
  final bool small;
  final IconData? icon;
  final Color? color;
  final bool expand;

  @override
  State<NeonButton> createState() => _NeonButtonState();
}

class _NeonButtonState extends State<NeonButton> {
  bool _hover = false;
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    final enabled = widget.onPressed != null;
    final tone =
        widget.color ??
        switch (widget.kind) {
          NeonButtonKind.primary => neon.cyan,
          NeonButtonKind.danger => neon.danger,
          _ => neon.magenta,
        };
    final lit = enabled && (_hover || _down);
    final primary = widget.kind == NeonButtonKind.primary;
    final text = widget.kind == NeonButtonKind.text;

    final fg = !enabled
        ? neon.inkFaint
        : neon.glass && !text
        ? Colors.white
        : primary
        ? (neon.dark ? const Color(0xFF00161B) : Colors.white)
        : (text ? (lit ? tone : neon.inkSoft) : (lit ? tone : neon.ink));

    final label = Text(
      widget.label,
      textAlign: TextAlign.center,
      style: TextStyle(
        color: fg,
        fontSize: widget.small ? 12.5 : 13.5,
        fontWeight: FontWeight.w600,
        letterSpacing: text ? 0.2 : 0.6,
        shadows: text && lit ? neon.textGlow(tone, radius: 8) : null,
      ),
    );

    final content = Row(
      mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (widget.icon != null) ...[
          Icon(widget.icon, size: widget.small ? 14 : 16, color: fg),
          const SizedBox(width: 8),
        ],
        Flexible(child: label),
      ],
    );

    Widget body;
    if (text) {
      body = Padding(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4), child: content);
    } else if (neon.glass) {
      final danger = widget.kind == NeonButtonKind.danger;
      body = GlassBox(
        radius: widget.small ? 12 : 14,
        blur: 12,
        padding: EdgeInsets.symmetric(horizontal: widget.small ? 12 : 18, vertical: widget.small ? 7 : 11),
        fill: !enabled
            ? const Color(0x0FFFFFFF)
            : danger
            ? neon.danger.withValues(alpha: lit ? 0.34 : 0.24)
            : Color.fromRGBO(255, 255, 255, (primary ? 0.18 : 0.08) + (lit ? 0.08 : 0)),
        edge: Color.fromRGBO(255, 255, 255, !enabled ? 0.10 : (primary || lit ? 0.40 : 0.18)),
        child: content,
      );
    } else {
      body = AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: EdgeInsets.symmetric(horizontal: widget.small ? 12 : 18, vertical: widget.small ? 7 : 11),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(widget.small ? 9 : 12),
          gradient: primary && enabled
              ? LinearGradient(
                  colors: [tone, Color.lerp(tone, neon.violet, lit ? 0.55 : 0.35)!],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                )
              : null,
          color: primary
              ? (enabled ? null : neon.inkFaint.withValues(alpha: 0.18))
              : (lit ? tone.withValues(alpha: 0.10) : neon.panel.withValues(alpha: neon.dark ? 0.35 : 0.8)),
          border: Border.all(
            color: !enabled
                ? neon.inkFaint.withValues(alpha: 0.35)
                : primary
                ? tone.withValues(alpha: 0.9)
                : tone.withValues(alpha: lit ? 0.95 : 0.45),
            width: 1.2,
          ),
          boxShadow: enabled ? neon.glow(tone, radius: lit ? 22 : (primary ? 14 : 6), intensity: lit ? 1 : 0.55) : null,
        ),
        child: content,
      );
    }

    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTapDown: enabled ? (_) => setState(() => _down = true) : null,
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: widget.onPressed,
        child: AnimatedScale(
          scale: _down ? 0.97 : 1,
          duration: const Duration(milliseconds: 90),
          child: Semantics(button: true, enabled: enabled, child: body),
        ),
      ),
    );
  }
}

/// Label + text input with a glowing focus ring.
class NeonField extends StatefulWidget {
  const NeonField({
    super.key,
    required this.label,
    required this.controller,
    this.obscure = false,
    this.autofocus = false,
    this.hint,
    this.mono = false,
    this.maxLines = 1,
    this.onSubmitted,
    this.onChanged,
    this.keyboardType,
    this.inputFormatters,
    this.focusNode,
    this.textCapitalization = TextCapitalization.none,
    this.autofillHints,
  });

  final String label;
  final TextEditingController controller;
  final bool obscure;
  final bool autofocus;
  final String? hint;
  final bool mono;
  final int maxLines;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final FocusNode? focusNode;
  final TextCapitalization textCapitalization;
  final Iterable<String>? autofillHints;

  @override
  State<NeonField> createState() => _NeonFieldState();
}

class _NeonFieldState extends State<NeonField> {
  late final FocusNode _focus = widget.focusNode ?? FocusNode();
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  void _onFocus() => setState(() => _focused = _focus.hasFocus);

  @override
  void dispose() {
    _focus.removeListener(_onFocus);
    if (widget.focusNode == null) _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        NeonLabel(widget.label),
        const SizedBox(height: 7),
        AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          decoration: BoxDecoration(
            color: neon.field,
            borderRadius: BorderRadius.circular(neon.glass ? 12 : 11),
            border: Border.all(
              color: neon.glass
                  ? (_focused ? const Color(0xC0FFFFFF) : Neon.glassEdge)
                  : _focused
                  ? neon.cyan
                  : neon.cyan.withValues(alpha: neon.dark ? 0.22 : 0.35),
              width: neon.glass ? 1 : 1.2,
            ),
            boxShadow: _focused ? neon.glow(neon.cyan, radius: 16, intensity: 0.7) : null,
          ),
          child: TextField(
            controller: widget.controller,
            focusNode: _focus,
            autofocus: widget.autofocus,
            obscureText: widget.obscure,
            enableSuggestions: !widget.obscure && !widget.mono,
            autocorrect: false,
            maxLines: widget.obscure ? 1 : widget.maxLines,
            minLines: widget.maxLines > 1 ? widget.maxLines : null,
            onSubmitted: widget.onSubmitted,
            onChanged: widget.onChanged,
            keyboardType: widget.keyboardType,
            inputFormatters: widget.inputFormatters,
            textCapitalization: widget.textCapitalization,
            autofillHints: widget.autofillHints,
            cursorColor: neon.cyan,
            style: TextStyle(
              color: neon.ink,
              fontSize: 14,
              fontFamily: widget.mono ? monoFont : null,
              fontFamilyFallback: widget.mono ? monoFallback : null,
              letterSpacing: widget.mono ? 1.2 : 0,
            ),
            decoration: InputDecoration(
              isDense: true,
              border: InputBorder.none,
              hintText: widget.hint,
              hintStyle: TextStyle(color: neon.inkFaint, fontFamily: widget.mono ? monoFont : null),
              contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
            ),
          ),
        ),
      ],
    );
  }
}

class NeonLabel extends StatelessWidget {
  const NeonLabel(this.text, {super.key, this.color});
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    return Text(
      text.toUpperCase(),
      style: TextStyle(color: color ?? neon.inkDim, fontSize: 10.5, letterSpacing: 1.8, fontWeight: FontWeight.w700),
    );
  }
}

class Eyebrow extends StatelessWidget {
  const Eyebrow(this.text, {super.key, this.color});
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    final tone = color ?? neon.magenta;
    final label = neon.glass ? const Color(0xE6FFFFFF) : tone;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 18,
          height: 2,
          decoration: BoxDecoration(color: tone, boxShadow: neon.glow(tone, radius: 6)),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            text.toUpperCase(),
            style: TextStyle(
              color: label,
              fontSize: 10.5,
              letterSpacing: 2.4,
              fontWeight: FontWeight.w700,
              shadows: neon.textGlow(tone, radius: 8, intensity: 0.6),
            ),
          ),
        ),
      ],
    );
  }
}

class HintText extends StatelessWidget {
  const HintText(this.text, {super.key, this.error = false, this.center = false});
  final String text;
  final bool error;
  final bool center;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    return Text(
      text,
      textAlign: center ? TextAlign.center : TextAlign.start,
      style: TextStyle(
        color: error ? neon.danger : neon.inkDim,
        fontSize: 12.5,
        height: 1.45,
        shadows: error ? neon.textGlow(neon.danger, radius: 8, intensity: 0.45) : null,
      ),
    );
  }
}

/// On/off tube switch.
class NeonSwitch extends StatelessWidget {
  const NeonSwitch({super.key, required this.value, required this.onChanged, required this.label});
  final bool value;
  final ValueChanged<bool> onChanged;
  final String label;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => onChanged(!value),
        behavior: HitTestBehavior.opaque,
        child: Semantics(
          toggled: value,
          label: label,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(label, style: TextStyle(color: neon.inkSoft, fontSize: 13)),
                ),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 40,
                  height: 22,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    color: neon.glass
                        ? (value ? const Color(0xFF4F63C2) : neon.field)
                        : (value ? neon.lime.withValues(alpha: 0.18) : neon.field),
                    border: Border.all(
                      color: neon.glass
                          ? (value ? const Color(0x99FFFFFF) : Neon.glassEdge)
                          : (value ? neon.lime : neon.inkFaint),
                      width: neon.glass ? 1 : 1.2,
                    ),
                    boxShadow: value ? neon.glow(neon.lime, radius: 12, intensity: 0.7) : null,
                  ),
                  child: AnimatedAlign(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutBack,
                    alignment: value ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: neon.glass ? (value ? Colors.white : neon.inkDim) : (value ? neon.lime : neon.inkDim),
                        boxShadow: value ? neon.glow(neon.lime, radius: 8) : null,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Segmented choice used for selects (type, algorithm, digits) and the theme switch.
class NeonSegmented<T> extends StatelessWidget {
  const NeonSegmented({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.color,
    this.dense = false,
  });

  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;
  final Color? color;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    final tone = neon.glass ? Colors.white : (color ?? neon.cyan);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: neon.field,
        borderRadius: BorderRadius.circular(neon.glass ? 14 : 11),
        border: Border.all(color: neon.glass ? Neon.glassEdge : tone.withValues(alpha: 0.25), width: 1.1),
      ),
      child: Row(
        children: [
          for (final (option, label) in options)
            Expanded(
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: () => onChanged(option),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: EdgeInsets.symmetric(vertical: dense ? 6 : 8, horizontal: 6),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(neon.glass ? 11 : 8),
                      color: option == value ? tone.withValues(alpha: neon.glass ? 0.24 : 0.16) : Colors.transparent,
                      border: Border.all(
                        color: option == value ? tone.withValues(alpha: neon.glass ? 0.55 : 1) : Colors.transparent,
                        width: 1.1,
                      ),
                      boxShadow: option == value ? neon.glow(tone, radius: 10, intensity: 0.6) : null,
                    ),
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: dense ? 11.5 : 12.5,
                        fontWeight: FontWeight.w600,
                        color: option == value ? tone : neon.inkDim,
                        shadows: option == value ? neon.textGlow(tone, radius: 8, intensity: 0.6) : null,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Glass panel with a neon edge.
class NeonPanel extends StatelessWidget {
  const NeonPanel({
    super.key,
    required this.child,
    this.color,
    this.padding = const EdgeInsets.all(20),
    this.radius = 18,
    this.glow = 0.5,
  });

  final Widget child;
  final Color? color;
  final EdgeInsets padding;
  final double radius;
  final double glow;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    if (neon.glass) return GlassBox(padding: padding, child: child);
    final tone = color ?? neon.cyan;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: neon.dark
              ? [neon.panel.withValues(alpha: 0.92), neon.bgDeep.withValues(alpha: 0.92)]
              : [neon.panel, neon.panel.withValues(alpha: 0.94)],
        ),
        border: Border.all(color: tone.withValues(alpha: neon.dark ? 0.45 : 0.4), width: 1.2),
        boxShadow: glow > 0 ? neon.glow(tone, radius: 26, intensity: glow) : null,
      ),
      child: child,
    );
  }
}

/// Night-city backdrop: deep gradient, perspective grid, two light blooms.
class NeonBackdrop extends StatelessWidget {
  const NeonBackdrop({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [neon.bg, neon.bgDeep],
        ),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: RepaintBoundary(child: CustomPaint(painter: neon.glass ? const _BlobPainter() : _GridPainter(neon))),
          ),
          child,
        ],
      ),
    );
  }
}

/// Large soft colour blobs behind the glass: plum, night blue, dark amber on near-black.
class _BlobPainter extends CustomPainter {
  const _BlobPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final unit = math.min(size.width, size.height * 0.75);
    void blob(Offset center, double radius, Color color, double alpha) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..color = color.withValues(alpha: alpha)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 0.28),
      );
    }

    // The dark base stays visible between them.
    blob(Offset(size.width * 0.12, size.height * 0.14), unit * 0.40, Neon.blobPlum, 0.9);
    blob(Offset(size.width * 0.95, size.height * 0.46), unit * 0.42, Neon.blobNight, 0.9);
    blob(Offset(size.width * 0.16, size.height * 0.84), unit * 0.36, Neon.blobAmber, 0.9);
  }

  @override
  bool shouldRepaint(covariant _BlobPainter oldDelegate) => false;
}

/// Frosted glass: blurs what is behind it, white 8 % fill, 1px white edge, 20px corners.
class GlassBox extends StatelessWidget {
  const GlassBox({
    super.key,
    required this.child,
    this.radius = 20,
    this.padding,
    this.blur = 16,
    this.fill = Neon.glassFill,
    this.edge = Neon.glassEdge,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final double blur;
  final Color fill;
  final Color edge;

  @override
  Widget build(BuildContext context) {
    final shape = BorderRadius.circular(radius);
    return ClipRRect(
      borderRadius: shape,
      child: BackdropFilter.grouped(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: padding,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: shape,
            border: Border.all(color: edge, width: 1),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Card surface: neon edge and bloom, or frosted glass.
class NeonSurface extends StatelessWidget {
  const NeonSurface({
    super.key,
    required this.tone,
    required this.child,
    this.padding,
    this.lit = false,
    this.edgeAlpha = 0.4,
  });

  final Color tone;
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final bool lit;
  final double edgeAlpha;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    if (neon.glass) {
      return GlassBox(
        padding: padding,
        fill: lit ? const Color(0x1FFFFFFF) : Neon.glassFill,
        edge: lit ? const Color(0x5CFFFFFF) : Neon.glassEdge,
        child: child,
      );
    }
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: neon.panel.withValues(alpha: neon.dark ? 0.72 : 0.92),
        border: Border.all(color: tone.withValues(alpha: lit ? 0.9 : edgeAlpha), width: 1.2),
        boxShadow: neon.glow(tone, radius: lit ? 24 : 12, intensity: lit ? 0.75 : 0.35),
      ),
      child: child,
    );
  }
}

class _GridPainter extends CustomPainter {
  _GridPainter(this.neon);
  final Neon neon;

  @override
  void paint(Canvas canvas, Size size) {
    // Blooms.
    void bloom(Offset center, double radius, Color color, double alpha) {
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: alpha),
            color.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, paint);
    }

    final k = neon.dark ? 1.0 : 0.55;
    bloom(Offset(size.width * 0.85, -size.height * 0.05), size.width * 0.55, neon.magenta, 0.16 * k);
    bloom(Offset(size.width * 0.05, size.height * 1.05), size.width * 0.6, neon.cyan, 0.12 * k);

    // Floor grid in perspective, lower third.
    final horizon = size.height * 0.62;
    final line = Paint()
      ..color = neon.grid
      ..strokeWidth = 1;
    final vanishing = Offset(size.width * 0.5, horizon);
    for (var i = -12; i <= 12; i++) {
      final x = size.width * 0.5 + i * size.width * 0.12;
      canvas.drawLine(vanishing, Offset(x, size.height), line);
    }
    var y = horizon;
    var step = 6.0;
    while (y < size.height) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
      step *= 1.32;
      y += step;
    }
    // Fade grid out near the horizon.
    final fade = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [neon.bgDeep, neon.bgDeep.withValues(alpha: 0)],
      ).createShader(Rect.fromLTWH(0, horizon - 2, size.width, size.height * 0.18));
    canvas.drawRect(Rect.fromLTWH(0, horizon - 2, size.width, size.height * 0.18), fade);
  }

  @override
  bool shouldRepaint(covariant _GridPainter oldDelegate) => oldDelegate.neon != neon;
}

/// Circular countdown tube.
class TimerRing extends StatelessWidget {
  const TimerRing({super.key, required this.progress, this.size = 168, this.low = false, this.child});

  /// Elapsed fraction of the period, 0..1.
  final double progress;
  final double size;
  final bool low;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _RingPainter(neon, progress, low),
        child: Center(child: child),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.neon, this.progress, this.low);
  final Neon neon;
  final double progress;
  final bool low;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = math.max(6.0, size.width * 0.045);
    final center = size.center(Offset.zero);
    final radius = (size.width - stroke) / 2 - 6;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final tone = low ? neon.magenta : neon.cyan;

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = tone.withValues(alpha: 0.12),
    );
    // Tick marks.
    final tick = Paint()
      ..color = tone.withValues(alpha: 0.35)
      ..strokeWidth = 1.2;
    for (var i = 0; i < 60; i++) {
      final a = i / 60 * 2 * math.pi;
      final inner = radius - stroke * (i % 5 == 0 ? 1.7 : 1.25);
      final outer = radius - stroke * 0.85;
      canvas.drawLine(
        center + Offset(math.cos(a), math.sin(a)) * inner,
        center + Offset(math.cos(a), math.sin(a)) * outer,
        tick,
      );
    }

    final sweep = (1 - progress) * 2 * math.pi;
    if (sweep <= 0) return;
    final glowPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke * 2.2
      ..strokeCap = StrokeCap.round
      ..color = tone.withValues(alpha: 0.35 * neon.glowStrength)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);
    canvas.drawArc(rect, -math.pi / 2, sweep, false, glowPaint);
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(
        startAngle: 0,
        endAngle: 2 * math.pi,
        colors: low ? [neon.amber, neon.magenta, neon.amber] : [neon.violet, neon.cyan, neon.violet],
        transform: const GradientRotation(-math.pi / 2),
      ).createShader(rect);
    canvas.drawArc(rect, -math.pi / 2, sweep, false, arc);
    final core = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke * 0.3
      ..strokeCap = StrokeCap.round
      ..color = Colors.white.withValues(alpha: neon.dark ? 0.75 : 0.5);
    canvas.drawArc(rect, -math.pi / 2, sweep, false, core);
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) => old.progress != progress || old.low != low || old.neon != neon;
}

/// Logo: a ring segment with a stylized "A" drawn as neon tubes.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 34});
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: CustomPaint(painter: _BrandPainter(context.neon)),
  );
}

class _BrandPainter extends CustomPainter {
  _BrandPainter(this.neon);
  final Neon neon;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 64;
    canvas.scale(s);
    void tube(Path path, Color color, double width) {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width * 2.4
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = color.withValues(alpha: 0.45 * neon.glowStrength)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = color,
      );
    }

    final ring = Path()..addArc(Rect.fromCircle(center: const Offset(32, 32), radius: 24), -80 * math.pi / 180, 4.67);
    tube(ring, neon.cyan, 3.5);
    final a = Path()
      ..moveTo(22, 46)
      ..lineTo(32, 16)
      ..lineTo(42, 46);
    tube(a, neon.magenta, 3.4);
    tube(
      Path()
        ..moveTo(25.2, 36.5)
        ..lineTo(38.8, 36.5),
      neon.cyan,
      3.2,
    );
  }

  @override
  bool shouldRepaint(covariant _BrandPainter old) => old.neon != neon;
}

class Brand extends StatelessWidget {
  const Brand({super.key, this.size = 30});
  final double size;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        BrandMark(size: size + 8),
        const SizedBox(width: 10),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: 'AUTHEN',
                style: TextStyle(color: neon.ink, shadows: neon.textGlow(neon.cyan, radius: 14, intensity: 0.7)),
              ),
              TextSpan(
                text: 'TICATOR',
                style: TextStyle(color: neon.magenta, shadows: neon.textGlow(neon.magenta, radius: 14)),
              ),
            ],
          ),
          style: TextStyle(
            fontFamily: displayFont,
            fontSize: size * 0.82,
            fontWeight: FontWeight.w700,
            letterSpacing: size * 0.07,
          ),
        ),
      ],
    );
  }
}

class ThemeSwitch extends StatelessWidget {
  const ThemeSwitch({super.key, required this.value, required this.onChanged});
  final ThemeChoice value;
  final ValueChanged<ThemeChoice> onChanged;

  @override
  Widget build(BuildContext context) {
    return NeonSegmented<ThemeChoice>(
      value: value,
      dense: true,
      color: context.neon.violet,
      options: [(ThemeChoice.light, tr('Sáng')), (ThemeChoice.dark, tr('Tối')), (ThemeChoice.system, tr('Hệ thống'))],
      onChanged: onChanged,
    );
  }
}

/// "Giao diện": Neon or frosted glass, each with a small preview.
class SkinPicker extends StatelessWidget {
  const SkinPicker({super.key, required this.value, required this.onChanged});
  final Skin value;
  final ValueChanged<Skin> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _SkinTile(skin: Skin.neon, label: 'Neon', selected: value == Skin.neon, onTap: onChanged),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _SkinTile(skin: Skin.glass, label: tr('Kính mờ'), selected: value == Skin.glass, onTap: onChanged),
        ),
      ],
    );
  }
}

class _SkinTile extends StatelessWidget {
  const _SkinTile({required this.skin, required this.label, required this.selected, required this.onTap});
  final Skin skin;
  final String label;
  final bool selected;
  final ValueChanged<Skin> onTap;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    final accent = neon.glass ? Colors.white : neon.cyan;
    return Semantics(
      button: true,
      selected: selected,
      label: tr('Giao diện {0}', [label]),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () => onTap(skin),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected ? accent.withValues(alpha: 0.9) : neon.inkFaint.withValues(alpha: 0.35),
                width: selected ? 1.6 : 1,
              ),
              color: selected ? accent.withValues(alpha: 0.10) : null,
            ),
            child: Column(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(11),
                  child: SizedBox(height: 74, width: double.infinity, child: _SkinPreview(skin)),
                ),
                const SizedBox(height: 7),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (selected) ...[
                      Icon(Icons.check_circle_rounded, size: 15, color: accent),
                      const SizedBox(width: 5),
                    ],
                    Text(
                      label,
                      style: TextStyle(
                        color: selected ? neon.ink : neon.inkDim,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A tiny drawing of each look, independent of the one in use.
class _SkinPreview extends StatelessWidget {
  const _SkinPreview(this.skin);
  final Skin skin;

  @override
  Widget build(BuildContext context) {
    if (skin == Skin.glass) {
      return Stack(
        fit: StackFit.expand,
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF0E0C1F), Color(0xFF090814)],
              ),
            ),
          ),
          const CustomPaint(painter: _BlobPainter()),
          Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
                child: Container(
                  width: 74,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Neon.glassFill,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: Neon.glassEdge),
                  ),
                  child: const Text(
                    '482 915',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      color: Colors.white,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }
    const night = Neon.night;
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [night.bg, night.bgDeep],
            ),
          ),
        ),
        CustomPaint(painter: _GridPainter(night)),
        Center(
          child: Container(
            width: 74,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: night.panel,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: night.cyan, width: 1.1),
              boxShadow: night.glow(night.cyan, radius: 12, intensity: 0.8),
            ),
            child: Text(
              '482 915',
              style: TextStyle(
                color: night.ink,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                shadows: night.textGlow(night.cyan, radius: 8, intensity: 0.7),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
