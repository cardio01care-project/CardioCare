import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';

import '../../data/secretary_store.dart';
import '../../state/app_state.dart';
import 'create_patient_screen.dart';
import 'secretary_widgets.dart';
import 'send_code_screen.dart';

class SecretaryDashboard extends StatelessWidget {
  const SecretaryDashboard({super.key, required this.onNavigate});
  final ValueChanged<int> onNavigate;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SecretaryStore>();
    final u = context.watch<AppState>().user!;
    void push(Widget w) => pushSec(context, w);
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight - 32),
          child: IntrinsicHeight(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(26),
                        gradient: const LinearGradient(
                            colors: [SecColors.deep, SecColors.mid],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight),
                        boxShadow: [
                          BoxShadow(
                              color: SecColors.mid.withOpacity(.35),
                              blurRadius: 22,
                              offset: const Offset(0, 10))
                        ]),
                    child: Row(children: [
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                            color: Colors.white.withOpacity(.18),
                            borderRadius: BorderRadius.circular(16)),
                        child: const Icon(Icons.headset_mic_rounded,
                            color: Colors.white, size: 28),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text('Bonjour, ${u.name}',
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 20,
                                    fontWeight: FontWeight.w900)),
                            Text('Assistant médical',
                                style: TextStyle(
                                    color: Colors.white.withOpacity(.85),
                                    fontWeight: FontWeight.w600)),
                          ])),
                    ]),
                  ),
                  const SizedBox(height: 16),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                        child: SecStat(
                            s.patients.length,
                            'Patients enregistrés',
                            Icons.groups_rounded,
                            C.blue,
                            () => onNavigate(1))),
                    const SizedBox(width: 12),
                    Expanded(
                        child: SecStat(s.pendingRequests, 'Demandes en attente',
                            Icons.link_rounded, C.warn, () => onNavigate(2))),
                  ]),
                  const SizedBox(height: 12),
                  const SizedBox(height: 20),
                  const Text('Actions rapides',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 10),
                  // Les boutons occupent tout l'espace restant (hauteur minimale 240).
                  Expanded(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 240),
                      child: Column(children: [
                        Expanded(
                            child: Row(children: [
                          Expanded(
                              child: SecAction(
                                  Icons.person_add_alt_1_rounded,
                                  'Créer un compte patient',
                                  C.blue,
                                  () => push(const CreatePatientScreen()))),
                          const SizedBox(width: 12),
                          Expanded(
                              child: SecAction(
                                  Icons.mail_outline_rounded,
                                  'Envoyer un code d’accès',
                                  C.purple,
                                  () => push(const SendCodeScreen()))),
                        ])),
                        const SizedBox(height: 12),
                        Expanded(
                            child: Row(children: [
                          Expanded(
                              child: SecAction(
                                  Icons.link_rounded,
                                  'Gérer les demandes d’association',
                                  C.teal,
                                  () => onNavigate(2))),
                          const SizedBox(width: 12),
                          Expanded(
                              child: SecAction(
                                  Icons.notifications_none_rounded,
                                  'Consulter les alertes médicales',
                                  C.crit,
                                  () => onNavigate(3))),
                        ])),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                      'Synchronisation administrative en cours de développement.',
                      style: TextStyle(color: C.muted, fontSize: 12)),
                ]),
          ),
        ),
      ),
    );
  }
}
