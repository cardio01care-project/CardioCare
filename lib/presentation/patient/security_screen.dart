import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../login/commun/mot_de_passe_oublie.dart';

class PatientSecurityScreen extends StatefulWidget {
  const PatientSecurityScreen({super.key});

  @override
  State<PatientSecurityScreen> createState() => _PatientSecurityScreenState();
}

class _PatientSecurityScreenState extends State<PatientSecurityScreen> {
  final _formKey = GlobalKey<FormState>();

  final _currentPasswordController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _hideCurrent = true;
  bool _hideNew = true;
  bool _hideConfirm = true;

  @override
  void dispose() {
    _currentPasswordController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  void _submitForm() {
    FocusScope.of(context).unfocus();

    if (!_formKey.currentState!.validate()) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Interface prête. Le changement réel du mot de passe sera connecté au backend.',
        ),
      ),
    );
  }

  Widget _passwordField({
    required String label,
    required String hint,
    required TextEditingController controller,
    required bool hidden,
    required VoidCallback onVisibilityChanged,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: controller,
      obscureText: hidden,
      enableSuggestions: false,
      autocorrect: false,
      validator: validator,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: const Icon(
          Icons.lock_outline_rounded,
          color: C.red,
        ),
        suffixIcon: IconButton(
          tooltip: hidden ? 'Afficher' : 'Masquer',
          onPressed: onVisibilityChanged,
          icon: Icon(
            hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined,
            color: C.muted,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GScaffold(
      title: 'Sécurité',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Modifier le mot de passe',
            style: TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Protégez votre compte CardioCare en utilisant un mot de passe sécurisé.',
            style: TextStyle(
              color: C.muted,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 22),
          AppCard(
            padding: const EdgeInsets.all(16),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Mot de passe actuel',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _passwordField(
                    label: 'Mot de passe actuel',
                    hint: 'Saisissez votre mot de passe actuel',
                    controller: _currentPasswordController,
                    hidden: _hideCurrent,
                    onVisibilityChanged: () {
                      setState(() => _hideCurrent = !_hideCurrent);
                    },
                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return 'Veuillez saisir votre mot de passe actuel';
                      }
                      return null;
                    },
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              const PasswordResetScreen(role: Role.patient),
                        ),
                      ),
                      child: const Text('Mot de passe oublié ?'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Nouveau mot de passe',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _passwordField(
                    label: 'Nouveau mot de passe',
                    hint: 'Saisissez un nouveau mot de passe',
                    controller: _newPasswordController,
                    hidden: _hideNew,
                    onVisibilityChanged: () {
                      setState(() => _hideNew = !_hideNew);
                    },
                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return 'Veuillez saisir un nouveau mot de passe';
                      }
                      if (value.length < 6) {
                        return 'Minimum 6 caractères';
                      }
                      if (value == _currentPasswordController.text) {
                        return 'Choisissez un mot de passe différent';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 8),
                  const Row(
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        size: 16,
                        color: C.muted,
                      ),
                      SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Utilisez au moins 6 caractères.',
                          style: TextStyle(
                            fontSize: 12,
                            color: C.muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  const Text(
                    'Confirmer le nouveau mot de passe',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _passwordField(
                    label: 'Confirmer le mot de passe',
                    hint: 'Saisissez à nouveau le mot de passe',
                    controller: _confirmPasswordController,
                    hidden: _hideConfirm,
                    onVisibilityChanged: () {
                      setState(() => _hideConfirm = !_hideConfirm);
                    },
                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return 'Veuillez confirmer le mot de passe';
                      }
                      if (value != _newPasswordController.text) {
                        return 'Les mots de passe ne correspondent pas';
                      }
                      return null;
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          AppCard(
            color: C.red.withOpacity(.07),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.shield_outlined,
                  color: C.red,
                ),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Ne partagez jamais votre mot de passe. Choisissez un mot de passe personnel et difficile à deviner.',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: C.red,
              foregroundColor: Colors.white,
            ),
            onPressed: _submitForm,
            icon: const Icon(Icons.lock_reset_rounded),
            label: const Text('Modifier le mot de passe'),
          ),
        ],
      ),
    );
  }
}
