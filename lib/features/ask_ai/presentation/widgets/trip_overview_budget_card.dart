import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/planora_colors.dart';
import '../../../../core/theme/planora_tokens.dart';
import '../../../../core/theme/planora_typography.dart';
import '../../data/ask_ai_repository.dart';

/// Trip Overview + Budget Status + Expandable Budget Breakdown rendered at the
/// top of Ask AI's structured itinerary card.
///
/// Strictly renders backend-computed dynamic expenditure, remaining budget,
/// budget status, category breakdown, and planning assumptions — never hardcodes
/// totals or equates Estimated Expenditure with the user's input budget.
class TripOverviewBudgetCard extends StatefulWidget {
  const TripOverviewBudgetCard({
    super.key,
    required this.card,
    this.isCheckingPrices = false,
  });

  final AiRouteCard card;
  final bool isCheckingPrices;

  @override
  State<TripOverviewBudgetCard> createState() => _TripOverviewBudgetCardState();
}

class _TripOverviewBudgetCardState extends State<TripOverviewBudgetCard> {
  bool _breakdownExpanded = false;
  bool _transportExpanded = false;

  String get _destinationLabel {
    final city = widget.card.city.trim();
    final country = widget.card.country.trim();
    if (city.isNotEmpty &&
        country.isNotEmpty &&
        !city.toLowerCase().contains(country.toLowerCase())) {
      return '$city, $country';
    }
    return city.isNotEmpty ? city : widget.card.title;
  }

  String get _durationLabel {
    final d = widget.card.tripDuration;
    return '$d ${d == 1 ? 'Day' : 'Days'}';
  }

  String get _datesLabel {
    if (widget.card.isFlexible) {
      final period = widget.card.preferredTravelPeriod?.trim();
      return (period != null && period.isNotEmpty)
          ? 'Flexible ($period)'
          : 'Flexible Dates';
    }
    if (widget.card.startDate != null && widget.card.endDate != null) {
      return '${widget.card.startDate} → ${widget.card.endDate}';
    }
    return 'Flexible Dates';
  }

  String get _travellersLabel {
    final summary = widget.card.budgetSummary;
    final groupSize = summary?.groupSize ?? 1;
    final children = widget.card.childrenCount ?? summary?.childrenCount ?? 0;
    final adults = widget.card.adultsCount ??
        summary?.adultsCount ??
        (groupSize - children).clamp(1, groupSize);
    if (groupSize <= 1 && children == 0) {
      return '1 Traveller (Solo)';
    }
    if (children > 0) {
      return '$groupSize Travellers ($adults ${adults == 1 ? 'Adult' : 'Adults'}, $children ${children == 1 ? 'Child' : 'Children'})';
    }
    return '$groupSize Travellers';
  }

  ({String label, Color bg, Color border, Color fg, IconData icon})
      _statusStyle(AiBudgetSummary summary) {
    switch (summary.budgetStatus) {
      case 'WITHIN_BUDGET':
        return (
          label: 'Within Budget',
          bg: PlanoraColors.sageSoft,
          border: const Color(0xFFBFE3CA),
          fg: PlanoraColors.sageInk,
          icon: LucideIcons.circleCheck,
        );
      case 'MAY_EXCEED_BUDGET':
        return (
          label: 'May Exceed Budget',
          bg: PlanoraColors.ochreSoft,
          border: PlanoraColors.ochre.withValues(alpha: 0.4),
          fg: PlanoraColors.ochreInk,
          icon: LucideIcons.triangleAlert,
        );
      case 'OVER_BUDGET':
        return (
          label: 'Over Budget',
          bg: PlanoraColors.dangerSoft,
          border: PlanoraColors.danger.withValues(alpha: 0.35),
          fg: PlanoraColors.danger,
          icon: LucideIcons.circleAlert,
        );
      default:
        return (
          label: 'Incomplete Estimate',
          bg: PlanoraColors.surfaceSecondary,
          border: PlanoraColors.borderStrong,
          fg: PlanoraColors.ochreInk,
          icon: LucideIcons.circleHelp,
        );
    }
  }

