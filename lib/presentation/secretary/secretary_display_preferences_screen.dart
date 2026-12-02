import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

class SecretaryDisplayPreferencesScreen extends StatefulWidget {
  const SecretaryDisplayPreferencesScreen({super.key});

  @override
  State<SecretaryDisplayPreferencesScreen> createState() =>
      _SecretaryDisplayPreferencesScreenState();
}

class _SecretaryDisplayPreferencesScreenState extends State<SecretaryDisplayPreferencesScreen> {
  String _theme = 'Clair';
  String _textSize = 'Normal';
  bool _reduceAnimations = false;

  void _savePreferences() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Préférences sélectionnées. Application globale à connecter.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GScaffold(
      title: 'Préférences d’affichage',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Personnalisez votre affichage',
            style: TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Adaptez l’apparence de CardioCare selon vos préférences.',
            style: TextStyle(color: C.muted, height: 1.4),
          ),

          // Thème
          const SectionLabel('Thème de l’application'),
          AppCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                _ThemeOption(
                  title: 'Clair',
                  subtitle: 'Apparence claire',
                  icon: Icons.light_mode_rounded,
                  selected: _theme == 'Clair',
                  onTap: () => setState(() => _theme = 'Clair'),
                ),
                const Divider(height: 1, color: C.line),
                _ThemeOption(
                  title: 'Sombre',
                  subtitle: 'Apparence sombre',
                  icon: Icons.dark_mode_rounded,
                  selected: _theme == 'Sombre',
                  onTap: () => setState(() => _theme = 'Sombre'),
                ),
                const Divider(height: 1, color: C.line),
                _ThemeOption(
                  title: 'Automatique',
                  subtitle: 'Selon les paramètres de l’appareil',
                  icon: Icons.brightness_auto_rounded,
                  selected: _theme == 'Automatique',
                  onTap: () => setState(() => _theme = 'Automatique'),
                ),
              ],
            ),
          ),

          // Taille du texte
          const SectionLabel('Taille du texte'),
          AppCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.text_fields_rounded,
                      color: C.teal,
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Choisir la taille du texte',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    Text(
                      _textSize,
                      style: const TextStyle(
                        color: C.teal,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _TextSizeOption(
                      label: 'Petite',
                      size: 13,
                      selected: _textSize == 'Petite',
                      onTap: () => setState(() => _textSize = 'Petite'),
                    ),
                    _TextSizeOption(
                      label: 'Normale',
                      size: 16,
                      selected: _textSize == 'Normal',
                      onTap: () => setState(() => _textSize = 'Normal'),
                    ),
                    _TextSizeOption(
                      label: 'Grande',
                      size: 19,
                      selected: _textSize == 'Grande',
                      onTap: () => setState(() => _textSize = 'Grande'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Text(
                  'Aperçu du texte',
                  style: TextStyle(color: C.muted, fontSize: 12),
                ),
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: C.teal.withOpacity(.07),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    'CardioCare - Suivi cardiaque',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: _textSize == 'Petite'
                          ? 13
                          : _textSize == 'Grande'
                              ? 19
                              : 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Animations
          const SectionLabel('Accessibilité'),
          AppCard(
            padding: const EdgeInsets.all(12),
            child: SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              activeColor: C.teal,
              secondary: const Icon(
                Icons.animation_rounded,
                color: C.teal,
              ),
              title: const Text(
                'Réduire les animations',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: const Text(
                'Limiter les animations de l’interface',
                style: TextStyle(
                  color: C.muted,
                  fontSize: 12,
                ),
              ),
              value: _reduceAnimations,
              onChanged: (value) {
                setState(() => _reduceAnimations = value);
              },
            ),
          ),

          const SizedBox(height: 18),
          const DisclaimerNote(compact: true),
          const SizedBox(height: 20),

          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: C.teal,
              foregroundColor: Colors.white,
            ),
            onPressed: _savePreferences,
            icon: const Icon(Icons.save_rounded),
            label: const Text('Enregistrer'),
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
    return ListTile(
      contentPadding: EdgeInsets.zero,
      onTap: onTap,
      leading: Icon(
        icon,
        color: selected ? C.teal : C.muted,
      ),
      title: Text(
        title,
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        subtitle,
        style: const TextStyle(fontSize: 12, color: C.muted),
      ),
      trailing: Icon(
        selected
            ? Icons.radio_button_checked_rounded
            : Icons.radio_button_unchecked_rounded,
        color: selected ? C.teal : C.muted,
      ),
    );
  }
}

class _TextSizeOption extends StatelessWidget {
  const _TextSizeOption({
    required this.label,
    required this.size,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final double size;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 12,
        ),
        decoration: BoxDecoration(
          color: selected ? C.teal.withOpacity(.10) : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? C.teal : C.line,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: size,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
            color: selected ? C.teal : C.ink,
          ),
        ),
      ),
    );
  }
}
