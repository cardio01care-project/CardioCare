import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';

class LinkDoctorScreen extends StatefulWidget {
  const LinkDoctorScreen({super.key});
  @override
  State<LinkDoctorScreen> createState() => _LinkDoctorScreenState();
}

class _LinkDoctorScreenState extends State<LinkDoctorScreen> {
  final _code = TextEditingController();
  bool _consent = false, _loading = false;
  String? _error;

  Future<void> _go() async {
    if (!_consent) {
      setState(() => _error = 'Le consentement est obligatoire.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await context.read<CardioApi>().redeemDoctorCode(_code.text.trim());
      await context.read<AppState>().refreshLink(context.read<CardioApi>());
    } catch (e) {
      if (mounted)
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final link = context.watch<AppState>().link;
    return GScaffold(
      title: 'Associer mon médecin',
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Center(
            child: CircleAvatar(
                radius: 38,
                backgroundColor: Color(0x1AE5243B),
                child: Icon(Icons.medical_services_outlined,
                    size: 38, color: C.red))),
        const SizedBox(height: 10),
        const Center(
            child: Text("Association par code d'invitation",
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900))),
        const Padding(
            padding: EdgeInsets.all(8),
            child: Text(
                "Saisissez le code fourni par votre médecin pour associer votre compte.",
                textAlign: TextAlign.center,
                style: TextStyle(color: C.muted))),
        if (link.status == LinkStatus.none) ...[
          TextField(
            controller: _code,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(
              label: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: "Code d'invitation "),
                    TextSpan(
                      text: '*',
                      style: TextStyle(color: Colors.red),
                    ),
                  ],
                ),
              ),
              hintText: 'DR7F9Q',
            ),
          ),
          CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _consent,
              onChanged: (v) => setState(() => _consent = v ?? false),
              title: const Text(
                  "J'autorise ce médecin à consulter mes données cardiaques et à recevoir mes alertes. Je peux révoquer ce consentement à tout moment.",
                  style: TextStyle(fontSize: 12.5))),
          if (_error != null)
            Text(_error!,
                style: const TextStyle(
                    color: C.crit, fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          FilledButton(
              onPressed: _loading ? null : _go,
              child: const Text('Associer le médecin')),
        ] else ...[
          const SectionLabel("État de l'association"),
          AppCard(
              child: Row(children: [
            Icon(
                link.status == LinkStatus.accepted
                    ? Icons.check_circle_rounded
                    : Icons.hourglass_top_rounded,
                color: link.status == LinkStatus.accepted ? C.ok : C.warn,
                size: 30),
            const SizedBox(width: 12),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(
                      link.status == LinkStatus.accepted
                          ? 'Médecin associé'
                          : 'Demande en attente',
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  Text(
                      '${link.doctorName ?? ''}${link.specialty != null ? '\n${link.specialty}' : ''}',
                      style: const TextStyle(color: C.muted, fontSize: 12.5)),
                ])),
            Pill(link.status == LinkStatus.accepted ? 'Accepté' : 'En attente',
                color: link.status == LinkStatus.accepted ? C.ok : C.warn),
          ])),
          if (link.status == LinkStatus.pending)
            TextButton.icon(
                onPressed: () => context.read<AppState>().refreshLink(context.read<CardioApi>()),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Actualiser')),
        ],
      ]),
    );
  }
}

