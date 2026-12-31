import 'package:material_ui/material_ui.dart';

import '../../data/sample_routes.dart';
import '../../l10n/l10n.dart';
import '../../models/ride_models.dart';
import '../../theme/app_theme.dart';
import '../ride_hud/route_elevation_painter.dart';

/// Route import & smoothing inspection screen showing Raw vs Smoothed elevation
/// and grade charts, detected climbs, Wattage Pacer setup, and compliant
/// Mapy.com / OSM / Google Maps import cards.
class RoutesScreen extends StatefulWidget {
  const RoutesScreen({
    super.key,
    required this.activeRoute,
    required this.riderMassKg,
    required this.smoothnessPreset,
    required this.onLoadGpxRoute,
    required this.onReconditionPreset,
    required this.onAddPacer,
    required this.onClearPacers,
  });

  final LoadedRouteInfo? activeRoute;
  final double riderMassKg;
  final SmoothnessPreset smoothnessPreset;
  final void Function(String name, String gpxXml, SmoothnessPreset preset)
      onLoadGpxRoute;
  final ValueChanged<SmoothnessPreset> onReconditionPreset;
  final void Function(String name, double powerWatts) onAddPacer;
  final VoidCallback onClearPacers;

  @override
  State<RoutesScreen> createState() => _RoutesScreenState();
}

