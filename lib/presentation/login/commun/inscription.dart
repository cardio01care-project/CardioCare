import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme.dart';
import '../../../core/widgets.dart';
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

  Future<void> _submit() async {
    if (_email.text.trim().isEmpty ||
        _pass.text.length < 6 ||
        _name.text.trim().isEmpty) {
      setState(() {
        _error =
            'Renseignez e-mail, nom et un mot de passe de 6 caractères minimum.';
      });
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
      data: buildTheme(accent),
      child: GScaffold(
        title: 'Créer mon profil',
        subtitle: _doctor ? 'Espace médecin' : 'Espace patient',
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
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
}
