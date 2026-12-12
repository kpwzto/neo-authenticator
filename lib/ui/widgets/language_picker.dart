import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../theme.dart';
import 'dialog_shell.dart';

/// One row showing the interface language; tapping it opens the list.
class LanguagePicker extends StatelessWidget {
  const LanguagePicker({super.key, required this.value, required this.onChanged});

  /// Null follows the system language.
  final AppLanguage? value;
  final ValueChanged<AppLanguage?> onChanged;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    final accent = neon.glass ? Colors.white : neon.violet;
    return Semantics(
      button: true,
      label: tr('Ngôn ngữ'),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => showNeonDialog<void>(context, (context) => _LanguageDialog(value: value, onChanged: onChanged)),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: accent.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                Icon(Icons.language_rounded, size: 18, color: accent),
                const SizedBox(width: 10),
                Text(tr('Ngôn ngữ'), style: TextStyle(color: neon.inkDim, fontSize: 13)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    value?.label ?? tr('Theo hệ thống'),
                    textAlign: TextAlign.end,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: neon.ink, fontSize: 13.5, fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(Icons.chevron_right_rounded, size: 18, color: neon.inkDim),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LanguageDialog extends StatelessWidget {
  const _LanguageDialog({required this.value, required this.onChanged});
  final AppLanguage? value;
  final ValueChanged<AppLanguage?> onChanged;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    final system = resolveLanguage(null, systemLanguageCodes());
    void pick(AppLanguage? choice) {
      Navigator.of(context).pop();
      onChanged(choice);
    }

    return DialogShell(
      eyebrow: tr('Hiển thị'),
      title: tr('Ngôn ngữ'),
      color: neon.violet,
      width: 380,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _LanguageRow(
            label: tr('Theo hệ thống'),
            detail: system.label,
            selected: value == null,
            onTap: () => pick(null),
          ),
          for (final language in AppLanguage.values)
            _LanguageRow(label: language.label, selected: value == language, onTap: () => pick(language)),
        ],
      ),
    );
  }
}

class _LanguageRow extends StatelessWidget {
  const _LanguageRow({required this.label, required this.selected, required this.onTap, this.detail});
  final String label;
  final String? detail;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    final accent = neon.glass ? Colors.white : neon.violet;
    return Semantics(
      button: true,
      selected: selected,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 3),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: selected ? accent.withValues(alpha: 0.12) : null,
              border: Border.all(color: accent.withValues(alpha: selected ? 0.7 : 0.18)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: neon.ink,
                      fontSize: 15,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
                if (detail != null) ...[
                  Text(detail!, style: TextStyle(color: neon.inkDim, fontSize: 13)),
                  const SizedBox(width: 8),
                ],
                if (selected) Icon(Icons.check_rounded, size: 18, color: accent),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
