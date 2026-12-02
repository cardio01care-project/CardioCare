import 'package:flutter/material.dart';

import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../data/secretary_store.dart';

/// Ouvre une page de l'espace secrétaire en lui transmettant le store (les
/// pages ouvertes avec Navigator.push sont au-dessus du Provider du shell).
void pushSec(BuildContext context, Widget page) {
  final store = context.read<SecretaryStore>();
  Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ChangeNotifierProvider.value(value: store, child: page)));
}

String sinceLabel(DateTime d) {
  final diff = DateTime.now().difference(d);
  if (diff.inMinutes < 1) return 'À l’instant';
  if (diff.inMinutes < 60) return 'Il y a ${diff.inMinutes} min';
  if (diff.inHours < 24) return 'Il y a ${diff.inHours} h';
  return 'Il y a ${diff.inDays} j';
}

String dayLabel(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Petite pastille de statut colorée.
class StatusChip extends StatelessWidget {
  const StatusChip(this.label, this.color, {super.key});
  final String label;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
            color: color.withOpacity(.12),
            borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(label,
              style: TextStyle(
                  color: color, fontSize: 12, fontWeight: FontWeight.w800)),
        ]),
      );
}

/// Palette turquoise de l'espace assistant médical.
class SecColors {
  static const deep = Color(0xFF00695F);
  static const mid = C.teal;
  static const soft = Color(0xFFE3F4F2);
}

/// Tuile de statistique moderne : fond teinté, pastille d'icône, grand
/// chiffre de la couleur de la tuile.
class SecStat extends StatelessWidget {
  const SecStat(this.n, this.label, this.icon, this.color, this.onTap,
      {super.key});
  final int n;
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        elevation: 0,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 104),
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: color.withOpacity(.18)),
                gradient: LinearGradient(
                    colors: [color.withOpacity(.14), color.withOpacity(.04)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight)),
            child: Row(children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                    color: color, borderRadius: BorderRadius.circular(14)),
                child: Icon(icon, color: Colors.white, size: 24),
              ),
              const SizedBox(width: 14),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text('$n',
                        style: TextStyle(
                            color: color,
                            fontSize: 28,
                            fontWeight: FontWeight.w900,
                            height: 1.05)),
                    Text(label,
                        style: const TextStyle(
                            color: C.ink,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700)),
                  ])),
            ]),
          ),
        ),
      );
}

/// Bouton d'action rapide moderne : pastille d'icône teintée + flèche.
class SecAction extends StatelessWidget {
  const SecAction(this.icon, this.label, this.color, this.onTap, {super.key});
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: C.line),
                boxShadow: [
                  BoxShadow(
                      color: color.withOpacity(.10),
                      blurRadius: 16,
                      offset: const Offset(0, 6))
                ]),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                              color: color.withOpacity(.12),
                              borderRadius: BorderRadius.circular(12)),
                          child: Icon(icon, color: color, size: 22),
                        ),
                        Icon(Icons.arrow_outward_rounded,
                            size: 18, color: color.withOpacity(.7)),
                      ]),
                  Text(label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                          height: 1.25)),
                ]),
          ),
        ),
      );
}

/// Pastille d'icône arrondie et teintée (style commun de l'espace).
class IconBadge extends StatelessWidget {
  const IconBadge(this.icon, this.color, {super.key, this.size = 44});
  final IconData icon;
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
            color: color.withOpacity(.12),
            borderRadius: BorderRadius.circular(size * .32)),
        child: Icon(icon, color: color, size: size * .52),
      );
}

/// Carte moderne : fond blanc, bord fin, ombre douce.
class SecCard extends StatelessWidget {
  const SecCard({super.key, required this.child, this.onTap, this.accent});
  final Widget child;
  final VoidCallback? onTap;
  final Color? accent;
  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: (accent ?? C.teal).withOpacity(.14)),
                boxShadow: [
                  BoxShadow(
                      color: (accent ?? C.teal).withOpacity(.08),
                      blurRadius: 14,
                      offset: const Offset(0, 5))
                ]),
            child: child,
          ),
        ),
      );
}

/// Titre de page avec sous-titre.
class SecTitle extends StatelessWidget {
  const SecTitle(this.title, this.subtitle, {super.key, this.trailing});
  final String title, subtitle;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title,
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
          Text(subtitle, style: const TextStyle(color: C.muted)),
        ])),
        if (trailing != null) trailing!,
      ]);
}

/// Initiales dans un cercle turquoise teinté.
class InitialsAvatar extends StatelessWidget {
  const InitialsAvatar(this.name, {super.key});
  final String name;
  @override
  Widget build(BuildContext context) {
    final parts = name.trim().split(RegExp(r'\s+'));
    final ini = parts.length > 1
        ? '${parts.first[0]}${parts.last[0]}'
        : name.isEmpty ? '?' : name[0];
    return CircleAvatar(
        radius: 23,
        backgroundColor: SecColors.soft,
        child: Text(ini.toUpperCase(),
            style: const TextStyle(
                color: SecColors.deep, fontWeight: FontWeight.w900)));
  }
}

/// Sélecteur segmenté moderne (remplace les anciens boutons de filtre) :
/// une capsule blanche avec une pastille turquoise animée sur l'option
/// choisie, et un petit compteur.
class SecSegmented<T> extends StatelessWidget {
  const SecSegmented(
      {super.key,
      required this.options,
      required this.value,
      required this.onChanged});

  /// (valeur, libellé, compteur)
  final List<(T, String, int)> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: C.line),
            boxShadow: [
              BoxShadow(
                  color: C.teal.withOpacity(.06),
                  blurRadius: 12,
                  offset: const Offset(0, 4))
            ]),
        child: Row(children: [
          for (final o in options)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(o.$1),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOut,
                  padding:
                      const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                  decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      gradient: o.$1 == value
                          ? const LinearGradient(
                              colors: [SecColors.deep, SecColors.mid])
                          : null),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(o.$2,
                          style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 13.5,
                              color: o.$1 == value ? Colors.white : C.muted)),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 1),
                        decoration: BoxDecoration(
                            color: o.$1 == value
                                ? Colors.white.withOpacity(.25)
                                : SecColors.soft,
                            borderRadius: BorderRadius.circular(10)),
                        child: Text('${o.$3}',
                            style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: o.$1 == value
                                    ? Colors.white
                                    : SecColors.deep)),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
        ]),
      );
}
