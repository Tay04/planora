import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../app/app_providers.dart';
import '../../../../core/theme/planora_colors.dart';
import '../../../../core/theme/planora_tokens.dart';
import '../../../../core/theme/planora_typography.dart';
import '../../../../core/utils/map_launcher.dart';
import '../../../../core/widgets/planora_card.dart';
import '../../../../core/widgets/planora_status_tag.dart';
import '../../../plan_hub/domain/trip_models.dart';
import '../../data/geo_weather_repository.dart';

/// Interactive cross-platform `flutter_map` widget (Android, iOS, Flutter Web)
/// displaying Geoapify/OSM map tiles, numbered terracotta stop pins, live route
/// polylines, travel mode selector, and native Google/Apple Maps deep-linking.
class PlanoraRouteMap extends ConsumerStatefulWidget {
  const PlanoraRouteMap({
    super.key,
    required this.trip,
    required this.stops,
    this.height,
    this.selectedStopId,
    this.onStopSelected,
  });

  final Trip trip;
  final List<TripStop> stops;
  final double? height;
  final String? selectedStopId;
  final ValueChanged<TripStop>? onStopSelected;

  @override
  ConsumerState<PlanoraRouteMap> createState() => _PlanoraRouteMapState();
}

class _PlanoraRouteMapState extends ConsumerState<PlanoraRouteMap> {
  static const String _geoapifyTileKey =
      String.fromEnvironment('GEOAPIFY_TILE_KEY');

  final MapController _mapController = MapController();
  String _mode = 'walk';
  RouteDirections? _directions;
  bool _loadingRoute = false;
  TripStop? _focusedStop;

  List<TripStop> get _geoStops =>
      widget.stops.where((s) => s.lat != 0 || s.lng != 0).toList();

  LatLng get _initialCenter {
    final valid = _geoStops;
    if (valid.isNotEmpty) {
      final avgLat =
          valid.map((s) => s.lat).reduce((a, b) => a + b) / valid.length;
      final avgLng =
          valid.map((s) => s.lng).reduce((a, b) => a + b) / valid.length;
      return LatLng(avgLat, avgLng);
    }
    if (widget.trip.destination.lat != 0 || widget.trip.destination.lng != 0) {
      return LatLng(widget.trip.destination.lat, widget.trip.destination.lng);
    }
    return const LatLng(1.3066, 103.8518);
  }

  @override
  void initState() {
    super.initState();
    _loadDirections();
  }

  @override
  void didUpdateWidget(covariant PlanoraRouteMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldIds = oldWidget.stops
        .map((s) => '${s.id}:${s.lat}:${s.lng}:${s.orderRank}')
        .join('|');
    final newIds = widget.stops
        .map((s) => '${s.id}:${s.lat}:${s.lng}:${s.orderRank}')
        .join('|');
    if (oldIds != newIds) {
      _loadDirections();
    }
  }

  Future<void> _loadDirections() async {
    final valid = _geoStops;
    if (valid.length < 2) {
      if (mounted) {
        setState(() {
          _directions = null;
          _loadingRoute = false;
        });
      }
      return;
    }

    if (mounted) setState(() => _loadingRoute = true);
    final repo = ref.read(geoWeatherRepositoryProvider);
    final result = await repo.getDirections(
      waypoints: valid.map((s) => LatLng(s.lat, s.lng)).toList(),
      mode: _mode,
    );
    if (!mounted) return;
    setState(() {
      _directions = result;
      _loadingRoute = false;
    });
  }

  void _recenterMap() {
    final valid = _geoStops;
    if (valid.isEmpty) {
      _mapController.move(_initialCenter, 13.5);
      return;
    }
    if (valid.length == 1) {
      _mapController.move(LatLng(valid.first.lat, valid.first.lng), 15.0);
      return;
    }
    final bounds = LatLngBounds.fromPoints(
      valid.map((s) => LatLng(s.lat, s.lng)).toList(),
    );
    _mapController.fitCamera(
      CameraFit.bounds(
        bounds: bounds,
        padding: const EdgeInsets.all(42),
      ),
    );
  }

  bool get _isWidgetTest =>
      WidgetsBinding.instance.runtimeType.toString().contains('Test');

