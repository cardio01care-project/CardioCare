import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'package:flutter/services.dart';
import '../../data/api.dart';
import '../../data/secretary_store.dart';

class LinkPatientScreen extends StatefulWidget {
  const LinkPatientScreen({super.key});
  @override
  State<LinkPatientScreen> createState() => _LinkPatientScreenState();
}

class _LinkPatientScreenState extends State<LinkPatientScreen> {
  final _code = TextEditingController();
  bool _consent = false, _loading = false;
  String? _error;
  String? _generated;

  Future<void> _go() async {
    if (!_consent) { setState(() => _error = 'Vous devez accepter le consentement du patient.'); return; }
    setState(() { _loading = true; _error = null; });
    try {
      final p = await context.read<CardioApi>().acceptPatientCode(_code.text.trim());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${p.name} a été associé.')));
      Navigator.pop(context);
    } on PendingSyncException catch (e) {
      // Pas une erreur : le code a été enregistré et sera traité dès le
      // retour de la connexion (voir LocalFirstApi.acceptPatientCode).
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => GScaffold(
        title: 'Associer un patient',
        body: ListView(padding: const EdgeInsets.all(16), children: [
          const Center(child: CircleAvatar(radius: 38, backgroundColor: Color(0x1A6D3FE0), child: Icon(Icons.person_add_alt_1_rounded, size: 38, color: C.purple))),
          const SizedBox(height: 10),
          const Center(child: Text("Association par code d'invitation", style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900))),
          const Padding(padding: EdgeInsets.all(8), child: Text("Saisissez le code d'invitation fourni par votre patient et acceptez son consentement pour démarrer le suivi.", textAlign: TextAlign.center, style: TextStyle(color: C.muted))),
          AppCard(
              child: Column(children: [
            const Text('Inviter un patient', style: TextStyle(color: C.muted)),
            const SizedBox(height: 8),
            if (_generated == null)
              const Text('Aucun code généré', style: TextStyle(fontWeight: FontWeight.w700))
            else
              Text(_generated!, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900, letterSpacing: 2)),
            if (_generated != null)
              const Text('Valable 7 jours', style: TextStyle(color: C.muted, fontSize: 12)),
            const SizedBox(height: 12),
            Row(children: [
              if (_generated != null) ...[
                Expanded(child: OutlinedButton.icon(icon: const Icon(Icons.copy_rounded), label: const Text('Copier'),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: _generated!));
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Code copié.')));
                    })),
                const SizedBox(width: 10),
              ],
              Expanded(child: FilledButton.icon(icon: const Icon(Icons.vpn_key_rounded),
                  label: Text(_generated == null ? 'Générer le code' : 'Nouveau code'),
                  onPressed: () => setState(() => _generated = SecretaryStore.newCode()))),
            ]),
          ])),
          const SizedBox(height: 16),
          const Divider(),
          const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('Ou saisissez le code fourni par le patient', textAlign: TextAlign.center, style: TextStyle(color: C.muted))),
          TextField(controller: _code, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: "Code d'invitation", hintText: 'INV-9F3K7')),
          CheckboxListTile(contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading, value: _consent,
              onChanged: (v) => setState(() => _consent = v ?? false),
              title: const Text("J'accepte le consentement du patient pour accéder à ses données de santé cardiaques et assurer son suivi.", style: TextStyle(fontSize: 12.5))),
          if (_error != null) Text(_error!, style: const TextStyle(color: C.crit, fontWeight: FontWeight.w600)),
          const SizedBox(height: 12),
          FilledButton.icon(icon: const Icon(Icons.check_rounded), onPressed: _loading ? null : _go, label: const Text('Accepter et associer')),
        ]),
      );
}
