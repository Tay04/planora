import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/theme/planora_assets.dart';
import '../../../../core/theme/planora_colors.dart';
import '../../../../core/theme/planora_tokens.dart';
import '../../../../core/theme/planora_typography.dart';
import '../../../../core/widgets/planora_button.dart';
import '../../../../core/widgets/planora_card.dart';
import '../../../../core/widgets/planora_pricing_row.dart';
import '../../../../core/widgets/planora_status_tag.dart';
import '../../../profile/domain/user_profile.dart';
import '../../data/ask_ai_repository.dart';

/// Exact Profile Travel Preferences option lists reused for trip-scoped Ask AI
/// pre-selection & refinement (never modifies the saved Profile directly).
const List<String> kProfileCompanionOptions = [
  'Solo',
  'Partner / Couple',
  'Friends',
  'Family with Kids',
];

const List<String> kProfileInterestOptions = [
  'Local Food',
  'Heritage Walks',
  'Nature & Hiking',
  'Cafes & Slow Living',
  'Nightlife & Markets',
  'Shopping & Craft',
  'Wellness & Beaches',
];

const List<String> kProfileSurpriseOptions = [
  'Hidden Neighborhood Gems',
  'Local Chef Recommendations',
  'Off-Peak Sunrise Spots',
  'Pop-Up Markets & Festivals',
  'Scenic Detours',
];

const List<String> kProfileAvoidanceOptions = [
  'Overcrowded Schedules',
  'Early 6 AM Starts',
  'Long Queue Traps',
  'Heavy Walking (>15k steps)',
  'Overpriced Tourist Traps',
];

const List<String> kProfileSpecialNeedsOptions = [
  'Halal-Friendly',
  'Vegetarian / Vegan',
  'No Pork / No Lard',
  'Wheelchair Accessible',
  'Stroller Friendly',
  'Nut / Shellfish Allergy',
];

/// Shared soft-sky banner indicating AI pre-selection sourced from Profile Travel Preferences.
class _PrefillReasonBanner extends StatelessWidget {
  const _PrefillReasonBanner({
    required this.reason,
    required this.isModified,
  });

  final String reason;
  final bool isModified;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: isModified ? PlanoraColors.sageSoft : PlanoraColors.accentSoft,
        borderRadius: PlanoraRadii.smBorder,
        border: Border.all(
          color: isModified
              ? PlanoraColors.sage.withValues(alpha: 0.35)
              : PlanoraColors.accentBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isModified ? LucideIcons.slidersHorizontal : LucideIcons.sparkles,
                size: 13,
                color: isModified ? PlanoraColors.sageInk : PlanoraColors.accentInk,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  isModified
                      ? 'CUSTOMIZED FOR THIS TRIP · PROFILE UNCHANGED'
                      : 'AI PRE-SELECTED FROM YOUR PROFILE',
                  style: PlanoraTypography.monoTag.copyWith(
                    fontSize: 10,
                    color: isModified
                        ? PlanoraColors.sageInk
                        : PlanoraColors.accentInk,
                  ),
                ),
              ),
            ],
          ),
          if (reason.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              reason,
              style: PlanoraTypography.bodySmall.copyWith(
                fontSize: 12,
                color: PlanoraColors.inkPrimary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Maps raw Profile Travel Preferences interest labels onto Planora's 5 fixed
/// Travel Interest categories so Ask AI pre-selects saved interests reliably.
List<String> mapProfileInterestsToCategories(List<String> rawInterests) {
  final out = <String>[];
  void addOnce(String cat) {
    if (!out.contains(cat)) out.add(cat);
  }

  for (final raw in rawInterests) {
    final low = raw.toLowerCase();
    if (low.contains('food') ||
        low.contains('dining') ||
        low.contains('cafe') ||
        low.contains('eat')) {
      addOnce('Food');
    }
    if (low.contains('heritage') ||
        low.contains('cultur') ||
        low.contains('museum') ||
        low.contains('art') ||
        low.contains('craft') ||
        low.contains('shop')) {
      addOnce('Culture');
    }
    if (low.contains('nature') ||
        low.contains('hik') ||
        low.contains('advent') ||
        low.contains('outdoor')) {
      addOnce('Adventure');
    }
    if (low.contains('night') || low.contains('market') || low.contains('bar')) {
      addOnce('Nightlife');
    }
    if (low.contains('wellness') ||
        low.contains('beach') ||
        low.contains('relax') ||
        low.contains('slow')) {
      addOnce('Relaxation');
    }
  }
  return out;
}

/// Normalizes companion labels from Profile/legacy storage into the 4 active types.
String? _normalizeCompanionLabel(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  final low = raw.trim().toLowerCase();
  if (low == 'solo') return 'Solo';
  if (low.contains('partner') || low.contains('couple')) {
    return 'Partner / Couple';
  }
  if (low == 'friends' || low.contains('friends')) return 'Friends';
  if (low.contains('family')) return 'Family with Kids';
  return null;
}

/// Unified thumbnail widget displaying a stop's verified real photograph or a
/// consistent Planora placeholder when the image is unavailable or fails to load.
class PlanoraStopThumbnail extends StatelessWidget {
  const PlanoraStopThumbnail({
    super.key,
    required this.imageUrl,
    required this.category,
    this.size = 58,
  });

  final String? imageUrl;
  final String category;
  final double size;

  @override
  Widget build(BuildContext context) {
    final hasUrl = imageUrl != null && imageUrl!.trim().isNotEmpty;
    return ClipRRect(
      borderRadius: PlanoraRadii.smBorder,
      child: SizedBox(
        width: size,
        height: size,
        child: hasUrl
            ? Image.network(
                imageUrl!,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => _StopImagePlaceholder(
                  category: category,
                  size: size,
                ),
                loadingBuilder: (context, child, progress) {
                  if (progress == null) return child;
                  return _StopImagePlaceholder(
                    category: category,
                    size: size,
                  );
                },
              )
            : _StopImagePlaceholder(category: category, size: size),
      ),
    );
  }
}

class _StopImagePlaceholder extends StatelessWidget {
  const _StopImagePlaceholder({
    required this.category,
    required this.size,
  });

  final String category;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('stop-image-placeholder'),
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: PlanoraColors.surfaceSecondary,
        borderRadius: PlanoraRadii.smBorder,
        border: Border.all(color: PlanoraColors.border),
      ),
      alignment: Alignment.center,
      child: Image.asset(
        PlanoraAssets.stopCategoryAsset(category),
        width: size * 0.48,
        height: size * 0.48,
        fit: BoxFit.contain,
      ),
    );
  }
}

