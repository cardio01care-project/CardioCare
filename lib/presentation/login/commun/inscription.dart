import '../../../data/auth/password_rules.dart';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme.dart';
import '../../../core/widgets.dart';
import '../../../data/auth/doctor_registration_api.dart';
import '../../../data/models.dart';
import '../../../data/profile_photo.dart';
import '../../../state/app_state.dart';
import '../medecin/espace_medecin.dart';
import '../patient/espace_patient.dart';

/// « Créer mon profil » : e-mail, mot de passe, informations, consentement.

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({
    super.key,
    required this.role,
  });

  final Role role;

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _email = TextEditingController();
  final _pass = TextEditingController();
  final _confirmation = TextEditingController();
  final _orderNumber = TextEditingController();
  final _emailCode = TextEditingController();
  final _name = TextEditingController();
  final _spec = TextEditingController(
    text: 'Cardiologie',
  );

  final _cond = TextEditingController();

  int _age = 45;
  String _sex = 'Homme';

  final List<String> _conditions = [];

  bool _consent = false;
  bool _hidePassword = true;
  bool _disclaimer = false;
  bool _loading = false;

  String? _error;
  String? _doctorApplicationEmail;
  bool _doctorPending = false;

  Uint8List? _photo;
  bool _choosing = false;

  Future<void> _choosePhoto() async {
    setState(() => _choosing = true);
    try {
      final photo = await ProfilePhoto.choose();
      if (mounted && photo != null) setState(() => _photo = photo);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Impossible de lire cette photo. Essayez une autre image.'),
      ));
    } finally {
      if (mounted) setState(() => _choosing = false);
    }
  }

  bool get _doctor => widget.role == Role.doctor;

  @override
  void dispose() {
    for (final controller in [
      _email, _pass, _confirmation, _orderNumber, _emailCode, _name, _spec, _cond,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _doctorOperation(
      Future<void> Function(DoctorRegistrationApi) action) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final client = context.read<SupabaseClient?>();
      if (client == null) {
        throw const DoctorRegistrationException(
            'Inscription indisponible dans ce mode.');
      }
      await action(DoctorRegistrationApi(client));
    } on DoctorRegistrationException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _submitDoctor() async {
    final email = _email.text.trim().toLowerCase();
    final name = _name.text.trim();
    final specialty = _spec.text.trim();
    final order = _orderNumber.text.trim();
    final password = _pass.text;
    if (email.length > 254 ||
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email) ||
        name.length < 2 || name.length > 120 ||
        specialty.isEmpty || specialty.length > 120 ||
        order.isEmpty || order.length > 64) {
      setState(() => _error =
          'Vérifiez le nom, l’e-mail, la spécialité, le numéro d’Ordre et le mot de passe.');
      return;
    }
    if (_confirmation.text.isEmpty) {
      setState(() => _error = 'Confirmez votre mot de passe.');
      return;
    }
    if (password != _confirmation.text) {
      setState(() => _error = 'Les deux mots de passe doivent être identiques.');
      return;
    }
    if (!_disclaimer) {
      setState(() => _error = 'Veuillez accepter l’avertissement.');
      return;
    }
    await _doctorOperation((api) async {
      await api.apply(email: email, name: name, specialty: specialty, orderNumber: order);
      if (mounted) {
        _pass.text = password;
        _confirmation.clear();
        setState(() => _doctorApplicationEmail = email);
      }
    });
  }

  Future<void> _verifyDoctorEmail() async {
    final code = _emailCode.text.trim();
    if (!RegExp(r'^\d{6,8}$').hasMatch(code)) {
      setState(() => _error = 'Saisissez le code reçu par e-mail.');
      return;
    }
    await _doctorOperation((api) async {
      final id = await api.verify(_doctorApplicationEmail!, code, _pass.text);
      if (!mounted) return;
      _pass.clear();
      _confirmation.clear();
      _emailCode.clear();
      setState(() => _doctorPending = true);
      final photo = _photo;
      if (photo != null) {
        try {
          await ProfilePhoto.save(id, photo);
        } catch (_) {
          if (mounted) {
            setState(() => _error = 'La photo n’a pas pu être enregistrée sur cet appareil.');
          }
        }
      }
    });
  }

  Future<void> _submit() async {
    final error = passwordError(_pass.text);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    if (_doctor) {
      await _submitDoctor();
      return;
    }
    if (_email.text.trim().isEmpty || _name.text.trim().isEmpty) {
      setState(() => _error = 'Renseignez l’e-mail et le nom.');
      return;
    }

    if (!_disclaimer || (!_doctor && !_consent)) {
      setState(() {
        _error = 'Les acceptations obligatoires doivent être cochées.';
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final state = context.read<AppState>();
      final messenger = ScaffoldMessenger.of(context);
      final connected = await state.register(
            photo: _photo,
            email: _email.text.trim(),
            password: _pass.text,
            role: widget.role,
            name: _name.text.trim(),
            age: _doctor ? null : _age,
            sex: _doctor ? null : _sex,
            conditions: _conditions,
            specialty: _doctor ? _spec.text.trim() : null,
          );

      if (messenger.mounted && state.photoSaveFailed) {
        messenger.showSnackBar(const SnackBar(content: Text('La photo n’a pas pu être enregistrée sur cet appareil.')));
      }
      if (mounted) {
        if (!connected) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Consultez votre messagerie pour confirmer votre adresse, puis connectez-vous.'),
          ));
        }
        Navigator.of(context).popUntil(
          (r) => r.isFirst,
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceFirst(
                'Exception: ',
                '',
              );
        });
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = _doctor ? C.purple : C.red;

    return Theme(
      data: buildTheme(accent, brightness: Theme.of(context).brightness),
      child: GScaffold(
        title: 'Créer mon profil',
        subtitle: _doctor ? 'Espace médecin' : 'Espace patient',
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: _doctorApplicationEmail != null ? _doctorVerificationFields() : [
            Center(
              child: IconButton(
                tooltip: _photo == null ? 'Ajouter une photo de profil' : 'Changer la photo de profil',
                onPressed: _loading || _choosing ? null : _choosePhoto,
                padding: EdgeInsets.zero,
                icon: CircleAvatar(
                  radius: 34,
                  backgroundColor: accent.withOpacity(.12),
                  backgroundImage: _photo == null ? null : MemoryImage(_photo!),
                  child: _photo == null ? Icon(Icons.add_a_photo_outlined, size: 34, color: accent) : null,
                ),
              ),
            ),

            const SizedBox(height: 8),

            const Center(
              child: Text(
                'Mes informations',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),

            const SizedBox(height: 16),

            // Email
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: InputDecoration(
                label: Text.rich(
                  TextSpan(
                    children: [
                      const TextSpan(text: 'E-mail '),
                      TextSpan(
                        text: '*',
                        style: TextStyle(color: C.red),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            const SizedBox(height: 12),

            // Mot de passe
            TextField(
              controller: _pass,
              obscureText: _hidePassword,
              decoration: InputDecoration(
                suffixIcon: IconButton(
                  tooltip: _hidePassword
                      ? 'Afficher le mot de passe'
                      : 'Masquer le mot de passe',
                  icon: Icon(_hidePassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined),
                  onPressed: () => setState(() => _hidePassword = !_hidePassword),
                ),
                label: Text.rich(
                  TextSpan(
                    children: [
                      const TextSpan(
                        text: 'Mot de passe ',
                      ),
                      TextSpan(
                        text: '*',
                        style: TextStyle(color: C.red),
                      ),
                      const TextSpan(
                        text: ' (6 caractères min.)',
                      ),
                    ],
                  ),
                ),
              ),
            ),

            const SizedBox(height: 12),

            if (_doctor) ...[
              TextField(
                controller: _confirmation,
                obscureText: _hidePassword,
                decoration: const InputDecoration(
                  label: Text.rich(
                    TextSpan(children: [
                      TextSpan(text: 'Confirmer le mot de passe '),
                      TextSpan(text: '*', style: TextStyle(color: C.red)),
                    ]),
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],

            // Nom complet
            TextField(
              controller: _name,
              decoration: InputDecoration(
                label: Text.rich(
                  TextSpan(
                    children: [
                      const TextSpan(
                        text: 'Nom complet ',
                      ),
                      TextSpan(
                        text: '*',
                        style: TextStyle(color: C.red),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            const SizedBox(height: 12),

            if (_doctor) ...[
              DoctorRegisterFields(specialty: _spec),
              const SizedBox(height: 12),
              TextField(
                controller: _orderNumber,
                decoration: const InputDecoration(labelText: 'Numéro d’inscription à l’Ordre'),
              ),
              const SizedBox(height: 8),
            ] else
              PatientRegisterFields(
                age: _age,
                sex: _sex,
                conditions: _conditions,
                conditionInput: _cond,
                consent: _consent,
                onAgeChanged: (age) => setState(() => _age = age),
                onSexChanged: (sex) => setState(() => _sex = sex),
                onAddCondition: (value) => setState(() => _conditions.add(value)),
                onRemoveCondition: (value) => setState(() => _conditions.remove(value)),
                onConsentChanged: (value) => setState(() => _consent = value),
              ),

            // Disclaimer
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _disclaimer,
              onChanged: (v) {
                setState(() {
                  _disclaimer = v ?? false;
                });
              },
              title: Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(
                      text:
                          "Je comprends que CardioCare est un projet pédagogique, n'est pas un dispositif médical et ne remplace pas un avis médical. ",
                    ),
                    TextSpan(
                      text: '*',
                      style: TextStyle(color: C.red),
                    ),
                  ],
                ),
                style: const TextStyle(fontSize: 12.5),
              ),
            ),

            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  _error!,
                  style: const TextStyle(
                    color: C.crit,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),

            const SizedBox(height: 12),

            // Bouton Créer mon compte
            FilledButton(
              onPressed: _loading || _choosing ? null : _submit,
              child: _loading
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Créer mon compte'),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _doctorVerificationFields() => [
    if (_doctorPending) ...[
      const Text('En attente de validation'),
      const Text('Votre e-mail est vérifié. Connectez-vous après validation par un administrateur.'),
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Retour à la connexion')),
    ] else ...[
      Text('Si un code peut être envoyé, consultez la boîte $_doctorApplicationEmail.'),
      TextField(
        controller: _emailCode,
        keyboardType: TextInputType.number,
        enabled: !_loading,
        decoration: const InputDecoration(labelText: 'Code e-mail'),
      ),
      FilledButton(
        onPressed: _loading ? null : _verifyDoctorEmail,
        child: const Text('Vérifier mon e-mail'),
      ),
      TextButton(
        onPressed: _loading ? null : () => _doctorOperation(
          (api) => api.resend(_doctorApplicationEmail!),
        ),
        child: const Text('Renvoyer le code'),
      ),
      TextButton(
        onPressed: _loading ? null : () => setState(() {
          _doctorApplicationEmail = null;
          _emailCode.clear();
          _error = null;
        }),
        child: const Text('Revenir au formulaire'),
      ),
    ],
    if (_error != null) Text(_error!, style: const TextStyle(color: C.crit)),
    if (_loading) const LinearProgressIndicator(),
  ];
}
