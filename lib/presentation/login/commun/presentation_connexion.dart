import 'package:flutter/material.dart';

import '../../../core/theme.dart';
import '../../../core/widgets.dart';

class LoginLayout extends StatelessWidget {
  const LoginLayout(
      {super.key,
      required this.accent,
      required this.icon,
      required this.form});
  final Color accent;
  final IconData icon;
  final Widget form;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: buildTheme(accent, brightness: Theme.of(context).brightness),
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
                  icon,
                  size: 64,
                  color: accent,
                ),
              ),
            ),
            const SizedBox(height: 24),
            form,
            const SizedBox(height: 16),
            const DisclaimerNote(compact: true),
          ],
        ),
      ),
    );
  }
}