/// Interactive Group Size & Companion Style selector embedded inside Ask AI chat.
/// Reads ALL saved companion styles from live Profile `travelTaste.companions`,
/// provides an expandable Adults / Children dropdown (total = Adults + Children),
/// and enforces real-time traveller count validation per travel type.
class AskAiGroupSizeSelectorCard extends StatefulWidget {
  const AskAiGroupSizeSelectorCard({
    super.key,
    this.prefillHint,
    this.profileTaste,
    required this.onConfirm,
  });

  final AiPrefillHint? prefillHint;
  final TravelTaste? profileTaste;
  final void Function(
    int groupSize,
    int adults,
    int children,
    String? companionLabel,
  ) onConfirm;

  @override
  State<AskAiGroupSizeSelectorCard> createState() =>
      _AskAiGroupSizeSelectorCardState();
}

class _AskAiGroupSizeSelectorCardState
    extends State<AskAiGroupSizeSelectorCard> {
  int _adults = 1;
  int _children = 0;
  bool _dropdownOpen = false;
  String? _companionLabel;
  bool _userChangedCompanion = false;
  List<String> _profileCompanions = const [];

  int get _totalTravellers => _adults + _children;

  List<String> _resolveProfileCompanions(
    TravelTaste? profile,
    AiPrefillHint? hint,
  ) {
    final out = <String>[];
    void addNormalized(String? raw) {
      final norm = _normalizeCompanionLabel(raw);
      if (norm != null && !out.contains(norm)) out.add(norm);
    }

    // ALWAYS prefer the live Profile Travel Preferences over older message hints
    if (profile != null) {
      for (final raw in profile.companions) {
        addNormalized(raw);
      }
      return out;
    }

    if (hint != null) {
      for (final raw in hint.suggestedCompanionLabels) {
        addNormalized(raw);
      }
      addNormalized(hint.suggestedCompanionLabel);
    }
    return out;
  }

  @override
  void initState() {
    super.initState();
    _profileCompanions = _resolveProfileCompanions(
      widget.profileTaste,
      widget.prefillHint,
    );
    _companionLabel =
        _profileCompanions.isNotEmpty ? _profileCompanions.first : null;

    final hintedSize = widget.prefillHint?.suggestedGroupSize;
    if (hintedSize != null && hintedSize >= 1 && hintedSize <= 50) {
      _adults = hintedSize;
      _children = 0;
    }
  }

  @override
  void didUpdateWidget(covariant AskAiGroupSizeSelectorCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final updated = _resolveProfileCompanions(
      widget.profileTaste,
      widget.prefillHint,
    );
    if (!_listEquals(_profileCompanions, updated)) {
      setState(() {
        _profileCompanions = updated;
        if (!_userChangedCompanion &&
            (_companionLabel == null || !updated.contains(_companionLabel))) {
          _companionLabel = updated.isNotEmpty ? updated.first : null;
        }
      });
    }
  }

  bool _listEquals(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  bool get _hasPrefill => _profileCompanions.isNotEmpty;

  /// Only mark as "Customized for this trip" when the selected travel type is NOT
  /// among the user's latest saved Profile companion preferences.
  bool get _isModifiedFromPrefill {
    if (!_hasPrefill) return false;
    return _companionLabel != null &&
        !_profileCompanions.contains(_companionLabel);
  }

  /// Real-time traveller count validation per selected travel type.
  String? get _validationMessage {
    final total = _totalTravellers;
    switch (_companionLabel) {
      case 'Solo':
        if (_adults != 1 || _children != 0) {
          return 'Solo travel requires exactly 1 adult (0 children).';
        }
        return null;
      case 'Partner / Couple':
        if (total < 2 || _adults < 1) {
          return 'Partner / Couple requires at least 2 travellers (including yourself).';
        }
        return null;
      case 'Friends':
        if (total < 2 || _adults < 1) {
          return 'Friends trips require at least 2 travellers (including yourself).';
        }
        return null;
      case 'Family with Kids':
        if (total < 2 || _adults < 1 || _children < 1) {
          return 'Family with Kids requires at least 2 travellers, including at least 1 adult and 1 child.';
        }
        return null;
      default:
        if (total < 1 || _adults < 1) {
          return 'Please include at least 1 adult traveller.';
        }
        return null;
    }
  }

  bool get _canConfirm => _validationMessage == null;

  void _changeAdults(int delta) {
    final next = _adults + delta;
    if (next < 0 || next + _children > 50) return;
    setState(() => _adults = next);
  }

  void _changeChildren(int delta) {
    final next = _children + delta;
    if (next < 0 || _adults + next > 50) return;
    setState(() => _children = next);
  }

  Widget _buildStepperRow({
    required String title,
    required String subtitle,
    required int count,
    required VoidCallback? onMinus,
    required VoidCallback? onPlus,
    required Key minusKey,
    required Key countKey,
    required Key plusKey,
  }) {
    Widget circleBtn({
      required Key key,
      required IconData icon,
      required String tooltip,
      required VoidCallback? onPressed,
    }) {
      final enabled = onPressed != null;
      return Tooltip(
        message: tooltip,
        child: InkWell(
          key: key,
          onTap: onPressed,
          borderRadius: BorderRadius.circular(999),
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: enabled
                  ? PlanoraColors.surface
                  : PlanoraColors.surfaceSecondary,
              border: Border.all(
                color: enabled
                    ? PlanoraColors.accentInk
                    : PlanoraColors.borderStrong,
                width: 1.25,
              ),
            ),
            alignment: Alignment.center,
            child: Icon(
              icon,
              size: 16,
              color: enabled
                  ? PlanoraColors.accentInk
                  : PlanoraColors.inkMuted,
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: PlanoraTypography.titleSmall),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: PlanoraTypography.bodySmall.copyWith(
                    color: PlanoraColors.inkMuted,
                  ),
                ),
              ],
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              circleBtn(
                key: minusKey,
                icon: LucideIcons.minus,
                tooltip: 'Decrease $title',
                onPressed: onMinus,
              ),
              SizedBox(
                width: 38,
                child: Text(
                  '$count',
                  key: countKey,
                  textAlign: TextAlign.center,
                  style: PlanoraTypography.titleMedium,
                ),
              ),
              circleBtn(
                key: plusKey,
                icon: LucideIcons.plus,
                tooltip: 'Increase $title',
                onPressed: onPlus,
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final profileLabelList = _profileCompanions.join(', ');
    final prefillReason = _hasPrefill
        ? (_isModifiedFromPrefill
            ? 'Using $_companionLabel for this trip only. Your saved Profile preferences ($profileLabelList) will remain unchanged.'
            : 'Pre-selected from your Profile Travel Preferences ($profileLabelList). Select your travel type and number of travellers, then tap Confirm.')
        : '';

    final total = _totalTravellers;
    final breakdownSummary = _children > 0
        ? '$total ${total == 1 ? 'Traveller' : 'Travellers'} · $_adults ${_adults == 1 ? 'Adult' : 'Adults'}, $_children ${_children == 1 ? 'Child' : 'Children'}'
        : '$total ${total == 1 ? 'Traveller' : 'Travellers'}';
    final validationError = _validationMessage;

    return PlanoraCard(
      padding: const EdgeInsets.all(14),
      borderColor: PlanoraColors.accentBorder,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('TRAVELLERS', style: PlanoraTypography.monoKicker),
              const Spacer(),
              PlanoraStatusTag(
                label: '$total ${total == 1 ? 'TRAVELLER' : 'TRAVELLERS'}',
                tone: _isModifiedFromPrefill
                    ? PlanoraTagTone.sage
                    : PlanoraTagTone.neutral,
              ),
            ],
          ),
          if (_hasPrefill) ...[
            const SizedBox(height: 8),
            _PrefillReasonBanner(
              reason: prefillReason,
              isModified: _isModifiedFromPrefill,
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: kProfileCompanionOptions.map((label) {
              final selected = _companionLabel == label;
              final isFromProfile = _profileCompanions.contains(label);
              return ChoiceChip(
                key: ValueKey('companion-chip-$label'),
                avatar: Image.asset(
                  PlanoraAssets.preferenceAsset(label),
                  width: 18,
                  height: 18,
                  fit: BoxFit.contain,
                ),
                label: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(label),
                    if (isFromProfile) ...[
                      const SizedBox(width: 4),
                      Icon(
                        LucideIcons.sparkles,
                        key: ValueKey('companion-profile-badge-$label'),
                        size: 12,
                        color: selected
                            ? PlanoraColors.accentInk
                            : PlanoraColors.accent,
                      ),
                    ],
                  ],
                ),
                selected: selected,
                selectedColor: PlanoraColors.accentSoft,
                backgroundColor: PlanoraColors.surface,
                labelStyle: PlanoraTypography.labelLarge.copyWith(
                  fontSize: 12,
                  color: selected
                      ? PlanoraColors.accentInk
                      : PlanoraColors.inkSecondary,
                ),
                side: BorderSide(
                  color: selected
                      ? PlanoraColors.accent
                      : (isFromProfile
                          ? PlanoraColors.accentBorder
                          : PlanoraColors.border),
                ),
                onSelected: (_) => setState(() {
                  _companionLabel = label;
                  _userChangedCompanion = true;
                }),
              );
            }).toList(),
          ),
          const SizedBox(height: 12),

          // Collapsible Travellers Dropdown Trigger (matching Image 5)
          InkWell(
            key: const ValueKey('travellers-dropdown-trigger'),
            borderRadius: PlanoraRadii.mdBorder,
            onTap: () => setState(() => _dropdownOpen = !_dropdownOpen),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                color: PlanoraColors.surface,
                borderRadius: PlanoraRadii.mdBorder,
                border: Border.all(
                  color: _dropdownOpen
                      ? PlanoraColors.accent
                      : PlanoraColors.borderStrong,
                  width: _dropdownOpen ? 1.5 : 1,
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    LucideIcons.users,
                    size: 18,
                    color: PlanoraColors.inkSecondary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Travellers',
                          style: PlanoraTypography.bodySmall.copyWith(
                            fontSize: 11.5,
                            color: PlanoraColors.inkMuted,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          breakdownSummary,
                          key: const ValueKey('travellers-total-summary'),
                          style: PlanoraTypography.titleSmall,
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    _dropdownOpen
                        ? LucideIcons.chevronUp
                        : LucideIcons.chevronDown,
                    size: 18,
                    color: PlanoraColors.inkSecondary,
                  ),
                ],
              ),
            ),
          ),

          // Expanded Adults & Children Dropdown Panel
          if (_dropdownOpen) ...[
            const SizedBox(height: 8),
            Container(
              key: const ValueKey('travellers-dropdown-panel'),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              decoration: BoxDecoration(
                color: PlanoraColors.surface,
                borderRadius: PlanoraRadii.cardBorder,
                border: Border.all(color: PlanoraColors.borderStrong),
                boxShadow: PlanoraShadows.card,
              ),
              child: Column(
                children: [
                  _buildStepperRow(
                    title: 'Adults',
                    subtitle: 'Above 12 years',
                    count: _adults,
                    onMinus: _adults > 0 ? () => _changeAdults(-1) : null,
                    onPlus:
                        _totalTravellers < 50 ? () => _changeAdults(1) : null,
                    minusKey: const ValueKey('travellers-adults-minus'),
                    countKey: const ValueKey('travellers-adults-count'),
                    plusKey: const ValueKey('travellers-adults-plus'),
                  ),
                  const Divider(height: 1),
                  _buildStepperRow(
                    title: 'Children',
                    subtitle: '2 – 11 years',
                    count: _children,
                    onMinus: _children > 0 ? () => _changeChildren(-1) : null,
                    onPlus:
                        _totalTravellers < 50 ? () => _changeChildren(1) : null,
                    minusKey: const ValueKey('travellers-children-minus'),
                    countKey: const ValueKey('travellers-children-count'),
                    plusKey: const ValueKey('travellers-children-plus'),
                  ),
                ],
              ),
            ),
          ],

          // Real-Time Validation Guidance when count does not satisfy Travel Type rule
          if (validationError != null) ...[
            const SizedBox(height: 10),
            Container(
              key: const ValueKey('travellers-validation-hint'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: PlanoraColors.ochreSoft,
                borderRadius: PlanoraRadii.smBorder,
                border: Border.all(
                  color: PlanoraColors.ochre.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 1),
                    child: Icon(
                      LucideIcons.circleAlert,
                      size: 14,
                      color: PlanoraColors.ochreInk,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      validationError,
                      style: PlanoraTypography.bodySmall.copyWith(
                        color: PlanoraColors.ochreInk,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 12),
          PlanoraButton(
            key: const ValueKey('group-size-confirm-btn'),
            label: total >= 1
                ? 'Confirm ($total ${total == 1 ? 'traveller' : 'travellers'})'
                : 'Confirm Travellers',
            icon: LucideIcons.check,
            variant: PlanoraButtonVariant.accent,
            compact: true,
            onPressed: _canConfirm
                ? () => widget.onConfirm(
                      total,
                      _adults,
                      _children,
                      _companionLabel,
                    )
                : null,
          ),
        ],
      ),
    );
  }
}

