import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../app/app_providers.dart';
import '../../../core/responsive/planora_breakpoints.dart';
import '../../../core/theme/planora_colors.dart';
import '../../../core/theme/planora_tokens.dart';
import '../../../core/theme/planora_typography.dart';
import '../../itinerary/data/geo_weather_repository.dart';
import '../domain/trip_models.dart';

/// Selected destination item stored in the New Trip builder state.
class _SelectedDestination {
  const _SelectedDestination({
    required this.id,
    required this.label,
    required this.city,
    required this.country,
    required this.subtitle,
    this.lat = 0,
    this.lng = 0,
  });

  final String id;
  final String label;
  final String city;
  final String country;
  final String subtitle;
  final double lat;
  final double lng;
}

/// Result returned by the "How long would you like to stay?" picker.
class _DurationSelection {
  const _DurationSelection.specific({
    required DateTime this.startDate,
    required DateTime this.endDate,
  })  : mode = TravelDateMode.specificDates,
        flexibleDays = null;

  const _DurationSelection.flexible({
    required int days,
  })  : mode = TravelDateMode.flexibleDuration,
        startDate = null,
        endDate = null,
        flexibleDays = days;

  final TravelDateMode mode;
  final DateTime? startDate;
  final DateTime? endDate;
  final int? flexibleDays;

  int get totalDays {
    if (mode == TravelDateMode.flexibleDuration) {
      return (flexibleDays ?? 1).clamp(1, 30);
    }
    if (startDate != null && endDate != null) {
      return (endDate!.difference(startDate!).inDays + 1).clamp(1, 30);
    }
    return 1;
  }

  String get displayLabel {
    if (mode == TravelDateMode.flexibleDuration) {
      final d = totalDays;
      return d == 1 ? '1 day' : '$d days';
    }
    final fmt = DateFormat('MMM d E');
    if (startDate != null && endDate != null) {
      if (DateUtils.isSameDay(startDate, endDate)) {
        return '${fmt.format(startDate!)} · 1 day';
      }
      return '${fmt.format(startDate!)} – ${fmt.format(endDate!)}';
    }
    return 'Start Date – End Date';
  }
}

/// Curated fallback destination catalog so destination autocomplete works
/// instantaneously in Offline Demo Mode and enriches Geoapify live results.
const List<_SelectedDestination> _kCuratedDestinations = [
  _SelectedDestination(
    id: 'cur-tokyo',
    label: 'Tokyo, Japan',
    city: 'Tokyo',
    country: 'Japan',
    subtitle: 'Kanto Region, Japan',
    lat: 35.6762,
    lng: 139.6503,
  ),
  _SelectedDestination(
    id: 'cur-kyoto',
    label: 'Kyoto, Japan',
    city: 'Kyoto',
    country: 'Japan',
    subtitle: 'Kansai Region, Japan',
    lat: 35.0116,
    lng: 135.7681,
  ),
  _SelectedDestination(
    id: 'cur-osaka',
    label: 'Osaka, Japan',
    city: 'Osaka',
    country: 'Japan',
    subtitle: 'Kansai Region, Japan',
    lat: 34.6937,
    lng: 135.5023,
  ),
  _SelectedDestination(
    id: 'cur-seoul',
    label: 'Seoul, South Korea',
    city: 'Seoul',
    country: 'South Korea',
    subtitle: 'Seoul Capital Area, South Korea',
    lat: 37.5665,
    lng: 126.9780,
  ),
  _SelectedDestination(
    id: 'cur-busan',
    label: 'Busan, South Korea',
    city: 'Busan',
    country: 'South Korea',
    subtitle: 'Yeongnam Region, South Korea',
    lat: 35.1796,
    lng: 129.0756,
  ),
  _SelectedDestination(
    id: 'cur-penang',
    label: 'Penang, Malaysia',
    city: 'Penang',
    country: 'Malaysia',
    subtitle: 'George Town, Penang, Malaysia',
    lat: 5.4141,
    lng: 100.3288,
  ),
  _SelectedDestination(
    id: 'cur-kl',
    label: 'Kuala Lumpur, Malaysia',
    city: 'Kuala Lumpur',
    country: 'Malaysia',
    subtitle: 'Federal Territory, Malaysia',
    lat: 3.1390,
    lng: 101.6869,
  ),
  _SelectedDestination(
    id: 'cur-langkawi',
    label: 'Langkawi, Malaysia',
    city: 'Langkawi',
    country: 'Malaysia',
    subtitle: 'Kedah, Malaysia',
    lat: 6.3500,
    lng: 99.8000,
  ),
  _SelectedDestination(
    id: 'cur-singapore',
    label: 'Singapore',
    city: 'Singapore',
    country: 'Singapore',
    subtitle: 'Singapore',
    lat: 1.3521,
    lng: 103.8198,
  ),
  _SelectedDestination(
    id: 'cur-bangkok',
    label: 'Bangkok, Thailand',
    city: 'Bangkok',
    country: 'Thailand',
    subtitle: 'Central Thailand',
    lat: 13.7563,
    lng: 100.5018,
  ),
  _SelectedDestination(
    id: 'cur-chiangmai',
    label: 'Chiang Mai, Thailand',
    city: 'Chiang Mai',
    country: 'Thailand',
    subtitle: 'Northern Thailand',
    lat: 18.7883,
    lng: 98.9853,
  ),
  _SelectedDestination(
    id: 'cur-bali',
    label: 'Bali, Indonesia',
    city: 'Bali',
    country: 'Indonesia',
    subtitle: 'Ubud & Denpasar, Indonesia',
    lat: -8.4095,
    lng: 115.1889,
  ),
  _SelectedDestination(
    id: 'cur-taipei',
    label: 'Taipei, Taiwan',
    city: 'Taipei',
    country: 'Taiwan',
    subtitle: 'Northern Taiwan',
    lat: 25.0330,
    lng: 121.5654,
  ),
  _SelectedDestination(
    id: 'cur-hongkong',
    label: 'Hong Kong',
    city: 'Hong Kong',
    country: 'Hong Kong',
    subtitle: 'Hong Kong SAR',
    lat: 22.3193,
    lng: 114.1694,
  ),
  _SelectedDestination(
    id: 'cur-paris',
    label: 'Paris, France',
    city: 'Paris',
    country: 'France',
    subtitle: 'Ile-de-France, France',
    lat: 48.8566,
    lng: 2.3522,
  ),
  _SelectedDestination(
    id: 'cur-london',
    label: 'London, United Kingdom',
    city: 'London',
    country: 'United Kingdom',
    subtitle: 'Greater London, United Kingdom',
    lat: 51.5074,
    lng: -0.1278,
  ),
  _SelectedDestination(
    id: 'cur-rome',
    label: 'Rome, Italy',
    city: 'Rome',
    country: 'Italy',
    subtitle: 'Lazio, Italy',
    lat: 41.9028,
    lng: 12.4964,
  ),
  _SelectedDestination(
    id: 'cur-zurich',
    label: 'Zurich, Switzerland',
    city: 'Zurich',
    country: 'Switzerland',
    subtitle: 'Zurich Canton, Switzerland',
    lat: 47.3769,
    lng: 8.5417,
  ),
  _SelectedDestination(
    id: 'cur-sydney',
    label: 'Sydney, Australia',
    city: 'Sydney',
    country: 'Australia',
    subtitle: 'New South Wales, Australia',
    lat: -33.8688,
    lng: 151.2093,
  ),
  _SelectedDestination(
    id: 'cur-melbourne',
    label: 'Melbourne, Australia',
    city: 'Melbourne',
    country: 'Australia',
    subtitle: 'Victoria, Australia',
    lat: -37.8136,
    lng: 144.9631,
  ),
  _SelectedDestination(
    id: 'cur-nyc',
    label: 'New York, United States',
    city: 'New York',
    country: 'United States',
    subtitle: 'New York State, United States',
    lat: 40.7128,
    lng: -74.0060,
  ),
];

