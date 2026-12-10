import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/responsive/planora_breakpoints.dart';
import '../../core/theme/planora_colors.dart';
import '../../core/theme/planora_tokens.dart';
import '../../core/theme/planora_typography.dart';
import '../../core/widgets/planora_button.dart';
import '../../core/widgets/planora_card.dart';
import '../../core/widgets/planora_section_header.dart';
import '../../core/widgets/planora_segmented_bar.dart';
import '../../core/widgets/planora_status_tag.dart';
import '../../core/widgets/planora_text_field.dart';

/// Interactive Design System Showcase verifying Unified A+B+D tokens and
/// all 6 component states (Default, Pressed, Selected, Disabled, Loading, Error).
class DesignSystemShowcaseScreen extends StatefulWidget {
  const DesignSystemShowcaseScreen({super.key});

  @override
  State<DesignSystemShowcaseScreen> createState() =>
      _DesignSystemShowcaseScreenState();
}

class _DesignSystemShowcaseScreenState
    extends State<DesignSystemShowcaseScreen> {
  bool _isSelected = true;
  bool _isLoading = false;
  bool _showInputError = false;
  final TextEditingController _sampleController = TextEditingController();

  @override
  void dispose() {
    _sampleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pad = context.horizontalPadding;
    final swatches = const [
      ('Canvas', '#FAF6F0', PlanoraColors.canvas),
      ('Surface', '#FFFFFF', PlanoraColors.surface),
      ('Sand', '#F3ECE2', PlanoraColors.surfaceSecondary),
      ('Terracotta', '#DF6A50', PlanoraColors.accent),
      ('Sage', '#4A7C5D', PlanoraColors.sage),
      ('Lavender', '#7660A0', PlanoraColors.lavender),
      ('Espresso', '#221D1A', PlanoraColors.ctaDark),
      ('Danger', '#C64336', PlanoraColors.danger),
    ];

    return Scaffold(
      backgroundColor: PlanoraColors.canvas,
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(LucideIcons.chevronLeft),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/plan');
            }
          },
        ),
        title: const Text('Design System (A + B + D)'),
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(pad, PlanoraSpacing.sm, pad, 36),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const PlanoraSectionHeader(title: 'Color Palette (Design B)'),
                PlanoraCard(
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: swatches.map((item) {
                      final (name, hex, color) = item;
                      return Container(
                        width: 104,
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: PlanoraColors.canvas,
                          borderRadius: PlanoraRadii.smBorder,
                          border: Border.all(color: PlanoraColors.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              height: 36,
                              decoration: BoxDecoration(
                                color: color,
                                borderRadius: PlanoraRadii.tagBorder,
                                border: Border.all(color: PlanoraColors.border),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(name, style: PlanoraTypography.titleSmall),
                            Text(
                              hex,
                              style: PlanoraTypography.monoTag.copyWith(
                                color: PlanoraColors.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const PlanoraSectionHeader(title: 'Typography Scale (Design D)'),
                PlanoraCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('01 · Display Hero', style: PlanoraTypography.displayHero),
                      const SizedBox(height: 6),
                      Text(
                        'Space Grotesk Headline',
                        style: PlanoraTypography.headlineLarge,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Inter body copy provides clean legibility across long itineraries, stop notes, and conversational AI responses.',
                        style: PlanoraTypography.bodyMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '09:30 - 10:30 · 6.2 KM · SGD 348.50 (JETBRAINS MONO)',
                        style: PlanoraTypography.monoData.copyWith(
                          color: PlanoraColors.accentInk,
                        ),
                      ),
                    ],
                  ),
                ),
                const PlanoraSectionHeader(
                  title: 'Button Variants & All 6 States',
                ),
                PlanoraCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          PlanoraButton(
                            label: 'Default Primary',
                            icon: LucideIcons.plus,
                            onPressed: () {},
                          ),
                          PlanoraButton(
                            label: 'Accent CTA',
                            icon: LucideIcons.sparkles,
                            variant: PlanoraButtonVariant.accent,
                            onPressed: () {},
                          ),
                          PlanoraButton(
                            label: _isSelected ? 'Selected' : 'Tap to Select',
                            icon: LucideIcons.check,
                            variant: PlanoraButtonVariant.secondary,
                            isSelected: _isSelected,
                            onPressed: () =>
                                setState(() => _isSelected = !_isSelected),
                          ),
                          const PlanoraButton(
                            label: 'Disabled',
                            onPressed: null,
                          ),
                          PlanoraButton(
                            label: _isLoading ? 'Loading...' : 'Test Loading',
                            variant: PlanoraButtonVariant.softAccent,
                            isLoading: _isLoading,
                            onPressed: () =>
                                setState(() => _isLoading = !_isLoading),
                          ),
                          PlanoraButton(
                            label: 'Error State',
                            icon: LucideIcons.triangleAlert,
                            hasError: true,
                            onPressed: () {},
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const PlanoraSectionHeader(
                  title: 'Status Tags, Progress Strip & Input Validation',
                ),
                PlanoraCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          PlanoraStatusTag(label: 'In Progress'),
                          PlanoraStatusTag(
                            label: 'Booked',
                            tone: PlanoraTagTone.sage,
                          ),
                          PlanoraStatusTag(
                            label: 'Rain 15:00',
                            tone: PlanoraTagTone.ochre,
                            icon: LucideIcons.cloudRain,
                          ),
                          PlanoraStatusTag(
                            label: 'Completed',
                            tone: PlanoraTagTone.neutral,
                          ),
                          PlanoraStatusTag(
                            label: 'Over Budget',
                            tone: PlanoraTagTone.danger,
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      const PlanoraSegmentedBar(
                        completedSegments: 4,
                        activeSegments: 3,
                      ),
                      const SizedBox(height: 16),
                      PlanoraTextField(
                        label: 'Destination Search Input',
                        controller: _sampleController,
                        hintText: 'Try typing a city (e.g., Singapore, Kyoto)',
                        prefixIcon: LucideIcons.search,
                        errorText: _showInputError
                            ? 'Please enter at least 2 characters to search.'
                            : null,
                      ),
                      const SizedBox(height: 10),
                      PlanoraButton(
                        label: _showInputError
                            ? 'Clear Validation Error'
                            : 'Simulate Input Error',
                        variant: PlanoraButtonVariant.secondary,
                        compact: true,
                        onPressed: () =>
                            setState(() => _showInputError = !_showInputError),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
