import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

class NotificationsSettingsScreen extends StatefulWidget {
  const NotificationsSettingsScreen({super.key});

  @override
  State<NotificationsSettingsScreen> createState() =>
      _NotificationsSettingsScreenState();
}

class _NotificationsSettingsScreenState
    extends State<NotificationsSettingsScreen> {
  bool _notificationsEnabled = true;
  bool _cardiacAlerts = true;
  bool _criticalAlerts = true;
  bool _reminders = true;

  void _savePreferences() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Préférences affichées. La sauvegarde définitive sera connectée au backend.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final enabled = _notificationsEnabled;

    return GScaffold(
      title: 'Notifications',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Gérez vos notifications',
            style: TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Choisissez les alertes et les rappels que vous souhaitez recevoir.',
            style: TextStyle(
              color: C.muted,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 20),

          // Activation générale
          AppCard(
            padding: const EdgeInsets.all(16),
            child: SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              activeColor: C.ok,
              title: const Text(
                'Activer les notifications',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              subtitle: Text(
                enabled
                    ? 'Les notifications sont activées'
                    : 'Toutes les notifications sont désactivées',
                style: const TextStyle(
                  color: C.muted,
                  fontSize: 12,
                ),
              ),
              value: _notificationsEnabled,
              onChanged: (value) {
                setState(() {
                  _notificationsEnabled = value;
                });
              },
            ),
          ),

          const SectionLabel('Types de notifications'),

          // Types de notifications
          AppCard(
            padding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 6,
            ),
            child: Column(
              children: [
                _NotificationOption(
                  icon: Icons.favorite_rounded,
                  color: C.red,
                  title: 'Alertes cardiaques',
                  subtitle:
                      'Notifications liées aux mesures du rythme cardiaque',
                  value: _cardiacAlerts,
                  enabled: enabled,
                  onChanged: (value) {
                    setState(() => _cardiacAlerts = value);
                  },
                ),
                const Divider(height: 1, color: C.line),
                _NotificationOption(
                  icon: Icons.warning_amber_rounded,
                  color: C.warn,
                  title: 'Alertes critiques',
                  subtitle:
                      'Notifications en cas de situation nécessitant une attention rapide',
                  value: _criticalAlerts,
                  enabled: enabled,
                  onChanged: (value) {
                    setState(() => _criticalAlerts = value);
                  },
                ),
                const Divider(height: 1, color: C.line),
                _NotificationOption(
                  icon: Icons.alarm_rounded,
                  color: C.blue,
                  title: 'Rappels',
                  subtitle: 'Rappels de suivi et de prise de mesures',
                  value: _reminders,
                  enabled: enabled,
                  onChanged: (value) {
                    setState(() => _reminders = value);
                  },
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),
          const DisclaimerNote(compact: true),
          const SizedBox(height: 20),

          // Bouton Enregistrer
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: C.red,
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

class _NotificationOption extends StatelessWidget {
  const _NotificationOption({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile.adaptive(
      contentPadding: EdgeInsets.zero,
      activeColor: C.ok,
      secondary: Icon(icon, color: color),
      title: Text(
        title,
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        subtitle,
        style: const TextStyle(
          color: C.muted,
          fontSize: 12,
          height: 1.3,
        ),
      ),
      value: value,
      onChanged: enabled ? onChanged : null,
    );
  }
}
