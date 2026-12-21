import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../app/app_providers.dart';
import '../../../core/responsive/planora_breakpoints.dart';
import '../../../core/theme/planora_assets.dart';
import '../../../core/theme/planora_colors.dart';
import '../../../core/theme/planora_tokens.dart';
import '../../../core/theme/planora_typography.dart';
import '../../../core/widgets/loading_button.dart';
import '../../../core/widgets/planora_button.dart';
import '../../../core/widgets/planora_card.dart';
import '../../../core/widgets/planora_segmented_bar.dart';
import '../../../core/widgets/planora_status_tag.dart';
import '../domain/user_profile.dart';

class _TasteOption {
  const _TasteOption({
    required this.label,
    required this.subtitle,
    required this.icon,
    this.assetPath,
  });

  final String label;
  final String subtitle;
  final IconData icon;
  final String? assetPath;
}

/// Phase 4 — 6-Step Travel Preferences Onboarding & Personalization Wizard (`/profile/travel-taste`).
/// Saves structured preferences to Firestore `users/{uid}.travelTaste`, which are
/// automatically injected into Ask AI itinerary generation & recommendations.
class TravelTasteWizardScreen extends ConsumerStatefulWidget {
  const TravelTasteWizardScreen({super.key});

  @override
  ConsumerState<TravelTasteWizardScreen> createState() =>
      _TravelTasteWizardScreenState();
}

