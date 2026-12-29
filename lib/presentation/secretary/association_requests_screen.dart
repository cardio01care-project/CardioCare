import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme.dart';
import '../../data/secretary_store.dart';
import '../../state/app_state.dart';
import 'secretary_widgets.dart';

class AssociationRequestsScreen extends StatelessWidget {
  const AssociationRequestsScreen({super.key});

  Future<void> _review(
    BuildContext context, SecretaryStore store, AssocRequest request,
  ) async {
    final patient = request.patientId ?? request.id;
    final state = context.read<AppState>();
    final client = context.read<SupabaseClient?>();
    final actor = state.user?.id;
    final version = state.permissionsVersion;
    final generation = state.authorizedGeneration;
    if (client == null || actor == null || version == null) return;
    bool current() => state.user?.id == actor && client.auth.currentUser?.id == actor &&
        state.permissionsVersion == version && state.authorizedGeneration == generation &&
        !state.isOfflineAuthorized;
    bool busy = false;
    bool consentConfirmed = false;
    String? error;
    final success = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ListenableBuilder(
        listenable: state,
        builder: (_, child) => StatefulBuilder(builder: (dialog, setDialogState) {
          Future<void> associate() async {
            if (busy || !consentConfirmed || !current()) return;
            setDialogState(() {
              busy = true;
              error = null;
            });
            try {
              if (!await state.canSync(actor, version) || !current()) {
                throw StateError('Session expirée');
              }
              if (!store.ownsPendingRequest(request)) {
                throw StateError('Cette demande n’est plus disponible.');
              }
              if (!dialog.mounted) return;
              await client.rpc('cardio_associate_patient', params: {
                'p_patient_id': patient,
                'p_consent_confirmed': consentConfirmed,
              }).timeout(const Duration(seconds: 15));
              if (dialog.mounted) Navigator.pop(dialog, true);
            } catch (e) {
              if (!dialog.mounted) return;
              setDialogState(() {
                busy = false;
                error = switch (e) {
                  PostgrestException() => e.message,
                  StateError() => e.message,
                  _ => 'Association non confirmée. Actualisez la liste avant de réessayer.',
                };
              });
            }
          }

          return PopScope(
            canPop: !busy,
            child: AlertDialog(
              scrollable: true,
              title: Text('Associer au médecin — ${request.patientName}'),
              content: Column(mainAxisSize: MainAxisSize.min, children: [
                if (!current())
                  const Text('Session expirée')
                else
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: consentConfirmed,
                    onChanged: busy ? null : (value) =>
                        setDialogState(() => consentConfirmed = value == true),
                    title: const Text(
                      'Je confirme que le patient a accepté le partage de ses données et que j’ai vérifié sa pièce d’identité.',
                    ),
                  ),
                if (error != null && current()) Text(error!),
              ]),
              actions: [
                FilledButton(
                  onPressed: busy || !consentConfirmed || !current() ? null : associate,
                  child: busy
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Associer'),
                ),
              ],
            ),
          );
        }),
      ),
    );
    if (success != true || !context.mounted || !current()) return;
    await store.refreshAfterAssociation();
    if (!context.mounted || !current()) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Association validée.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<SecretaryStore>();
    final list = store.requests;
    return ListView(padding: const EdgeInsets.all(16), children: [
      SecTitle('Demandes d’association',
          '${store.pendingRequests} en attente de validation'),
      const SizedBox(height: 14),
      if (store.officialMode) ...[
        Text(store.requestsStatus, style: const TextStyle(color: C.muted)),
        TextButton.icon(
          onPressed: () async {
            await store.refreshOfficialRequests();
          },
          icon: const Icon(Icons.refresh),
          label: Text(store.requestsStatus.contains('indisponible')
              ? 'Réessayer'
              : 'Actualiser'),
        ),
      ],
      if (list.isEmpty && !store.officialMode)
        const Center(
            child: Text('Aucune demande.', style: TextStyle(color: C.muted))),
      for (final r in list)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: SecCard(
              accent: C.warn,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      InitialsAvatar(r.patientName),
                      const SizedBox(width: 12),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text(r.patientName,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 15)),
                            Text('${r.doctor} · ${sinceLabel(r.date)}',
                                style: const TextStyle(
                                    color: C.muted, fontSize: 12.5)),
                          ])),
                      if (r.awaitingAssociationRequest)
                        const StatusChip('Compte activé', C.warn)
                      else if (r.state == RequestState.pending && r.patientId != null)
                        const StatusChip('Envoyée', C.warn)
                      else if (r.state == RequestState.pending)
                        const StatusChip('En attente', C.warn),
                      if (r.state == RequestState.accepted)
                        const StatusChip('Acceptée', C.ok),
                      if (r.state == RequestState.refused)
                        const StatusChip('Refusée', C.crit),
                    ]),
                    if (store.ownsPendingRequest(r))
                      FilledButton(
                        onPressed: store.canApproveOfficial
                            ? () => _review(context, store, r) : null,
                        child: const Text('Associer au médecin'),
                      ),
                  ])),
        ),
    ]);
  }
}