/// Interactive Inline Multi-Select Travel Interests & Trip Preferences Card.
/// Automatically pre-selects saved interests and ALL Profile preferences
/// (surprises, avoidances, special needs) while keeping edits trip-scoped.
class AskAiTravelInterestsCard extends StatefulWidget {
  const AskAiTravelInterestsCard({
    super.key,
    required this.initialSelected,
    this.prefillHint,
    this.profileTaste,
    required this.onConfirm,
  });

  final List<String> initialSelected;
  final AiPrefillHint? prefillHint;
  final TravelTaste? profileTaste;
  final void Function(List<String> interests, TravelTaste? tripOverrides)
      onConfirm;

  @override
  State<AskAiTravelInterestsCard> createState() =>
      _AskAiTravelInterestsCardState();
}

/// Formats a clean, unambiguous User Reply Bubble string summarizing ALL
/// confirmed trip preferences (Travel Interests, Travel Preferences, Avoidances,
/// Dietary & Accessibility, and Surprises & Extras) while omitting empty groups.
String formatConfirmedPreferencesReply({
  required List<String> interests,
  TravelTaste? tripOverrides,
}) {
  final lines = <String>[];
  if (interests.isNotEmpty) {
    lines.add('Travel Interests: ${interests.join(', ')}');
  }
  if (tripOverrides != null) {
    final specificPrefs = tripOverrides.interests
        .where(
          (item) => !interests.any(
            (cat) => cat.toLowerCase() == item.toLowerCase(),
          ),
        )
        .toList();
    if (specificPrefs.isNotEmpty) {
      lines.add('Travel Preferences: ${specificPrefs.join(', ')}');
    }
    if (tripOverrides.avoidances.isNotEmpty) {
      lines.add('Avoid: ${tripOverrides.avoidances.join(', ')}');
    }
    if (tripOverrides.specialNeeds.isNotEmpty) {
      lines.add(
        'Dietary & Accessibility: ${tripOverrides.specialNeeds.join(', ')}',
      );
    }
    if (tripOverrides.surprises.isNotEmpty) {
      lines.add('Extras: ${tripOverrides.surprises.join(', ')}');
    }
  }
  if (lines.isEmpty) {
    return interests.join(', ');
  }
  return lines.join('\n');
}