  String get _tileUrlTemplate => _geoapifyTileKey.isNotEmpty
    ? 'https://maps.geoapify.com/v1/tile/positron/{z}/{x}/{y}.png?apiKey=$_geoapifyTileKey'
    : 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

  String get _attributionLabel => _geoapifyTileKey.isNotEmpty
      ? 'Powered by Geoapify & © OpenStreetMap'
      : '© OpenStreetMap contributors · © CARTO';

  @override
  Widget build(BuildContext context) {
    final validStops = _geoStops;
    final activeStop = _focusedStop ??
        (validStops.isNotEmpty ? validStops.first : null);
    final polylinePoints = _directions?.polyline ??
        validStops.map((s) => LatLng(s.lat, s.lng)).toList();

    final mapWidget = ClipRRect(
      borderRadius: PlanoraRadii.mdBorder,
      child: Stack(
        children: [
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: _initialCenter,
              initialZoom: validStops.length > 1 ? 13.8 : 13.0,
              minZoom: 3,
              maxZoom: 18,
              backgroundColor: PlanoraColors.surfaceSecondary,
            ),
            children: [
              if (!_isWidgetTest)
                TileLayer(
                  urlTemplate: _tileUrlTemplate,
                  userAgentPackageName: 'com.planora.app',
                  evictErrorTileStrategy: EvictErrorTileStrategy.notVisible,
                ),
              if (polylinePoints.length >= 2)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: polylinePoints,
                      strokeWidth: 4,
                      color: PlanoraColors.accent,
                      borderStrokeWidth: 1.5,
                      borderColor: Colors.white,
                    ),
                  ],
                ),
              MarkerLayer(
                markers: validStops.asMap().entries.map((entry) {
                  final idx = entry.key + 1;
                  final stop = entry.value;
                  final isSelected =
                      stop.id == (_focusedStop?.id ?? widget.selectedStopId);
                  return Marker(
                    point: LatLng(stop.lat, stop.lng),
                    width: isSelected ? 40 : 34,
                    height: isSelected ? 40 : 34,
                    child: GestureDetector(
                      onTap: () {
                        setState(() => _focusedStop = stop);
                        widget.onStopSelected?.call(stop);
                      },
                      child: AnimatedContainer(
                        duration: PlanoraDurations.fast,
                        decoration: BoxDecoration(
                          color: isSelected
                              ? PlanoraColors.ctaDark
                              : PlanoraColors.accent,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2.5),
                          boxShadow: PlanoraShadows.card,
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          '$idx',
                          style: PlanoraTypography.monoTag.copyWith(
                            color: Colors.white,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),

          // Top-right Recenter & Route Telemetry Pill
          Positioned(
            top: 10,
            right: 10,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_directions != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: PlanoraColors.surface.withValues(alpha: 0.94),
                      borderRadius: PlanoraRadii.smBorder,
                      border: Border.all(color: PlanoraColors.borderStrong),
                    ),
                    child: Text(
                      _directions!.formattedSummary,
                      style: PlanoraTypography.monoTag.copyWith(
                        color: PlanoraColors.inkPrimary,
                      ),
                    ),
                  ),
                const SizedBox(width: 6),
                Material(
                  color: PlanoraColors.surface.withValues(alpha: 0.94),
                  borderRadius: PlanoraRadii.smBorder,
                  child: InkWell(
                    borderRadius: PlanoraRadii.smBorder,
                    onTap: _recenterMap,
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        borderRadius: PlanoraRadii.smBorder,
                        border: Border.all(color: PlanoraColors.borderStrong),
                      ),
                      child: const Icon(
                        LucideIcons.locateFixed,
                        size: 16,
                        color: PlanoraColors.inkPrimary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Bottom-left OpenStreetMap / Geoapify attribution required by license
          Positioned(
            left: 8,
            bottom: 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: PlanoraColors.surface.withValues(alpha: 0.9),
                borderRadius: PlanoraRadii.smBorder,
                border: Border.all(color: PlanoraColors.border),
              ),
              child: Text(
                _attributionLabel,
                style: PlanoraTypography.monoTag.copyWith(
                  fontSize: 9,
                  color: PlanoraColors.inkMuted,
                ),
              ),
            ),
          ),
        ],
      ),
    );

    return PlanoraCard(
      padding: const EdgeInsets.all(PlanoraSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                LucideIcons.map,
                size: 17,
                color: PlanoraColors.accentInk,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'ROUTE MAP WORKSPACE',
                  overflow: TextOverflow.ellipsis,
                  style: PlanoraTypography.monoKicker.copyWith(
                    color: PlanoraColors.accentInk,
                  ),
                ),
              ),
              if (_loadingRoute)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                PlanoraStatusTag(
                  label: '${validStops.length} PINS',
                  tone: PlanoraTagTone.sage,
                ),
            ],
          ),
          const SizedBox(height: 10),

          // Travel mode selector + Native Maps Deep-Link
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _ModePill(
                label: 'Walk',
                icon: LucideIcons.footprints,
                selected: _mode == 'walk',
                onTap: () {
                  setState(() => _mode = 'walk');
                  _loadDirections();
                },
              ),
              _ModePill(
                label: 'Transit',
                icon: LucideIcons.trainFront,
                selected: _mode == 'transit',
                onTap: () {
                  setState(() => _mode = 'transit');
                  _loadDirections();
                },
              ),
              _ModePill(
                label: 'Drive',
                icon: LucideIcons.car,
                selected: _mode == 'drive',
                onTap: () {
                  setState(() => _mode = 'drive');
                  _loadDirections();
                },
              ),
              if (activeStop != null)
                InkWell(
                  key: const ValueKey('route-map-open-maps-btn'),
                  borderRadius: PlanoraRadii.smBorder,
                  onTap: () async {
                    final navMode = switch (_mode) {
                      'drive' => 'driving',
                      'transit' => 'transit',
                      _ => 'walking',
                    };
                    final useCoords =
                        MapLauncher.areCoordinatesConsistentWithDestination(
                      stopLat: activeStop.lat,
                      stopLng: activeStop.lng,
                      destLat: widget.trip.destination.lat,
                      destLng: widget.trip.destination.lng,
                    );
                    final result = await MapLauncher.openDirections(
                      lat: useCoords ? activeStop.lat : 0,
                      lng: useCoords ? activeStop.lng : 0,
                      label: activeStop.title,
                      address: activeStop.address,
                      city: widget.trip.destination.city,
                      country: widget.trip.destination.country,
                      travelMode: navMode,
                    );
                    if (!result.success && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            result.errorMessage ??
                                'Unable to open maps navigation for "${activeStop.title}".',
                          ),
                        ),
                      );
                    }
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: PlanoraColors.ctaDark,
                      borderRadius: PlanoraRadii.smBorder,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          LucideIcons.navigation,
                          size: 12,
                          color: Colors.white,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'Open in Maps',
                          style: PlanoraTypography.labelLarge.copyWith(
                            fontSize: 11.5,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),

