import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../features/plan_hub/domain/trip_models.dart';
import '../theme/planora_colors.dart';
import '../theme/planora_tokens.dart';
import '../theme/planora_typography.dart';

/// Maps a TripStop category (Culture, Food, Adventure, etc.) into one of Planora's
/// Expense Module categories so "Log Expense" prefills accurately.
String mapStopCategoryToExpenseCategory(String stopCategory) {
  final low = stopCategory.trim().toLowerCase();
  if (low.contains('food') ||
      low.contains('dining') ||
      low.contains('cafe') ||
      low.contains('restaurant')) {
    return 'Food';
  }
  if (low.contains('shop') || low.contains('market')) {
    return 'Shopping';
  }
  if (low.contains('hotel') || low.contains('stay')) {
    return 'Stay';
  }
  if (low.contains('transport') ||
      low.contains('transit') ||
      low.contains('train') ||
      low.contains('flight')) {
    return 'Transport';
  }
  if (low.contains('culture') ||
      low.contains('landmark') ||
      low.contains('museum') ||
      low.contains('temple') ||
      low.contains('ticket')) {
    return 'Tickets';
  }
  if (low.contains('adventure') ||
      low.contains('nightlife') ||
      low.contains('relax')) {
    return 'Activities';
  }
  return 'Activities';
}

/// Reusable Place-Based Pricing row rendered in Ask AI route cards, Trip Planning
/// activity cards, and Expense Module Planned Costs.
///
/// Displays verified reference price (or FREE / Optional spending / Price unavailable /
/// Price temporarily unavailable), clickable external source link (`View tickets`,
/// `View menu`, or `Source`), optional child ticket note, linked actual expense status
/// (`Expense logged` + `View expenses`), and a `Log Expense` CTA.
class PlanoraPricingRow extends StatelessWidget {
  const PlanoraPricingRow({
    super.key,
    required this.pricing,
    required this.category,
    this.isLoading = false,
    this.onLogExpense,
    this.linkedExpenseCount = 0,
    this.onViewExpenses,
    this.showStatusTag = false,
    this.compact = false,
  });

  final PlacePricing? pricing;
  final String category;
  final bool isLoading;
  final VoidCallback? onLogExpense;
  final int linkedExpenseCount;
  final VoidCallback? onViewExpenses;
  final bool showStatusTag;
  final bool compact;