class _AskAiTravelInterestsCardState extends State<AskAiTravelInterestsCard> {
  late Set<String> _selected;
  late Set<String> _experiences;
  late Set<String> _surprises;
  late Set<String> _avoidances;
  late Set<String> _specialNeeds;
  late Set<String> _origInterests;
  late Set<String> _origExperiences;
  late Set<String> _origSurprises;
  late Set<String> _origAvoidances;
  late Set<String> _origSpecialNeeds;
  bool _hasActualPrefill = false;
  String _prefillReason = '';
  bool _showExtraPrefs = false;
  bool _userHasEdited = false;

  void _hydrateFromLatest({required bool resetUserSelections}) {
    final hint = widget.prefillHint;
    final profile = widget.profileTaste;

    // ALWAYS prefer the live Profile Travel Preferences over older message hints
    final suggestedExperiences = profile != null
        ? profile.interests
            .where((e) => kProfileInterestOptions.contains(e))
            .toList()
        : const <String>[];
    final suggestedInterests = profile != null
        ? mapProfileInterestsToCategories(profile.interests)
        : (hint?.suggestedInterests ?? const <String>[]);
    final suggestedSurprises =
        profile != null ? profile.surprises : (hint?.suggestedSurprises ?? const <String>[]);
    final suggestedAvoidances =
        profile != null ? profile.avoidances : (hint?.suggestedAvoidances ?? const <String>[]);
    final suggestedNeeds =
        profile != null ? profile.specialNeeds : (hint?.suggestedSpecialNeeds ?? const <String>[]);

    _origInterests = Set<String>.from(suggestedInterests);
    _origExperiences = Set<String>.from(suggestedExperiences);
    _origSurprises = Set<String>.from(suggestedSurprises);
    _origAvoidances = Set<String>.from(suggestedAvoidances);
    _origSpecialNeeds = Set<String>.from(suggestedNeeds);

    if (resetUserSelections) {
      if (widget.initialSelected.isNotEmpty) {
        _selected = Set<String>.from(widget.initialSelected);
      } else {
        _selected = Set<String>.from(suggestedInterests);
      }
      _experiences = Set<String>.from(suggestedExperiences);
      _surprises = Set<String>.from(suggestedSurprises);
      _avoidances = Set<String>.from(suggestedAvoidances);
      _specialNeeds = Set<String>.from(suggestedNeeds);
    }

    _hasActualPrefill = _origInterests.isNotEmpty ||
        _origExperiences.isNotEmpty ||
        _origSurprises.isNotEmpty ||
        _origAvoidances.isNotEmpty ||
        _origSpecialNeeds.isNotEmpty;

    if (_hasActualPrefill) {
      final parts = <String>[
        if (_origExperiences.isNotEmpty)
          _origExperiences.take(3).join(', ')
        else if (_origInterests.isNotEmpty)
          _origInterests.join(', '),
        if (_origAvoidances.isNotEmpty)
          'avoiding ${_origAvoidances.take(2).join(', ')}',
        if (_origSpecialNeeds.isNotEmpty) _origSpecialNeeds.take(2).join(', '),
      ];
      _prefillReason = parts.isNotEmpty
          ? 'Pre-selected from your Profile Travel Preferences (${parts.join(' · ')}). Adjust freely for this trip and tap Confirm.'
          : 'Pre-selected from your Profile Travel Preferences. Adjust freely for this trip and tap Confirm.';
    } else {
      _prefillReason = '';
    }

    _showExtraPrefs = _experiences.isNotEmpty ||
        _surprises.isNotEmpty ||
        _avoidances.isNotEmpty ||
        _specialNeeds.isNotEmpty;
  }

  @override
  void initState() {
    super.initState();
    _hydrateFromLatest(resetUserSelections: true);
  }

