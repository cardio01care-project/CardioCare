import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../domain/monitor_controller.dart';

class ThresholdsInfoScreen extends StatelessWidget {
  const ThresholdsInfoScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final thresholds = context.watch<MonitorController>().thresholds;

    return GScaffold(
      title: 'Seuils de détection',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Vos seuils cardiaques',
            style: TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Ces valeurs permettent de détecter les variations de votre rythme cardiaque.',
            style: TextStyle(
              color: C.muted,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 22),

          // Seuil bas
          AppCard(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: C.blue.withOpacity(.10),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    Icons.arrow_downward_rounded,
                    color: C.blue,
                    size: 26,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Seuil minimum',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Text(
                        'Bradycardie',
                        style: TextStyle(
                          color: C.muted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  '${thresholds.low}',
                  style: const TextStyle(
                    fontSize: 27,
                    fontWeight: FontWeight.w900,
                    color: C.blue,
                  ),
                ),
                const SizedBox(width: 5),
                const Text(
                  'BPM',
                  style: TextStyle(
                    color: C.muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // Seuil haut
          AppCard(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: C.red.withOpacity(.10),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    Icons.arrow_upward_rounded,
                    color: C.red,
                    size: 26,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Seuil maximum',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Text(
                        'Tachycardie',
                        style: TextStyle(
                          color: C.muted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  '${thresholds.high}',
                  style: const TextStyle(
                    fontSize: 27,
                    fontWeight: FontWeight.w900,
                    color: C.red,
                  ),
                ),
                const SizedBox(width: 5),
                const Text(
                  'BPM',
                  style: TextStyle(
                    color: C.muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // Plage de détection
          AppCard(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Plage de détection',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 18),
                ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: Container(
                          height: 12,
                          color: C.blue,
                        ),
                      ),
                      Expanded(
                        flex: 4,
                        child: Container(
                          height: 12,
                          color: C.ok,
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Container(
                          height: 12,
                          color: C.red,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '< ${thresholds.low} BPM',
                      style: const TextStyle(
                        color: C.blue,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '${thresholds.low}–${thresholds.high} BPM',
                      style: const TextStyle(
                        color: C.ok,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '> ${thresholds.high} BPM',
                      style: const TextStyle(
                        color: C.red,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 18),

          AppCard(
            color: C.blue.withOpacity(.07),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  color: C.blue,
                ),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Ces seuils sont définis par votre médecin selon votre profil. Vous pouvez les consulter, mais seul votre médecin peut les modifier.',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 18),
          const DisclaimerNote(),
        ],
      ),
    );
  }
}
