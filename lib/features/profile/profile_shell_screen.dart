import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../app/app_providers.dart';
import '../../core/responsive/planora_breakpoints.dart';
import '../../core/theme/planora_colors.dart';
import '../../core/theme/planora_tokens.dart';
import '../../core/theme/planora_typography.dart';
import '../../core/widgets/planora_button.dart';
import '../../core/widgets/planora_card.dart';
import '../../core/widgets/planora_module_shell_card.dart';
import '../../core/widgets/planora_status_tag.dart';

/// Phase 0 Profile Shell with live Offline Demo Mode toggle and Design System entry.
class ProfileShellScreen extends ConsumerWidget {
  const ProfileShellScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pad = context.horizontalPadding;
    final isDemoMode = ref.watch(offlineDemoModeProvider);

    final controlsCard = PlanoraCard(
      padding: const EdgeInsets.all(PlanoraSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: const BoxDecoration(
                  color: PlanoraColors.accentSoft,
                  borderRadius: PlanoraRadii.cardBorder,
                ),
                child: const Icon(
                  LucideIcons.user,
                  color: PlanoraColors.accentInk,
                  size: 26,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Guest Traveler', style: PlanoraTypography.headlineMedium),
                    const SizedBox(height: 3),
                    Text(
                      'Firebase Authentication arrives in Phase 1',
                      style: PlanoraTypography.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: PlanoraSpacing.md),
          const Divider(),
          const SizedBox(height: PlanoraSpacing.md),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text('Offline Demo Mode', style: PlanoraTypography.titleSmall),
                        PlanoraStatusTag(
                          label: isDemoMode ? 'ACTIVE' : 'OFF',
                          tone: isDemoMode
                              ? PlanoraTagTone.ochre
                              : PlanoraTagTone.neutral,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Independent defense failsafe for testing without Wi-Fi or external APIs.',
                      style: PlanoraTypography.bodySmall,
                    ),
                  ],
                ),
              ),
              Switch(
                value: isDemoMode,
                activeThumbColor: PlanoraColors.accent,
                onChanged: (value) =>
                    ref.read(offlineDemoModeProvider.notifier).setEnabled(value),
              ),
            ],
          ),
          const SizedBox(height: PlanoraSpacing.md),
          PlanoraButton(
            label: 'Open Design System Showcase',
            icon: LucideIcons.palette,
            variant: PlanoraButtonVariant.softAccent,
            fullWidth: true,
            onPressed: () => context.push('/design-system'),
          ),
        ],
      ),
    );

    final roadmapCard = const PlanoraModuleShellCard(
      icon: LucideIcons.slidersHorizontal,
      title: 'Account, Travel Taste & Settings',
      description:
          'Firebase Email/Google/Apple sign-in, 6-step Travel Taste preferences, Travel Stories stats, Plan Trash recovery, and Saved Places.',
      phaseLabel: 'PHASE 1 + 4',
      highlights: ['Firebase Auth', 'Travel Taste', 'Settings Drawer'],
    );

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(pad, PlanoraSpacing.md, pad, 32),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Profile', style: PlanoraTypography.headlineLarge),
              const SizedBox(height: PlanoraSpacing.md),
              if (context.isExpanded)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: controlsCard),
                    const SizedBox(width: PlanoraSpacing.md),
                    Expanded(child: roadmapCard),
                  ],
                )
              else ...[
                controlsCard,
                const SizedBox(height: PlanoraSpacing.sm),
                roadmapCard,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