class _RoutesScreenState extends State<RoutesScreen> {
  final TextEditingController _gpxController = TextEditingController();
  late SmoothnessPreset _selectedPreset;
  double _pacerWatts = 220;
  bool _useWkg = false;
  String? _lastGpxXml;
  String _lastRouteName = 'Jested Ridge Switchbacks';
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _selectedPreset = widget.smoothnessPreset;
  }

  @override
  void didUpdateWidget(covariant RoutesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.smoothnessPreset != widget.smoothnessPreset) {
      _selectedPreset = widget.smoothnessPreset;
    }
  }

  @override
  void dispose() {
    _gpxController.dispose();
    super.dispose();
  }

  void _loadSample() {
    final xml = buildSampleNoisyMountainGpx();
    _lastGpxXml = xml;
    _lastRouteName = 'Jested Ridge Switchbacks';
    _tryLoad(_lastRouteName, xml, _selectedPreset);
  }

  void _loadCustomGpx(AppLocalizations l10n) {
    final xml = _gpxController.text.trim();
    if (xml.isEmpty) {
      setState(() => _errorText = l10n.errorPasteGpxFirst);
      return;
    }
    _lastGpxXml = xml;
    _lastRouteName = l10n.customGpxRouteName;
    _tryLoad(_lastRouteName, xml, _selectedPreset);
  }

  void _tryLoad(String name, String xml, SmoothnessPreset preset) {
    try {
      widget.onLoadGpxRoute(name, xml, preset);
      setState(() => _errorText = null);
    } catch (err) {
      setState(() => _errorText = err.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final route = widget.activeRoute;
    final pacerWkg =
        widget.riderMassKg > 0 ? _pacerWatts / widget.riderMassKg : 0.0;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.routesHeaderTitle,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      FilledButton.icon(
                        key: const Key('load_sample_gpx_btn'),
                        onPressed: _loadSample,
                        icon: const Icon(Icons.terrain),
                        label: Text(l10n.btnLoadSampleGpx),
                      ),
                      SegmentedButton<SmoothnessPreset>(
                        segments: SmoothnessPreset.values
                            .map(
                              (p) => ButtonSegment(
                                value: p,
                                label: Text(p.localizedLabel(l10n)),
                              ),
                            )
                            .toList(),
                        selected: {_selectedPreset},
                        onSelectionChanged: (sel) {
                          final preset = sel.first;
                          setState(() => _selectedPreset = preset);
                          if (_lastGpxXml != null) {
                            _tryLoad(_lastRouteName, _lastGpxXml!, preset);
                          } else {
                            widget.onReconditionPreset(preset);
                          }
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _gpxController,
                    maxLines: 3,
                    decoration: InputDecoration(
                      labelText: l10n.labelPasteGpx,
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => _loadCustomGpx(l10n),
                        icon: const Icon(Icons.upload_file),
                        label: Text(l10n.btnConditionPastedGpx),
                      ),
                    ],
                  ),
                  if (_errorText != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _errorText!,
                      style: const TextStyle(color: AppColors.heartRate),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (route != null) ...[
            _buildConditionedComparisonCard(l10n, route),
            const SizedBox(height: 12),
            _buildClimbsCard(l10n, route),
            const SizedBox(height: 12),
          ],
          _buildPacerCard(l10n, pacerWkg),
          const SizedBox(height: 12),
          _buildProviderCards(l10n),
        ],
      ),
    );
  }

  Widget _buildConditionedComparisonCard(
    AppLocalizations l10n,
    LoadedRouteInfo route,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.routePresetHeading(
                route.name,
                route.preset.localizedLabel(l10n),
              ),
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.routeStatsSummary(
                (route.totalDistanceMeters / 1000).toStringAsFixed(2),
                route.totalAscentMeters.round(),
                route.totalDescentMeters.round(),
                route.maxRawGradePercent.toStringAsFixed(1),
                route.maxSmoothedGradePercent.toStringAsFixed(1),
              ),
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              l10n.chartElevationComparison,
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 4),
            SizedBox(
              height: 150,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border),
                ),
                child: CustomPaint(
                  painter: ElevationProfilePainter(
                    points: route.points,
                    riderDistanceMeters: 0,
                    showRawOverlay: true,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              l10n.chartGradeComparison,
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 4),
            SizedBox(
              height: 130,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border),
                ),
                child: CustomPaint(
                  painter: GradeComparisonPainter(points: route.points),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildClimbsCard(AppLocalizations l10n, LoadedRouteInfo route) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.detectedClimbsTitle(route.climbs.length),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            if (route.climbs.isEmpty)
              Text(
                l10n.noClimbsDetected,
                style: const TextStyle(color: AppColors.textSecondary),
              )
            else
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columnSpacing: 18,
                  headingRowHeight: 36,
                  dataRowMinHeight: 34,
                  dataRowMaxHeight: 40,
                  columns: [
                    const DataColumn(label: Text('#')),
                    DataColumn(label: Text(l10n.colStart)),
                    DataColumn(label: Text(l10n.colLength)),
                    DataColumn(label: Text(l10n.colGain)),
                    DataColumn(label: Text(l10n.colAvgPercent)),
                    DataColumn(label: Text(l10n.colMaxPercent)),
                  ],
                  rows: route.climbs
                      .map(
                        (c) => DataRow(
                          cells: [
                            DataCell(Text('${c.index}')),
                            DataCell(
                              Text(
                                '${(c.startDistanceMeters / 1000).toStringAsFixed(2)} km',
                              ),
                            ),
                            DataCell(
                              Text('${(c.lengthMeters / 1000).toStringAsFixed(2)} km'),
                            ),
                            DataCell(Text('${c.elevationGainMeters.round()} m')),
                            DataCell(Text('${c.avgGradePercent.toStringAsFixed(1)}%')),
                            DataCell(Text('${c.maxGradePercent.toStringAsFixed(1)}%')),
                          ],
                        ),
                      )
                      .toList(),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildPacerCard(AppLocalizations l10n, double pacerWkg) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.pacerCardTitle,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Slider(
                    min: 100,
                    max: 400,
                    divisions: 60,
                    value: _pacerWatts.clamp(100, 400),
                    onChanged: (v) => setState(() => _pacerWatts = v),
                  ),
                ),
                SizedBox(
                  width: 96,
                  child: Text(
                    _useWkg
                        ? '${pacerWkg.toStringAsFixed(2)} W/kg'
                        : '${_pacerWatts.round()} W',
                    textAlign: TextAlign.right,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilterChip(
                  label: Text(l10n.chipShowWkg),
                  selected: _useWkg,
                  onSelected: (v) => setState(() => _useWkg = v),
                ),
                FilledButton.tonalIcon(
                  onPressed: () {
                    final label = _useWkg
                        ? '${pacerWkg.toStringAsFixed(1)} W/kg Bot'
                        : '${_pacerWatts.round()} W Bot';
                    widget.onAddPacer(label, _pacerWatts);
                  },
                  icon: const Icon(Icons.directions_bike, size: 18),
                  label: Text(l10n.btnAddPacer),
                ),
                TextButton(
                  onPressed: widget.onClearPacers,
                  child: Text(l10n.btnClearPacers),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProviderCards(AppLocalizations l10n) {
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        _ProviderCard(
          title: l10n.providerMapyTitle,
          badge: l10n.providerMapyBadge,
          description: l10n.providerMapyDesc,
          icon: Icons.map_outlined,
        ),
        _ProviderCard(
          title: l10n.providerOsmTitle,
          badge: l10n.providerOsmBadge,
          description: l10n.providerOsmDesc,
          icon: Icons.public,
        ),
        _ProviderCard(
          title: l10n.providerGoogleTitle,
          badge: l10n.providerGoogleBadge,
          description: l10n.providerGoogleDesc,
          icon: Icons.link,
        ),
      ],
    );
  }
}

class _ProviderCard extends StatelessWidget {
  const _ProviderCard({
    required this.title,
    required this.badge,
    required this.description,
    required this.icon,
  });

  final String title;
  final String badge;
  final String description;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 320,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: AppColors.primary, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                badge,
                style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.positive,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                description,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
