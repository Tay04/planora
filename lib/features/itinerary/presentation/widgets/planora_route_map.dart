import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../app/app_providers.dart';
import '../../../../core/theme/planora_assets.dart';
import '../../../../core/theme/planora_colors.dart';
import '../../../../core/theme/planora_tokens.dart';
import '../../../../core/theme/planora_typography.dart';
import '../../../../core/widgets/planora_card.dart';
import '../../../../core/widgets/planora_status_tag.dart';
import '../../../plan_hub/domain/trip_models.dart';
import '../../data/geo_weather_repository.dart';

/// Interactive cross-platform `flutter_map` widget (Android, iOS, Flutter Web)
/// displaying Geoapify/OSM map tiles, numbered terracotta stop pins, live route
/// polylines, and map recenter control.
class PlanoraRouteMap extends ConsumerStatefulWidget {
  const PlanoraRouteMap({
    super.key,
    required this.trip,
    required this.stops,
    this.height,
    this.selectedStopId,
    this.onStopSelected,
    this.fullScreen = false,
    this.floatingControlsBottom = 16,
    this.showFloatingControls = true,
  });

  final Trip trip;
  final List<TripStop> stops;
  final double? height;
  final String? selectedStopId;
  final ValueChanged<TripStop>? onStopSelected;
  final bool fullScreen;
  final double floatingControlsBottom;
  final bool showFloatingControls;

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
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant PlanoraRouteMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldIds = oldWidget.stops
        .map((s) => '${s.id}:${s.lat}:${s.lng}:${s.orderRank}:${s.transitToNext?.mode ?? ""}')
        .join('|');
    final newIds = widget.stops
        .map((s) => '${s.id}:${s.lat}:${s.lng}:${s.orderRank}:${s.transitToNext?.mode ?? ""}')
        .join('|');
    if (oldIds != newIds) {
      _focusedStop = null;
      _loadDirections();
      if (widget.fullScreen) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted ||
              WidgetsBinding.instance.lifecycleState ==
                  AppLifecycleState.detached) {
            return;
          }
          try {
            _recenterMap();
          } catch (_) {
            // MapController may not be attached yet during route transitions.
          }
        });
      }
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

    // Check if stops specify per-leg transport modes (Walk / Drive).
    final perLegModes = <String>[];
    for (int i = 0; i < valid.length - 1; i++) {
      final saved = valid[i].transitToNext?.mode;
      perLegModes.add(saved == 'drive' ? 'drive' : 'walk');
    }
    final hasMixedPerLegModes = perLegModes.toSet().length > 1;
    final hasSingleSavedDrive = perLegModes.isNotEmpty &&
        perLegModes.every((m) => m == 'drive');

    RouteDirections? result;
    if (hasMixedPerLegModes) {
      final legFutures = <Future<RouteDirections?>>[];
      for (int i = 0; i < valid.length - 1; i++) {
        legFutures.add(
          repo.getDirections(
            waypoints: [
              LatLng(valid[i].lat, valid[i].lng),
              LatLng(valid[i + 1].lat, valid[i + 1].lng),
            ],
            mode: perLegModes[i],
          ),
        );
      }
      final legs = await Future.wait(legFutures);
      final combinedPolyline = <LatLng>[];
      int totalDist = 0;
      int totalDur = 0;
      for (int i = 0; i < legs.length; i++) {
        final leg = legs[i];
        if (leg != null) {
          totalDist += leg.totalDistanceM;
          totalDur += leg.totalDurationMin;
          if (combinedPolyline.isNotEmpty && leg.polyline.isNotEmpty) {
            combinedPolyline.addAll(leg.polyline.skip(1));
          } else {
            combinedPolyline.addAll(leg.polyline);
          }
        } else {
          combinedPolyline.add(LatLng(valid[i].lat, valid[i].lng));
          combinedPolyline.add(LatLng(valid[i + 1].lat, valid[i + 1].lng));
        }
      }
      result = RouteDirections(
        mode: 'mixed',
        totalDistanceM: totalDist,
        totalDurationMin: totalDur,
        polyline: combinedPolyline,
        provider: 'geoapify-mixed',
        fallbackUsed: legs.any((l) => l?.fallbackUsed == true),
      );
    } else {
      final effectiveMode = hasSingleSavedDrive ? 'drive' : _mode;
      if (hasSingleSavedDrive && mounted) {
        _mode = 'drive';
      }
      result = await repo.getDirections(
        waypoints: valid.map((s) => LatLng(s.lat, s.lng)).toList(),
        mode: effectiveMode,
      );
    }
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

    if (widget.fullScreen) {
      return Stack(
        children: [
          Positioned.fill(
            child: FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: _initialCenter,
                initialZoom: validStops.length > 1 ? 13.5 : 13.0,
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
                      alignment: Alignment.center,
                      child: GestureDetector(
                        key: ValueKey('map-pin-${stop.id}'),
                        onTap: () {
                          setState(() => _focusedStop = stop);
                          widget.onStopSelected?.call(stop);
                        },
                        child: AnimatedContainer(
                          duration: PlanoraDurations.fast,
                          decoration: BoxDecoration(
                            color: isSelected
                                ? PlanoraColors.inkPrimary
                                : PlanoraColors.accent,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white,
                              width: isSelected ? 3 : 2.2,
                            ),
                            boxShadow: PlanoraShadows.card,
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            '$idx',
                            style: PlanoraTypography.monoTag.copyWith(
                              color: Colors.white,
                              fontSize: isSelected ? 13 : 11.5,
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),

          // Floating Location Recenter Button (Walk/Drive & summary pill removed)
          if (widget.showFloatingControls)
            Positioned(
              right: 12,
              bottom: widget.floatingControlsBottom,
              child: Material(
                color: PlanoraColors.surface.withValues(alpha: 0.96),
                shape: const CircleBorder(),
                elevation: 2,
                child: InkWell(
                  key: const ValueKey('route-map-recenter-btn'),
                  customBorder: const CircleBorder(),
                  onTap: _recenterMap,
                  child: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: PlanoraColors.borderStrong),
                    ),
                    child: const Icon(
                      LucideIcons.locateFixed,
                      size: 17,
                      color: PlanoraColors.inkPrimary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    }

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
                  final markerAsset = PlanoraAssets.mapMarkerAsset(
                    index: entry.key,
                    total: validStops.length,
                    category: stop.category,
                  );
                  return Marker(
                    point: LatLng(stop.lat, stop.lng),
                    width: isSelected ? 46 : 40,
                    height: isSelected ? 46 : 40,
                    alignment: Alignment.topCenter,
                    child: GestureDetector(
                      onTap: () {
                        setState(() => _focusedStop = stop);
                        widget.onStopSelected?.call(stop);
                      },
                      child: Stack(
                        alignment: Alignment.center,
                        clipBehavior: Clip.none,
                        children: [
                          Image.asset(
                            markerAsset,
                            width: isSelected ? 44 : 38,
                            height: isSelected ? 44 : 38,
                            fit: BoxFit.contain,
                          ),
                          Positioned(
                            top: -2,
                            right: -2,
                            child: Container(
                              width: 18,
                              height: 18,
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? PlanoraColors.inkPrimary
                                    : PlanoraColors.accent,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white,
                                  width: 1.5,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                '$idx',
                                style: PlanoraTypography.monoTag.copyWith(
                                  color: Colors.white,
                                  fontSize: 9.5,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),

          // Top-right Recenter button
          Positioned(
            top: 10,
            right: 10,
            child: Material(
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
              Image.asset(
                PlanoraAssets.icRoute,
                width: 22,
                height: 22,
                fit: BoxFit.contain,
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