class _TravelTasteWizardScreenState
    extends ConsumerState<TravelTasteWizardScreen> {
  static const int _totalSteps = 6;

  int _step = 0; // 0..5
  bool _initialized = false;
  bool _saving = false;
  bool _saveSuccess = false;
  String? _error;

  final Set<String> _companions = {};
  final Set<String> _interests = {};
  final Set<String> _surprises = {};
  final Set<String> _avoidances = {};
  final Set<String> _specialNeeds = {};

  static const List<_TasteOption> _companionOptions = [
    _TasteOption(
      label: 'Solo',
      subtitle: 'Flexible pacing and spontaneous coffee stops',
      icon: LucideIcons.user,
      assetPath: PlanoraAssets.travelPreSolo,
    ),
    _TasteOption(
      label: 'Partner / Couple',
      subtitle: 'Scenic strolls, boutique stays, and memorable dinners',
      icon: LucideIcons.heart,
      assetPath: PlanoraAssets.travelPrePartnerCouple,
    ),
    _TasteOption(
      label: 'Friends',
      subtitle: 'Social dining, shared splits, and lively neighborhoods',
      icon: LucideIcons.users,
      assetPath: PlanoraAssets.icTravelers,
    ),
    _TasteOption(
      label: 'Family with Kids',
      subtitle: 'Relaxed transit, kid-friendly venues, and rest breaks',
      icon: LucideIcons.baby,
      assetPath: PlanoraAssets.mascotFriends,
    ),
  ];

  static const List<_TasteOption> _interestOptions = [
    _TasteOption(
      label: 'Local Food',
      subtitle: 'Hawker stalls, neighborhood eateries, and signature dishes',
      icon: LucideIcons.utensils,
      assetPath: PlanoraAssets.interestFood,
    ),
    _TasteOption(
      label: 'Heritage Walks',
      subtitle: 'Historic quarters, temples, museums, and cultural stories',
      icon: LucideIcons.landmark,
      assetPath: PlanoraAssets.interestCulture,
    ),
    _TasteOption(
      label: 'Nature & Hiking',
      subtitle: 'Parks, coastal trails, gardens, and panoramic lookouts',
      icon: LucideIcons.trees,
      assetPath: PlanoraAssets.interestAdventure,
    ),
    _TasteOption(
      label: 'Cafes & Slow Living',
      subtitle: 'Specialty roasters, kissaten, and relaxed afternoons',
      icon: LucideIcons.coffee,
      assetPath: PlanoraAssets.travelPreCafesSlowLiving,
    ),
    _TasteOption(
      label: 'Nightlife & Markets',
      subtitle: 'Night markets, rooftop lounges, and evening city walks',
      icon: LucideIcons.moonStar,
      assetPath: PlanoraAssets.interestNightlife,
    ),
    _TasteOption(
      label: 'Shopping & Craft',
      subtitle: 'Local boutiques, craft alleys, and design districts',
      icon: LucideIcons.shoppingBag,
      assetPath: PlanoraAssets.expenseShopping,
    ),
    _TasteOption(
      label: 'Wellness & Beaches',
      subtitle: 'Spas, hot springs, waterfront sunsets, and slow mornings',
      icon: LucideIcons.sun,
      assetPath: PlanoraAssets.interestRelaxation,
    ),
  ];

  static const List<_TasteOption> _surpriseOptions = [
    _TasteOption(
      label: 'Hidden Neighborhood Gems',
      subtitle: 'Quiet alleys and local favorites off the main tourist loop',
      icon: LucideIcons.gem,
      assetPath: PlanoraAssets.decoCompass,
    ),
    _TasteOption(
      label: 'Local Chef Recommendations',
      subtitle: 'Small family-run kitchens and regional specialties',
      icon: LucideIcons.chefHat,
      assetPath: PlanoraAssets.expenseFood,
    ),
    _TasteOption(
      label: 'Off-Peak Sunrise Spots',
      subtitle: 'Iconic landmarks timed when crowds are lightest',
      icon: LucideIcons.sunrise,
      assetPath: PlanoraAssets.travelPreOffPeakSunrise,
    ),
    _TasteOption(
      label: 'Pop-Up Markets & Festivals',
      subtitle: 'Weekend craft fairs, seasonal lights, and live performances',
      icon: LucideIcons.sparkles,
      assetPath: PlanoraAssets.decoSparkles,
    ),
    _TasteOption(
      label: 'Scenic Detours',
      subtitle: 'Riverside ferries, heritage trams, and architectural views',
      icon: LucideIcons.compass,
      assetPath: PlanoraAssets.icRoute,
    ),
  ];

  static const List<_TasteOption> _avoidanceOptions = [
    _TasteOption(
      label: 'Overcrowded Schedules',
      subtitle: 'Keep days spacious with breathing room between stops',
      icon: LucideIcons.clock,
      assetPath: PlanoraAssets.icCalendar,
    ),
    _TasteOption(
      label: 'Early 6 AM Starts',
      subtitle: 'Begin mornings comfortably around 09:00 or later',
      icon: LucideIcons.alarmClockOff,
      assetPath: PlanoraAssets.travelPreEarlyStarts,
    ),
    _TasteOption(
      label: 'Long Queue Traps',
      subtitle: 'Prefer reservation-friendly or smartly timed alternatives',
      icon: LucideIcons.hourglass,
      assetPath: PlanoraAssets.travelPreLongQueue,
    ),
    _TasteOption(
      label: 'Heavy Walking (>15k steps)',
      subtitle: 'Cluster nearby stops and recommend short transit hops',
      icon: LucideIcons.footprints,
      assetPath: PlanoraAssets.travelPreHeavyWalking,
    ),
    _TasteOption(
      label: 'Overpriced Tourist Traps',
      subtitle: 'Focus on authentic value-for-money experiences',
      icon: LucideIcons.badgeDollarSign,
      assetPath: PlanoraAssets.icBudget,
    ),
  ];

  static const List<_TasteOption> _specialNeedsOptions = [
    _TasteOption(
      label: 'Halal-Friendly',
      subtitle: 'Prioritize certified Halal and Muslim-friendly dining',
      icon: LucideIcons.shieldCheck,
      assetPath: PlanoraAssets.travelPreHalalFriendly,
    ),
    _TasteOption(
      label: 'Vegetarian / Vegan',
      subtitle: 'Highlight plant-based cafes and vegetarian menus',
      icon: LucideIcons.leaf,
      assetPath: PlanoraAssets.travelPreVegetarianVegan,
    ),
    _TasteOption(
      label: 'No Pork / No Lard',
      subtitle: 'Avoid pork-based broths and dishes in food picks',
      icon: LucideIcons.ban,
      assetPath: PlanoraAssets.travelPreNoPorkNoLard,
    ),
    _TasteOption(
      label: 'Wheelchair Accessible',
      subtitle: 'Favor step-free routes, lifts, and accessible transit',
      icon: LucideIcons.accessibility,
      assetPath: PlanoraAssets.travelPreWheelchairAccessible,
    ),
    _TasteOption(
      label: 'Stroller Friendly',
      subtitle: 'Avoid steep stair-heavy climbs and cramped venues',
      icon: LucideIcons.navigation,
      assetPath: PlanoraAssets.travelPreStrollerFriendly,
    ),
    _TasteOption(
      label: 'Nut / Shellfish Allergy',
      subtitle: 'Include allergy caution notes on dining recommendations',
      icon: LucideIcons.circleAlert,
      assetPath: PlanoraAssets.travelPreNutShellfishAllergy,
    ),
  ];

  void _hydrateFromProfile(UserProfile? profile) {
    if (_initialized || profile == null) return;
    _initialized = true;
    for (final raw in profile.travelTaste.companions) {
      if (raw == 'Solo & Friends') {
        _companions.add('Friends');
      } else if (raw != 'Multi-Gen Group') {
        _companions.add(raw);
      }
    }
    _interests.addAll(profile.travelTaste.interests);
    _surprises.addAll(profile.travelTaste.surprises);
    _avoidances.addAll(profile.travelTaste.avoidances);
    _specialNeeds.addAll(profile.travelTaste.specialNeeds);
  }

  void _toggle(Set<String> target, String value) {
    setState(() {
      if (target.contains(value)) {
        target.remove(value);
      } else {
        target.add(value);
      }
      _error = null;
    });
  }

  Future<void> _saveTaste(UserProfile profile) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final updatedTaste = TravelTaste(
        companions: _companions.toList(),
        interests: _interests.toList(),
        surprises: _surprises.toList(),
        avoidances: _avoidances.toList(),
        specialNeeds: _specialNeeds.toList(),
      );
      await ref.read(profileRepositoryProvider).updateProfile(
            profile.copyWith(
              travelTaste: updatedTaste,
              updatedAt: DateTime.now(),
            ),
          );
      // Force Riverpod's profile stream to immediately emit the newly saved preferences
      ref.invalidate(userProfileProvider);
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveSuccess = true;
      });
      await showBriefButtonSuccessBeat(context);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Travel Preferences saved — Ask AI will now personalize every itinerary for you.',
          ),
        ),
      );
      if (context.canPop()) {
        context.pop<TravelTaste>(updatedTaste);
      } else {
        context.go('/profile');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveSuccess = false;
        _error = 'Unable to save Travel Preferences: $e';
      });
    }
  }

  ({String kicker, String title, String subtitle}) _stepHeader() {
    return switch (_step) {
      0 => (
          kicker: 'STEP 1 OF 6 · COMPANIONS',
          title: 'Who do you usually travel with?',
          subtitle: 'Select one or more styles so pacing and venues match your group.',
        ),
      1 => (
          kicker: 'STEP 2 OF 6 · INTERESTS',
          title: 'What excites you most on a trip?',
          subtitle: 'Planora prioritizes stops and dining aligned with these interests.',
        ),
      2 => (
          kicker: 'STEP 3 OF 6 · SURPRISES',
          title: 'What kind of surprises do you love?',
          subtitle: 'Choose extra touches Ask AI can weave into your daily routes.',
        ),
      3 => (
          kicker: 'STEP 4 OF 6 · AVOIDANCES',
          title: 'Anything you prefer to avoid?',
          subtitle: 'Help Planora steer clear of schedules or spots that drain your energy.',
        ),
      4 => (
          kicker: 'STEP 5 OF 6 · SPECIAL NEEDS',
          title: 'Dietary or accessibility preferences?',
          subtitle: 'Optional — leave unselected if you have no specific requirements.',
        ),
      _ => (
          kicker: 'STEP 6 OF 6 · PERSONALIZATION PREVIEW',
          title: 'Your Travel Preferences are ready',
          subtitle: 'Review how Planora AI will tailor your future itineraries and dining tips.',
        ),
    };
  }

  Widget _buildOptionGrid(List<_TasteOption> options, Set<String> selectedSet) {
    return Column(
      children: options.map((opt) {
        final selected = selectedSet.contains(opt.label);
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: InkWell(
            key: ValueKey('taste-opt-${opt.label}'),
            borderRadius: PlanoraRadii.cardBorder,
            onTap: () => _toggle(selectedSet, opt.label),
            child: AnimatedContainer(
              duration: PlanoraDurations.fast,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: selected ? PlanoraColors.accentSoft : PlanoraColors.surface,
                borderRadius: PlanoraRadii.cardBorder,
                border: Border.all(
                  color: selected ? PlanoraColors.accent : PlanoraColors.border,
                  width: selected ? 1.5 : 1,
                ),
                boxShadow: selected ? null : PlanoraShadows.card,
              ),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    padding: opt.assetPath != null
                        ? const EdgeInsets.all(5)
                        : EdgeInsets.zero,
                    decoration: BoxDecoration(
                      color: opt.assetPath != null
                          ? (selected
                              ? PlanoraColors.surface
                              : PlanoraColors.surfaceSecondary)
                          : (selected
                              ? PlanoraColors.accent
                              : PlanoraColors.surfaceSecondary),
                      borderRadius: PlanoraRadii.smBorder,
                    ),
                    child: opt.assetPath != null
                        ? Image.asset(opt.assetPath!, fit: BoxFit.contain)
                        : Icon(
                            opt.icon,
                            size: 18,
                            color: selected
                                ? Colors.white
                                : PlanoraColors.inkPrimary,
                          ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          opt.label,
                          style: PlanoraTypography.titleSmall.copyWith(
                            color: selected
                                ? PlanoraColors.accentInk
                                : PlanoraColors.inkPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          opt.subtitle,
                          style: PlanoraTypography.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Icon(
                    selected ? LucideIcons.circleCheck : LucideIcons.circle,
                    size: 20,
                    color: selected
                        ? PlanoraColors.accentInk
                        : PlanoraColors.borderStrong,
                  ),
                ],
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildReviewStep() {
    Widget summaryRow(String label, Set<String> values, int editStep) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: PlanoraCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(label, style: PlanoraTypography.monoKicker),
                  InkWell(
                    borderRadius: PlanoraRadii.tagBorder,
                    onTap: () => setState(() => _step = editStep),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      child: Text(
                        'Edit',
                        style: PlanoraTypography.labelLarge.copyWith(
                          fontSize: 12,
                          color: PlanoraColors.accentInk,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (values.isEmpty)
                Text(
                  'No preference selected (open to all)',
                  style: PlanoraTypography.bodySmall,
                )
              else
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: values
                      .map(
                        (v) => PlanoraStatusTag(
                          label: v,
                          tone: editStep == 3
                              ? PlanoraTagTone.coral
                              : PlanoraTagTone.sage,
                        ),
                      )
                      .toList(),
                ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PlanoraCard(
          backgroundColor: PlanoraColors.accentSoft,
          borderColor: PlanoraColors.accentBorder,
          padding: const EdgeInsets.all(PlanoraSpacing.lg),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Image.asset(
                PlanoraAssets.mascotAi,
                width: 52,
                height: 52,
                fit: BoxFit.contain,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'AI PERSONALIZATION ACTIVE',
                      style: PlanoraTypography.monoTag.copyWith(
                        color: PlanoraColors.accentInk,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Ask AI will prioritize ${_interests.isEmpty ? 'balanced sightseeing' : _interests.take(3).join(', ')}, adapt pacing for ${_companions.isEmpty ? 'your group' : _companions.first}, and respect ${_avoidances.isEmpty ? 'relaxed start times' : _avoidances.take(2).join(' & ')}.',
                      style: PlanoraTypography.bodySmall.copyWith(
                        color: PlanoraColors.inkPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        summaryRow('TRAVEL COMPANIONS', _companions, 0),
        summaryRow('CORE INTERESTS', _interests, 1),
        summaryRow('DELIGHTFUL SURPRISES', _surprises, 2),
        summaryRow('THINGS TO AVOID', _avoidances, 3),
        summaryRow('SPECIAL NEEDS & DIETARY', _specialNeeds, 4),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final profileAsync = ref.watch(userProfileProvider);
    final profile = profileAsync.value;
    _hydrateFromProfile(profile);

    final pad = context.horizontalPadding;
    final header = _stepHeader();

    return Scaffold(
      backgroundColor: PlanoraColors.canvas,
      appBar: AppBar(
        backgroundColor: PlanoraColors.canvas,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(LucideIcons.chevronLeft),
          onPressed: () {
            if (_step > 0) {
              setState(() => _step -= 1);
            } else if (context.canPop()) {
              context.pop();
            } else {
              context.go('/profile');
            }
          },
        ),
        title: Text(
          'Travel Preferences',
          style: PlanoraTypography.headlineMedium,
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: Center(
              child: PlanoraStatusTag(
                label: '${_step + 1} / $_totalSteps',
                tone: PlanoraTagTone.neutral,
              ),
            ),
          ),
        ],
      ),
      body: profile == null
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                // Top Step Progress Bar
                Padding(
                  padding: EdgeInsets.fromLTRB(pad, 4, pad, 12),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 680),
                      child: PlanoraSegmentedBar(
                        totalSegments: _totalSteps,
                        completedSegments: _step,
                        activeSegments: 1,
                      ),
                    ),
                  ),
                ),

                // Scrollable Step Content
                Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(pad, 6, pad, 28),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 680),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        header.kicker,
                                        style: PlanoraTypography.monoKicker
                                            .copyWith(
                                          color: PlanoraColors.accentInk,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        header.title,
                                        style: PlanoraTypography.headlineLarge,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Image.asset(
                                  switch (_step) {
                                    0 => PlanoraAssets.mascotFriends,
                                    1 => PlanoraAssets.mascotExplorer,
                                    2 => PlanoraAssets.mascotAi,
                                    3 => PlanoraAssets.mascotThinking,
                                    4 => PlanoraAssets.mascotWelcome,
                                    _ => PlanoraAssets.mascotSuccess,
                                  },
                                  width: 68,
                                  height: 68,
                                  fit: BoxFit.contain,
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              header.subtitle,
                              style: PlanoraTypography.bodyMedium.copyWith(
                                color: PlanoraColors.inkSecondary,
                              ),
                            ),
                            const SizedBox(height: 18),
                            if (_error != null) ...[
                              PlanoraCard(
                                backgroundColor: PlanoraColors.dangerSoft,
                                borderColor: PlanoraColors.danger,
                                padding: const EdgeInsets.all(12),
                                child: Text(
                                  _error!,
                                  style: PlanoraTypography.bodySmall.copyWith(
                                    color: PlanoraColors.danger,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                            ],
                            if (_step == 0)
                              _buildOptionGrid(_companionOptions, _companions)
                            else if (_step == 1)
                              _buildOptionGrid(_interestOptions, _interests)
                            else if (_step == 2)
                              _buildOptionGrid(_surpriseOptions, _surprises)
                            else if (_step == 3)
                              _buildOptionGrid(_avoidanceOptions, _avoidances)
                            else if (_step == 4)
                              _buildOptionGrid(_specialNeedsOptions, _specialNeeds)
                            else
                              _buildReviewStep(),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

                // Pinned Bottom Action Bar
                Container(
                  width: double.infinity,
                  padding: EdgeInsets.fromLTRB(pad, 12, pad, 16),
                  decoration: const BoxDecoration(
                    color: PlanoraColors.canvas,
                    border: Border(top: BorderSide(color: PlanoraColors.border)),
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 680),
                      child: Row(
                        children: [
                          if (_step > 0) ...[
                            PlanoraButton(
                              key: const ValueKey('taste-prev-btn'),
                              label: 'Back',
                              icon: LucideIcons.chevronLeft,
                              variant: PlanoraButtonVariant.secondary,
                              onPressed: _saving
                                  ? null
                                  : () => setState(() => _step -= 1),
                            ),
                            const SizedBox(width: 10),
                          ],
                          Expanded(
                            child: _step < _totalSteps - 1
                                ? PlanoraButton(
                                    key: const ValueKey('taste-next-btn'),
                                    label: 'Continue',
                                    icon: LucideIcons.chevronRight,
                                    variant: PlanoraButtonVariant.primary,
                                    fullWidth: true,
                                    onPressed: () => setState(() => _step += 1),
                                  )
                                : LoadingButton(
                                    key: const ValueKey('taste-save-btn'),
                                    label: 'Save Travel Preferences',
                                    loadingLabel: 'Saving...',
                                    successLabel: 'Saved!',
                                    icon: LucideIcons.check,
                                    variant: PlanoraButtonVariant.accent,
                                    fullWidth: true,
                                    state: _saving
                                        ? LoadingButtonState.loading
                                        : (_saveSuccess
                                            ? LoadingButtonState.success
                                            : LoadingButtonState.idle),
                                    onPressed: _saving
                                        ? null
                                        : () => _saveTaste(profile),
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
