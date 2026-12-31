import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../models/ride_models.dart';
import '../../theme/app_theme.dart';
import '../ride_hud/route_elevation_painter.dart';

/// Visual custom interval builder producing `workout-engine`-compatible JSON
/// with live Rust-calculated TSS / IF / kJ preview and block profile chart.
class WorkoutBuilderScreen extends StatefulWidget {
  const WorkoutBuilderScreen({
    super.key,
    required this.ftpWatts,
    required this.estimateWorkout,
    required this.onStartCustomWorkout,
  });

  final double ftpWatts;
  final WorkoutEstimate Function(CustomWorkoutDefinition) estimateWorkout;
  final ValueChanged<CustomWorkoutDefinition> onStartCustomWorkout;

  @override
  State<WorkoutBuilderScreen> createState() => _WorkoutBuilderScreenState();
}

class _WorkoutBuilderScreenState extends State<WorkoutBuilderScreen> {
  final TextEditingController _nameController =
      TextEditingController(text: 'Custom Sweet Spot Builder');
  final List<CustomWorkoutBlock> _blocks = [
    const CustomWorkoutBlock(
      type: CustomBlockType.warmupRamp,
      durationSeconds: 300,
      startPowerValue: 0.45,
      endPowerValue: 0.75,
      label: 'Warmup',
    ),
    const CustomWorkoutBlock(
      type: CustomBlockType.repeat,
      durationSeconds: 180,
      startPowerValue: 0.90,
      endPowerValue: 0.90,
      repeatCount: 3,
      offDurationSeconds: 90,
      offPowerValue: 0.55,
      cadenceTargetRpm: 90,
      label: 'Sweet Spot',
    ),
    const CustomWorkoutBlock(
      type: CustomBlockType.cooldownRamp,
      durationSeconds: 300,
      startPowerValue: 0.65,
      endPowerValue: 0.40,
      label: 'Cooldown',
    ),
  ];

  WorkoutEstimate? _estimate;
  String? _errorText;
  bool _emptyBlocksError = false;

