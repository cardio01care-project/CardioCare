import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/secretary_store.dart';
import 'secretary_widgets.dart';

/// Créer un compte patient : mêmes champs que l'inscription d'un patient.
/// Le code d'invitation est généré ensuite, à la demande de la secrétaire.
class CreatePatientScreen extends StatefulWidget {
  const CreatePatientScreen({super.key});
  @override
  State<CreatePatientScreen> createState() => _CreatePatientScreenState();
}

class _CreatePatientScreenState extends State<CreatePatientScreen> {
  final _email = TextEditingController();
  final _pass = TextEditingController();
  final _name = TextEditingController();
  final _cond = TextEditingController();
  final _conditions = <String>[];
  int _age = 45;
  String _sex = 'Homme';
  bool _hide = true;
  String? _error;
  SecPatient? _created;

  @override
  void dispose() {
    for (final c in [_email, _pass, _name, _cond]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _label(String text) => Text.rich(TextSpan(children: [
        TextSpan(text: '$text '),
        const TextSpan(text: '*', style: TextStyle(color: C.red)),
      ]));

  void _create() {
    if (_email.text.trim().isEmpty ||
        _pass.text.length < 6 ||
        _name.text.trim().isEmpty) {
      setState(() => _error =
          'Renseignez e-mail, nom et un mot de passe de 6 caractères minimum.');
      return;
    }
    final p = context.read<SecretaryStore>().createPatient(
        name: _name.text.trim(),
        email: _email.text.trim(),
        age: _age,
        sex: _sex,
        conditions: List.of(_conditions));
    setState(() {
      _created = p;
      _error = null;
    });
  }

  void _addCondition() {
    final v = _cond.text.trim();
    if (v.isEmpty) return;
    setState(() {
      _conditions.add(v);
      _cond.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = _created;
    return GScaffold(
      title: 'Créer un compte patient',
      body: ListView(padding: const EdgeInsets.all(20), children: [
        if (p != null) ..._done(p) else ..._form(),
      ]),
    );
  }

  List<Widget> _form() => [
        const Center(
            child: Text('Informations du patient',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
        const SizedBox(height: 16),
        TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            decoration: InputDecoration(label: _label('E-mail'))),
        const SizedBox(height: 12),
        TextField(
          controller: _pass,
          obscureText: _hide,
          decoration: InputDecoration(
            label: Text.rich(TextSpan(children: [
              const TextSpan(text: 'Mot de passe '),
              const TextSpan(text: '*', style: TextStyle(color: C.red)),
              const TextSpan(text: ' (6 caractères min.)'),
            ])),
            suffixIcon: IconButton(
                tooltip: _hide
                    ? 'Afficher le mot de passe'
                    : 'Masquer le mot de passe',
                icon: Icon(_hide
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined),
                onPressed: () => setState(() => _hide = !_hide)),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(label: _label('Nom complet'))),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          value: _age,
          decoration: InputDecoration(label: _label('Âge')),
          items: [
            for (var a = 1; a <= 110; a++)
              DropdownMenuItem(value: a, child: Text('$a ans')),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _age = v);
          },
        ),
        const SizedBox(height: 14),
        Text.rich(TextSpan(
            children: [
              const TextSpan(text: 'Sexe '),
              const TextSpan(text: '*', style: TextStyle(color: C.red)),
            ],
            style: const TextStyle(fontWeight: FontWeight.w700))),
        Row(children: [
          for (final s in const ['Homme', 'Femme'])
            Expanded(
                child: RadioListTile<String>(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(s, style: const TextStyle(fontSize: 13)),
              value: s,
              groupValue: _sex,
              onChanged: (v) {
                if (v != null) setState(() => _sex = v);
              },
            )),
        ]),
        const Text('Pathologies (optionnel)',
            style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, children: [
          for (final c in _conditions)
            InputChip(
                label: Text(c),
                onDeleted: () => setState(() => _conditions.remove(c))),
        ]),
        Row(children: [
          Expanded(
              child: TextField(
                  controller: _cond,
                  onSubmitted: (_) => _addCondition(),
                  decoration: const InputDecoration(
                      hintText: 'Ex. : hypertension'))),
          IconButton(
              tooltip: 'Ajouter',
              icon: const Icon(Icons.add_circle_outline_rounded),
              onPressed: _addCondition),
        ]),
        const SizedBox(height: 12),
        const SecCard(
            child: Row(children: [
          IconBadge(Icons.medical_services_outlined, C.teal, size: 38),
          SizedBox(width: 10),
          Expanded(child: Text('Médecin ciblé : Dr Bennani (votre médecin)')),
        ])),
        if (_error != null)
          Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_error!,
                  style: const TextStyle(
                      color: C.crit, fontWeight: FontWeight.w600))),
        const SizedBox(height: 16),
        FilledButton(onPressed: _create, child: const Text('Créer le compte')),
      ];

  List<Widget> _done(SecPatient p) => [
        const Center(
            child: IconBadge(Icons.check_circle_rounded, C.ok, size: 72)),
        const SizedBox(height: 8),
        Center(
            child: Text('Compte créé pour ${p.name}',
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w900))),
        const SizedBox(height: 4),
        const Center(
            child: Text('Générez maintenant son code d’invitation.',
                style: TextStyle(color: C.muted))),
        const SizedBox(height: 16),
        CodeCard(p),
        const SizedBox(height: 12),
        OutlinedButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Terminer')),
      ];
}

/// Carte du code d'invitation : « Générer le code » (manuel), puis
/// Copier / Envoyer.
class CodeCard extends StatelessWidget {
  const CodeCard(this.p, {super.key});
  final SecPatient p;
  @override
  Widget build(BuildContext context) {
    final store = context.watch<SecretaryStore>();
    return SecCard(
      child: Column(children: [
        const Text('Code d’invitation', style: TextStyle(color: C.muted)),
        const SizedBox(height: 6),
        if (p.code == null) ...[
          const Text('Aucun code généré',
              style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          FilledButton.icon(
              icon: const Icon(Icons.vpn_key_rounded),
              label: const Text('Générer le code'),
              onPressed: () => store.generateCode(p)),
        ] else ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 14),
            decoration: BoxDecoration(
                color: SecColors.soft,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: C.teal.withOpacity(.3))),
            child: Text(p.code!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 2,
                    color: SecColors.deep)),
          ),
          const SizedBox(height: 6),
          if (p.codeExpiresAt != null)
            Text('Valable 7 jours · expire le ${dayLabel(p.codeExpiresAt!)}',
                style: const TextStyle(color: C.muted, fontSize: 12)),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
                child: OutlinedButton.icon(
                    icon: const Icon(Icons.copy_rounded),
                    label: const Text('Copier'),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: p.code!));
                      ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Code copié.')));
                    })),
            const SizedBox(width: 10),
            Expanded(
                child: FilledButton.icon(
                    icon: const Icon(Icons.send_rounded),
                    label: const Text('Envoyer'),
                    onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                            content: Text(
                                'Code envoyé à ${p.contact} (démo : aucun message réel).'))))),
          ]),
          TextButton.icon(
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Générer un nouveau code'),
              onPressed: () => store.generateCode(p)),
        ],
      ]),
    );
  }
}
