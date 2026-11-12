import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/app_state.dart';

class AccountInformationScreen extends StatelessWidget {
  const AccountInformationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AppState>().user!;

    return GScaffold(
      title: 'Informations du compte',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Mon compte',
            style: TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Consultez les informations de votre compte CardioCare.',
            style: TextStyle(color: C.muted),
          ),
          const SizedBox(height: 22),
          Center(
            child: ProfileAvatar(
              user.id, user.name,
              radius: 42,
              color: C.purple,
            ),
          ),
          const SizedBox(height: 12),
          Center(
            child: Text(
              user.name,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const Center(
            child: Text(
              'Médecin',
              style: TextStyle(
                color: C.purple,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 24),
          AppCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                _InfoRow(
                  icon: Icons.person_outline_rounded,
                  label: 'Nom complet',
                  value: user.name,
                ),
                const Divider(height: 24),
                _InfoRow(
                  icon: Icons.medical_services_outlined,
                  label: 'Spécialité',
                  value: user.specialty?.isNotEmpty == true
                      ? user.specialty!
                      : 'Non renseignée',
                ),
                const Divider(height: 24),
                _InfoRow(
                  icon: Icons.badge_outlined,
                  label: 'Identifiant du compte',
                  value: user.id,
                ),
                const Divider(height: 24),
                const _InfoRow(
                  icon: Icons.verified_user_outlined,
                  label: 'Type de compte',
                  value: 'Professionnel de santé',
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          AppCard(
            color: C.purple.withOpacity(.07),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  color: C.purple,
                ),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Les informations affichées proviennent du profil enregistré dans CardioCare.',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, color: C.purple, size: 23),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  color: C.muted,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                value,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