  @override
  void didUpdateWidget(covariant AskAiTravelInterestsCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profileTaste != widget.profileTaste) {
      setState(() {
        _hydrateFromLatest(resetUserSelections: !_userHasEdited);
      });
    }
  }

  bool get _isModifiedFromPrefill {
    if (!_hasActualPrefill) return false;
    return !_setEquals(_selected, _origInterests) ||
        !_setEquals(_experiences, _origExperiences) ||
        !_setEquals(_surprises, _origSurprises) ||
        !_setEquals(_avoidances, _origAvoidances) ||
        !_setEquals(_specialNeeds, _origSpecialNeeds);
  }

  bool _setEquals(Set<String> a, Set<String> b) =>
      a.length == b.length && a.containsAll(b);

  int get _totalSelectedCount =>
      _selected.length +
      _experiences.length +
      _avoidances.length +
      _specialNeeds.length +
      _surprises.length;

  @override
  Widget build(BuildContext context) {
    final profileCompanions = widget.profileTaste?.companions
            .map(_normalizeCompanionLabel)
            .whereType<String>()
            .toList() ??
        const <String>[];
    final fallbackCompanion =
        _normalizeCompanionLabel(widget.prefillHint?.suggestedCompanionLabel);

    return PlanoraCard(
      padding: const EdgeInsets.all(14),
      borderColor: PlanoraColors.accentBorder,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'SELECT TRAVEL INTERESTS',
                  style: PlanoraTypography.monoKicker,
                ),
              ),
              if (_totalSelectedCount > 0) ...[
                const SizedBox(width: 8),
                PlanoraStatusTag(
                  label: '$_totalSelectedCount SELECTED',
                  tone: PlanoraTagTone.sage,
                ),
              ],
            ],
          ),
          if (_hasActualPrefill) ...[
            const SizedBox(height: 8),
            _PrefillReasonBanner(
              reason: _prefillReason,
              isModified: _isModifiedFromPrefill,
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: kTravelInterestCategories.map((cat) {
              final active = _selected.contains(cat);
              final isAiPick = _origInterests.contains(cat);
              return FilterChip(
                avatar: Image.asset(
                  PlanoraAssets.preferenceAsset(cat),
                  width: 20,
                  height: 20,
                  fit: BoxFit.contain,
                ),
                label: Text(cat),
                selected: active,
                selectedColor: PlanoraColors.accentSoft,
                checkmarkColor: PlanoraColors.accentInk,
                backgroundColor: PlanoraColors.surface,
                side: BorderSide(
                  color: active
                      ? PlanoraColors.accent
                      : (isAiPick
                          ? PlanoraColors.accentBorder
                          : PlanoraColors.border),
                ),
                onSelected: (v) {
                  setState(() {
                    _userHasEdited = true;
                    if (v) {
                      _selected.add(cat);
                    } else {
                      _selected.remove(cat);
                    }
                  });
                },
              );
            }).toList(),
          ),

          // Trip-specific experiences, avoidances, dietary, accessibility & surprises mapped directly from Profile Travel Preferences
          const SizedBox(height: 10),
          InkWell(
            borderRadius: PlanoraRadii.smBorder,
            onTap: () => setState(() => _showExtraPrefs = !_showExtraPrefs),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Icon(
                    _showExtraPrefs
                        ? LucideIcons.chevronDown
                        : LucideIcons.chevronRight,
                    size: 15,
                    color: PlanoraColors.accentInk,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      'Travel Preferences, Pacing, Dietary & Accessibility',
                      style: PlanoraTypography.labelLarge.copyWith(
                        fontSize: 12,
                        color: PlanoraColors.accentInk,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_showExtraPrefs) ...[
            const SizedBox(height: 6),
            _PreferenceChipGroup(
              title: 'TRAVEL EXPERIENCES',
              options: kProfileInterestOptions,
              selected: _experiences,
              onToggle: (v) => setState(() {
                _userHasEdited = true;
                if (!_experiences.remove(v)) {
                  _experiences.add(v);
                  // Keep broad category aligned when adding a specific experience
                  for (final mapped in mapProfileInterestsToCategories([v])) {
                    _selected.add(mapped);
                  }
                }
              }),
            ),
            const SizedBox(height: 8),
            _PreferenceChipGroup(
              title: 'AVOIDANCES & PACING (THINGS TO AVOID)',
              options: kProfileAvoidanceOptions,
              selected: _avoidances,
              onToggle: (v) => setState(() {
                _userHasEdited = true;
                if (!_avoidances.remove(v)) _avoidances.add(v);
              }),
            ),
            const SizedBox(height: 8),
            _PreferenceChipGroup(
              title: 'DIETARY & ACCESSIBILITY',
              options: kProfileSpecialNeedsOptions,
              selected: _specialNeeds,
              onToggle: (v) => setState(() {
                _userHasEdited = true;
                if (!_specialNeeds.remove(v)) _specialNeeds.add(v);
              }),
            ),
            const SizedBox(height: 8),
            _PreferenceChipGroup(
              title: 'SURPRISES & EXTRAS',
              options: kProfileSurpriseOptions,
              selected: _surprises,
              onToggle: (v) => setState(() {
                _userHasEdited = true;
                if (!_surprises.remove(v)) _surprises.add(v);
              }),
            ),
          ],

          const SizedBox(height: 12),
          PlanoraButton(
            key: const ValueKey('confirm-interests-btn'),
            label: 'Confirm Preferences',
            icon: LucideIcons.check,
            variant: PlanoraButtonVariant.accent,
            compact: true,
            onPressed: _selected.isEmpty && _experiences.isEmpty
                ? null
                : () {
                    final effectiveCats = _selected.isNotEmpty
                        ? _selected.toList()
                        : mapProfileInterestsToCategories(_experiences.toList());
                    final combinedInterests = <String>[
                      ..._experiences,
                      for (final c in effectiveCats)
                        if (!_experiences.contains(c)) c,
                    ];
                    final overrides = TravelTaste(
                      companions: profileCompanions.isNotEmpty
                          ? profileCompanions
                          : (fallbackCompanion != null
                              ? [fallbackCompanion]
                              : const []),
                      interests: combinedInterests,
                      surprises: _surprises.toList(),
                      avoidances: _avoidances.toList(),
                      specialNeeds: _specialNeeds.toList(),
                    );
                    widget.onConfirm(
                      effectiveCats.isNotEmpty ? effectiveCats : const ['Culture'],
                      overrides,
                    );
                  },
          ),
        ],
      ),
    );
  }
}

/// Interactive Destination Recommendation Cards embedded in the Ask AI chat stream.
/// Shows 3–5 verified real cities with real photos, tags, highlights, personalized
/// reasons, attractions, best time, optional estimated budget, and Select / Show More / Refine actions.
class AskAiDestinationRecommendationsSection extends StatelessWidget {
  const AskAiDestinationRecommendationsSection({
    super.key,
    required this.recommendations,
    required this.isInteractive,
    required this.onSelectDestination,
    required this.onShowMore,
    required this.onRefinePreferences,
  });