          // Interactive Map Viewport
          if (widget.height != null)
            SizedBox(height: widget.height, child: mapWidget)
          else
            Expanded(child: mapWidget),

          if (activeStop != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: PlanoraColors.surfaceSecondary,
                borderRadius: PlanoraRadii.mdBorder,
                border: Border.all(color: PlanoraColors.border),
              ),
              child: Row(
                children: [
                  const Icon(
                    LucideIcons.mapPin,
                    size: 15,
                    color: PlanoraColors.accentInk,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          activeStop.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PlanoraTypography.titleSmall,
                        ),
                        if (activeStop.address.isNotEmpty)
                          Text(
                            activeStop.address,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PlanoraTypography.bodySmall,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    activeStop.startTime,
                    style: PlanoraTypography.monoTag.copyWith(
                      color: PlanoraColors.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ModePill extends StatelessWidget {
  const _ModePill({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: PlanoraRadii.smBorder,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? PlanoraColors.accentSoft
              : PlanoraColors.surfaceSecondary,
          borderRadius: PlanoraRadii.smBorder,
          border: Border.all(
            color: selected ? PlanoraColors.accent : PlanoraColors.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 12,
              color: selected
                  ? PlanoraColors.accentInk
                  : PlanoraColors.inkSecondary,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: PlanoraTypography.labelLarge.copyWith(
                fontSize: 11.5,
                color: selected
                    ? PlanoraColors.accentInk
                    : PlanoraColors.inkSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
