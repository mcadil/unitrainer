import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../models/ride_models.dart';
import '../../theme/app_theme.dart';
import 'workout_builder_screen.dart';

/// Displays FTP Power Tests (Ramp Test & Allen/Coggan 20-min FTP Test), the 8
/// built-in structured workouts from Rust, and entry into the Custom Interval Builder.
class WorkoutsScreen extends StatelessWidget {
  const WorkoutsScreen({
    super.key,
    required this.ftpWatts,
    required this.catalog,
    required this.estimateWorkout,
    required this.onStartWorkoutByName,
    required this.onStartCustomWorkout,
  });

  final double ftpWatts;
  final List<WorkoutCatalogEntry> catalog;
  final WorkoutEstimate Function(CustomWorkoutDefinition) estimateWorkout;
  final ValueChanged<String> onStartWorkoutByName;
  final ValueChanged<CustomWorkoutDefinition> onStartCustomWorkout;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final powerTests = catalog.where((w) => w.isPowerTest).toList();
    final structured = catalog.where((w) => !w.isPowerTest).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.workoutsHeaderTitle,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                  Text(
                    l10n.workoutsScaledToFtp(ftpWatts.round()),
                    style: const TextStyle(color: AppColors.textSecondary),
                  ),
                ],
              ),
              FilledButton.icon(
                key: const Key('open_builder_btn'),
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => WorkoutBuilderScreen(
                        ftpWatts: ftpWatts,
                        estimateWorkout: estimateWorkout,
                        onStartCustomWorkout: onStartCustomWorkout,
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.tune),
                label: Text(l10n.btnCustomBuilder),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            l10n.sectionFtpPowerTests,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 700;
              final cards = powerTests
                  .map(
                    (w) => _WorkoutCard(
                      entry: w,
                      accent: AppColors.heartRate,
                      onStart: () => onStartWorkoutByName(w.name),
                    ),
                  )
                  .toList();
              if (isWide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < cards.length; i++) ...[
                      if (i > 0) const SizedBox(width: 12),
                      Expanded(child: cards[i]),
                    ],
                  ],
                );
              }
              return Column(
                children: [
                  for (var i = 0; i < cards.length; i++) ...[
                    if (i > 0) const SizedBox(height: 10),
                    cards[i],
                  ],
                ],
              );
            },
          ),
          const SizedBox(height: 20),
          Text(
            l10n.sectionBuiltInLibrary,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 900 ? 2 : 1;
              const spacing = 12.0;
              final cardWidth = (constraints.maxWidth - spacing * (cols - 1)) / cols;
              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: structured
                    .map(
                      (w) => SizedBox(
                        width: cardWidth,
                        child: _WorkoutCard(
                          entry: w,
                          accent: AppColors.power,
                          onStart: () => onStartWorkoutByName(w.name),
                        ),
                      ),
                    )
                    .toList(),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _WorkoutCard extends StatelessWidget {
  const _WorkoutCard({
    required this.entry,
    required this.accent,
    required this.onStart,
  });

  final WorkoutCatalogEntry entry;
  final Color accent;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  entry.isPowerTest ? Icons.speed : Icons.fitness_center,
                  color: accent,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    entry.name,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              entry.description,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${formatDurationMmSs(entry.durationSeconds)}  •  '
                  'TSS ${entry.estimatedTss.round()}  •  '
                  'IF ${entry.estimatedIf.toStringAsFixed(2)}  •  '
                  '${entry.estimatedWorkKj.round()} kJ',
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ),
                FilledButton.tonal(
                  onPressed: onStart,
                  child: Text(l10n.btnStart),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
