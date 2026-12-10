import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../app/app_providers.dart';
import '../../../core/firebase/firebase_bootstrap.dart';
import '../../../core/responsive/planora_breakpoints.dart';
import '../../../core/theme/planora_colors.dart';
import '../../../core/theme/planora_tokens.dart';
import '../../../core/theme/planora_typography.dart';
import '../../../core/widgets/planora_button.dart';
import '../../../core/widgets/planora_card.dart';
import '../../../core/widgets/planora_status_tag.dart';
import '../../../core/widgets/planora_text_field.dart';
import '../data/auth_repository.dart';

/// Unified Authentication screen (Email/Password, Google Sign-In, Password Reset,
/// and independent Offline Demo Mode entry for local/defense testing).
class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  bool _isRegister = false;
  bool _isSubmitting = false;
  String? _errorMessage;
  String? _infoMessage;

  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submitEmailAuth() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final name = _nameController.text.trim();

    if (_isRegister && name.length < 2) {
      setState(() => _errorMessage = 'Please enter your display name.');
      return;
    }
    if (!email.contains('@') || !email.contains('.')) {
      setState(() => _errorMessage = 'Please enter a valid email address.');
      return;
    }
    if (password.length < 6) {
      setState(
        () => _errorMessage = 'Password must be at least 6 characters long.',
      );
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
      _infoMessage = null;
    });

    try {
      final authRepo = ref.read(authRepositoryProvider);
      final profileRepo = ref.read(profileRepositoryProvider);
      final user = _isRegister
          ? await authRepo.registerWithEmail(
              displayName: name,
              email: email,
              password: password,
            )
          : await authRepo.signInWithEmail(email: email, password: password);
      await profileRepo.ensureProfile(user);
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _errorMessage = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              _errorMessage = 'Unable to sign in right now. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _signInWithGoogle() async {
    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
      _infoMessage = null;
    });

    try {
      final authRepo = ref.read(authRepositoryProvider);
      final profileRepo = ref.read(profileRepositoryProvider);
      final user = await authRepo.signInWithGoogle();
      await profileRepo.ensureProfile(user);
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _errorMessage = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _errorMessage = 'Google sign-in could not be completed.',
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _sendResetEmail() async {
    final email = _emailController.text.trim();
    if (!email.contains('@')) {
      setState(
        () => _errorMessage = 'Enter your email address first to reset password.',
      );
      return;
    }
    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });
    try {
      await ref.read(authRepositoryProvider).sendPasswordReset(email);
      if (mounted) {
        setState(
          () => _infoMessage = 'Password reset link sent to $email.',
        );
      }
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _errorMessage = e.message);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  void _enterOfflineDemoMode() {
    ref.read(offlineDemoModeProvider.notifier).setEnabled(true);
  }

  @override
  Widget build(BuildContext context) {
    final firebaseReady = FirebaseBootstrap.isReady;
    final pendingInvite = ref.watch(pendingInviteTokenProvider);
    final pad = context.horizontalPadding;

    return Scaffold(
      backgroundColor: PlanoraColors.canvas,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(horizontal: pad, vertical: 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: const BoxDecoration(
                          color: PlanoraColors.accent,
                          borderRadius: PlanoraRadii.mdBorder,
                        ),
                        child: const Icon(
                          LucideIcons.compass,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Planora',
                              style: PlanoraTypography.headlineLarge,
                            ),
                            Text(
                              'AI TRAVEL PLANNER & EXPENSE TRACKER',
                              overflow: TextOverflow.ellipsis,
                              style: PlanoraTypography.monoTag.copyWith(
                                color: PlanoraColors.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  if (pendingInvite != null) ...[
                    PlanoraCard(
                      key: const ValueKey('auth-pending-invite-banner'),
                      backgroundColor: PlanoraColors.sageSoft,
                      borderColor: PlanoraColors.sage,
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            LucideIcons.users,
                            size: 18,
                            color: PlanoraColors.sageInk,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'You have been invited to join a collaborative trip. Sign in or create an account to accept the invite.',
                              style: PlanoraTypography.bodySmall.copyWith(
                                color: PlanoraColors.inkPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  if (!firebaseReady) ...[
                    PlanoraCard(
                      backgroundColor: PlanoraColors.ochreSoft,
                      borderColor: PlanoraColors.borderStrong,
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            LucideIcons.info,
                            size: 18,
                            color: PlanoraColors.ochreInk,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Firebase cloud credentials are not linked yet. Tap "Continue in Offline Demo Mode" below to test all Phase 1 features immediately, or run "flutterfire configure" to connect live Firebase.',
                              style: PlanoraTypography.bodySmall.copyWith(
                                color: PlanoraColors.inkPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  PlanoraCard(
                    padding: const EdgeInsets.all(PlanoraSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Mode Segmented Switch
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: PlanoraColors.surfaceSecondary,
                            borderRadius: PlanoraRadii.mdBorder,
                            border: Border.all(color: PlanoraColors.border),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: _SegmentTab(
                                  label: 'Sign In',
                                  selected: !_isRegister,
                                  onTap: () => setState(() {
                                    _isRegister = false;
                                    _errorMessage = null;
                                  }),
                                ),
                              ),
                              Expanded(
                                child: _SegmentTab(
                                  label: 'Create Account',
                                  selected: _isRegister,
                                  onTap: () => setState(() {
                                    _isRegister = true;
                                    _errorMessage = null;
                                  }),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                        if (_isRegister) ...[
                          PlanoraTextField(
                            label: 'Display Name',
                            controller: _nameController,
                            hintText: 'e.g., Maya Lin',
                            prefixIcon: LucideIcons.user,
                          ),
                          const SizedBox(height: 12),
                        ],
                        PlanoraTextField(
                          label: 'Email Address',
                          controller: _emailController,
                          hintText: 'you@example.com',
                          prefixIcon: LucideIcons.mail,
                        ),
                        const SizedBox(height: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('PASSWORD', style: PlanoraTypography.monoKicker),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _passwordController,
                              obscureText: true,
                              style: PlanoraTypography.bodyMedium,
                              decoration: const InputDecoration(
                                hintText: 'At least 6 characters',
                                prefixIcon: Icon(
                                  LucideIcons.lock,
                                  size: 18,
                                  color: PlanoraColors.inkMuted,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (!_isRegister) ...[
                          const SizedBox(height: 6),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: _isSubmitting ? null : _sendResetEmail,
                              child: Text(
                                'Forgot password?',
                                style: PlanoraTypography.bodySmall.copyWith(
                                  color: PlanoraColors.accentInk,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ] else
                          const SizedBox(height: 14),
                        if (_errorMessage != null) ...[
                          Container(
                            padding: const EdgeInsets.all(10),
                            margin: const EdgeInsets.only(bottom: 12),
                            decoration: BoxDecoration(
                              color: PlanoraColors.dangerSoft,
                              borderRadius: PlanoraRadii.smBorder,
                              border: Border.all(color: PlanoraColors.danger),
                            ),
                            child: Text(
                              _errorMessage!,
                              style: PlanoraTypography.bodySmall.copyWith(
                                color: PlanoraColors.danger,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                        if (_infoMessage != null) ...[
                          Container(
                            padding: const EdgeInsets.all(10),
                            margin: const EdgeInsets.only(bottom: 12),
                            decoration: const BoxDecoration(
                              color: PlanoraColors.sageSoft,
                              borderRadius: PlanoraRadii.smBorder,
                            ),
                            child: Text(
                              _infoMessage!,
                              style: PlanoraTypography.bodySmall.copyWith(
                                color: PlanoraColors.sageInk,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                        PlanoraButton(
                          label: _isRegister ? 'Create Account' : 'Sign In',
                          variant: PlanoraButtonVariant.primary,
                          fullWidth: true,
                          isLoading: _isSubmitting,
                          onPressed: _submitEmailAuth,
                        ),
                        const SizedBox(height: 10),
                        PlanoraButton(
                          label: 'Continue with Google',
                          icon: LucideIcons.globe,
                          variant: PlanoraButtonVariant.secondary,
                          fullWidth: true,
                          onPressed: _isSubmitting ? null : _signInWithGoogle,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  PlanoraCard(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                'OFFLINE DEMO & DEFENSE',
                                overflow: TextOverflow.ellipsis,
                                style: PlanoraTypography.monoKicker,
                              ),
                            ),
                            const SizedBox(width: 8),
                            const PlanoraStatusTag(
                              label: 'NO WI-FI NEEDED',
                              tone: PlanoraTagTone.sage,
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Explore the full Plan, Itinerary, Drag-to-Reorder, and Profile flows using local sample trips without signing in to Firebase.',
                          style: PlanoraTypography.bodySmall,
                        ),
                        const SizedBox(height: 12),
                        PlanoraButton(
                          label: 'Continue in Offline Demo Mode',
                          icon: LucideIcons.sparkles,
                          variant: PlanoraButtonVariant.accent,
                          fullWidth: true,
                          onPressed: _enterOfflineDemoMode,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SegmentTab extends StatelessWidget {
  const _SegmentTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: PlanoraRadii.smBorder,
      child: AnimatedContainer(
        duration: PlanoraDurations.fast,
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          color: selected ? PlanoraColors.surface : Colors.transparent,
          borderRadius: PlanoraRadii.smBorder,
          boxShadow: selected ? PlanoraShadows.card : null,
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: PlanoraTypography.labelLarge.copyWith(
            color: selected
                ? PlanoraColors.inkPrimary
                : PlanoraColors.inkSecondary,
            fontSize: 12.5,
          ),
        ),
      ),
    );
  }
}
