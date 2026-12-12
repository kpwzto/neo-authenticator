import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/otp.dart';
import '../theme.dart';
import 'dialog_shell.dart';
import 'neon.dart';
import '../../l10n/l10n.dart';

List<String> _splitCode(String code) {
  if (code.length <= 4) return [code];
  final mid = (code.length / 2).ceil();
  return [code.substring(0, mid), code.substring(mid)];
}

/// Rotates through the tube colors so every card has its own sign.
Color accentFor(Neon neon, int index) {
  final colors = [neon.cyan, neon.magenta, neon.lime, neon.violet, neon.amber];
  return colors[(index - 1) % colors.length];
}

class AccountCard extends StatefulWidget {
  const AccountCard({
    super.key,
    required this.account,
    required this.index,
    required this.now,
    required this.hideCodes,
    required this.onCopy,
    required this.onTogglePin,
    required this.onEdit,
    required this.onDelete,
    required this.onIncrement,
    this.compact = false,
  });

  final Account account;
  final int index;
  final int now;
  final bool hideCodes;
  final ValueChanged<String> onCopy;
  final VoidCallback onTogglePin;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onIncrement;

  /// Phone layout: the whole card copies, and pin / edit / delete move into a sheet
  /// (the ⋯ button or a long press) so the code keeps the full width.
  final bool compact;

  @override
  State<AccountCard> createState() => _AccountCardState();
}

class _AccountCardState extends State<AccountCard> {
  String? _lastCode;
  bool _shown = false;
  bool _fresh = false;
  bool _confirming = false;
  bool _hover = false;
  Timer? _freshTimer;
  Timer? _confirmTimer;

  @override
  void dispose() {
    _freshTimer?.cancel();
    _confirmTimer?.cancel();
    super.dispose();
  }

