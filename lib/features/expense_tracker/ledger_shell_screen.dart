import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/responsive/planora_breakpoints.dart';
import '../../core/theme/planora_tokens.dart';
import '../../core/theme/planora_typography.dart';
import '../../core/widgets/planora_module_shell_card.dart';

/// Phase 0 Expense Shell — adapts from single column to 2-pane dashboard on Web.
class LedgerShellScreen extends StatelessWidget {
  const LedgerShellScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final pad = context.horizontalPadding;
    final leftPane = const PlanoraModuleShellCard(
      icon: LucideIcons.wallet,
      title: 'Travel Expense',
      description:
          'Log trip spending with a custom 2-decimal keypad, category filters, and personal vs. group visibility controls backed by integer minor-unit math.',
      phaseLabel: 'PHASE 3',
      highlights: ['Minor-Unit Math', 'Custom Keypad', 'Group Splits'],
    );
    final rightPane = const PlanoraModuleShellCard(
      icon: LucideIcons.chartPie,
      title: 'Spending Overview & FX Settlement',
      description:
          'Category breakdown donut chart, daily spend bar chart, 24h cached ExchangeRate/Frankfurter conversion, and minimum-transfer group debt settlement.',
      phaseLabel: 'PHASE 3',
      highlights: ['fl_chart Analytics', '24h FX Cache', 'Real-Time Sync'],
    );

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(pad, PlanoraSpacing.md, pad, 32),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Expense', style: PlanoraTypography.headlineLarge),
              const SizedBox(height: 4),
              Text(
                'Expense tracking and multi-currency analytics will be activated in Phase 3.',
                style: PlanoraTypography.bodySmall,
              ),
              const SizedBox(height: PlanoraSpacing.md),
              if (context.isExpanded)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 6, child: leftPane),
                    const SizedBox(width: PlanoraSpacing.md),
                    Expanded(flex: 5, child: rightPane),
                  ],
                )
              else ...[
                leftPane,
                const SizedBox(height: PlanoraSpacing.sm),
                rightPane,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
