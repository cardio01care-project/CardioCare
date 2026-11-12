import 'password_reset_screen.dart';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../data/profile_photo.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _email = TextEditingController();
  final _pass = TextEditingController();

  Role _role = Role.patient;
  bool _hide = true;
  bool _loading = false;
  String? _error;

  Future<void> _login() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      await context.read<AppState>().signIn(
            _email.text,
            _pass.text,
            _role,
          );
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceFirst('Exception: ', '');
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
    final accent = _role == Role.doctor ? C.purple : C.red;

    return Theme(
      data: buildTheme(accent),
      child: GScaffold(
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const SizedBox(height: 16),
            const Center(
              child: Brand(size: 56),
            ),
            const SizedBox(height: 28),
            Center(
              child: Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: accent.withOpacity(.1),
                  boxShadow: [
                    BoxShadow(
                      color: accent.withOpacity(.25),
                      blurRadius: 40,
                    )
                  ],
                ),
                child: Icon(
                  Icons.favorite_rounded,
                  size: 64,
                  color: accent,
                ),
              ),
            ),
            const SizedBox(height: 24),
            AppCard(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Center(
                    child: Text(
                      'Connexion',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const Center(
                    child: Text(
                      'Accédez à votre espace',
                      style: TextStyle(color: C.muted),
                    ),
                  ),
                  const SizedBox(height: 18),

                  // Champ Email
                  TextField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.mail_outline_rounded),
                      hintText: 'E-mail',
                    ),
                  ),

                  const SizedBox(height: 12),

                  // Champ Mot de passe
                  TextField(
                    controller: _pass,
                    obscureText: _hide,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(
                        Icons.lock_outline_rounded,
                      ),
                      hintText: 'Mot de passe',
                      suffixIcon: IconButton(
                        icon: Icon(
                          _hide
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                        ),
                        onPressed: () {
                          setState(() => _hide = !_hide);
                        },
                      ),
                    ),
                  ),

                  // Mot de passe oublié
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: _loading ? null : () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => PasswordResetScreen(email: _email.text)),
                      ),
                      child: const Text('Mot de passe oublié ?'),
                    ),
                  ),

                  const Text(
                    'Choisissez votre rôle',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                    ),
                  ),

                  const SizedBox(height: 8),

                  Row(
                    children: [
                      Expanded(
                        child: _RoleCard(
                          Icons.person_outline_rounded,
                          'Patient',
                          _role == Role.patient,
                          C.red,
                          () => setState(
                            () => _role = Role.patient,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _RoleCard(
                          Icons.medical_services_outlined,
                          'Médecin',
                          _role == Role.doctor,
                          C.purple,
                          () => setState(
                            () => _role = Role.doctor,
                          ),
                        ),
                      ),
                    ],
                  ),

                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        _error!,
                        style: const TextStyle(
                          color: C.crit,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),

                  const SizedBox(height: 18),

                  // Bouton Connexion
                  FilledButton(
                    onPressed: _loading ? null : _login,
                    child: _loading
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: Colors.white,
                            ),
                          )
                        : const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text('Se connecter'),
                              SizedBox(width: 8),
                              Icon(
                                Icons.arrow_forward_rounded,
                                size: 20,
                              ),
                            ],
                          ),
                  ),

                  // Bouton Créer un compte
                  Center(
                    child: TextButton(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => RegisterScreen(
                              role: _role,
                            ),
                          ),
                        );
                      },
                      child: const Text('Créer un compte'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const DisclaimerNote(compact: true),
          ],
        ),
      ),
    );
  }
}

// --------------------------------------------------
// ROLE CARD
// --------------------------------------------------

class _RoleCard extends StatelessWidget {
  const _RoleCard(
    this.icon,
    this.label,
    this.selected,
    this.color,
    this.onTap,
  );

  final IconData icon;
  final String label;
  final bool selected;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        decoration: BoxDecoration(
          color: selected ? color.withOpacity(.08) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? color : C.line,
            width: selected ? 2 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              vertical: 14,
            ),
            child: Column(
              children: [
                Icon(
                  selected ? Icons.check_circle_rounded : icon,
                  color: selected ? color : C.muted,
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: selected ? color : C.ink,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

// --------------------------------------------------
// REGISTER SCREEN
// --------------------------------------------------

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

            if (_doctor)
              TextField(
                controller: _spec,
                decoration: const InputDecoration(
                  labelText: 'Spécialité',
                ),
              )
            else ...[
              // Age
              DropdownButtonFormField<int>(
                value: _age,
                decoration: InputDecoration(
                  label: Text.rich(
                    TextSpan(
                      children: [
                        const TextSpan(text: 'Âge '),
                        TextSpan(
                          text: '*',
                          style: TextStyle(color: C.red),
                        ),
                      ],
                    ),
                  ),
                ),
                items: [
                  for (var a = 1; a <= 110; a++)
                    DropdownMenuItem(
                      value: a,
                      child: Text('$a ans'),
                    ),
                ],
                onChanged: (v) {
                  setState(() => _age = v ?? _age);
                },
              ),

              const SizedBox(height: 14),

              // Sexe
              Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(text: 'Sexe '),
                    TextSpan(
                      text: '*',
                      style: TextStyle(color: C.red),
                    ),
                  ],
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),

              Row(
                children: [
                  for (final s in const [
                    'Homme',
                    'Femme',
                  ])
                    Expanded(
                      child: RadioListTile<String>(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text(
                          s,
                          style: const TextStyle(
                            fontSize: 13,
                          ),
                        ),
                        value: s,
                        groupValue: _sex,
                        onChanged: (v) {
                          setState(() {
                            _sex = v ?? _sex;
                          });
                        },
                      ),
                    ),
                ],
              ),

              const Text(
                'Pathologies (optionnel)',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                ),
              ),

              const SizedBox(height: 6),

              Wrap(
                spacing: 8,
                children: [
                  for (final c in _conditions)
                    InputChip(
                      label: Text(c),
                      onDeleted: () {
                        setState(() {
                          _conditions.remove(c);
                        });
                      },
                    ),
                ],
              ),

              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _cond,
                      decoration: const InputDecoration(
                        hintText: 'Ajouter une pathologie',
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.add_circle_rounded,
                    ),
                    color: accent,
                    onPressed: () {
                      final v = _cond.text.trim();

                      if (v.isNotEmpty) {
                        setState(() {
                          _conditions.add(v);
                          _cond.clear();
                        });
                      }
                    },
                  ),
                ],
              ),
            ],

            const SizedBox(height: 8),

            // Consentement patient
            if (!_doctor)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _consent,
                onChanged: (v) {
                  setState(() {
                    _consent = v ?? false;
                  });
                },
                title: Text.rich(
                  TextSpan(
                    children: [
                      const TextSpan(
                        text:
                            'Je consens au partage de mes données de santé cardiaque avec mon médecin pour le suivi et les alertes. ',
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