  final List<AiDestinationRecommendation> recommendations;
  final bool isInteractive;
  final ValueChanged<AiDestinationRecommendation> onSelectDestination;
  final VoidCallback onShowMore;
  final VoidCallback onRefinePreferences;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...recommendations.map(
          (rec) => Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _DestinationRecommendationCard(
              rec: rec,
              isInteractive: isInteractive,
              onSelect: () => onSelectDestination(rec),
            ),
          ),
        ),
        if (isInteractive)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              PlanoraButton(
                key: const ValueKey('show-more-destinations-btn'),
                label: 'Show More Destinations',
                icon: LucideIcons.compass,
                variant: PlanoraButtonVariant.secondary,
                compact: true,
                onPressed: onShowMore,
              ),
              PlanoraButton(
                key: const ValueKey('refine-preferences-btn'),
                label: 'Refine Preferences',
                icon: LucideIcons.slidersHorizontal,
                variant: PlanoraButtonVariant.softAccent,
                compact: true,
                onPressed: onRefinePreferences,
              ),
            ],
          ),
      ],
    );
  }
}

class _DestinationRecommendationCard extends StatelessWidget {
  const _DestinationRecommendationCard({
    required this.rec,
    required this.isInteractive,
    required this.onSelect,
  });

  final AiDestinationRecommendation rec;
  final bool isInteractive;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final cityKey = rec.city.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');

