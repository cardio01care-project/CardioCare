import 'package:flutter/material.dart';

class ChampsNouveauMotDePasse extends StatefulWidget {
  const ChampsNouveauMotDePasse({
    super.key,
    required this.motDePasse,
    required this.confirmation,
    required this.actif,
  });

  final TextEditingController motDePasse;
  final TextEditingController confirmation;
  final bool actif;

  @override
  State<ChampsNouveauMotDePasse> createState() =>
      _ChampsNouveauMotDePasseState();
}

class _ChampsNouveauMotDePasseState extends State<ChampsNouveauMotDePasse> {
  bool _masquerNouveau = true;
  bool _masquerConfirmation = true;

  Widget _oeil(bool masque, VoidCallback onPressed) => IconButton(
        tooltip: masque ? 'Afficher' : 'Masquer',
        onPressed: onPressed,
        icon: Icon(
          masque ? Icons.visibility_off_outlined : Icons.visibility_outlined,
        ),
      );

  @override
  Widget build(BuildContext context) => Column(
        children: [
          TextFormField(
            controller: widget.motDePasse,
            enabled: widget.actif,
            obscureText: _masquerNouveau,
            keyboardType: TextInputType.visiblePassword,
            decoration: InputDecoration(
              labelText: 'Nouveau mot de passe',
              suffixIcon: _oeil(
                _masquerNouveau,
                () => setState(() => _masquerNouveau = !_masquerNouveau),
              ),
            ),
            validator: (value) => (value ?? '').length < 6
                ? 'Saisissez au moins 6 caractères.'
                : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: widget.confirmation,
            enabled: widget.actif,
            obscureText: _masquerConfirmation,
            decoration: InputDecoration(
              labelText: 'Confirmer le mot de passe',
              suffixIcon: _oeil(
                _masquerConfirmation,
                () => setState(
                    () => _masquerConfirmation = !_masquerConfirmation),
              ),
            ),
            validator: (value) => value == widget.motDePasse.text
                ? null
                : 'Les mots de passe doivent être identiques.',
          ),
        ],
      );
}