  IconData _categoryIcon(String key) {
    switch (key) {
      case 'ATTRACTIONS':
        return LucideIcons.landmark;
      case 'FOOD':
        return LucideIcons.utensils;
      case 'TRANSPORTATION':
        return LucideIcons.trainFront;
      case 'ACCOMMODATION':
        return LucideIcons.bedDouble;
      default:
        return LucideIcons.receiptText;
    }
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final summary = card.budgetSummary;
    final interests = card.travelInterests;
    final prefs = card.travelPreferencesSummary;

    return Container(
      key: const ValueKey('trip-overview-card'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: PlanoraColors.canvas,
        borderRadius: PlanoraRadii.mdBorder,
        border: Border.all(color: PlanoraColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top Header: Trip Overview kicker + Dynamic Budget Status Badge
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    LucideIcons.compass,
                    size: 14,
                    color: PlanoraColors.accentInk,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    'TRIP OVERVIEW',
                    style: PlanoraTypography.monoKicker.copyWith(
                      color: PlanoraColors.accentInk,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              if (summary != null)
                Builder(
                  builder: (_) {
                    final st = _statusStyle(summary);
                    return Container(
                      key: ValueKey('budget-status-badge-${summary.budgetStatus}'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3.5,
                      ),
                      decoration: BoxDecoration(
                        color: st.bg,
                        borderRadius: PlanoraRadii.tagBorder,
                        border: Border.all(color: st.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(st.icon, size: 12, color: st.fg),
                          const SizedBox(width: 4),
                          Text(
                            st.label,
                            style: PlanoraTypography.monoTag.copyWith(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: st.fg,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
            ],
          ),

          const SizedBox(height: 8),

          // Metadata Pills: Destination, Duration, Travellers, Travel Dates
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _OverviewMetaChip(
                icon: LucideIcons.mapPin,
                label: _destinationLabel,
              ),
              _OverviewMetaChip(
                icon: LucideIcons.clock,
                label: _durationLabel,
              ),
              _OverviewMetaChip(
                icon: LucideIcons.users,
                label: _travellersLabel,
              ),
              _OverviewMetaChip(
                icon: LucideIcons.calendar,
                label: _datesLabel,
              ),
            ],
          ),

          // Financial Strip: Total Budget | Estimated Expenditure | Remaining Budget
          if (summary != null) ...[
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 460;
                final totalTile = _BudgetMetricTile(
                  key: const ValueKey('overview-total-budget'),
                  label: 'Total Budget',
                  value: summary.formattedTotalBudget,
                  subtitle: summary.budgetType == 'PER_PERSON'
                      ? 'Per person'
                      : 'Shared group (${summary.groupSize})',
                  valueColor: PlanoraColors.inkPrimary,
                );
                final estTile = _BudgetMetricTile(
                  key: const ValueKey('overview-estimated-expenditure'),
                  label: 'Estimated Expenditure',
                  value: widget.isCheckingPrices &&
                          summary.effectiveMaxUserMinor == 0
                      ? 'Checking prices...'
                      : summary.formattedEstimatedExpenditure,
                  subtitle: widget.isCheckingPrices
                      ? 'Verifying live prices...'
                      : (summary.isPartialEstimate
                          ? 'Partial Estimate'
                          : 'Based on itinerary'),
                  subtitleColor: summary.isPartialEstimate
                      ? PlanoraColors.ochreInk
                      : PlanoraColors.inkSecondary,
                  valueColor: PlanoraColors.accentInk,
                );
                final isNegRemaining = summary.effectiveRemainingMinMinor < 0;
                final remTile = _BudgetMetricTile(
                  key: const ValueKey('overview-remaining-budget'),
                  label: 'Remaining Budget',
                  value: summary.formattedRemainingBudget,
                  subtitle: isNegRemaining
                      ? 'Above stated budget'
                      : (summary.isPartialEstimate
                          ? 'Excludes unpriced stops'
                          : 'Estimated buffer'),
                  valueColor: isNegRemaining
                      ? PlanoraColors.danger
                      : PlanoraColors.sageInk,
                );

                if (isWide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: totalTile),
                      const SizedBox(width: 8),
                      Expanded(child: estTile),
                      const SizedBox(width: 8),
                      Expanded(child: remTile),
                    ],
                  );
                }

                // Responsive mobile stack: 2 columns top row + full-width bottom row
                return Column(
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: totalTile),
                        const SizedBox(width: 8),
                        Expanded(child: estTile),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SizedBox(width: double.infinity, child: remTile),
                  ],
                );
              },
            ),
          ],

          // Travel Interests & Preferences (unambiguously separating Interests,
          // Experiences, Avoidances prefixed with "Avoid: ", and Dietary/Accessibility)
          if (interests.isNotEmpty ||
              prefs.isNotEmpty ||
              card.confirmedExperiences.isNotEmpty ||
              card.confirmedAvoidances.isNotEmpty ||
              card.confirmedSpecialNeeds.isNotEmpty ||
              card.confirmedSurprises.isNotEmpty) ...[
            const SizedBox(height: 10),
            Builder(
              builder: (_) {
                final hasStructured = card.confirmedExperiences.isNotEmpty ||
                    card.confirmedAvoidances.isNotEmpty ||
                    card.confirmedSpecialNeeds.isNotEmpty ||
                    card.confirmedSurprises.isNotEmpty;

                final experienceTags = hasStructured
                    ? [
                        ...card.confirmedExperiences,
                        ...card.confirmedSurprises,
                      ]
                    : prefs
                        .where((p) => !p.toLowerCase().startsWith('avoid:'))
                        .toList();
                final avoidanceTags = hasStructured
                    ? card.confirmedAvoidances
                        .map((a) => a.toLowerCase().startsWith('avoid:')
                            ? a
                            : 'Avoid: $a')
                        .toList()
                    : prefs
                        .where((p) => p.toLowerCase().startsWith('avoid:'))
                        .toList();
                final specialNeedsTags = hasStructured
                    ? card.confirmedSpecialNeeds
                    : const <String>[];

                return Wrap(
                  spacing: 6,
                  runSpacing: 5,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final interest in interests)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: PlanoraColors.accentSoft,
                          borderRadius: PlanoraRadii.tagBorder,
                          border: Border.all(color: PlanoraColors.accentBorder),
                        ),
                        child: Text(
                          interest,
                          style: PlanoraTypography.monoTag.copyWith(
                            fontSize: 10.5,
                            color: PlanoraColors.accentInk,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    for (final exp in experienceTags)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: PlanoraColors.surface,
                          borderRadius: PlanoraRadii.tagBorder,
                          border: Border.all(color: PlanoraColors.borderStrong),
                        ),
                        child: Text(
                          exp,
                          style: PlanoraTypography.monoTag.copyWith(
                            fontSize: 10.5,
                            color: PlanoraColors.inkSecondary,
                          ),
                        ),
                      ),
                    for (final avoid in avoidanceTags)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: PlanoraColors.ochreSoft,
                          borderRadius: PlanoraRadii.tagBorder,
                          border: Border.all(
                            color: PlanoraColors.ochre.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Text(
                          avoid,
                          style: PlanoraTypography.monoTag.copyWith(
                            fontSize: 10.5,
                            color: PlanoraColors.ochreInk,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    for (final need in specialNeedsTags)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: PlanoraColors.sageSoft,
                          borderRadius: PlanoraRadii.tagBorder,
                          border: Border.all(color: const Color(0xFFBFE3CA)),
                        ),
                        child: Text(
                          need,
                          style: PlanoraTypography.monoTag.copyWith(
                            fontSize: 10.5,
                            color: PlanoraColors.sageInk,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],

          // Auto-Optimization / Over-Budget Explanation Notice
          if (summary != null &&
              summary.optimizationNote != null &&
              summary.optimizationNote!.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              key: const ValueKey('budget-optimization-note'),
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: summary.budgetStatus == 'OVER_BUDGET'
                    ? PlanoraColors.dangerSoft
                    : PlanoraColors.ochreSoft,
                borderRadius: PlanoraRadii.smBorder,
                border: Border.all(
                  color: (summary.budgetStatus == 'OVER_BUDGET'
                          ? PlanoraColors.danger
                          : PlanoraColors.ochre)
                      .withValues(alpha: 0.3),
                ),
              ),
              child: Text(
                summary.optimizationNote!,
                style: PlanoraTypography.bodySmall.copyWith(
                  fontSize: 11.5,
                  color: summary.budgetStatus == 'OVER_BUDGET'
                      ? PlanoraColors.danger
                      : PlanoraColors.ochreInk,
                ),
              ),
            ),
          ],

          // Planning Assumptions (clear scope: accommodation / flights / partial estimate)
          if (summary != null && summary.planningAssumptions.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              summary.planningAssumptions.join(' '),
              key: const ValueKey('budget-planning-assumptions'),
              style: PlanoraTypography.bodySmall.copyWith(
                fontSize: 11,
                color: PlanoraColors.inkMuted,
                height: 1.35,
              ),
            ),
          ],

          // Expandable Budget Breakdown Accordion
          if (summary != null && summary.categoryBreakdown.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              decoration: BoxDecoration(
                color: PlanoraColors.surface,
                borderRadius: PlanoraRadii.smBorder,
                border: Border.all(color: PlanoraColors.border),
              ),
              child: Column(
                children: [
                  InkWell(
                    key: const ValueKey('route-card-budget-breakdown-toggle'),
                    borderRadius: PlanoraRadii.smBorder,
                    onTap: () => setState(
                      () => _breakdownExpanded = !_breakdownExpanded,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            LucideIcons.wallet,
                            size: 14,
                            color: PlanoraColors.accentInk,
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              'Budget Breakdown',
                              style: PlanoraTypography.labelLarge.copyWith(
                                fontSize: 12.5,
                                color: PlanoraColors.inkPrimary,
                              ),
                            ),
                          ),
                          if (summary.isPartialEstimate)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: Text(
                                'Partial',
                                style: PlanoraTypography.monoTag.copyWith(
                                  fontSize: 10,
                                  color: PlanoraColors.ochreInk,
                                ),
                              ),
                            ),
                          AnimatedRotation(
                            turns: _breakdownExpanded ? 0.5 : 0.0,
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            child: const Icon(
                              LucideIcons.chevronDown,
                              size: 16,
                              color: PlanoraColors.inkSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  AnimatedCrossFade(
                    firstChild: const SizedBox.shrink(),
                    secondChild: Padding(
                      key: const ValueKey('route-card-budget-breakdown-body'),
                      padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Divider(height: 1),
                          const SizedBox(height: 8),
                          for (final cat in summary.categoryBreakdown)
                            _buildCategoryRow(summary, cat),
                          const Divider(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Total Estimated Expenditure',
                                  style: PlanoraTypography.labelLarge.copyWith(
                                    fontSize: 12,
                                    color: PlanoraColors.inkPrimary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                summary.formattedEstimatedExpenditure,
                                style: PlanoraTypography.monoTag.copyWith(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: PlanoraColors.accentInk,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Remaining Budget',
                                  style: PlanoraTypography.labelLarge.copyWith(
                                    fontSize: 12,
                                    color: PlanoraColors.inkPrimary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                summary.formattedRemainingBudget,
                                style: PlanoraTypography.monoTag.copyWith(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color:
                                      summary.effectiveRemainingMinMinor < 0
                                          ? PlanoraColors.danger
                                          : PlanoraColors.sageInk,
                                ),
                              ),
                            ],
                          ),
                          if (summary.missingPriceItems.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              'Not included (Price Unavailable): ${summary.missingPriceItems.join(', ')}',
                              style: PlanoraTypography.bodySmall.copyWith(
                                fontSize: 10.5,
                                color: PlanoraColors.ochreInk,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    crossFadeState: _breakdownExpanded
                        ? CrossFadeState.showSecond
                        : CrossFadeState.showFirst,
                    duration: const Duration(milliseconds: 220),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCategoryRow(
    AiBudgetSummary summary,
    AiBudgetCategoryBreakdown cat,
  ) {
    final isTransport = cat.key == 'TRANSPORTATION';
    final segments = isTransport ? summary.transportSegments : const <AiTransportSegment>[];
    final hasExpandableSegments = isTransport && segments.isNotEmpty;
    final allWalkFree = isTransport &&
        segments.isNotEmpty &&
        segments.every((s) => s.mode == 'walk' || s.pricingStatus == 'FREE') &&
        cat.maxUserCurrencyMinor == 0 &&
        cat.missingPriceCount == 0;

    final amountLabel = allWalkFree
        ? 'Free'
        : (cat.maxUserCurrencyMinor == 0 && cat.missingPriceCount > 0
            ? 'Price Unavailable'
            : summary.formatMinorRange(
                cat.minUserCurrencyMinor,
                cat.maxUserCurrencyMinor,
              ));

    final amountColor = allWalkFree
        ? PlanoraColors.sageInk
        : (cat.maxUserCurrencyMinor == 0 && cat.missingPriceCount > 0
            ? PlanoraColors.ochreInk
            : PlanoraColors.inkPrimary);

    final headerRow = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(
            _categoryIcon(cat.key),
            size: 13,
            color: PlanoraColors.inkSecondary,
          ),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Wrap(
            spacing: 4,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                cat.label,
                style: PlanoraTypography.bodySmall.copyWith(
                  color: PlanoraColors.inkPrimary,
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (hasExpandableSegments) ...[
                Text(
                  '(${segments.length} ${segments.length == 1 ? 'leg' : 'legs'})',
                  style: PlanoraTypography.bodySmall.copyWith(
                    fontSize: 10.5,
                    color: PlanoraColors.accentInk,
                  ),
                ),
                AnimatedRotation(
                  turns: _transportExpanded ? 0.5 : 0.0,
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  child: const Icon(
                    LucideIcons.chevronDown,
                    size: 13,
                    color: PlanoraColors.accentInk,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          flex: 0,
          child: Text(
            amountLabel,
            textAlign: TextAlign.right,
            style: PlanoraTypography.monoTag.copyWith(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: amountColor,
            ),
          ),
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasExpandableSegments)
            InkWell(
              key: const ValueKey('transport-breakdown-toggle'),
              borderRadius: PlanoraRadii.smBorder,
              onTap: () =>
                  setState(() => _transportExpanded = !_transportExpanded),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: headerRow,
              ),
            )
          else
            headerRow,
          if (cat.note != null && cat.note!.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 20, top: 2),
              child: Text(
                cat.note!,
                style: PlanoraTypography.bodySmall.copyWith(
                  fontSize: 10.5,
                  color: PlanoraColors.inkMuted,
                ),
              ),
            ),
          if (hasExpandableSegments)
            AnimatedCrossFade(
              firstChild: const SizedBox.shrink(),
              secondChild: Container(
                key: const ValueKey('transport-breakdown-segments'),
                margin: const EdgeInsets.only(left: 14, top: 6),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: PlanoraColors.canvas,
                  borderRadius: PlanoraRadii.smBorder,
                  border: Border.all(color: PlanoraColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (int i = 0; i < segments.length; i++) ...[
                      if (i > 0) const Divider(height: 12),
                      _TransportSegmentDetailRow(
                        segment: segments[i],
                        summary: summary,
                      ),
                    ],
                  ],
                ),
              ),
              crossFadeState: _transportExpanded
                  ? CrossFadeState.showSecond
                  : CrossFadeState.showFirst,
              duration: const Duration(milliseconds: 220),
            ),
        ],
      ),
    );
  }
}

class _TransportSegmentDetailRow extends StatelessWidget {
  const _TransportSegmentDetailRow({
    required this.segment,
    required this.summary,
  });

  final AiTransportSegment segment;
  final AiBudgetSummary summary;

  IconData get _modeIcon {
    switch (segment.mode) {
      case 'drive':
        return LucideIcons.car;
      case 'transit':
        return LucideIcons.trainFront;
      default:
        return LucideIcons.footprints;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isFree =
        segment.mode == 'walk' || segment.pricingStatus == 'FREE';
    final isUnavailable = segment.pricingStatus == 'UNAVAILABLE' ||
        (!isFree && segment.estimatedCostMinUserMinor == null);

    final fareText = isFree
        ? 'Free'
        : isUnavailable
            ? 'Price Unavailable'
            : summary.formatMinorRange(
                segment.estimatedCostMinUserMinor ?? 0,
                segment.estimatedCostMaxUserMinor ??
                    segment.estimatedCostMinUserMinor ??
                    0,
              );

    final statusLabel = switch (segment.pricingStatus) {
      'FREE' => 'Free',
      'VERIFIED' => 'Verified',
      'ESTIMATED' => 'Estimated',
      _ => 'Unverified',
    };

    final scopeLabel = switch (segment.costScope) {
      'PER_VEHICLE' => 'Per vehicle',
      'PER_PERSON' => 'Per person',
      _ => '',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                _modeIcon,
                size: 12,
                color: PlanoraColors.accentInk,
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'Day ${segment.dayIndex} · ${segment.fromTitle} → ${segment.toTitle}',
                style: PlanoraTypography.bodySmall.copyWith(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: PlanoraColors.inkPrimary,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              fareText,
              style: PlanoraTypography.monoTag.copyWith(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: isFree
                    ? PlanoraColors.sageInk
                    : isUnavailable
                        ? PlanoraColors.ochreInk
                        : PlanoraColors.inkPrimary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 3),
        Wrap(
          spacing: 6,
          runSpacing: 3,
          children: [
            Text(
              '${segment.modeLabel} · ${segment.formattedDistance} · ${segment.durationMin} min',
              style: PlanoraTypography.bodySmall.copyWith(
                fontSize: 10.5,
                color: PlanoraColors.inkSecondary,
              ),
            ),
            if (scopeLabel.isNotEmpty)
              Text(
                '· $scopeLabel',
                style: PlanoraTypography.bodySmall.copyWith(
                  fontSize: 10.5,
                  color: PlanoraColors.inkMuted,
                ),
              ),
            Text(
              '· $statusLabel',
              style: PlanoraTypography.monoTag.copyWith(
                fontSize: 10,
                color: isFree
                    ? PlanoraColors.sageInk
                    : isUnavailable
                        ? PlanoraColors.ochreInk
                        : PlanoraColors.accentInk,
              ),
            ),
          ],
        ),
        if (segment.reason.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            segment.reason,
            style: PlanoraTypography.bodySmall.copyWith(
              fontSize: 10,
              color: PlanoraColors.inkMuted,
            ),
          ),
        ],
        if (segment.sourceMethod.isNotEmpty) ...[
          const SizedBox(height: 1),
          Text(
            'Source: ${segment.sourceMethod}',
            style: PlanoraTypography.bodySmall.copyWith(
              fontSize: 9.5,
              color: PlanoraColors.inkMuted,
            ),
          ),
        ],
      ],
    );
  }
}

class _OverviewMetaChip extends StatelessWidget {
  const _OverviewMetaChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: PlanoraColors.surface,
        borderRadius: PlanoraRadii.tagBorder,
        border: Border.all(color: PlanoraColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: PlanoraColors.inkSecondary),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              style: PlanoraTypography.bodySmall.copyWith(
                fontSize: 11.5,
                color: PlanoraColors.inkPrimary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BudgetMetricTile extends StatelessWidget {
  const _BudgetMetricTile({
    super.key,
    required this.label,
    required this.value,
    required this.subtitle,
    required this.valueColor,
    this.subtitleColor,
  });

  final String label;
  final String value;
  final String subtitle;
  final Color valueColor;
  final Color? subtitleColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: PlanoraColors.surface,
        borderRadius: PlanoraRadii.smBorder,
        border: Border.all(color: PlanoraColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: PlanoraTypography.bodySmall.copyWith(
              fontSize: 10.5,
              color: PlanoraColors.inkSecondary,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: PlanoraTypography.titleSmall.copyWith(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: valueColor,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: PlanoraTypography.bodySmall.copyWith(
              fontSize: 10,
              color: subtitleColor ?? PlanoraColors.inkMuted,
            ),
          ),
        ],
      ),
    );
  }
}
