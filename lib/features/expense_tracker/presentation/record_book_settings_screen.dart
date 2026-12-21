import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../app/app_providers.dart';
import '../../../core/theme/planora_assets.dart';
import '../../../core/theme/planora_colors.dart';
import '../../../core/theme/planora_tokens.dart';
import '../../../core/theme/planora_typography.dart';
import '../../../core/widgets/animated_navigation_arrow.dart';
import '../../../core/widgets/planora_card.dart';
import '../../../core/widgets/planora_status_tag.dart';
import '../../../core/widgets/planora_user_avatar.dart';
import '../../itinerary/presentation/widgets/invite_companions_dialog.dart';
import '../../plan_hub/domain/trip_models.dart';
import '../domain/expense_models.dart';

/// Dedicated Record Book Settings Screen (`/expense/:tripId/settings`):
/// - Recording Currency & Settlement Currency pickers (persisted to Firestore)
/// - Members list & "Invite Friends" action (24-hour invite link)
class RecordBookSettingsScreen extends ConsumerStatefulWidget {
  const RecordBookSettingsScreen({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<RecordBookSettingsScreen> createState() =>
      _RecordBookSettingsScreenState();
}

class _RecordBookSettingsScreenState
    extends ConsumerState<RecordBookSettingsScreen> {
  bool _isUpdating = false;

  Future<void> _updateLedgerConfig(
    Trip trip,
    TripLedgerConfig nextConfig, {
    int? nextUserBudgetMinor,
    String? nextBudgetCurrency,
    required String confirmationMessage,
  }) async {
    if (_isUpdating) return;
    setState(() => _isUpdating = true);
    try {
      await ref.read(tripRepositoryProvider).updateTrip(
            trip.copyWith(
              ledgerConfig: nextConfig,
              userBudgetMinor: nextUserBudgetMinor ?? trip.userBudgetMinor,
              budgetCurrency: nextBudgetCurrency ?? trip.budgetCurrency,
            ),
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(confirmationMessage)),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: PlanoraColors.danger,
          content: Text(
            'Unable to save currency settings. Please check your connection and try again.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _isUpdating = false);
    }
  }

  Future<void> _pickCurrency({
    required Trip trip,
    required String title,
    required String currentCode,
    required bool isSettlement,
    required bool isOwner,
  }) async {
    final chosen = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PlanoraColors.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: PlanoraRadii.cardBorder,
          side: BorderSide(color: PlanoraColors.border),
        ),
        title: Text(title, style: PlanoraTypography.headlineMedium),
        content: SizedBox(
          width: 360,
          height: 380,
          child: ListView.separated(
            itemCount: kExpenseCurrencies.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (_, idx) {
              final code = kExpenseCurrencies[idx];
              final name = kCurrencyNames[code] ?? code;
              final selected = code == currentCode;
              return ListTile(
                key: ValueKey('currency-option-$code'),
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                title: Text(
                  '$code · $name',
                  style: PlanoraTypography.titleSmall.copyWith(
                    color: selected
                        ? PlanoraColors.accentInk
                        : PlanoraColors.inkPrimary,
                  ),
                ),
                trailing: selected
                    ? const Icon(
                        LucideIcons.check,
                        size: 16,
                        color: PlanoraColors.accentInk,
                      )
                    : null,
                onTap: () => Navigator.of(ctx).pop(code),
              );
            },
          ),
        ),
      ),
    );

    if (chosen == null || chosen == currentCode || !mounted) return;

    TripLedgerConfig nextConfig;
    int? nextUserBudgetMinor;
    String? nextBudgetCurrency;
    if (isSettlement) {
      var nextBudgetMinor = trip.effectiveEnteredBudgetMinor;
      final budgetSourceCurrency = trip.effectiveBudgetCurrency;
      final prevSettlement = trip.ledgerConfig.settlementCurrency;
      var nextMemberBudgets =
          Map<String, int>.from(trip.ledgerConfig.memberBudgetsMinor);
      var nextUnjoinedSlot = trip.ledgerConfig.unjoinedSlotBudgetMinor;
      final hasCustomMemberBudgets =
          nextMemberBudgets.isNotEmpty || nextUnjoinedSlot != null;

      // Keep Trip Budget & per-member budgets aligned in the new Settlement Currency
      // when Owner updates Settlement Currency.
      if (isOwner &&
          (nextBudgetMinor > 0 || hasCustomMemberBudgets) &&
          (chosen.toUpperCase() != budgetSourceCurrency.toUpperCase() ||
              chosen.toUpperCase() != prevSettlement.toUpperCase())) {
        try {
          final fxBundle =
              await ref.read(fxRatesRepositoryProvider).getRates(chosen);
          if (nextBudgetMinor > 0 &&
              chosen.toUpperCase() != budgetSourceCurrency.toUpperCase()) {
            final rate = fxBundle.strictRateToBase(budgetSourceCurrency);
            if (rate == null) {
              if (!mounted) return;
              ScaffoldMessenger.of(context).clearSnackBars();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  backgroundColor: PlanoraColors.danger,
                  content: Text(
                    'Unable to fetch exchange rate from $budgetSourceCurrency to $chosen. Please try again.',
                  ),
                ),
              );
              return;
            }
            nextBudgetMinor = ExpenseMath.convertMinor(nextBudgetMinor, rate);
          }
          if (hasCustomMemberBudgets &&
              chosen.toUpperCase() != prevSettlement.toUpperCase()) {
            final memberRate = fxBundle.strictRateToBase(prevSettlement);
            if (memberRate == null) {
              if (!mounted) return;
              ScaffoldMessenger.of(context).clearSnackBars();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  backgroundColor: PlanoraColors.danger,
                  content: Text(
                    'Unable to fetch exchange rate from $prevSettlement to $chosen. Please try again.',
                  ),
                ),
              );
              return;
            }
            nextMemberBudgets = nextMemberBudgets.map(
              (uid, val) => MapEntry(uid, ExpenseMath.convertMinor(val, memberRate)),
            );
            if (nextUnjoinedSlot != null) {
              nextUnjoinedSlot =
                  ExpenseMath.convertMinor(nextUnjoinedSlot, memberRate);
            }
          }
        } catch (_) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).clearSnackBars();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: PlanoraColors.danger,
              content: Text(
                'Unable to fetch exchange rate from $budgetSourceCurrency to $chosen. Please try again.',
              ),
            ),
          );
          return;
        }
      }
      if (isOwner) {
        nextUserBudgetMinor = nextBudgetMinor;
        nextBudgetCurrency = chosen;
        nextConfig = trip.ledgerConfig.copyWith(
          settlementCurrency: chosen,
          budgetMinor: nextBudgetMinor,
          memberBudgetsMinor: nextMemberBudgets,
          unjoinedSlotBudgetMinor: nextUnjoinedSlot,
        );
      } else {
        nextConfig = trip.ledgerConfig.copyWith(settlementCurrency: chosen);
      }
    } else {
      nextConfig = trip.ledgerConfig.copyWith(baseCurrency: chosen);
    }

    await _updateLedgerConfig(
      trip,
      nextConfig,
      nextUserBudgetMinor: nextUserBudgetMinor,
      nextBudgetCurrency: nextBudgetCurrency,
      confirmationMessage: isSettlement
          ? 'Settlement currency saved ($chosen)'
          : 'Recording currency saved ($chosen)',
    );
  }

  @override
  Widget build(BuildContext context) {
    final tripAsync = ref.watch(tripDetailProvider(widget.tripId));
    final currentUid = ref.watch(authStateProvider).value?.uid ?? '';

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
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/expense');
            }
          },
        ),
        title: Text(
          'Record Book Settings',
          style: PlanoraTypography.headlineMedium,
        ),
      ),
      body: tripAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Unable to load record book settings: $err',
              style: PlanoraTypography.bodySmall
                  .copyWith(color: PlanoraColors.danger),
            ),
          ),
        ),
        data: (trip) {
          if (trip == null) {
            return const Center(child: Text('Trip not found'));
          }

          final baseCode = trip.ledgerConfig.baseCurrency;
          final settleCode = trip.ledgerConfig.settlementCurrency;
          final isOwner = trip.isOwner(currentUid);
          final canEditCurrencies = trip.canEdit(currentUid);
          final members = trip.members.values.toList();

          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 36),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Active Trip Context Pill
                    Row(
                      children: [
                        Image.asset(
                          PlanoraAssets.icCurrency,
                          width: 28,
                          height: 28,
                          fit: BoxFit.contain,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            trip.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PlanoraTypography.titleSmall,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Card 1: Simplified Currency Settings (ISO codes only, auto-saved)
                    PlanoraCard(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: [
                          _SettingsRowTile(
                            key: const ValueKey('settings-recording-currency'),
                            title: 'Recording Currency',
                            valueText: baseCode,
                            isLoading: _isUpdating,
                            onTap: (_isUpdating || !canEditCurrencies)
                                ? null
                                : () => _pickCurrency(
                                      trip: trip,
                                      title: 'Recording Currency',
                                      currentCode: baseCode,
                                      isSettlement: false,
                                      isOwner: isOwner,
                                    ),
                          ),
                          const Divider(height: 1, indent: 16, endIndent: 16),
                          _SettingsRowTile(
                            key: const ValueKey('settings-settlement-currency'),
                            title: 'Settlement Currency',
                            valueText: settleCode,
                            isLoading: _isUpdating,
                            onTap: (_isUpdating || !canEditCurrencies)
                                ? null
                                : () => _pickCurrency(
                                      trip: trip,
                                      title: 'Settlement Currency',
                                      currentCode: settleCode,
                                      isSettlement: true,
                                      isOwner: isOwner,
                                    ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Card 2: Record Book Members & Invite Friends (matching reference Image 4)
                    PlanoraCard(
                      padding: const EdgeInsets.all(PlanoraSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Record Book Members',
                                      style: PlanoraTypography.headlineMedium
                                          .copyWith(fontSize: 18),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      'Friends who join this trip can track and split shared expenses together.',
                                      style: PlanoraTypography.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              Image.asset(
                                PlanoraAssets.mascotFriends,
                                width: 54,
                                height: 54,
                                fit: BoxFit.contain,
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Material(
                              color: PlanoraColors.accent,
                              shape: const StadiumBorder(),
                              child: InkWell(
                                key: const ValueKey(
                                  'settings-invite-friends-btn',
                                ),
                                customBorder: const StadiumBorder(),
                                onTap: () => showInviteCompanionsSheet(
                                  context,
                                  trip: trip,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 9,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        LucideIcons.userPlus,
                                        size: 15,
                                        color: Colors.white,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        'Invite Friends',
                                        style: PlanoraTypography.labelLarge
                                            .copyWith(
                                          fontSize: 12.5,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          ...members.map((m) {
                            final isMe = m.uid == currentUid;
                            final isMemberOwner = m.uid == trip.createdBy ||
                                m.role == 'owner';
                            final memberRole = trip.roleFor(m.uid);
                            final roleTagLabel = memberRole == 'owner'
                                ? 'OWNER'
                                : memberRole == 'viewer'
                                    ? 'VIEWER'
                                    : 'EDITOR';
                            final roleLabel = [
                              if (isMemberOwner) 'Trip Creator' else 'Member',
                              if (isMe) 'You',
                            ].join(' · ');

                            return Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Row(
                                children: [
                                  PlanoraUserAvatar(
                                    uid: m.uid,
                                    initials: m.initials,
                                    fallbackPhotoUrl: m.photoUrl,
                                    size: 40,
                                    backgroundColor: isMe
                                        ? PlanoraColors.accentSoft
                                        : PlanoraColors.sageSoft,
                                    textColor: isMe
                                        ? PlanoraColors.accentInk
                                        : PlanoraColors.sageInk,
                                    borderColor: isMe
                                        ? PlanoraColors.accentBorder
                                        : PlanoraColors.border,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          m.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: PlanoraTypography.titleSmall,
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          roleLabel,
                                          style: PlanoraTypography.bodySmall,
                                        ),
                                      ],
                                    ),
                                  ),
                                  PlanoraStatusTag(
                                    label: roleTagLabel,
                                    tone: isMemberOwner
                                        ? PlanoraTagTone.coral
                                        : PlanoraTagTone.neutral,
                                  ),
                                ],
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SettingsRowTile extends StatelessWidget {
  const _SettingsRowTile({
    super.key,
    required this.title,
    required this.valueText,
    required this.onTap,
    this.isLoading = false,
  });

  final String title;
  final String valueText;
  final VoidCallback? onTap;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final isEnabled = onTap != null && !isLoading;
    return NavigationArrowInteraction(
      enabled: isEnabled,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PlanoraTypography.titleSmall,
                ),
              ),
              const SizedBox(width: 12),
              if (isLoading)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                Text(
                  valueText,
                  style: PlanoraTypography.bodyMedium.copyWith(
                    color: PlanoraColors.inkSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              const SizedBox(width: 4),
              AnimatedNavigationArrow(
                icon: LucideIcons.chevronRight,
                size: 16,
                color: PlanoraColors.inkMuted,
                enabled: isEnabled,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
