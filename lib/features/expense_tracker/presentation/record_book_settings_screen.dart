import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../app/app_providers.dart';
import '../../../core/theme/planora_colors.dart';
import '../../../core/theme/planora_tokens.dart';
import '../../../core/theme/planora_typography.dart';
import '../../../core/widgets/planora_card.dart';
import '../../../core/widgets/planora_status_tag.dart';
import '../../itinerary/presentation/widgets/invite_companions_dialog.dart';
import '../../plan_hub/domain/trip_models.dart';
import '../domain/expense_models.dart';

/// Dedicated Record Book Settings Screen (`/expense/:tripId/settings`):
/// - Recording Currency & Settlement Currency pickers (persisted to Firestore)
/// - Privacy Settings toggle: "Share Personal Spending with Members" (saved per-UID
///   in Firestore and enforced by Security Rules; does not affect Group/Split expenses)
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
    required String confirmationMessage,
  }) async {
    if (_isUpdating) return;
    setState(() => _isUpdating = true);
    try {
      await ref
          .read(tripRepositoryProvider)
          .updateTrip(trip.copyWith(ledgerConfig: nextConfig));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(confirmationMessage)),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not update settings: $e')),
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
    final nextConfig = isSettlement
        ? trip.ledgerConfig.copyWith(settlementCurrency: chosen)
        : trip.ledgerConfig.copyWith(baseCurrency: chosen);
    await _updateLedgerConfig(
      trip,
      nextConfig,
      confirmationMessage: isSettlement
          ? 'Settlement currency updated to $chosen'
          : 'Recording currency updated to $chosen',
    );
  }

  Future<void> _togglePersonalPrivacy(Trip trip, String uid, bool value) async {
    final updatedMap = Map<String, bool>.from(
      trip.ledgerConfig.personalVisibilityByUid,
    )..[uid] = value;
    final nextConfig = trip.ledgerConfig.copyWith(
      personalVisibilityByUid: updatedMap,
      sharePersonalByDefault:
          trip.createdBy == uid ? value : trip.ledgerConfig.sharePersonalByDefault,
    );
    await _updateLedgerConfig(
      trip,
      nextConfig,
      confirmationMessage: value
          ? 'Personal spending is now visible to trip members.'
          : 'Personal spending is now private to you only.',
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
          final baseName = kCurrencyNames[baseCode] ?? baseCode;
          final settleCode = trip.ledgerConfig.settlementCurrency;
          final settleName = kCurrencyNames[settleCode] ?? settleCode;
          final sharePersonal =
              trip.ledgerConfig.isPersonalSharedFor(currentUid);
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
                        const Icon(
                          LucideIcons.compass,
                          size: 15,
                          color: PlanoraColors.accentInk,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            trip.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PlanoraTypography.monoTag.copyWith(
                              color: PlanoraColors.inkSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Card 1: Currency & Privacy Settings (matching reference Image 4)
                    PlanoraCard(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: [
                          _SettingsRowTile(
                            key: const ValueKey('settings-recording-currency'),
                            title: 'Recording Currency',
                            infoMessage:
                                'Primary currency used to record and summarize expenses for this trip.',
                            valueText: '$baseCode · $baseName',
                            onTap: _isUpdating
                                ? null
                                : () => _pickCurrency(
                                      trip: trip,
                                      title: 'Recording Currency',
                                      currentCode: baseCode,
                                      isSettlement: false,
                                    ),
                          ),
                          const Divider(height: 1, indent: 16, endIndent: 16),
                          _SettingsRowTile(
                            key: const ValueKey('settings-settlement-currency'),
                            title: 'Settlement Currency',
                            infoMessage:
                                'Preferred currency for settling shared group balances.',
                            valueText: '$settleCode · $settleName',
                            onTap: _isUpdating
                                ? null
                                : () => _pickCurrency(
                                      trip: trip,
                                      title: 'Settlement Currency',
                                      currentCode: settleCode,
                                      isSettlement: true,
                                    ),
                          ),
                          const Divider(height: 1, indent: 16, endIndent: 16),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Privacy Settings',
                                        style: PlanoraTypography.monoKicker
                                            .copyWith(
                                          color: PlanoraColors.inkMuted,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'Share Personal Spending with Members',
                                        style: PlanoraTypography.titleSmall,
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        sharePersonal
                                            ? 'Trip companions can view your personal expenses. Group & split expenses remain shared.'
                                            : 'Only you can view your personal expenses. Group & split expenses remain shared.',
                                        style: PlanoraTypography.bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Switch(
                                  key: const ValueKey(
                                    'privacy-share-personal-switch',
                                  ),
                                  value: sharePersonal,
                                  activeThumbColor: Colors.white,
                                  activeTrackColor: PlanoraColors.accent,
                                  inactiveThumbColor: Colors.white,
                                  inactiveTrackColor:
                                      PlanoraColors.borderStrong,
                                  onChanged: _isUpdating || currentUid.isEmpty
                                      ? null
                                      : (val) => _togglePersonalPrivacy(
                                            trip,
                                            currentUid,
                                            val,
                                          ),
                                ),
                              ],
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
                              const SizedBox(width: 12),
                              Material(
                                color: PlanoraColors.accent,
                                shape: const StadiumBorder(),
                                child: InkWell(
                                  key: const ValueKey(
                                    'settings-invite-friends-btn',
                                  ),
                                  customBorder: const StadiumBorder(),
                                  onTap: () => showDialog<void>(
                                    context: context,
                                    builder: (_) =>
                                        InviteCompanionsDialog(trip: trip),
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
                            ],
                          ),
                          const SizedBox(height: 16),
                          ...members.map((m) {
                            final isMe = m.uid == currentUid;
                            final isOwner = m.uid == trip.createdBy ||
                                m.role == 'owner';
                            final memberSharesPersonal =
                                trip.ledgerConfig.isPersonalSharedFor(m.uid);
                            final roleLabel = [
                              if (isOwner) 'Trip Creator' else 'Member',
                              if (isMe) 'You',
                            ].join(' · ');

                            return Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Row(
                                children: [
                                  Container(
                                    width: 40,
                                    height: 40,
                                    decoration: BoxDecoration(
                                      color: isMe
                                          ? PlanoraColors.accentSoft
                                          : PlanoraColors.sageSoft,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: isMe
                                            ? PlanoraColors.accentBorder
                                            : PlanoraColors.border,
                                      ),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      m.initials,
                                      style: PlanoraTypography.monoTag.copyWith(
                                        color: isMe
                                            ? PlanoraColors.accentInk
                                            : PlanoraColors.sageInk,
                                      ),
                                    ),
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
                                    label: memberSharesPersonal
                                        ? 'SHARING PERSONAL'
                                        : 'PRIVATE PERSONAL',
                                    tone: memberSharesPersonal
                                        ? PlanoraTagTone.sage
                                        : PlanoraTagTone.neutral,
                                    icon: memberSharesPersonal
                                        ? LucideIcons.eye
                                        : LucideIcons.lock,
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
    required this.infoMessage,
    required this.valueText,
    required this.onTap,
  });

  final String title;
  final String infoMessage;
  final String valueText;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        child: Row(
          children: [
            Flexible(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PlanoraTypography.titleSmall,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Tooltip(
                    message: infoMessage,
                    child: const Icon(
                      LucideIcons.info,
                      size: 14,
                      color: PlanoraColors.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Flexible(
                    child: Text(
                      valueText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: PlanoraTypography.bodySmall.copyWith(
                        color: PlanoraColors.inkSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(
                    LucideIcons.chevronRight,
                    size: 16,
                    color: PlanoraColors.inkMuted,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
