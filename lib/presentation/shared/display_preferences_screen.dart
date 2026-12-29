import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../state/display_theme.dart';
import '../../core/widgets.dart';

class DisplayPreferencesScreen extends StatelessWidget {
  const DisplayPreferencesScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final preference = context.watch<DisplayTheme>();
    return GScaffold(
      title: 'Préférences d’affichage',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const SectionLabel('Thème de l’application'),
          AppCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                _ThemeOption(
                  title: 'Clair',
                  subtitle: 'Apparence claire',
                  icon: Icons.light_mode_rounded,
                  selected: preference.mode == ThemeMode.light,
                  onTap: () => _select(context, preference, ThemeMode.light),
                ),
                const Divider(height: 1),
                _ThemeOption(
                  title: 'Sombre',
                  subtitle: 'Apparence sombre',
                  icon: Icons.dark_mode_rounded,
                  selected: preference.mode == ThemeMode.dark,
                  onTap: () => _select(context, preference, ThemeMode.dark),
                ),
                const Divider(height: 1),
                _ThemeOption(
                  title: 'Automatique',
                  subtitle: 'Selon les paramètres de l’appareil',
                  icon: Icons.brightness_auto_rounded,
                  selected: preference.mode == ThemeMode.system,
                  onTap: () => _select(context, preference, ThemeMode.system),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ThemeOption extends StatelessWidget {
  const _ThemeOption({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      onTap: onTap,
      leading: Icon(
        icon,
        color: selected ? colors.primary : colors.onSurfaceVariant,
      ),
      title: Text(
        title,
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
      ),
      trailing: Icon(
        selected
            ? Icons.radio_button_checked_rounded
            : Icons.radio_button_unchecked_rounded,
        color: selected ? colors.primary : colors.onSurfaceVariant,
      ),
    );
  }
}

Future<void> _select(
    BuildContext context, DisplayTheme preference, ThemeMode mode) async {
  try {
    if (await preference.select(mode)) return;
  } on Exception {
    // The choice remains active for this run.
  }
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('Impossible d’enregistrer le thème.')),
  );
}
