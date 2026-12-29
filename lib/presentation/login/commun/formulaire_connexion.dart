import '../patient/activation_patient.dart';
import '../patient/patient_account_activation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme.dart';
import '../../../core/widgets.dart';
import '../../../data/models.dart';
import '../../../state/app_state.dart';

import '../secretaire/activation_secretaire.dart';
import 'inscription.dart';
import 'mot_de_passe_oublie.dart';

class LoginForm extends StatefulWidget {
  const LoginForm({super.key, required this.role, required this.onRoleChanged});
  final Role role;
  final ValueChanged<Role> onRoleChanged;

  @override
  State<LoginForm> createState() => _LoginFormState();
}

class _LoginFormState extends State<LoginForm> {
  final _email = TextEditingController();
  final _pass = TextEditingController();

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
            widget.role,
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
  void didUpdateWidget(LoginForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.role != widget.role) {
      _email.clear();
      _pass.clear();
      _error = null;
      _hide = true;
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _pass.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppCard(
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
                onPressed: _loading
                    ? null
                    : () => Navigator.of(context).push(
                          MaterialPageRoute(
                              builder: (_) => PasswordResetScreen(
                                  email: _email.text, role: widget.role)),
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
                  child: RoleCard(
                    Icons.person_outline_rounded,
                    'Patient',
                    widget.role == Role.patient,
                    C.red,
                    () => widget.onRoleChanged(Role.patient),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: RoleCard(
                    Icons.headset_mic_outlined,
                    'Ass. méd.',
                    widget.role == Role.secretary,
                    C.teal,
                    () => widget.onRoleChanged(Role.secretary),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: RoleCard(
                    Icons.medical_services_outlined,
                    'Médecin',
                    widget.role == Role.doctor,
                    C.purple,
                    () => widget.onRoleChanged(Role.doctor),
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

            if (widget.role == Role.secretary && secretaryActivationEnabled)
              Center(
                child: TextButton.icon(
                  icon: const Icon(Icons.lock_open_rounded),
                  label: const Text('Activer mon compte'),
                  onPressed: _loading
                      ? null
                      : () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => SecretaryActivationScreen(
                                email: _email.text.trim(),
                              ),
                            ),
                          ),
                ),
              ),

            // Bouton Créer un compte (pas pour la secrétaire : son compte est
            // créé par son médecin)
            if (widget.role == Role.secretary)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Center(
                  child: Text(
                    'Votre compte est créé par votre médecin.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: C.muted),
                  ),
                ),
              )
            else if (widget.role == Role.doctor)
              Center(
                child: TextButton.icon(
                  icon: const Icon(Icons.person_add_outlined),
                  label: const Text('Créer mon compte'),
                  onPressed: _loading
                      ? null
                      : () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) =>
                                  const RegisterScreen(role: Role.doctor),
                            ),
                          ),
                ),
              )
            else if (widget.role == Role.patient && patientActivationEnabled)
              Center(
                child: TextButton.icon(
                  icon: const Icon(Icons.lock_open_rounded),
                  label: const Text('Activer mon compte'),
                  onPressed: _loading
                      ? null
                      : () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const PatientAccountActivationScreen(),
                            ),
                          ),
                ),
              ),
          ],
        ),
      );
}

class RoleCard extends StatelessWidget {
  const RoleCard(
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
              horizontal: 6,
            ),
            child: Column(
              children: [
                Icon(
                  selected ? Icons.check_circle_rounded : icon,
                  color: selected ? color : C.muted,
                ),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: selected ? color : Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}
