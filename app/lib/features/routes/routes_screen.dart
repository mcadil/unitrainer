import 'package:material_ui/material_ui.dart';

import '../../data/sample_routes.dart';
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
    required this.onAddPacer,
    required this.onClearPacers,
  });

  final LoadedRouteInfo? activeRoute;
  final double riderMassKg;
  final SmoothnessPreset smoothnessPreset;
  final void Function(String name, String gpxXml, SmoothnessPreset preset)
      onLoadGpxRoute;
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

  void _loadCustomGpx() {
    final xml = _gpxController.text.trim();
    if (xml.isEmpty) {
      setState(() => _errorText = 'Paste GPX XML first or load the sample route.');
      return;
    }
    _lastGpxXml = xml;
    _lastRouteName = 'Custom GPX Route';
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
    final route = widget.activeRoute;
    final pacerWkg =
        widget.riderMassKg > 0 ? _pacerWatts / widget.riderMassKg : 0.0;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Routes & Stage 1 Elevation Denoising',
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
                        label: const Text('Load Sample Noisy Mountain GPX'),
                      ),
                      SegmentedButton<SmoothnessPreset>(
                        segments: SmoothnessPreset.values
                            .map((p) => ButtonSegment(value: p, label: Text(p.label)))
                            .toList(),
                        selected: {_selectedPreset},
                        onSelectionChanged: (sel) {
                          final preset = sel.first;
                          setState(() => _selectedPreset = preset);
                          if (_lastGpxXml != null) {
                            _tryLoad(_lastRouteName, _lastGpxXml!, preset);
                          }
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _gpxController,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Paste custom GPX XML (<trkpt> or <rtept>)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _loadCustomGpx,
                        icon: const Icon(Icons.upload_file),
                        label: const Text('Condition Pasted GPX'),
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
            _buildConditionedComparisonCard(route),
            const SizedBox(height: 12),
            _buildClimbsCard(route),
            const SizedBox(height: 12),
          ],
          _buildPacerCard(pacerWkg),
          const SizedBox(height: 12),
          _buildProviderCards(),
        ],
      ),
    );
  }

  Widget _buildConditionedComparisonCard(LoadedRouteInfo route) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${route.name}  •  ${route.preset.label} Preset',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            ),
            const SizedBox(height: 4),
            Text(
              '${(route.totalDistanceMeters / 1000).toStringAsFixed(2)} km  •  '
              'Ascent ${route.totalAscentMeters.round()} m  •  '
              'Descent ${route.totalDescentMeters.round()} m  •  '
              'Peak Raw Grade ${route.maxRawGradePercent.toStringAsFixed(1)}% -> '
              'Smoothed ${route.maxSmoothedGradePercent.toStringAsFixed(1)}%',
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'Elevation: Raw (red) vs. Smoothed (colored)',
              style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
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
            const Text(
              'Grade %: Raw Sawtooth (red) vs. Curvature-Clamped (green)',
              style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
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

  Widget _buildClimbsCard(LoadedRouteInfo route) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Detected Climbs (${route.climbs.length})',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            if (route.climbs.isEmpty)
              const Text(
                'No sustained climbs >= 3.0% over >= 300 m detected.',
                style: TextStyle(color: AppColors.textSecondary),
              )
            else
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columnSpacing: 18,
                  headingRowHeight: 36,
                  dataRowMinHeight: 34,
                  dataRowMaxHeight: 40,
                  columns: const [
                    DataColumn(label: Text('#')),
                    DataColumn(label: Text('Start')),
                    DataColumn(label: Text('Length')),
                    DataColumn(label: Text('Gain')),
                    DataColumn(label: Text('Avg %')),
                    DataColumn(label: Text('Max %')),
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

  Widget _buildPacerCard(double pacerWkg) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Virtual Wattage Pacer',
              style: TextStyle(fontWeight: FontWeight.w700),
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
                  label: const Text('Show W/kg'),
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
                  label: const Text('Add Pacer'),
                ),
                TextButton(
                  onPressed: widget.onClearPacers,
                  child: const Text('Clear Pacers'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProviderCards() {
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: const [
        _ProviderCard(
          title: 'Mapy.com REST API v1',
          badge: 'Road & MTB + Elevation',
          description:
              'Uses /v1/routing/route and /v1/elevation batched up to 256 points '
              'with X-Mapy-Api-Key header auth and share-URL waypoint extraction.',
          icon: Icons.map_outlined,
        ),
        _ProviderCard(
          title: 'OpenStreetMap (BRouter / Valhalla)',
          badge: 'Self-Hosted / Open',
          description:
              'Generates cycling profile requests returning open GeoJSON tracks '
              'directly into Stage 1 route conditioning.',
          icon: Icons.public,
        ),
        _ProviderCard(
          title: 'Google Maps Link Import',
          badge: 'ToS-Compliant Re-Route',
          description:
              'Extracts waypoints solely from user-pasted Google Maps URLs or '
              'KML <coordinates>, then fetches compliant geometry and elevation '
              'from OSM or Mapy.com.',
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