    return PlanoraCard(
      key: ValueKey('dest-rec-card-$cityKey'),
      padding: EdgeInsets.zero,
      borderColor: PlanoraColors.accentBorder,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Destination Real Photo Header (graceful gradient fallback when unavailable)
          ClipRRect(
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(PlanoraRadii.card - 1),
            ),
            child: SizedBox(
              height: 148,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (rec.imageUrl != null && rec.imageUrl!.isNotEmpty)
                    Image.network(
                      rec.imageUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => _DestinationPhotoFallback(
                        city: rec.city,
                      ),
                      loadingBuilder: (context, child, progress) {
                        if (progress == null) return child;
                        return _DestinationPhotoFallback(city: rec.city);
                      },
                    )
                  else
                    _DestinationPhotoFallback(city: rec.city),
                  // Subtle bottom scrim for legibility of city/country title overlay
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0x001B2B3A),
                          Color(0xB81B2B3A),
                        ],
                        stops: [0.35, 1.0],
                      ),
                    ),
                  ),
                  Positioned(
                    top: 10,
                    right: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: PlanoraColors.surface.withValues(alpha: 0.92),
                        borderRadius: PlanoraRadii.pillBorder,
                      ),
                      child: Text(
                        rec.destinationCurrency,
                        style: PlanoraTypography.monoTag.copyWith(
                          fontSize: 10.5,
                          color: PlanoraColors.accentInk,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 14,
                    right: 14,
                    bottom: 12,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          rec.city,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PlanoraTypography.headlineMedium.copyWith(
                            color: Colors.white,
                            fontSize: 20,
                          ),
                        ),
                        if (rec.country.isNotEmpty)
                          Text(
                            rec.country,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PlanoraTypography.bodySmall.copyWith(
                              color: Colors.white.withValues(alpha: 0.92),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Travel Interest Tags
                if (rec.interestTags.isNotEmpty) ...[
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: rec.interestTags.map((tag) {
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: PlanoraColors.accentSoft,
                          borderRadius: PlanoraRadii.tagBorder,
                          border: Border.all(color: PlanoraColors.accentBorder),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Image.asset(
                              PlanoraAssets.interestAsset(tag),
                              width: 14,
                              height: 14,
                              fit: BoxFit.contain,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              tag,
                              style: PlanoraTypography.monoTag.copyWith(
                                fontSize: 10.5,
                                color: PlanoraColors.accentInk,
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),
                ],

                // Why We Recommend It
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: PlanoraColors.surfaceSecondary,
                    borderRadius: PlanoraRadii.smBorder,
                    border: Border.all(color: PlanoraColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            LucideIcons.sparkles,
                            size: 13,
                            color: PlanoraColors.accentInk,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            'WHY WE RECOMMEND IT',
                            style: PlanoraTypography.monoTag.copyWith(
                              fontSize: 10,
                              color: PlanoraColors.accentInk,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        rec.whyRecommended,
                        style: PlanoraTypography.bodySmall.copyWith(
                          color: PlanoraColors.inkPrimary,
                        ),
                      ),
                    ],
                  ),
                ),

                // Travel Highlights
                if (rec.highlights.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text('TRAVEL HIGHLIGHTS', style: PlanoraTypography.monoKicker),
                  const SizedBox(height: 5),
                  ...rec.highlights.map(
                    (h) => Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Padding(
                            padding: EdgeInsets.only(top: 5),
                            child: Icon(
                              LucideIcons.check,
                              size: 12,
                              color: PlanoraColors.sageInk,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              h,
                              style: PlanoraTypography.bodySmall.copyWith(
                                color: PlanoraColors.inkPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],

                // Popular Attractions
                if (rec.popularAttractions.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    'POPULAR ATTRACTIONS',
                    style: PlanoraTypography.monoKicker,
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: rec.popularAttractions
                        .map(
                          (place) => PlanoraStatusTag(
                            label: place,
                            tone: PlanoraTagTone.neutral,
                            icon: LucideIcons.mapPin,
                          ),
                        )
                        .toList(),
                  ),
                ],

                // Best Time to Visit & Estimated Budget
                const SizedBox(height: 10),
                const Divider(height: 1),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      LucideIcons.calendar,
                      size: 14,
                      color: PlanoraColors.accentInk,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Best time: ${rec.bestTimeToVisit}',
                        style: PlanoraTypography.bodySmall.copyWith(
                          color: PlanoraColors.inkPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                if (rec.estimatedBudgetRange != null &&
                    rec.estimatedBudgetRange!.trim().isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        LucideIcons.wallet,
                        size: 14,
                        color: PlanoraColors.ochreInk,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Estimated budget: ${rec.estimatedBudgetRange}',
                          style: PlanoraTypography.bodySmall.copyWith(
                            color: PlanoraColors.inkPrimary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],

                if (isInteractive) ...[
                  const SizedBox(height: 12),
                  PlanoraButton(
                    key: ValueKey('select-dest-$cityKey'),
                    label: 'Select Destination',
                    icon: LucideIcons.arrowRight,
                    variant: PlanoraButtonVariant.primary,
                    fullWidth: true,
                    compact: true,
                    onPressed: onSelect,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DestinationPhotoFallback extends StatelessWidget {
  const _DestinationPhotoFallback({required this.city});

  final String city;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF9ED4F5),
            Color(0xFF286EA8),
          ],
        ),
      ),
      alignment: Alignment.center,
      child: Opacity(
        opacity: 0.9,
        child: Image.asset(
          PlanoraAssets.icDestination,
          width: 48,
          height: 48,
          fit: BoxFit.contain,
        ),
      ),
    );
  }
}

/// Inline card shown when user clicks "Refine Preferences" below Destination
/// Recommendation Cards. Edits apply strictly to this trip and never overwrite Profile.
class AskAiRefinePreferencesCard extends StatefulWidget {
  const AskAiRefinePreferencesCard({
    super.key,
    this.prefillHint,
    required this.onConfirm,
  });

  final AiPrefillHint? prefillHint;
  final void Function({
    required List<String> interests,
    required TravelTaste tripPreferences,
    String? regionPreference,
  }) onConfirm;

  @override
  State<AskAiRefinePreferencesCard> createState() =>
      _AskAiRefinePreferencesCardState();
}

class _AskAiRefinePreferencesCardState
    extends State<AskAiRefinePreferencesCard> {
  late final Set<String> _interests;
  late final Set<String> _companions;
  late final Set<String> _avoidances;
  late final Set<String> _specialNeeds;
  late final Set<String> _surprises;
  final TextEditingController _regionCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    final h = widget.prefillHint;
    _interests = Set<String>.from(h?.suggestedInterests ?? const <String>[]);
    _companions = h?.suggestedCompanionLabel != null
        ? {h!.suggestedCompanionLabel!}
        : <String>{};
    _avoidances = Set<String>.from(h?.suggestedAvoidances ?? const <String>[]);
    _specialNeeds =
        Set<String>.from(h?.suggestedSpecialNeeds ?? const <String>[]);
    _surprises = Set<String>.from(h?.suggestedSurprises ?? const <String>[]);
  }

  @override
  void dispose() {
    _regionCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PlanoraCard(
      padding: const EdgeInsets.all(14),
      borderColor: PlanoraColors.accentBorder,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                LucideIcons.slidersHorizontal,
                size: 14,
                color: PlanoraColors.accentInk,
              ),
              const SizedBox(width: 6),
              Text(
                'REFINE TRIP PREFERENCES',
                style: PlanoraTypography.monoKicker.copyWith(
                  color: PlanoraColors.accentInk,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Changes apply to this trip only and will not modify your saved Profile.',
            style: PlanoraTypography.bodySmall,
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('refine-region-input'),
            controller: _regionCtrl,
            decoration: const InputDecoration(
              labelText: 'Preferred Region or Country (Optional)',
              hintText: 'e.g., Japan, Southeast Asia, Europe',
              prefixIcon: Icon(LucideIcons.globe, size: 16),
              isDense: true,
            ),
          ),
          const SizedBox(height: 12),
          _PreferenceChipGroup(
            title: 'TRAVEL INTERESTS',
            options: kTravelInterestCategories,
            selected: _interests,
            onToggle: (v) => setState(() {
              if (!_interests.remove(v)) _interests.add(v);
            }),
          ),
          const SizedBox(height: 10),
          _PreferenceChipGroup(
            title: 'COMPANIONS',
            options: kProfileCompanionOptions,
            selected: _companions,
            onToggle: (v) => setState(() {
              if (_companions.contains(v)) {
                _companions.remove(v);
              } else {
                _companions
                  ..clear()
                  ..add(v);
              }
            }),
          ),
          const SizedBox(height: 10),
          _PreferenceChipGroup(
            title: 'AVOIDANCES & PACING',
            options: kProfileAvoidanceOptions,
            selected: _avoidances,
            onToggle: (v) => setState(() {
              if (!_avoidances.remove(v)) _avoidances.add(v);
            }),
          ),
          const SizedBox(height: 10),
          _PreferenceChipGroup(
            title: 'DIETARY & ACCESSIBILITY',
            options: kProfileSpecialNeedsOptions,
            selected: _specialNeeds,
            onToggle: (v) => setState(() {
              if (!_specialNeeds.remove(v)) _specialNeeds.add(v);
            }),
          ),
          const SizedBox(height: 14),
          PlanoraButton(
            key: const ValueKey('confirm-refine-preferences-btn'),
            label: 'Confirm & Recommend',
            icon: LucideIcons.sparkles,
            variant: PlanoraButtonVariant.primary,
            fullWidth: true,
            compact: true,
            onPressed: () {
              final region = _regionCtrl.text.trim();
              widget.onConfirm(
                interests: _interests.toList(),
                tripPreferences: TravelTaste(
                  companions: _companions.toList(),
                  interests: _interests.toList(),
                  surprises: _surprises.toList(),
                  avoidances: _avoidances.toList(),
                  specialNeeds: _specialNeeds.toList(),
                ),
                regionPreference: region.isEmpty ? null : region,
              );
            },
          ),
        ],
      ),
    );
  }
}

class _PreferenceChipGroup extends StatelessWidget {
  const _PreferenceChipGroup({
    required this.title,
    required this.options,
    required this.selected,
    required this.onToggle,
  });

  final String title;
  final List<String> options;
  final Set<String> selected;
  final ValueChanged<String> onToggle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: PlanoraTypography.monoKicker),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: options.map((opt) {
            final active = selected.contains(opt);
            return FilterChip(
              key: ValueKey('pref-chip-$opt'),
              avatar: Image.asset(
                PlanoraAssets.preferenceAsset(opt),
                width: 18,
                height: 18,
                fit: BoxFit.contain,
              ),
              label: Text(
                opt,
                style: PlanoraTypography.bodySmall.copyWith(
                  fontSize: 11.5,
                  color: active
                      ? PlanoraColors.accentInk
                      : PlanoraColors.inkPrimary,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
              showCheckmark: false,
              selected: active,
              selectedColor: PlanoraColors.accentSoft,
              backgroundColor: PlanoraColors.surface,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              side: BorderSide(
                color: active ? PlanoraColors.accent : PlanoraColors.border,
                width: active ? 1.4 : 1,
              ),
              onSelected: (_) => onToggle(opt),
            );
          }).toList(),
        ),
      ],
    );
  }
}

/// Interactive Travel Preferences Setup card shown when a user asks for
/// personalized recommendations before configuring Travel Preferences in Profile.
class AskAiTravelPreferencesSetupCard extends StatelessWidget {
  const AskAiTravelPreferencesSetupCard({
    super.key,
    required this.isUnavailable,
    required this.isInteractive,
    required this.onSetTravelPreferences,
    required this.onContinueWithoutPreferences,
  });

  final bool isUnavailable;
  final bool isInteractive;
  final VoidCallback onSetTravelPreferences;
  final VoidCallback onContinueWithoutPreferences;