/// Standalone New Trip Screen (`/plan/new`) following Planora A+B+D design tokens:
/// 1. Progressive destination search ("Where would you like to go?") with Geoapify
///    autocomplete, highlighted query matches, and removable destination pills.
/// 2. Trip duration selector ("How long would you like to stay?") supporting both
///    Specific Dates (multi-month range calendar) and Flexible Days (1-30 wheel).
/// 3. Pinned bottom bar with "Plan with AI" handoff and "Confirm & Create" CTA.
class NewTripScreen extends ConsumerStatefulWidget {
  const NewTripScreen({super.key});

  @override
  ConsumerState<NewTripScreen> createState() => _NewTripScreenState();
}

class _NewTripScreenState extends ConsumerState<NewTripScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  final List<_SelectedDestination> _destinations = [];
  _DurationSelection? _duration;

  List<_SelectedDestination> _suggestions = const [];
  bool _isSearching = false;
  bool _isCreating = false;
  String? _validationBanner;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _searchFocus.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _onSearchChanged(String raw) {
    final query = raw.trim();
    _debounce?.cancel();
    setState(() => _validationBanner = null);

    if (query.isEmpty) {
      setState(() {
        _suggestions = const [];
        _isSearching = false;
      });
      return;
    }

    // Immediate local catalog matches for zero-latency feedback
    final localMatches = _filterCurated(query);
    setState(() {
      _suggestions = localMatches;
      _isSearching = query.length >= 2;
    });

    if (query.length < 2) return;

    _debounce = Timer(const Duration(milliseconds: 280), () async {
      try {
        final remote = await ref
            .read(geoWeatherRepositoryProvider)
            .searchPlaces(query: query);
        if (!mounted || _searchCtrl.text.trim() != query) return;

        final merged = <_SelectedDestination>[];
        final seenKeys = <String>{};

        void addUnique(_SelectedDestination item) {
          final key = '${item.city.toLowerCase()}|${item.country.toLowerCase()}';
          if (seenKeys.add(key)) merged.add(item);
        }

        for (final local in localMatches) {
          addUnique(local);
        }
        for (final r in remote) {
          addUnique(_fromPlaceSuggestion(r));
        }

        setState(() {
          _suggestions = merged.take(8).toList();
          _isSearching = false;
        });
      } catch (_) {
        if (mounted) setState(() => _isSearching = false);
      }
    });
  }

  List<_SelectedDestination> _filterCurated(String query) {
    final lower = query.toLowerCase();
    return _kCuratedDestinations.where((item) {
      return item.label.toLowerCase().contains(lower) ||
          item.city.toLowerCase().contains(lower) ||
          item.country.toLowerCase().contains(lower) ||
          item.subtitle.toLowerCase().contains(lower);
    }).toList();
  }

  _SelectedDestination _fromPlaceSuggestion(PlaceSuggestion place) {
    final city = place.city.isNotEmpty ? place.city : place.title;
    final country = place.country;
    final label = (country.isNotEmpty &&
            !city.toLowerCase().contains(country.toLowerCase()))
        ? '$city, $country'
        : city;
    final subtitle = place.address.isNotEmpty
        ? place.address
        : (country.isNotEmpty ? country : place.title);
    return _SelectedDestination(
      id: place.placeId.isNotEmpty
          ? place.placeId
          : 'geo-${city.toLowerCase()}-${country.toLowerCase()}',
      label: label,
      city: city,
      country: country,
      subtitle: subtitle,
      lat: place.lat,
      lng: place.lng,
    );
  }

  void _addDestination(_SelectedDestination destination) {
    final alreadyAdded = _destinations.any(
      (d) =>
          d.city.toLowerCase() == destination.city.toLowerCase() &&
          d.country.toLowerCase() == destination.country.toLowerCase(),
    );
    setState(() {
      if (!alreadyAdded) {
        _destinations.add(destination);
      }
      _searchCtrl.clear();
      _suggestions = const [];
      _isSearching = false;
      _validationBanner = null;
    });
    _searchFocus.unfocus();
  }

  void _addCustomQueryDestination(String rawQuery) {
    final clean = rawQuery.trim();
    if (clean.length < 2) return;
    final parts = clean.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    final city = parts.first;
    final country = parts.length > 1 ? parts.last : '';
    _addDestination(
      _SelectedDestination(
        id: 'custom-${clean.toLowerCase()}',
        label: clean,
        city: city,
        country: country,
        subtitle: country.isNotEmpty ? country : 'Custom destination',
      ),
    );
  }

  void _removeDestination(int index) {
    setState(() {
      _destinations.removeAt(index);
      _validationBanner = null;
    });
  }

  Future<void> _openDurationPicker() async {
    _searchFocus.unfocus();
    final isCompact = context.isCompact;
    final current = _duration;

    final _DurationSelection? result;
    if (isCompact) {
      result = await showModalBottomSheet<_DurationSelection>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) => _DurationPickerSheet(
          initialSelection: current,
          isDialog: false,
        ),
      );
    } else {
      result = await showDialog<_DurationSelection>(
        context: context,
        builder: (ctx) => Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480, maxHeight: 680),
            child: _DurationPickerSheet(
              initialSelection: current,
              isDialog: true,
            ),
          ),
        ),
      );
    }

    if (result != null && mounted) {
      setState(() {
        _duration = result;
        _validationBanner = null;
      });
    }
  }

  String _detectDestinationCurrency(_SelectedDestination dest) {
    final hay = '${dest.city} ${dest.country} ${dest.label}'.toLowerCase();
    if (hay.contains('japan') ||
        hay.contains('tokyo') ||
        hay.contains('kyoto') ||
        hay.contains('osaka')) {
      return 'JPY';
    }
    if (hay.contains('korea') || hay.contains('seoul') || hay.contains('busan')) {
      return 'KRW';
    }
    if (hay.contains('malaysia') ||
        hay.contains('penang') ||
        hay.contains('kuala lumpur') ||
        hay.contains('langkawi')) {
      return 'MYR';
    }
    if (hay.contains('singapore')) return 'SGD';
    if (hay.contains('thailand') ||
        hay.contains('bangkok') ||
        hay.contains('phuket') ||
        hay.contains('chiang mai')) {
      return 'THB';
    }
    if (hay.contains('indonesia') || hay.contains('bali') || hay.contains('jakarta')) {
      return 'IDR';
    }
    if (hay.contains('taiwan') || hay.contains('taipei')) return 'TWD';
    if (hay.contains('hong kong')) return 'HKD';
    if (hay.contains('united kingdom') || hay.contains('london')) return 'GBP';
    if (hay.contains('switzerland') || hay.contains('zurich')) return 'CHF';
    if (hay.contains('australia') ||
        hay.contains('sydney') ||
        hay.contains('melbourne')) {
      return 'AUD';
    }
    if (hay.contains('france') ||
        hay.contains('paris') ||
        hay.contains('italy') ||
        hay.contains('rome') ||
        hay.contains('spain') ||
        hay.contains('germany')) {
      return 'EUR';
    }
    if (hay.contains('united states') || hay.contains('new york')) return 'USD';
    return 'USD';
  }

  String _buildAutoTripTitle() {
    final cityNames = _destinations.map((d) => d.city).toList();
    final placeSummary = cityNames.length == 1
        ? cityNames.first
        : (cityNames.length == 2
            ? '${cityNames[0]} & ${cityNames[1]}'
            : '${cityNames.first} + ${cityNames.length - 1} More');
    final dur = _duration;
    if (dur == null) return '$placeSummary Trip';
    final days = dur.totalDays;
    return days == 1 ? '$placeSummary Day Trip' : '$placeSummary $days-Day Trip';
  }

  void _handlePlanWithAi() {
    if (_destinations.isEmpty) {
      setState(() => _validationBanner = 'Please select at least one destination first.');
      return;
    }
    final destText = _destinations.map((d) => d.label).join(' and ');
    final dur = _duration;

    final String prompt;
    if (dur == null) {
      prompt = 'Help me plan a trip to $destText.';
    } else if (dur.mode == TravelDateMode.flexibleDuration) {
      final d = dur.totalDays;
      prompt = 'Help me plan a $d-day flexible trip to $destText.';
    } else {
      final fmt = DateFormat('d MMMM yyyy');
      prompt =
          'Help me plan a trip to $destText from ${fmt.format(dur.startDate!)} to ${fmt.format(dur.endDate!)}.';
    }

    ref.read(pendingAiPromptProvider.notifier).setPrompt(prompt);
    context.go('/ask-ai');
  }

  Future<void> _handleConfirmCreate() async {
    if (_isCreating) return;
    if (_destinations.isEmpty) {
      setState(() => _validationBanner = 'Please add a destination to continue.');
      return;
    }

    // Never invent fake dates: prompt the user to choose Specific Dates or Flexible Days
    if (_duration == null) {
      setState(
        () => _validationBanner =
            'Choose specific travel dates or flexible days before creating your trip.',
      );
      await _openDurationPicker();
      if (_duration == null || !mounted) return;
    }

    final user = ref.read(authStateProvider).value;
    final profile = ref.read(userProfileProvider).value;
    if (user == null) return;

    setState(() {
      _isCreating = true;
      _validationBanner = null;
    });

    try {
      final primary = _destinations.first;
      final dur = _duration!;
      final currency = _detectDestinationCurrency(primary);
      final title = _buildAutoTripTitle();
      final citySummary = _destinations.map((d) => d.city).join(' · ');

      final created = await ref.read(tripRepositoryProvider).createTrip(
            uid: user.uid,
            ownerName: profile?.displayName ?? user.displayName,
            ownerInitials: profile?.initials ?? 'TR',
            title: title,
            destinationCity: citySummary,
            destinationCountry: primary.country,
            destinationLat: primary.lat,
            destinationLng: primary.lng,
            travelDateMode: dur.mode,
            startDate: dur.startDate,
            endDate: dur.endDate,
            tripDuration: dur.totalDays,
            baseCurrency: currency,
            budgetMinor: 0,
          );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Created "${created.title}"')),
      );
      context.pushReplacement('/plan/${created.id}');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isCreating = false;
        _validationBanner = 'Could not create trip right now: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchCtrl.text.trim();
    final hasDestinations = _destinations.isNotEmpty;
    final showSuggestions = query.isNotEmpty;
    final isDesktop = !context.isCompact;

    return Scaffold(
      backgroundColor: PlanoraColors.canvas,
      appBar: AppBar(
        backgroundColor: PlanoraColors.canvas,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(LucideIcons.arrowLeft, size: 22),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/plan');
            }
          },
        ),
        title: isDesktop
            ? Text(
                'NEW TRIP',
                style: PlanoraTypography.monoKicker.copyWith(
                  color: PlanoraColors.inkMuted,
                ),
              )
            : null,
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  isDesktop ? 28 : 20,
                  isDesktop ? 20 : 12,
                  isDesktop ? 28 : 20,
                  32,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // ── Section 1: Where would you like to go? ──
                        Text(
                          'Where would you like to go?',
                          style: PlanoraTypography.headlineLarge.copyWith(
                            fontSize: isDesktop ? 26 : 23,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Destination Input Card (with selected chips + search input)
                        AnimatedContainer(
                          duration: PlanoraDurations.fast,
                          decoration: BoxDecoration(
                            color: PlanoraColors.surface,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: _searchFocus.hasFocus
                                  ? PlanoraColors.accent.withValues(alpha: 0.65)
                                  : PlanoraColors.border,
                              width: _searchFocus.hasFocus ? 1.5 : 1,
                            ),
                            boxShadow: _searchFocus.hasFocus
                                ? PlanoraShadows.floating
                                : PlanoraShadows.card,
                          ),
                          padding: EdgeInsets.fromLTRB(
                            16,
                            hasDestinations ? 14 : 6,
                            12,
                            6,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (hasDestinations) ...[
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: List.generate(
                                    _destinations.length,
                                    (index) {
                                      final dest = _destinations[index];
                                      return Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 7,
                                        ),
                                        decoration: BoxDecoration(
                                          color: PlanoraColors.surfaceSecondary,
                                          borderRadius: PlanoraRadii.pillBorder,
                                          border: Border.all(
                                            color: PlanoraColors.border,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Flexible(
                                              child: Text(
                                                dest.label,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: PlanoraTypography.labelLarge
                                                    .copyWith(
                                                  fontSize: 13,
                                                  color:
                                                      PlanoraColors.inkPrimary,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            InkWell(
                                              key: ValueKey(
                                                'remove-dest-${dest.id}',
                                              ),
                                              borderRadius:
                                                  PlanoraRadii.pillBorder,
                                              onTap: () =>
                                                  _removeDestination(index),
                                              child: const Padding(
                                                padding: EdgeInsets.all(2),
                                                child: Icon(
                                                  LucideIcons.x,
                                                  size: 14,
                                                  color:
                                                      PlanoraColors.inkMuted,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      );
                                    },
                                  ),
                                ),
                                const SizedBox(height: 8),
                              ],
                              Row(
                                children: [
                                  const Icon(
                                    LucideIcons.search,
                                    size: 19,
                                    color: PlanoraColors.inkPrimary,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: TextField(
                                      key: const ValueKey(
                                        'new-trip-destination-input',
                                      ),
                                      controller: _searchCtrl,
                                      focusNode: _searchFocus,
                                      textInputAction: TextInputAction.search,
                                      onChanged: _onSearchChanged,
                                      onSubmitted: (val) {
                                        if (_suggestions.isNotEmpty) {
                                          _addDestination(_suggestions.first);
                                        } else {
                                          _addCustomQueryDestination(val);
                                        }
                                      },
                                      style: PlanoraTypography.bodyMedium
                                          .copyWith(
                                        color: PlanoraColors.inkPrimary,
                                      ),
                                      decoration: InputDecoration(
                                        filled: false,
                                        isDense: true,
                                        border: InputBorder.none,
                                        enabledBorder: InputBorder.none,
                                        focusedBorder: InputBorder.none,
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                          vertical: 12,
                                        ),
                                        hintText: hasDestinations
                                            ? 'Add another destination'
                                            : 'Enter a destination or tell me your idea',
                                        hintStyle: PlanoraTypography.bodyMedium
                                            .copyWith(
                                          color: PlanoraColors.inkMuted,
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (_isSearching)
                                    const Padding(
                                      padding: EdgeInsets.only(right: 6),
                                      child: SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      ),
                                    )
                                  else if (query.isNotEmpty)
                                    InkWell(
                                      borderRadius: PlanoraRadii.pillBorder,
                                      onTap: () {
                                        _searchCtrl.clear();
                                        _onSearchChanged('');
                                      },
                                      child: Container(
                                        width: 22,
                                        height: 22,
                                        decoration: const BoxDecoration(
                                          color: PlanoraColors.surfaceTertiary,
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(
                                          LucideIcons.x,
                                          size: 13,
                                          color: PlanoraColors.inkSecondary,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),

                        // Live Destination Autocomplete Results List
                        if (showSuggestions) ...[
                          const SizedBox(height: 12),
                          _DestinationResultsList(
                            query: query,
                            suggestions: _suggestions,
                            isSearching: _isSearching,
                            onAdd: _addDestination,
                            onAddCustom: () => _addCustomQueryDestination(query),
                          ),
                        ],

                        // ── Section 2: How long would you like to stay? ──
                        // Revealed progressively once at least one destination is selected
                        AnimatedSwitcher(
                          duration: PlanoraDurations.normal,
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          child: hasDestinations && !showSuggestions
                              ? Padding(
                                  key: const ValueKey('duration-section'),
                                  padding: const EdgeInsets.only(top: 30),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'How long would you like to stay?',
                                        style: PlanoraTypography.headlineLarge
                                            .copyWith(
                                          fontSize: isDesktop ? 24 : 22,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 14),
                                      InkWell(
                                        key: const ValueKey(
                                          'new-trip-duration-field',
                                        ),
                                        borderRadius: BorderRadius.circular(20),
                                        onTap: _openDurationPicker,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 16,
                                            vertical: 16,
                                          ),
                                          decoration: BoxDecoration(
                                            color: PlanoraColors.surface,
                                            borderRadius:
                                                BorderRadius.circular(20),
                                            border: Border.all(
                                              color: _duration != null
                                                  ? PlanoraColors.borderStrong
                                                  : PlanoraColors.border,
                                            ),
                                            boxShadow: PlanoraShadows.card,
                                          ),
                                          child: Row(
                                            children: [
                                              const Icon(
                                                LucideIcons.calendar,
                                                size: 19,
                                                color: PlanoraColors.inkPrimary,
                                              ),
                                              const SizedBox(width: 12),
                                              Expanded(
                                                child: Text(
                                                  _duration?.displayLabel ??
                                                      'Start Date – End Date',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: PlanoraTypography
                                                      .bodyMedium
                                                      .copyWith(
                                                    color: _duration != null
                                                        ? PlanoraColors
                                                            .inkPrimary
                                                        : PlanoraColors
                                                            .inkMuted,
                                                    fontWeight:
                                                        _duration != null
                                                            ? FontWeight.w600
                                                            : FontWeight.w400,
                                                  ),
                                                ),
                                              ),
                                              if (_duration != null) ...[
                                                const SizedBox(width: 8),
                                                InkWell(
                                                  key: const ValueKey(
                                                    'clear-duration-btn',
                                                  ),
                                                  borderRadius:
                                                      PlanoraRadii.pillBorder,
                                                  onTap: () => setState(
                                                    () => _duration = null,
                                                  ),
                                                  child: Container(
                                                    width: 22,
                                                    height: 22,
                                                    decoration:
                                                        const BoxDecoration(
                                                      color: PlanoraColors
                                                          .surfaceTertiary,
                                                      shape: BoxShape.circle,
                                                    ),
                                                    child: const Icon(
                                                      LucideIcons.x,
                                                      size: 13,
                                                      color: PlanoraColors
                                                          .inkSecondary,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                      ),
                                      if (_duration != null) ...[
                                        const SizedBox(height: 10),
                                        Row(
                                          children: [
                                            Icon(
                                              _duration!.mode ==
                                                      TravelDateMode
                                                          .flexibleDuration
                                                  ? LucideIcons.calendarClock
                                                  : LucideIcons.calendarCheck,
                                              size: 14,
                                              color: PlanoraColors.sageInk,
                                            ),
                                            const SizedBox(width: 6),
                                            Expanded(
                                              child: Text(
                                                _duration!.mode ==
                                                        TravelDateMode
                                                            .flexibleDuration
                                                    ? 'Flexible duration · You can assign exact dates anytime in Plans.'
                                                    : '${_duration!.totalDays} ${_duration!.totalDays == 1 ? 'day' : 'days'} selected · Dates will sync with daily itinerary tabs.',
                                                style: PlanoraTypography
                                                    .bodySmall
                                                    .copyWith(
                                                  color:
                                                      PlanoraColors.inkSecondary,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ],
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),

                        // Inline validation feedback
                        if (_validationBanner != null) ...[
                          const SizedBox(height: 18),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 11,
                            ),
                            decoration: BoxDecoration(
                              color: PlanoraColors.accentSoft,
                              borderRadius: PlanoraRadii.mdBorder,
                              border: Border.all(
                                color: PlanoraColors.accentBorder,
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  LucideIcons.info,
                                  size: 16,
                                  color: PlanoraColors.accentInk,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _validationBanner!,
                                    style: PlanoraTypography.bodySmall.copyWith(
                                      color: PlanoraColors.accentInk,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // ── Pinned Bottom Action Bar (Plan with AI + Confirm & Create) ──
            if (hasDestinations && !showSuggestions)
              Container(
                padding: EdgeInsets.fromLTRB(
                  isDesktop ? 28 : 20,
                  12,
                  isDesktop ? 28 : 20,
                  18,
                ),
                decoration: const BoxDecoration(
                  color: PlanoraColors.canvas,
                  border: Border(
                    top: BorderSide(color: PlanoraColors.border, width: 1),
                  ),
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: Row(
                      children: [
                        // Left Pill Button: Plan with AI
                        Expanded(
                          child: SizedBox(
                            height: 50,
                            child: Material(
                              color: PlanoraColors.surface,
                              shape: const StadiumBorder(
                                side: BorderSide(
                                  color: PlanoraColors.borderStrong,
                                ),
                              ),
                              elevation: 0,
                              child: InkWell(
                                key: const ValueKey('plan-with-ai-btn'),
                                customBorder: const StadiumBorder(),
                                onTap: _isCreating ? null : _handlePlanWithAi,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const Icon(
                                        LucideIcons.sparkles,
                                        size: 17,
                                        color: PlanoraColors.accent,
                                      ),
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: Text(
                                          'Plan with AI',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: PlanoraTypography.labelLarge
                                              .copyWith(
                                            fontSize: 14,
                                            color: PlanoraColors.inkPrimary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),

                        // Right Pill Button: Confirm & Create
                        Expanded(
                          child: SizedBox(
                            height: 50,
                            child: Material(
                              color: PlanoraColors.ctaDark,
                              shape: const StadiumBorder(),
                              child: InkWell(
                                key: const ValueKey('confirm-create-trip-btn'),
                                customBorder: const StadiumBorder(),
                                onTap:
                                    _isCreating ? null : _handleConfirmCreate,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      if (_isCreating) ...[
                                        const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: PlanoraColors.ctaDarkInk,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                      ],
                                      Flexible(
                                        child: Text(
                                          _isCreating
                                              ? 'Creating...'
                                              : 'Confirm & Create',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: PlanoraTypography.labelLarge
                                              .copyWith(
                                            fontSize: 14,
                                            color: PlanoraColors.ctaDarkInk,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Live search results list highlighting matched text with a right-side `+` action.
class _DestinationResultsList extends StatelessWidget {
  const _DestinationResultsList({
    required this.query,
    required this.suggestions,
    required this.isSearching,
    required this.onAdd,
    required this.onAddCustom,
  });

  final String query;
  final List<_SelectedDestination> suggestions;
  final bool isSearching;
  final ValueChanged<_SelectedDestination> onAdd;
  final VoidCallback onAddCustom;

  TextSpan _highlightMatch(String text, String query) {
    final lowerText = text.toLowerCase();
    final lowerQuery = query.toLowerCase();
    final idx = lowerText.indexOf(lowerQuery);
    if (idx < 0 || query.isEmpty) {
      return TextSpan(
        text: text,
        style: PlanoraTypography.titleSmall.copyWith(
          color: PlanoraColors.inkPrimary,
          fontWeight: FontWeight.w600,
        ),
      );
    }
    return TextSpan(
      children: [
        if (idx > 0)
          TextSpan(
            text: text.substring(0, idx),
            style: PlanoraTypography.titleSmall.copyWith(
              color: PlanoraColors.inkPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
        TextSpan(
          text: text.substring(idx, idx + query.length),
          style: PlanoraTypography.titleSmall.copyWith(
            color: PlanoraColors.accentInk,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (idx + query.length < text.length)
          TextSpan(
            text: text.substring(idx + query.length),
            style: PlanoraTypography.titleSmall.copyWith(
              color: PlanoraColors.inkSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final exactMatch = suggestions.any(
      (s) =>
          s.label.toLowerCase() == query.toLowerCase() ||
          s.city.toLowerCase() == query.toLowerCase(),
    );

    return Container(
      decoration: BoxDecoration(
        color: PlanoraColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: PlanoraColors.border),
      ),
      child: Column(
        children: [
          ...suggestions.asMap().entries.map((entry) {
            final idx = entry.key;
            final item = entry.value;
            return Column(
              children: [
                if (idx > 0)
                  const Divider(height: 1, indent: 16, endIndent: 16),
                InkWell(
                  key: ValueKey('dest-result-${item.id}'),
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => onAdd(item),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 13,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              RichText(
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                text: _highlightMatch(item.label, query),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                item.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: PlanoraTypography.bodySmall.copyWith(
                                  color: PlanoraColors.inkMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Icon(
                          LucideIcons.plus,
                          size: 18,
                          color: PlanoraColors.inkSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          }),
          if (!exactMatch && query.length >= 2) ...[
            if (suggestions.isNotEmpty)
              const Divider(height: 1, indent: 16, endIndent: 16),
            InkWell(
              key: const ValueKey('dest-result-custom'),
              borderRadius: BorderRadius.circular(14),
              onTap: onAddCustom,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 13,
                ),
                child: Row(
                  children: [
                    const Icon(
                      LucideIcons.mapPin,
                      size: 16,
                      color: PlanoraColors.accentInk,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Add "$query"',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PlanoraTypography.titleSmall.copyWith(
                              color: PlanoraColors.accentInk,
                            ),
                          ),
                          Text(
                            isSearching
                                ? 'Searching Geoapify...'
                                : 'Use as custom destination',
                            style: PlanoraTypography.bodySmall.copyWith(
                              color: PlanoraColors.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      LucideIcons.plus,
                      size: 18,
                      color: PlanoraColors.accentInk,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Modal sheet / dialog for selecting Specific Dates (multi-month calendar)
/// or Flexible Days (1-30 day wheel picker) toggled by the top-right pill switch.
class _DurationPickerSheet extends StatefulWidget {
  const _DurationPickerSheet({
    required this.initialSelection,
    required this.isDialog,
  });

  final _DurationSelection? initialSelection;
  final bool isDialog;

  @override
  State<_DurationPickerSheet> createState() => _DurationPickerSheetState();
}

class _DurationPickerSheetState extends State<_DurationPickerSheet> {
  late bool _isFlexible;
  DateTime? _startDate;
  DateTime? _endDate;
  late int _flexibleDays;
  String? _rangeError;

  late final FixedExtentScrollController _wheelCtrl;
  late final DateTime _today;
  late final List<DateTime> _months;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _today = DateTime(now.year, now.month, now.day);
    _months = List.generate(
      12,
      (i) => DateTime(_today.year, _today.month + i, 1),
    );

    final init = widget.initialSelection;
    _isFlexible = init?.mode == TravelDateMode.flexibleDuration;
    _startDate = init?.startDate;
    _endDate = init?.endDate;
    _flexibleDays = (init?.flexibleDays ?? 5).clamp(1, 30);
    _wheelCtrl = FixedExtentScrollController(initialItem: _flexibleDays - 1);
  }

  @override
  void dispose() {
    _wheelCtrl.dispose();
    super.dispose();
  }

  String _formatLocalTimezone() {
    final now = DateTime.now();
    final offset = now.timeZoneOffset;
    final sign = offset.isNegative ? '-' : '+';
    final hours = offset.inHours.abs();
    final mins = (offset.inMinutes.abs() % 60).toString().padLeft(2, '0');
    final tz = now.timeZoneName.trim();
    return tz.isNotEmpty
        ? 'Timezone: $tz (GMT$sign$hours:$mins)'
        : 'Timezone: Local (GMT$sign$hours:$mins)';
  }

  void _onDateTapped(DateTime date) {
    if (date.isBefore(_today)) return;

    setState(() {
      _rangeError = null;
      if (_startDate == null || (_startDate != null && _endDate != null)) {
        _startDate = date;
        _endDate = null;
        return;
      }

      if (date.isBefore(_startDate!)) {
        _startDate = date;
        _endDate = null;
        return;
      }

      final days = date.difference(_startDate!).inDays + 1;
      if (days > 30) {
        _rangeError = 'Please choose a trip duration between 1 and 30 days.';
        return;
      }

      _endDate = date;
    });
  }

  void _stepFlexibleDays(int delta) {
    final next = (_flexibleDays + delta).clamp(1, 30);
    if (next == _flexibleDays) return;
    setState(() => _flexibleDays = next);
    if (_wheelCtrl.hasClients) {
      _wheelCtrl.animateToItem(
        next - 1,
        duration: PlanoraDurations.fast,
        curve: Curves.easeOut,
      );
    }
  }

  void _confirm() {
    if (_isFlexible) {
      Navigator.of(context).pop(_DurationSelection.flexible(days: _flexibleDays));
      return;
    }
    if (_startDate == null) return;
    final end = _endDate ?? _startDate!;
    Navigator.of(context).pop(
      _DurationSelection.specific(startDate: _startDate!, endDate: end),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canConfirm = _isFlexible || _startDate != null;
    final selectedSpecificDays = (_startDate != null)
        ? ((_endDate ?? _startDate!).difference(_startDate!).inDays + 1)
        : 0;

    final containerRadius = widget.isDialog
        ? BorderRadius.circular(24)
        : const BorderRadius.vertical(top: Radius.circular(28));

    final sheetHeight = widget.isDialog
        ? 640.0
        : MediaQuery.sizeOf(context).height * 0.82;

    return Container(
      height: sheetHeight,
      decoration: BoxDecoration(
        color: PlanoraColors.surface,
        borderRadius: containerRadius,
        border: widget.isDialog
            ? Border.all(color: PlanoraColors.border)
            : null,
      ),
      child: Column(
        children: [
          // Drag handle (mobile bottom sheet)
          if (!widget.isDialog) ...[
            const SizedBox(height: 10),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: PlanoraColors.borderStrong,
                borderRadius: PlanoraRadii.pillBorder,
              ),
            ),
          ],

          // Header row: "How long would you like to stay?" + Flexible Days toggle
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 18, 18, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'How long would you like to stay?',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: PlanoraTypography.headlineMedium.copyWith(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                InkWell(
                  key: const ValueKey('flexible-days-toggle'),
                  borderRadius: PlanoraRadii.pillBorder,
                  onTap: () {
                    setState(() {
                      _isFlexible = !_isFlexible;
                      _rangeError = null;
                    });
                    if (_isFlexible) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (_wheelCtrl.hasClients) {
                          _wheelCtrl.jumpToItem(_flexibleDays - 1);
                        }
                      });
                    }
                  },
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(6, 4, 12, 4),
                    decoration: BoxDecoration(
                      color: _isFlexible
                          ? PlanoraColors.accentSoft
                          : PlanoraColors.surfaceSecondary,
                      borderRadius: PlanoraRadii.pillBorder,
                      border: Border.all(
                        color: _isFlexible
                            ? PlanoraColors.accentBorder
                            : PlanoraColors.border,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Transform.scale(
                          scale: 0.75,
                          child: Switch(
                            value: _isFlexible,
                            activeThumbColor: Colors.white,
                            activeTrackColor: PlanoraColors.accent,
                            inactiveThumbColor: Colors.white,
                            inactiveTrackColor: PlanoraColors.borderStrong,
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                            onChanged: (val) {
                              setState(() {
                                _isFlexible = val;
                                _rangeError = null;
                              });
                              if (val) {
                                WidgetsBinding.instance.addPostFrameCallback(
                                  (_) {
                                    if (_wheelCtrl.hasClients) {
                                      _wheelCtrl.jumpToItem(_flexibleDays - 1);
                                    }
                                  },
                                );
                              }
                            },
                          ),
                        ),
                        Text(
                          'Flexible Days',
                          style: PlanoraTypography.labelLarge.copyWith(
                            fontSize: 12,
                            color: _isFlexible
                                ? PlanoraColors.accentInk
                                : PlanoraColors.inkSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Body: Specific Dates Calendar OR Flexible Days Wheel
          Expanded(
            child: _isFlexible
                ? _buildFlexibleWheelBody()
                : _buildSpecificCalendarBody(),
          ),

          // Inline range error if user tries > 30 days
          if (_rangeError != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: PlanoraColors.dangerSoft,
                  borderRadius: PlanoraRadii.smBorder,
                  border: Border.all(
                    color: PlanoraColors.danger.withValues(alpha: 0.4),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      LucideIcons.circleAlert,
                      size: 15,
                      color: PlanoraColors.danger,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _rangeError!,
                        style: PlanoraTypography.bodySmall.copyWith(
                          color: PlanoraColors.danger,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // Pinned Bottom Confirm CTA
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 10, 22, 18),
              child: Center(
                child: SizedBox(
                  width: 196,
                  height: 48,
                  child: Material(
                    color: canConfirm
                        ? PlanoraColors.ctaDark
                        : PlanoraColors.surfaceTertiary,
                    shape: const StadiumBorder(),
                    child: InkWell(
                      key: const ValueKey('duration-confirm-btn'),
                      customBorder: const StadiumBorder(),
                      onTap: canConfirm ? _confirm : null,
                      child: Center(
                        child: Text(
                          _isFlexible
                              ? 'Confirm'
                              : (selectedSpecificDays > 0
                                  ? 'Confirm · $selectedSpecificDays ${selectedSpecificDays == 1 ? 'day' : 'days'}'
                                  : 'Confirm'),
                          style: PlanoraTypography.labelLarge.copyWith(
                            fontSize: 14.5,
                            color: canConfirm
                                ? PlanoraColors.ctaDarkInk
                                : PlanoraColors.inkMuted,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFlexibleWheelBody() {
    final nights = _flexibleDays > 1 ? _flexibleDays - 1 : 0;
    final subtitle = _flexibleDays == 1
        ? '1 day · Day trip'
        : '$_flexibleDays days · $nights ${nights == 1 ? 'night' : 'nights'}';

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SizedBox(
          height: 250,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Center rounded highlight pill matching reference
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Container(
                  height: 64,
                  decoration: BoxDecoration(
                    color: PlanoraColors.surfaceSecondary,
                    borderRadius: PlanoraRadii.pillBorder,
                    border: Border.all(color: PlanoraColors.border),
                  ),
                ),
              ),
              ListWheelScrollView.useDelegate(
                key: const ValueKey('flexible-days-wheel'),
                controller: _wheelCtrl,
                itemExtent: 64,
                perspective: 0.003,
                diameterRatio: 1.5,
                physics: const FixedExtentScrollPhysics(),
                onSelectedItemChanged: (idx) {
                  setState(() => _flexibleDays = idx + 1);
                },
                childDelegate: ListWheelChildBuilderDelegate(
                  childCount: 30,
                  builder: (context, index) {
                    final day = index + 1;
                    final isSelected = day == _flexibleDays;
                    return Center(
                      child: AnimatedDefaultTextStyle(
                        duration: PlanoraDurations.fast,
                        style: PlanoraTypography.displayHero.copyWith(
                          fontSize: isSelected ? 36 : 25,
                          fontWeight:
                              isSelected ? FontWeight.w700 : FontWeight.w500,
                          color: isSelected
                              ? PlanoraColors.inkPrimary
                              : PlanoraColors.inkMuted.withValues(alpha: 0.65),
                        ),
                        child: Text('$day'),
                      ),
                    );
                  },
                ),
              ),
              // Accessible +/- controls overlaid at left/right edges for Desktop Web
              Positioned(
                left: 38,
                child: IconButton(
                  key: const ValueKey('flexible-days-minus'),
                  tooltip: 'Decrease days',
                  onPressed:
                      _flexibleDays > 1 ? () => _stepFlexibleDays(-1) : null,
                  icon: Icon(
                    LucideIcons.minus,
                    size: 18,
                    color: _flexibleDays > 1
                        ? PlanoraColors.inkSecondary
                        : PlanoraColors.borderStrong,
                  ),
                ),
              ),
              Positioned(
                right: 38,
                child: IconButton(
                  key: const ValueKey('flexible-days-plus'),
                  tooltip: 'Increase days',
                  onPressed:
                      _flexibleDays < 30 ? () => _stepFlexibleDays(1) : null,
                  icon: Icon(
                    LucideIcons.plus,
                    size: 18,
                    color: _flexibleDays < 30
                        ? PlanoraColors.inkSecondary
                        : PlanoraColors.borderStrong,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text(
          subtitle,
          style: PlanoraTypography.monoTag.copyWith(
            fontSize: 12,
            color: PlanoraColors.inkSecondary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Scroll or tap + / − to choose 1–30 days',
          style: PlanoraTypography.bodySmall.copyWith(
            color: PlanoraColors.inkMuted,
          ),
        ),
      ],
    );
  }

  Widget _buildSpecificCalendarBody() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 12),
          child: Text(
            _formatLocalTimezone(),
            style: PlanoraTypography.bodySmall.copyWith(
              color: PlanoraColors.inkMuted,
              fontSize: 12,
            ),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
            itemCount: _months.length,
            itemBuilder: (context, idx) {
              final monthStart = _months[idx];
              return Padding(
                padding: const EdgeInsets.only(bottom: 24),
                child: _MonthCalendarGrid(
                  monthStart: monthStart,
                  today: _today,
                  startDate: _startDate,
                  endDate: _endDate,
                  onDateTap: _onDateTapped,
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Renders one month grid with continuous rounded range pills matching the reference.
class _MonthCalendarGrid extends StatelessWidget {
  const _MonthCalendarGrid({
    required this.monthStart,
    required this.today,
    required this.startDate,
    required this.endDate,
    required this.onDateTap,
  });

  final DateTime monthStart;
  final DateTime today;
  final DateTime? startDate;
  final DateTime? endDate;
  final ValueChanged<DateTime> onDateTap;

  static const List<String> _weekdays = [
    'Sun',
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
  ];

  @override
  Widget build(BuildContext context) {
    final daysInMonth =
        DateUtils.getDaysInMonth(monthStart.year, monthStart.month);
    // DateTime.weekday: Mon=1..Sun=7 -> convert so Sun=0..Sat=6
    final leadingBlanks = monthStart.weekday % 7;
    final totalCells = leadingBlanks + daysInMonth;
    final rowCount = (totalCells / 7).ceil();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 12),
          child: Text(
            DateFormat('MMMM yyyy').format(monthStart),
            style: PlanoraTypography.headlineMedium.copyWith(
              fontSize: 19,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Row(
          children: _weekdays
              .map(
                (w) => Expanded(
                  child: Center(
                    child: Text(
                      w,
                      style: PlanoraTypography.monoTag.copyWith(
                        fontSize: 11,
                        color: PlanoraColors.inkMuted,
                      ),
                    ),
                  ),
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 8),
        ...List.generate(rowCount, (row) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: List.generate(7, (col) {
                final cellIndex = row * 7 + col;
                final dayNumber = cellIndex - leadingBlanks + 1;
                if (dayNumber < 1 || dayNumber > daysInMonth) {
                  return const Expanded(child: SizedBox(height: 44));
                }

                final date = DateTime(
                  monthStart.year,
                  monthStart.month,
                  dayNumber,
                );
                final isPast = date.isBefore(today);
                final isToday = DateUtils.isSameDay(date, today);
                final isStart =
                    startDate != null && DateUtils.isSameDay(date, startDate);
                final isEnd =
                    endDate != null && DateUtils.isSameDay(date, endDate);
                final hasRange = startDate != null &&
                    endDate != null &&
                    !DateUtils.isSameDay(startDate, endDate);
                final isBetween = hasRange &&
                    date.isAfter(startDate!) &&
                    date.isBefore(endDate!);

                final showLeftBand =
                    hasRange && (isEnd || isBetween) && col > 0;
                final showRightBand =
                    hasRange && (isStart || isBetween) && col < 6;
                final bandColor = PlanoraColors.ctaDark.withValues(alpha: 0.80);

                return Expanded(
                  child: SizedBox(
                    height: 44,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        // Continuous range connector band
                        if (hasRange && (isStart || isEnd || isBetween))
                          Positioned.fill(
                            child: Row(
                              children: [
                                Expanded(
                                  child: Container(
                                    margin: const EdgeInsets.symmetric(
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: (isEnd || isBetween)
                                          ? bandColor
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.horizontal(
                                        left: !showLeftBand && isBetween
                                            ? const Radius.circular(20)
                                            : Radius.zero,
                                      ),
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Container(
                                    margin: const EdgeInsets.symmetric(
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: (isStart || isBetween)
                                          ? bandColor
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.horizontal(
                                        right: !showRightBand && isBetween
                                            ? const Radius.circular(20)
                                            : Radius.zero,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),

                        // Interactive day circle
                        InkWell(
                          key: ValueKey(
                            'cal-${date.year}-${date.month}-${date.day}',
                          ),
                          customBorder: const CircleBorder(),
                          onTap: isPast ? null : () => onDateTap(date),
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: (isStart || isEnd)
                                  ? PlanoraColors.ctaDark
                                  : (isToday && !isBetween
                                      ? PlanoraColors.accentSoft
                                      : Colors.transparent),
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    '$dayNumber',
                                    style: PlanoraTypography.labelLarge.copyWith(
                                      fontSize: 14,
                                      fontWeight: (isStart || isEnd || isToday)
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: (isStart || isEnd || isBetween)
                                          ? PlanoraColors.ctaDarkInk
                                          : (isPast
                                              ? PlanoraColors.inkMuted
                                                  .withValues(alpha: 0.45)
                                              : (isToday
                                                  ? PlanoraColors.accentInk
                                                  : PlanoraColors.inkPrimary)),
                                    ),
                                  ),
                                  if (isToday &&
                                      !isStart &&
                                      !isEnd &&
                                      !isBetween)
                                    Text(
                                      'Today',
                                      style: PlanoraTypography.monoTag.copyWith(
                                        fontSize: 8,
                                        height: 1.0,
                                        color: PlanoraColors.accentInk,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ),
          );
        }),
      ],
    );
  }
}