  void _codeChanged() {
    _shown = false;
    _fresh = true;
    _freshTimer?.cancel();
    _freshTimer = Timer(const Duration(milliseconds: 450), () {
      if (mounted) setState(() => _fresh = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    final account = widget.account;
    final code = tryGenerate(account, widget.now);
    if (code != _lastCode) {
      _lastCode = code;
      _codeChanged();
    }
    final left = secondsLeft(account.period, widget.now);
    final hidden = widget.hideCodes && !_shown;
    final expiring = account.type == OtpType.totp && left <= 5;
    final tone = account.isPinned ? neon.amber : accentFor(neon, widget.index);
    final codeTone = expiring ? neon.magenta : tone;
    // Glass skin: white digits; the accent stays on the issuer and the meter.
    final digitTone = neon.glass && !expiring ? neon.ink : codeTone;
    final parts = code == null ? ['——'] : _splitCode(hidden ? '••••••••'.substring(0, account.digits) : code);
    final VoidCallback? onCode = code == null
        ? null
        : () {
            if (hidden) {
              setState(() => _shown = true);
              return;
            }
            widget.onCopy(code);
          };

    if (widget.compact) {
      return _compact(neon, account, parts, tone, codeTone, digitTone, hidden, left, onCode);
    }

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: NeonSurface(
        tone: tone,
        lit: _hover,
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              width: 34,
              child: Text(
                twoDigits(widget.index),
                style: TextStyle(
                  fontFamily: monoFont,
                  fontFamilyFallback: monoFallback,
                  color: tone.withValues(alpha: 0.75),
                  fontSize: 13,
                  shadows: neon.textGlow(tone, radius: 8, intensity: 0.5),
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (account.isPinned) ...[
                        Icon(
                          Icons.push_pin,
                          size: 13,
                          color: neon.amber,
                          shadows: neon.textGlow(neon.amber, radius: 8),
                        ),
                        const SizedBox(width: 5),
                      ],
                      Flexible(
                        child: Text(
                          (account.issuer.isEmpty ? tr('Tài khoản') : account.issuer).toUpperCase(),
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: tone,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 2,
                            shadows: neon.textGlow(tone, radius: 8, intensity: 0.55),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    account.label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: neon.inkDim, fontSize: 13),
                  ),
                  const SizedBox(height: 6),
                  _CodeButton(parts: parts, color: digitTone, fresh: _fresh, hidden: hidden, onTap: onCode),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (account.type == OtpType.totp)
                  _Meter(left: left, fraction: 1 - elapsedFraction(account.period, widget.now), color: codeTone)
                else
                  NeonButton(label: tr('Mã kế'), small: true, onPressed: widget.onIncrement, color: tone),
                const SizedBox(height: 10),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    NeonButton(
                      label: account.isPinned ? tr('Bỏ ghim') : tr('Ghim'),
                      kind: NeonButtonKind.text,
                      color: neon.amber,
                      onPressed: widget.onTogglePin,
                    ),
                    const SizedBox(width: 8),
                    NeonButton(label: tr('Sửa'), kind: NeonButtonKind.text, color: neon.cyan, onPressed: widget.onEdit),
                    const SizedBox(width: 8),
                    NeonButton(
                      label: _confirming ? tr('Xác nhận xóa') : tr('Xóa'),
                      kind: NeonButtonKind.text,
                      color: neon.danger,
                      onPressed: () {
                        if (!_confirming) {
                          setState(() => _confirming = true);
                          _confirmTimer?.cancel();
                          _confirmTimer = Timer(const Duration(seconds: 4), () {
                            if (mounted) setState(() => _confirming = false);
                          });
                          return;
                        }
                        widget.onDelete();
                      },
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _compact(
    Neon neon,
    Account account,
    List<String> parts,
    Color tone,
    Color codeTone,
    Color digitTone,
    bool hidden,
    int left,
    VoidCallback? onCode,
  ) {
    return Semantics(
      button: true,
      label: '${account.issuer.isEmpty ? 'Tài khoản' : account.issuer} ${account.label}',
      hint: hidden ? tr('Chạm để hiện mã') : tr('Chạm để chép mã'),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onCode,
        onLongPress: () => _showActions(context, account),
        child: NeonSurface(
          tone: tone,
          edgeAlpha: 0.45,
          padding: const EdgeInsets.fromLTRB(14, 14, 6, 14),
          child: Row(
            children: [
              SizedBox(
                width: 26,
                child: Text(
                  twoDigits(widget.index),
                  style: TextStyle(
                    fontFamily: monoFont,
                    fontFamilyFallback: monoFallback,
                    color: tone.withValues(alpha: 0.75),
                    fontSize: 12,
                    shadows: neon.textGlow(tone, radius: 8, intensity: 0.5),
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (account.isPinned) ...[
                          Icon(
                            Icons.push_pin,
                            size: 12,
                            color: neon.amber,
                            shadows: neon.textGlow(neon.amber, radius: 8),
                          ),
                          const SizedBox(width: 4),
                        ],
                        Flexible(
                          child: Text(
                            (account.issuer.isEmpty ? tr('Tài khoản') : account.issuer).toUpperCase(),
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: tone,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.8,
                              shadows: neon.textGlow(tone, radius: 8, intensity: 0.55),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      account.label,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: neon.inkDim, fontSize: 12.5),
                    ),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: _CodeButton(
                        parts: parts,
                        color: digitTone,
                        fresh: _fresh,
                        hidden: hidden,
                        onTap: onCode,
                        size: 32,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (account.type == OtpType.totp)
                    _Meter(
                      left: left,
                      fraction: 1 - elapsedFraction(account.period, widget.now),
                      color: codeTone,
                      width: 54,
                    )
                  else
                    NeonButton(label: tr('Mã kế'), small: true, onPressed: widget.onIncrement, color: tone),
                  const SizedBox(height: 6),
                  IconButton(
                    tooltip: tr('Tùy chọn'),
                    onPressed: () => _showActions(context, account),
                    icon: Icon(Icons.more_horiz_rounded, color: neon.inkSoft),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showActions(BuildContext context, Account account) {
    HapticFeedback.selectionClick();
    final neon = context.neon;
    return showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      barrierColor: neon.veil,
      builder: (sheet) => _ActionSheet(
        account: account,
        onTogglePin: () {
          Navigator.of(sheet).pop();
          widget.onTogglePin();
        },
        onEdit: () {
          Navigator.of(sheet).pop();
          widget.onEdit();
        },
        onDelete: () {
          Navigator.of(sheet).pop();
          widget.onDelete();
        },
      ),
    );
  }
}

class _ActionSheet extends StatefulWidget {
  const _ActionSheet({required this.account, required this.onTogglePin, required this.onEdit, required this.onDelete});
  final Account account;
  final VoidCallback onTogglePin;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  State<_ActionSheet> createState() => _ActionSheetState();
}

class _ActionSheetState extends State<_ActionSheet> {
  bool _confirming = false;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    final account = widget.account;
    final tone = _confirming ? neon.danger : neon.cyan;
    return SafeArea(
      minimum: const EdgeInsets.all(12),
      child: NeonPanel(
        color: tone,
        glow: 0.9,
        radius: 20,
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Eyebrow(account.issuer.isEmpty ? tr('Tài khoản') : account.issuer, color: tone),
            const Gap(6),
            Text(
              account.label.isEmpty ? tr('Không tên') : account.label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontFamily: displayFont, fontSize: 22, fontWeight: FontWeight.w700, color: neon.ink),
            ),
            const Gap(16),
            if (_confirming) ...[
              HintText(
                tr(
                  'Xóa tài khoản này khỏi két? Mã sẽ không còn trên máy này và các máy đồng bộ cùng Google Drive. Hãy chắc rằng bạn đã tắt xác thực hai lớp hoặc có cách đăng nhập khác.',
                ),
              ),
              const Gap(16),
              RowActions(
                children: [
                  NeonButton(label: tr('Giữ lại'), onPressed: () => setState(() => _confirming = false)),
                  NeonButton(label: tr('Xóa'), kind: NeonButtonKind.danger, onPressed: widget.onDelete),
                ],
              ),
            ] else ...[
              NeonButton(
                label: account.isPinned ? tr('Bỏ ghim') : tr('Ghim lên đầu'),
                icon: Icons.push_pin_outlined,
                color: neon.amber,
                expand: true,
                onPressed: widget.onTogglePin,
              ),
              const Gap(10),
              NeonButton(
                label: tr('Sửa'),
                icon: Icons.edit_outlined,
                color: neon.cyan,
                expand: true,
                onPressed: widget.onEdit,
              ),
              const Gap(10),
              NeonButton(
                label: tr('Xóa'),
                icon: Icons.delete_outline_rounded,
                kind: NeonButtonKind.danger,
                expand: true,
                onPressed: () {
                  HapticFeedback.mediumImpact();
                  setState(() => _confirming = true);
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CodeButton extends StatefulWidget {
  const _CodeButton({
    required this.parts,
    required this.color,
    required this.fresh,
    required this.hidden,
    required this.onTap,
    this.size = 34,
  });

  final double size;
  final List<String> parts;
  final Color color;
  final bool fresh;
  final bool hidden;
  final VoidCallback? onTap;

  @override
  State<_CodeButton> createState() => _CodeButtonState();
}

class _CodeButtonState extends State<_CodeButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    final style = TextStyle(
      fontFamily: monoFont,
      fontFamilyFallback: monoFallback,
      fontSize: widget.size,
      fontWeight: FontWeight.w600,
      letterSpacing: widget.size / 8.5,
      color: Color.lerp(widget.color, Colors.white, neon.dark ? (_hover ? 0.45 : 0.25) : 0),
      shadows: neon.textGlow(widget.color, radius: _hover ? 22 : 16, intensity: widget.fresh ? 1.4 : 1),
    );
    return Tooltip(
      message: widget.hidden ? tr('Hiện mã') : tr('Chép mã'),
      waitDuration: const Duration(milliseconds: 600),
      child: MouseRegion(
        cursor: widget.onTap == null ? SystemMouseCursors.basic : SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          // The gap between the two digit groups is empty space: take taps there too.
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 250),
            opacity: widget.fresh ? 0.55 : 1,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(widget.parts[0], style: style),
                if (widget.parts.length > 1) ...[const SizedBox(width: 14), Text(widget.parts[1], style: style)],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Meter extends StatelessWidget {
  const _Meter({required this.left, required this.fraction, required this.color, this.width = 84});
  final double width;
  final int left;
  final double fraction;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '${left}s',
          style: TextStyle(
            fontFamily: monoFont,
            fontFamilyFallback: monoFallback,
            color: color,
            fontSize: 12,
            shadows: neon.textGlow(color, radius: 8, intensity: 0.6),
          ),
        ),
        const SizedBox(width: 8),
        Container(
          width: width,
          height: 5,
          decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(4)),
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: fraction.clamp(0, 1),
            child: Container(
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(4),
                boxShadow: neon.glow(color, radius: 8),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