  Future<void> _openSourceUrl(BuildContext context, String rawUrl) async {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
      return;
    }
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unable to open pricing source link right now.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = pricing;
    if (isLoading) {
      return Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Container(
            key: const ValueKey('pricing-checking-indicator'),
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 7 : 8,
              vertical: compact ? 3 : 4,
            ),
            decoration: BoxDecoration(
              color: PlanoraColors.accentSoft,
              borderRadius: PlanoraRadii.tagBorder,
              border: Border.all(color: PlanoraColors.accentBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 10.5,
                  height: 10.5,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.6,
                    color: PlanoraColors.accentInk,
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  'Checking price...',
                  style: PlanoraTypography.monoTag.copyWith(
                    fontSize: compact ? 10.5 : 11,
                    color: PlanoraColors.accentInk,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }
    if (p == null && onLogExpense == null && linkedExpenseCount <= 0) {
      return const SizedBox.shrink();
    }

    final isFree = p != null && p.isFree;
    final isOptional = p != null && p.isOptional;
    final isTempUnavailable = p != null && p.isTemporarilyUnavailable;
    final isUnavailable = p == null || p.isUnavailable;
    final label = p?.displayLabel ?? 'Price unavailable';

    final Color bgColor;
    final Color borderColor;
    final Color textColor;

    if (isFree) {
      bgColor = PlanoraColors.sageSoft;
      borderColor = const Color(0xFFBFE3CA);
      textColor = PlanoraColors.sageInk;
    } else if (isOptional) {
      bgColor = PlanoraColors.surfaceSecondary;
      borderColor = PlanoraColors.borderStrong;
      textColor = PlanoraColors.inkSecondary;
    } else if (isTempUnavailable) {
      bgColor = PlanoraColors.ochreSoft;
      borderColor = PlanoraColors.ochre.withValues(alpha: 0.35);
      textColor = PlanoraColors.ochreInk;
    } else if (isUnavailable) {
      bgColor = PlanoraColors.surfaceSecondary;
      borderColor = PlanoraColors.border;
      textColor = PlanoraColors.inkMuted;
    } else {
      bgColor = PlanoraColors.accentSoft;
      borderColor = PlanoraColors.accentBorder;
      textColor = PlanoraColors.accentInk;
    }

    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (p != null)
          Container(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 7 : 8,
              vertical: compact ? 3 : 4,
            ),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: PlanoraRadii.tagBorder,
              border: Border.all(color: borderColor),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isFree
                      ? LucideIcons.badgeCheck
                      : isOptional
                          ? LucideIcons.shoppingBag
                          : isUnavailable
                              ? LucideIcons.circleHelp
                              : LucideIcons.tag,
                  size: 11.5,
                  color: textColor,
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    label,
                    style: PlanoraTypography.monoTag.copyWith(
                      fontSize: compact ? 10.5 : 11,
                      color: textColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (showStatusTag && p != null && !isOptional && !isUnavailable)
          Text(
            isFree ? 'Free admission · Optional spending' : p.statusLabel,
            style: PlanoraTypography.bodySmall.copyWith(
              fontSize: 11,
              color: PlanoraColors.inkMuted,
            ),
          ),
        if (p?.childPriceText != null &&
            p!.childPriceText!.trim().isNotEmpty)
          Text(
            p.childPriceText!.trim(),
            style: PlanoraTypography.bodySmall.copyWith(
              fontSize: 11,
              color: PlanoraColors.inkSecondary,
            ),
          ),
        if (p != null && p.hasValidSourceUrl)
          InkWell(
            key: ValueKey('pricing-source-link-${p.sourceUrl}'),
            borderRadius: PlanoraRadii.tagBorder,
            onTap: () => _openSourceUrl(context, p.sourceUrl!),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      p.sourceActionLabel(category),
                      style: PlanoraTypography.labelLarge.copyWith(
                        fontSize: 11.5,
                        color: PlanoraColors.accentInk,
                        decoration: TextDecoration.underline,
                        decorationColor: PlanoraColors.accentInk,
                      ),
                    ),
                  ),
                  const SizedBox(width: 3),
                  const Icon(
                    LucideIcons.externalLink,
                    size: 11,
                    color: PlanoraColors.accentInk,
                  ),
                ],
              ),
            ),
          ),
        if (linkedExpenseCount > 0)
          InkWell(
            borderRadius: PlanoraRadii.tagBorder,
            onTap: onViewExpenses,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: PlanoraColors.sageSoft,
                borderRadius: PlanoraRadii.tagBorder,
                border: Border.all(color: const Color(0xFFBFE3CA)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    LucideIcons.circleCheck,
                    size: 11.5,
                    color: PlanoraColors.sageInk,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      onViewExpenses != null
                          ? (linkedExpenseCount == 1
                              ? 'Expense logged · View'
                              : 'View expenses ($linkedExpenseCount)')
                          : 'Expense logged',
                      style: PlanoraTypography.labelLarge.copyWith(
                        fontSize: 11,
                        color: PlanoraColors.sageInk,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (onLogExpense != null)
          InkWell(
            borderRadius: PlanoraRadii.tagBorder,
            onTap: onLogExpense,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: PlanoraColors.surface,
                borderRadius: PlanoraRadii.tagBorder,
                border: Border.all(color: PlanoraColors.borderStrong),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    LucideIcons.receiptText,
                    size: 11.5,
                    color: PlanoraColors.inkPrimary,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      'Log Expense',
                      style: PlanoraTypography.labelLarge.copyWith(
                        fontSize: 11,
                        color: PlanoraColors.inkPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