  @override
  void initState() {
    super.initState();
    _refreshEstimate();
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  CustomWorkoutDefinition _buildDefinition({AppLocalizations? l10n}) {
    return CustomWorkoutDefinition(
      name: _nameController.text.trim().isEmpty
          ? (l10n?.builderDefaultName ?? 'Custom Workout')
          : _nameController.text.trim(),
      description: l10n?.builderDefaultDescription ??
          'Built in UniTrainer Custom Interval Builder',
      blocks: List.unmodifiable(_blocks),
    );
  }

  void _refreshEstimate() {
    if (_blocks.isEmpty) {
      setState(() {
        _estimate = null;
        _errorText = null;
        _emptyBlocksError = true;
      });
      return;
    }
    try {
      final est = widget.estimateWorkout(_buildDefinition());
      setState(() {
        _estimate = est;
        _errorText = null;
        _emptyBlocksError = false;
      });
    } catch (err) {
      setState(() {
        _estimate = null;
        _errorText = err.toString();
        _emptyBlocksError = false;
      });
    }
  }

  void _addBlock(CustomBlockType type) {
    final CustomWorkoutBlock block;
    switch (type) {
      case CustomBlockType.warmupRamp:
        block = const CustomWorkoutBlock(
          type: CustomBlockType.warmupRamp,
          durationSeconds: 300,
          startPowerValue: 0.45,
          endPowerValue: 0.75,
        );
      case CustomBlockType.steady:
        block = const CustomWorkoutBlock(
          type: CustomBlockType.steady,
          durationSeconds: 300,
          startPowerValue: 0.85,
          endPowerValue: 0.85,
          cadenceTargetRpm: 88,
        );
      case CustomBlockType.cooldownRamp:
        block = const CustomWorkoutBlock(
          type: CustomBlockType.cooldownRamp,
          durationSeconds: 300,
          startPowerValue: 0.65,
          endPowerValue: 0.40,
        );
      case CustomBlockType.freeRideSlope:
        block = const CustomWorkoutBlock(
          type: CustomBlockType.freeRideSlope,
          durationSeconds: 300,
          startPowerValue: 0.70,
          endPowerValue: 0.70,
          gradePercent: 2.5,
        );
      case CustomBlockType.repeat:
        block = const CustomWorkoutBlock(
          type: CustomBlockType.repeat,
          durationSeconds: 60,
          startPowerValue: 1.10,
          endPowerValue: 1.10,
          repeatCount: 4,
          offDurationSeconds: 60,
          offPowerValue: 0.55,
        );
    }
    setState(() => _blocks.add(block));
    _refreshEstimate();
  }

  void _updateBlock(int index, CustomWorkoutBlock updated) {
    setState(() => _blocks[index] = updated);
    _refreshEstimate();
  }

  void _removeBlock(int index) {
    setState(() => _blocks.removeAt(index));
    _refreshEstimate();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final est = _estimate;
    final displayError =
        _emptyBlocksError ? l10n.builderAddBlockError : _errorText;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.builderTitle),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              key: const Key('builder_start_btn'),
              onPressed: _blocks.isEmpty || displayError != null
                  ? null
                  : () {
                      widget.onStartCustomWorkout(
                        _buildDefinition(l10n: l10n),
                      );
                      Navigator.of(context).pop();
                    },
              icon: const Icon(Icons.play_arrow),
              label: Text(l10n.btnStartRide),
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _nameController,
                      decoration: InputDecoration(
                        labelText: l10n.labelWorkoutName,
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 130,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: AppColors.background,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: CustomPaint(
                          painter: WorkoutProfilePainter(
                            blocks: _blocks,
                            ftpWatts: widget.ftpWatts,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (displayError != null)
                      Text(
                        displayError,
                        style: const TextStyle(color: AppColors.heartRate),
                      )
                    else if (est != null)
                      Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        children: [
                          Chip(
                            label: Text(
                              l10n.chipDuration(
                                formatDurationMmSs(est.totalDurationSeconds),
                              ),
                            ),
                          ),
                          Chip(
                            label: Text('TSS: ${est.estimatedTss.round()}'),
                          ),
                          Chip(
                            label: Text('IF: ${est.estimatedIf.toStringAsFixed(2)}'),
                          ),
                          Chip(
                            label: Text(
                              l10n.chipWork(est.estimatedWorkKj.round()),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: CustomBlockType.values
                  .map(
                    (type) => ActionChip(
                      key: Key('add_block_${type.name}'),
                      avatar: const Icon(Icons.add, size: 16),
                      label: Text(type.localizedLabel(l10n)),
                      onPressed: () => _addBlock(type),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 12),
            for (var i = 0; i < _blocks.length; i++) ...[
              _BlockEditorCard(
                index: i,
                block: _blocks[i],
                ftpWatts: widget.ftpWatts,
                onChanged: (updated) => _updateBlock(i, updated),
                onDelete: () => _removeBlock(i),
              ),
              const SizedBox(height: 10),
            ],
          ],
        ),
      ),
    );
  }
}

class _BlockEditorCard extends StatelessWidget {
  const _BlockEditorCard({
    required this.index,
    required this.block,
    required this.ftpWatts,
    required this.onChanged,
    required this.onDelete,
  });

  final int index;
  final CustomWorkoutBlock block;
  final double ftpWatts;
  final ValueChanged<CustomWorkoutBlock> onChanged;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final safeFtp = ftpWatts > 0 ? ftpWatts : 250.0;
    final isWatts = block.useAbsoluteWatts;
    final powerLabel = isWatts
        ? '${block.startPowerValue.round()} W'
        : '${(block.startPowerValue * 100).round()}% FTP';
    final offPowerLabel = isWatts
        ? '${block.offPowerValue.round()} W'
        : '${(block.offPowerValue * 100).round()}% FTP';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '#${index + 1}  ${block.type.localizedLabel(l10n)}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                if (block.type != CustomBlockType.freeRideSlope)
                  TextButton(
                    key: Key('toggle_units_$index'),
                    onPressed: () {
                      double convert(double v) => isWatts
                          ? (v / safeFtp).clamp(0.3, 1.6)
                          : (v * safeFtp).clamp(50.0, 500.0);
                      onChanged(
                        block.copyWith(
                          useAbsoluteWatts: !isWatts,
                          startPowerValue: convert(block.startPowerValue),
                          endPowerValue: convert(block.endPowerValue),
                          offPowerValue: convert(block.offPowerValue),
                        ),
                      );
                    },
                    child: Text(
                      isWatts
                          ? l10n.btnSwitchToPercentFtp
                          : l10n.btnSwitchToWatts,
                    ),
                  ),
                IconButton(
                  onPressed: onDelete,
                  icon: const Icon(Icons.delete_outline),
                  tooltip: l10n.tooltipRemoveBlock,
                ),
              ],
            ),
            Row(
              children: [
                SizedBox(
                  width: 82,
                  child: Text(
                    l10n.labelDuration,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                Expanded(
                  child: Slider(
                    min: 30,
                    max: 1200,
                    divisions: 39,
                    value: block.durationSeconds.clamp(30, 1200),
                    onChanged: (v) =>
                        onChanged(block.copyWith(durationSeconds: v)),
                  ),
                ),
                SizedBox(
                  width: 54,
                  child: Text(
                    formatDurationMmSs(block.durationSeconds),
                    textAlign: TextAlign.right,
                  ),
                ),
              ],
            ),
            if (block.type == CustomBlockType.freeRideSlope)
              Row(
                children: [
                  SizedBox(
                    width: 82,
                    child: Text(
                      l10n.labelGrade,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  Expanded(
                    child: Slider(
                      min: -8,
                      max: 14,
                      divisions: 44,
                      value: block.gradePercent.clamp(-8, 14),
                      onChanged: (v) =>
                          onChanged(block.copyWith(gradePercent: v)),
                    ),
                  ),
                  SizedBox(
                    width: 54,
                    child: Text(
                      '${block.gradePercent.toStringAsFixed(1)}%',
                      textAlign: TextAlign.right,
                    ),
                  ),
                ],
              )
            else
              Row(
                children: [
                  SizedBox(
                    width: 82,
                    child: Text(
                      block.type == CustomBlockType.steady
                          ? l10n.labelTarget
                          : l10n.labelStartOn,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  Expanded(
                    child: Slider(
                      min: isWatts ? 50 : 0.30,
                      max: isWatts ? 500 : 1.60,
                      value: block.startPowerValue
                          .clamp(isWatts ? 50 : 0.30, isWatts ? 500 : 1.60),
                      onChanged: (v) =>
                          onChanged(block.copyWith(startPowerValue: v)),
                    ),
                  ),
                  SizedBox(
                    width: 68,
                    child: Text(powerLabel, textAlign: TextAlign.right),
                  ),
                ],
              ),
            if (block.type == CustomBlockType.warmupRamp ||
                block.type == CustomBlockType.cooldownRamp)
              Row(
                children: [
                  SizedBox(
                    width: 82,
                    child: Text(
                      l10n.labelEndTarget,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  Expanded(
                    child: Slider(
                      min: isWatts ? 50 : 0.30,
                      max: isWatts ? 500 : 1.60,
                      value: block.endPowerValue
                          .clamp(isWatts ? 50 : 0.30, isWatts ? 500 : 1.60),
                      onChanged: (v) =>
                          onChanged(block.copyWith(endPowerValue: v)),
                    ),
                  ),
                  SizedBox(
                    width: 68,
                    child: Text(
                      isWatts
                          ? '${block.endPowerValue.round()} W'
                          : '${(block.endPowerValue * 100).round()}% FTP',
                      textAlign: TextAlign.right,
                    ),
                  ),
                ],
              ),
            if (block.type == CustomBlockType.repeat) ...[
              Row(
                children: [
                  SizedBox(
                    width: 82,
                    child: Text(
                      l10n.labelRecovery,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  Expanded(
                    child: Slider(
                      min: isWatts ? 50 : 0.30,
                      max: isWatts ? 500 : 1.60,
                      value: block.offPowerValue
                          .clamp(isWatts ? 50 : 0.30, isWatts ? 500 : 1.60),
                      onChanged: (v) =>
                          onChanged(block.copyWith(offPowerValue: v)),
                    ),
                  ),
                  SizedBox(
                    width: 68,
                    child: Text(offPowerLabel, textAlign: TextAlign.right),
                  ),
                ],
              ),
              Row(
                children: [
                  SizedBox(
                    width: 82,
                    child: Text(
                      l10n.labelRepeats,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  Expanded(
                    child: Slider(
                      min: 1,
                      max: 12,
                      divisions: 11,
                      value: block.repeatCount.toDouble().clamp(1, 12),
                      onChanged: (v) =>
                          onChanged(block.copyWith(repeatCount: v.round())),
                    ),
                  ),
                  SizedBox(
                    width: 54,
                    child: Text(
                      '${block.repeatCount}x',
                      textAlign: TextAlign.right,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
