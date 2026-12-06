import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../settings/classic_settings_icons.dart';
import '../settings/settings_widgets.dart';

/// Settings menu row backed by a Material SimpleDialog selector.
class GlassSettingMenu<T> extends StatefulWidget {
  const GlassSettingMenu({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    required this.reduceMotion,
    this.semanticLabel,
    this.valueLabel,
  });
  final IconData icon;
  final String label;
  final String? semanticLabel;
  final String? valueLabel;
  final T value;
  final Map<T, String> options;
  final FutureOr<void> Function(T) onChanged;
  final bool reduceMotion;

  @override
  State<GlassSettingMenu<T>> createState() => _GlassSettingMenuState<T>();
}

class _GlassSettingMenuState<T> extends State<GlassSettingMenu<T>> {
  bool _saving = false;

  Future<void> _openClassic() async {
    if (_saving) return;
    final scheme = Theme.of(context).colorScheme;
    ModalRoute<T>? chooser;
    final selected = await showDialog<T>(
      context: context,
      builder: (dialogContext) {
        chooser = ModalRoute.of<T>(dialogContext);
        return SimpleDialog(
          title: Text(widget.label),
          children: [
            for (final option in widget.options.entries)
              ListTile(
                title: Text(option.value),
                trailing: option.key == widget.value
                    ? Icon(Icons.check, size: 18, color: scheme.onSurface)
                    : null,
                onTap: () => Navigator.pop(dialogContext, option.key),
              ),
          ],
        );
      },
    );
    await chooser?.completed;
    if (!mounted || selected == null || selected == widget.value) return;
    setState(() => _saving = true);
    try {
      await widget.onChanged(selected);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SettingsRow(
      icon: classicSettingsIcon(widget.label, widget.icon),
      iconTile: true,
      title: widget.label,
      value: widget.valueLabel ?? widget.options[widget.value] ?? '',
      onTap: _saving ? null : _openClassic,
    );
  }
}