  @override
  Widget build(BuildContext context) {
    return PlanoraCard(
      key: const ValueKey('travel-preferences-setup-card'),
      backgroundColor: PlanoraColors.accentSoft,
      borderColor: PlanoraColors.accentBorder,
      padding: const EdgeInsets.all(PlanoraSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                LucideIcons.slidersHorizontal,
                size: 15,
                color: PlanoraColors.accentInk,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  isUnavailable
                      ? 'TRAVEL PREFERENCES UNAVAILABLE'
                      : 'PERSONALIZE YOUR RECOMMENDATIONS',
                  style: PlanoraTypography.monoKicker.copyWith(
                    color: PlanoraColors.accentInk,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            isUnavailable
                ? 'We could not load your saved preferences right now. You can review them in Profile or continue with general destination ideas.'
                : 'Choose your travel style, interests, and pace in Profile — then we will automatically resume your recommendation request.',
            style: PlanoraTypography.bodySmall.copyWith(
              color: PlanoraColors.inkSecondary,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              PlanoraButton(
                key: const ValueKey('setup-travel-preferences-btn'),
                label: 'Set Travel Preferences',
                icon: LucideIcons.sparkles,
                variant: PlanoraButtonVariant.primary,
                compact: true,
                onPressed: isInteractive ? onSetTravelPreferences : null,
              ),
              PlanoraButton(
                key: const ValueKey('continue-without-preferences-btn'),
                label: 'Continue without preferences',
                icon: LucideIcons.compass,
                variant: PlanoraButtonVariant.secondary,
                compact: true,
                onPressed: isInteractive ? onContinueWithoutPreferences : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Structured Attraction / Food / Things-to-Do List rendered for direct
/// discovery queries (e.g. "Malaysia must visit places", "Best food in Penang").
class AskAiAttractionListCard extends StatelessWidget {
  const AskAiAttractionListCard({
    super.key,
    required this.attractions,
  });

  final List<AiAttractionItem> attractions;

  Future<void> _openSource(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    return PlanoraCard(
      key: const ValueKey('ai-attraction-list'),
      padding: const EdgeInsets.all(PlanoraSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                LucideIcons.mapPin,
                size: 15,
                color: PlanoraColors.accentInk,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'RECOMMENDED PLACES',
                  style: PlanoraTypography.monoKicker.copyWith(
                    color: PlanoraColors.accentInk,
                  ),
                ),
              ),
              PlanoraStatusTag(
                label: '${attractions.length} PLACES',
                tone: PlanoraTagTone.neutral,
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (int i = 0; i < attractions.length; i++) ...[
            if (i > 0)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 10),
                child: Divider(height: 1, color: PlanoraColors.border),
              ),
            _AttractionListItemRow(
              index: i + 1,
              item: attractions[i],
              onOpenSource: _openSource,
            ),
          ],
        ],
      ),
    );
  }
}

class _AttractionListItemRow extends StatelessWidget {
  const _AttractionListItemRow({
    required this.index,
    required this.item,
    required this.onOpenSource,
  });

  final int index;
  final AiAttractionItem item;
  final Future<void> Function(String url) onOpenSource;

  @override
  Widget build(BuildContext context) {
    final hasSource =
        item.sourceUrl != null && item.sourceUrl!.trim().isNotEmpty;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: PlanoraColors.accentSoft,
            borderRadius: PlanoraRadii.tagBorder,
            border: Border.all(color: PlanoraColors.accentBorder),
          ),
          child: Text(
            '$index',
            style: PlanoraTypography.monoTag.copyWith(
              fontSize: 11,
              color: PlanoraColors.accentInk,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    item.name,
                    style: PlanoraTypography.titleSmall,
                  ),
                  if (item.location.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: PlanoraColors.surfaceSecondary,
                        borderRadius: PlanoraRadii.pillBorder,
                        border: Border.all(color: PlanoraColors.border),
                      ),
                      child: Text(
                        item.location,
                        style: PlanoraTypography.monoTag.copyWith(
                          fontSize: 10,
                          color: PlanoraColors.inkSecondary,
                        ),
                      ),
                    ),
                ],
              ),
              if (item.description.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  item.description,
                  style: PlanoraTypography.bodySmall.copyWith(
                    color: PlanoraColors.inkSecondary,
                  ),
                ),
              ],
              if (hasSource) ...[
                const SizedBox(height: 6),
                InkWell(
                  borderRadius: PlanoraRadii.tagBorder,
                  onTap: () => onOpenSource(item.sourceUrl!),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          LucideIcons.externalLink,
                          size: 12,
                          color: PlanoraColors.accentInk,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            item.sourceName?.isNotEmpty == true
                                ? item.sourceName!
                                : 'Verified Source',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PlanoraTypography.labelLarge.copyWith(
                              fontSize: 11.5,
                              color: PlanoraColors.accentInk,
                              decoration: TextDecoration.underline,
                              decorationColor: PlanoraColors.accentInk,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Structured Place-Based Pricing Cards rendered when a user directly asks for
/// ticket, admission, or menu prices (e.g. "How much is Universal Studios Singapore?").
class AskAiPricingInquirySection extends StatelessWidget {
  const AskAiPricingInquirySection({
    super.key,
    required this.cards,
  });

  final List<AiPricingCardItem> cards;

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const ValueKey('ai-pricing-inquiry-cards'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (int i = 0; i < cards.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          PlanoraCard(
            padding: const EdgeInsets.all(PlanoraSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      LucideIcons.ticket,
                      size: 15,
                      color: PlanoraColors.accentInk,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        cards[i].placeName,
                        style: PlanoraTypography.titleSmall,
                      ),
                    ),
                    if (cards[i].locationLabel.isNotEmpty)
                      PlanoraStatusTag(
                        label: cards[i].locationLabel.toUpperCase(),
                        tone: PlanoraTagTone.neutral,
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                PlanoraPricingRow(
                  pricing: cards[i].pricing,
                  category: 'Tickets',
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Compact verified web-source link chips rendered beneath grounded general travel replies.
class AskAiSourceLinksRow extends StatelessWidget {
  const AskAiSourceLinksRow({
    super.key,
    required this.sources,
  });

  final List<AiSourceLink> sources;

  Future<void> _openSource(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    return Wrap(
      key: const ValueKey('ai-source-links'),
      spacing: 6,
      runSpacing: 6,
      children: sources.map((s) {
        return InkWell(
          borderRadius: PlanoraRadii.pillBorder,
          onTap: () => _openSource(s.url),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: PlanoraColors.surface,
              borderRadius: PlanoraRadii.pillBorder,
              border: Border.all(color: PlanoraColors.borderStrong),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  LucideIcons.externalLink,
                  size: 11,
                  color: PlanoraColors.accentInk,
                ),
                const SizedBox(width: 5),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 200),
                  child: Text(
                    s.siteName?.isNotEmpty == true ? s.siteName! : s.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PlanoraTypography.labelLarge.copyWith(
                      fontSize: 11,
                      color: PlanoraColors.accentInk,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}
