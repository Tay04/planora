import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../app/app_providers.dart';
import '../../../core/firebase/firebase_bootstrap.dart';
import '../../../core/responsive/planora_breakpoints.dart';
import '../../../core/theme/planora_assets.dart';
import '../../../core/theme/planora_colors.dart';
import '../../../core/theme/planora_tokens.dart';
import '../../../core/theme/planora_typography.dart';
import '../../../core/widgets/error_shake.dart';
import '../../../core/widgets/planora_button.dart';
import '../../../core/widgets/planora_card.dart';
import '../../../core/widgets/planora_sliding_tabs.dart';
import '../../../core/widgets/planora_text_field.dart';
import '../data/auth_repository.dart';

/// Unified Authentication screen (Email/Password, Google Sign-In, Password Reset).
class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({
    super.key,
    this.initialRegister = false,
  });

  /// Whether to open directly in Create Account (Sign Up) mode.
  final bool initialRegister;

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  static final RegExp _emailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
  static const int _resendCooldownTotalSec = 60;

  late bool _isRegister;
  bool _isSubmitting = false;
  bool _submitSuccess = false;
  bool _isResendingVerification = false;
  bool _obscurePassword = true;
  bool _showResendVerification = false;
  int _resendCooldownSec = 0;
  Timer? _cooldownTimer;
  String? _errorMessage;
  String? _infoMessage;

  // Per-field validation errors & monotonic shake triggers (only offending
  // fields or the credential error region shake; network/server errors never shake).
  String? _nameError;
  String? _emailError;
  String? _passwordError;
  bool _credentialErrorHighlight = false;
  int _nameShakeTrigger = 0;
  int _emailShakeTrigger = 0;
  int _passwordShakeTrigger = 0;
  int _errorBannerShakeTrigger = 0;

  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _nameFocusNode = FocusNode();
  final _emailFocusNode = FocusNode();
  final _passwordFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _isRegister = widget.initialRegister;
  }

  @override
  void didUpdateWidget(covariant AuthScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialRegister != widget.initialRegister) {
      _isRegister = widget.initialRegister;
      _clearValidationErrors();
      _infoMessage = null;
    }
  }

  void _clearValidationErrors() {
    _errorMessage = null;
    _nameError = null;
    _emailError = null;
    _passwordError = null;
    _credentialErrorHighlight = false;
  }

  bool _isNonShakeServerOrNetworkCode(String? code) {
    final normalized = (code ?? '').trim().toLowerCase();
    if (normalized.isEmpty) return true;
    return normalized == 'network-request-failed' ||
        normalized == 'too-many-requests' ||
        normalized == 'internal-error' ||
        normalized == 'unavailable' ||
        normalized == 'operation-not-allowed' ||
        normalized == 'popup-closed-by-user' ||
        normalized == 'email-not-verified';
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _nameFocusNode.dispose();
    _emailFocusNode.dispose();
    _passwordFocusNode.dispose();
    super.dispose();
  }

  void _startResendCooldown() {
    _cooldownTimer?.cancel();
    setState(() => _resendCooldownSec = _resendCooldownTotalSec);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_resendCooldownSec <= 1) {
        timer.cancel();
        setState(() => _resendCooldownSec = 0);
      } else {
        setState(() => _resendCooldownSec -= 1);
      }
    });
  }

  Future<void> _resendVerificationEmail() async {
    if (_isResendingVerification || _resendCooldownSec > 0) return;
    // Never cache or store plaintext passwords: require the user to type their
    // email and password directly to authenticate before Firebase resends.
    final email = _emailController.text.trim();
    final password = _passwordController.text;

    if (!_emailPattern.hasMatch(email)) {
      setState(() {
        _infoMessage = null;
        _emailError = email.isEmpty
            ? 'Please enter your email address.'
            : 'Please enter a valid email address.';
        _emailShakeTrigger += 1;
      });
      return;
    }
    if (password.length < 6) {
      setState(() {
        _infoMessage = null;
        _passwordError = password.isEmpty
            ? 'Please enter your password.'
            : 'Password must be at least 6 characters long.';
        _errorMessage =
            'Please enter your password above to resend the verification email.';
        _passwordShakeTrigger += 1;
      });
      _passwordFocusNode.requestFocus();
      return;
    }

    setState(() {
      _isResendingVerification = true;
      _clearValidationErrors();
      _infoMessage = null;
    });

    try {
      await ref.read(authRepositoryProvider).resendVerificationEmail(
            email: email,
            password: password,
          );
      if (!mounted) return;
      // Only show success and start cooldown AFTER Firebase confirms delivery request.
      _startResendCooldown();
      setState(() {
        _showResendVerification = true;
        _infoMessage =
            'A verification email has been sent to $email. Please check your inbox and spam/junk folder before signing in.';
      });
    } on AuthFailure catch (e) {
      if (!mounted) return;
      if (e.code == 'already-verified') {
        setState(() {
          _showResendVerification = false;
          _errorMessage = null;
          _infoMessage = e.message;
        });
      } else {
        setState(() {
          _infoMessage = null;
          _errorMessage = e.message;
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _infoMessage = null;
        _errorMessage =
            'Unable to send verification email right now. Please try again.';
      });
    } finally {
      if (mounted) setState(() => _isResendingVerification = false);
    }
  }

  Future<void> _submitEmailAuth() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final name = _nameController.text.trim();

    String? nextNameError;
    String? nextEmailError;
    String? nextPasswordError;

    if (_isRegister) {
      if (name.isEmpty) {
        nextNameError = 'Please enter your display name.';
      } else if (name.length < 2) {
        nextNameError = 'Display name must be at least 2 characters.';
      }
    }

    if (email.isEmpty) {
      nextEmailError = 'Please enter your email address.';
    } else if (!_emailPattern.hasMatch(email)) {
      nextEmailError = 'Please enter a valid email address.';
    }

    if (password.isEmpty) {
      nextPasswordError = 'Please enter your password.';
    } else if (password.length < 6) {
      nextPasswordError = 'Password must be at least 6 characters long.';
    }

    if (nextNameError != null ||
        nextEmailError != null ||
        nextPasswordError != null) {
      setState(() {
        _errorMessage = null;
        _credentialErrorHighlight = false;
        _nameError = nextNameError;
        _emailError = nextEmailError;
        _passwordError = nextPasswordError;
        if (nextNameError != null) _nameShakeTrigger += 1;
        if (nextEmailError != null) _emailShakeTrigger += 1;
        if (nextPasswordError != null) _passwordShakeTrigger += 1;
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
      _submitSuccess = false;
      _clearValidationErrors();
      _infoMessage = null;
    });

    try {
      final authRepo = ref.read(authRepositoryProvider);
      final profileRepo = ref.read(profileRepositoryProvider);
      if (_isRegister) {
        final createdUser = await authRepo.registerWithEmail(
          displayName: name,
          email: email,
          password: password,
        );
        if (!mounted) return;
        if (!createdUser.emailVerified) {
          _passwordController.clear();
          _startResendCooldown();
          setState(() {
            _isSubmitting = false;
            _submitSuccess = false;
            _isRegister = false;
            _showResendVerification = true;
            _clearValidationErrors();
            _infoMessage =
                'A verification email has been sent to your email address. Please verify your email before signing in. Check your spam/junk folder if you do not see it.';
          });
          return;
        }
        await profileRepo.ensureProfile(createdUser);
        if (!mounted) return;
        setState(() {
          _isSubmitting = false;
          _submitSuccess = true;
        });
      } else {
        final user = await authRepo.signInWithEmail(
          email: email,
          password: password,
        );
        await profileRepo.ensureProfile(user);
        if (!mounted) return;
        setState(() {
          _isSubmitting = false;
          _submitSuccess = true;
        });
      }
    } on AuthFailure catch (e) {
      if (mounted) {
        final code = (e.code ?? '').trim().toLowerCase();
        setState(() {
          _infoMessage = null;
          _nameError = null;
          _emailError = null;
          _passwordError = null;
          _credentialErrorHighlight = false;

          if (e.requiresEmailVerification) {
            _isRegister = false;
            _showResendVerification = true;
            _errorMessage = e.message;
            return;
          }

          // Network or server errors show normal error copy without shaking.
          if (_isNonShakeServerOrNetworkCode(code)) {
            _errorMessage = e.message;
            return;
          }

          switch (code) {
            case 'invalid-email':
            case 'user-not-found':
            case 'email-already-in-use':
            case 'user-disabled':
              _emailError = e.message;
              _errorMessage = null;
              _emailShakeTrigger += 1;
              break;
            case 'wrong-password':
            case 'weak-password':
              _passwordError = e.message;
              _errorMessage = null;
              _passwordShakeTrigger += 1;
              break;
            case 'invalid-credential':
            case 'invalid-login-credentials':
              _errorMessage = e.message;
              _credentialErrorHighlight = true;
              _errorBannerShakeTrigger += 1;
              break;
            default:
              _errorMessage = e.message;
              break;
          }
        });
      }
    } catch (_) {
      // Unexpected server/network error: normal error banner, no shake.
      if (mounted) {
        setState(() {
          _credentialErrorHighlight = false;
          _errorMessage = 'Unable to sign in right now. Please try again.';
        });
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
      if (mounted) {
        setState(() => _errorMessage = e.message);
      }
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
    if (!_emailPattern.hasMatch(email)) {
      setState(() {
        _emailError = 'Enter your email address first to reset password.';
        _emailShakeTrigger += 1;
      });
      return;
    }
    setState(() {
      _isSubmitting = true;
      _clearValidationErrors();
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

  @override
  Widget build(BuildContext context) {
    final firebaseReady = FirebaseBootstrap.isReady;
    final pendingInvite = ref.watch(pendingInviteTokenProvider);
    final pad = context.horizontalPadding;

    final bannerBg =
        _isRegister ? PlanoraColors.ochreSoft : PlanoraColors.accentSoft;
    final bannerBorder =
        _isRegister ? const Color(0xFFF3DDB3) : PlanoraColors.accentBorder;
    final bannerMascot = pendingInvite != null
        ? PlanoraAssets.mascotFriends
        : (_isRegister
            ? PlanoraAssets.mascotPlanning
            : PlanoraAssets.mascotWelcome);
    final bannerHeading = pendingInvite != null
        ? 'Join your travel\ncompanions'
        : (_isRegister ? "Let's go\nexplore!" : 'Welcome\nback!');
    final bannerSubtitle = pendingInvite != null
        ? (_isRegister ? 'Create an account' : 'Sign in to Planora')
        : (_isRegister
            ? 'Create your Planora account.'
            : "Let's plan your next adventure.");

    return Scaffold(
      backgroundColor: PlanoraColors.canvas,
      body: SafeArea(
        child: Column(
          children: [
            // Pinned Top Bar: Back Button + Planora Logo right below Safe Area
            Padding(
              padding: EdgeInsets.fromLTRB(pad, 10, pad, 6),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Material(
                        color: PlanoraColors.surfaceSecondary,
                        shape: const CircleBorder(),
                        child: InkWell(
                          key: const ValueKey('auth-back-to-welcome-btn'),
                          customBorder: const CircleBorder(),
                          onTap: () {
                            if (context.canPop()) {
                              context.pop();
                            } else {
                              context.go('/welcome');
                            }
                          },
                          child: const SizedBox(
                            width: 40,
                            height: 40,
                            child: Icon(
                              LucideIcons.chevronLeft,
                              size: 20,
                              color: PlanoraColors.accent,
                            ),
                          ),
                        ),
                      ),
                      Image.asset(
                        PlanoraAssets.planoraLogo,
                        height: 32,
                        fit: BoxFit.contain,
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Top-aligned scrollable form body (consistent between Sign In & Create Account)
            Expanded(
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.fromLTRB(pad, 10, pad, 28),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [

                  // Pastel Hero Banner with Pip Mascot
                  AnimatedContainer(
                    duration: PlanoraDurations.normal,
                    padding: const EdgeInsets.fromLTRB(20, 18, 14, 14),
                    decoration: BoxDecoration(
                      color: bannerBg,
                      borderRadius: PlanoraRadii.cardBorder,
                      border: Border.all(color: bannerBorder),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                bannerHeading,
                                style: PlanoraTypography.headlineLarge.copyWith(
                                  fontSize: 22,
                                  height: 1.15,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                bannerSubtitle,
                                style: PlanoraTypography.bodySmall.copyWith(
                                  color: PlanoraColors.inkSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Image.asset(
                          bannerMascot,
                          width: 92,
                          height: 92,
                          fit: BoxFit.contain,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  if (pendingInvite != null) ...[
                    PlanoraCard(
                      key: const ValueKey('auth-pending-invite-banner'),
                      backgroundColor: PlanoraColors.sageSoft,
                      borderColor: const Color(0xFFC4E4D0),
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: const BoxDecoration(
                              color: PlanoraColors.surface,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              LucideIcons.userPlus,
                              size: 17,
                              color: PlanoraColors.sageInk,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Trip invitation',
                                  style: PlanoraTypography.titleSmall.copyWith(
                                    color: PlanoraColors.sageInk,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'You have been invited to join a collaborative trip. Sign in or create an account to accept the invite.',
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
                  ],

                  if (!firebaseReady) ...[
                    PlanoraCard(
                      backgroundColor: PlanoraColors.ochreSoft,
                      borderColor: const Color(0xFFF3DDB3),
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
                              'Firebase cloud services are currently unavailable. Please check your internet connection and restart the app.',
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
                        // Mode Segmented Switch (Ocean Blue sliding pill)
                        PlanoraSlidingTabs(
                          key: const ValueKey('auth-mode-sliding-tabs'),
                          indicatorKey:
                              const ValueKey('auth-mode-sliding-indicator'),
                          items: const [
                            PlanoraSlidingTabItem(label: 'Sign In'),
                            PlanoraSlidingTabItem(label: 'Create Account'),
                          ],
                          selectedIndex: _isRegister ? 1 : 0,
                          onSelected: (index) => setState(() {
                            _isRegister = index == 1;
                            _clearValidationErrors();
                          }),
                        ),
                        const SizedBox(height: 18),
                        if (_isRegister) ...[
                          ErrorShake(
                            key: const ValueKey('auth-name-shake'),
                            trigger: _nameShakeTrigger,
                            child: PlanoraTextField(
                              label: 'Display Name',
                              controller: _nameController,
                              focusNode: _nameFocusNode,
                              hintText: 'e.g., Maya Lin',
                              prefixIcon: LucideIcons.user,
                              errorText: _nameError,
                              textInputAction: TextInputAction.next,
                              onChanged: (value) {
                                if (_nameError != null &&
                                    value.trim().length >= 2) {
                                  setState(() => _nameError = null);
                                }
                              },
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                        ErrorShake(
                          key: const ValueKey('auth-email-shake'),
                          trigger: _emailShakeTrigger,
                          child: PlanoraTextField(
                            label: 'Email Address',
                            controller: _emailController,
                            focusNode: _emailFocusNode,
                            hintText: 'you@example.com',
                            prefixIcon: LucideIcons.mail,
                            errorText: _emailError,
                            hasErrorHighlight: _credentialErrorHighlight,
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.next,
                            onChanged: (value) {
                              final validEmail =
                                  _emailPattern.hasMatch(value.trim());
                              final isServerEmailErr = _emailError != null &&
                                  _emailError !=
                                      'Please enter your email address.' &&
                                  _emailError !=
                                      'Please enter a valid email address.';
                              if ((_emailError != null &&
                                      (validEmail || isServerEmailErr)) ||
                                  _credentialErrorHighlight) {
                                setState(() {
                                  if (validEmail || isServerEmailErr) {
                                    _emailError = null;
                                  }
                                  if (_credentialErrorHighlight) {
                                    _credentialErrorHighlight = false;
                                    _errorMessage = null;
                                  }
                                });
                              }
                            },
                          ),
                        ),
                        const SizedBox(height: 12),
                        ErrorShake(
                          key: const ValueKey('auth-password-shake'),
                          trigger: _passwordShakeTrigger,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'PASSWORD',
                                style: PlanoraTypography.monoKicker,
                              ),
                              const SizedBox(height: 8),
                              Builder(
                                builder: (context) {
                                  final isPasswordError =
                                      _passwordError != null ||
                                          _credentialErrorHighlight;
                                  const dangerBorder = OutlineInputBorder(
                                    borderRadius: PlanoraRadii.mdBorder,
                                    borderSide: BorderSide(
                                      color: PlanoraColors.danger,
                                      width: PlanoraStrokes.emphasis,
                                    ),
                                  );
                                  return TextField(
                                    controller: _passwordController,
                                    focusNode: _passwordFocusNode,
                                    obscureText: _obscurePassword,
                                    textInputAction: TextInputAction.done,
                                    onSubmitted: (_) {
                                      if (!_isSubmitting) _submitEmailAuth();
                                    },
                                    onChanged: (value) {
                                      final validPassword = value.length >= 6;
                                      final isServerPwdErr =
                                          _passwordError != null &&
                                              _passwordError !=
                                                  'Please enter your password.' &&
                                              _passwordError !=
                                                  'Password must be at least 6 characters long.';
                                      if ((_passwordError != null &&
                                              (validPassword ||
                                                  isServerPwdErr)) ||
                                          _credentialErrorHighlight) {
                                        setState(() {
                                          if (validPassword || isServerPwdErr) {
                                            _passwordError = null;
                                          }
                                          if (_credentialErrorHighlight) {
                                            _credentialErrorHighlight = false;
                                            _errorMessage = null;
                                          }
                                        });
                                      }
                                    },
                                    style: PlanoraTypography.bodyMedium,
                                    decoration: InputDecoration(
                                      hintText: 'At least 6 characters',
                                      errorText: _passwordError,
                                      errorMaxLines: 2,
                                      fillColor: isPasswordError
                                          ? PlanoraColors.dangerSoft
                                          : PlanoraColors.surfaceSecondary,
                                      enabledBorder: _credentialErrorHighlight &&
                                              _passwordError == null
                                          ? dangerBorder
                                          : null,
                                      focusedBorder: _credentialErrorHighlight &&
                                              _passwordError == null
                                          ? dangerBorder
                                          : null,
                                      prefixIcon: Icon(
                                        LucideIcons.lock,
                                        size: 18,
                                        color: isPasswordError
                                            ? PlanoraColors.danger
                                            : PlanoraColors.inkMuted,
                                      ),
                                      suffixIcon: IconButton(
                                        tooltip: _obscurePassword
                                            ? 'Show password'
                                            : 'Hide password',
                                        icon: Icon(
                                          _obscurePassword
                                              ? LucideIcons.eye
                                              : LucideIcons.eyeOff,
                                          size: 18,
                                          color: PlanoraColors.inkMuted,
                                        ),
                                        onPressed: () => setState(
                                          () => _obscurePassword =
                                              !_obscurePassword,
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                        if (!_isRegister) ...[
                          const SizedBox(height: 4),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: _isSubmitting ? null : _sendResetEmail,
                              child: Text(
                                'Forgot password?',
                                style: PlanoraTypography.bodySmall.copyWith(
                                  color: PlanoraColors.accent,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ] else
                          const SizedBox(height: 16),
                        ErrorShake(
                          key: const ValueKey('auth-error-banner-shake'),
                          trigger: _errorBannerShakeTrigger,
                          child: _errorMessage != null
                              ? Container(
                                  key: const ValueKey('auth-error-banner'),
                                  padding: const EdgeInsets.all(10),
                                  margin: const EdgeInsets.only(bottom: 12),
                                  decoration: BoxDecoration(
                                    color: PlanoraColors.dangerSoft,
                                    borderRadius: PlanoraRadii.smBorder,
                                    border: Border.all(
                                      color: PlanoraColors.danger
                                          .withValues(alpha: 0.45),
                                    ),
                                  ),
                                  child: Text(
                                    _errorMessage!,
                                    style: PlanoraTypography.bodySmall.copyWith(
                                      color: PlanoraColors.danger,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                        if (_infoMessage != null) ...[
                          Container(
                            key: const ValueKey('auth-info-banner'),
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
                        if (!_isRegister && _showResendVerification) ...[
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                key: const ValueKey(
                                  'auth-resend-verification-btn',
                                ),
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 4,
                                  ),
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  foregroundColor: PlanoraColors.accentInk,
                                ),
                                icon: const Icon(LucideIcons.mailCheck, size: 15),
                                label: Text(
                                  _isResendingVerification
                                      ? 'Sending verification email...'
                                      : (_resendCooldownSec > 0
                                          ? 'Resend Verification Email (${_resendCooldownSec}s)'
                                          : 'Resend Verification Email'),
                                  style: PlanoraTypography.bodySmall.copyWith(
                                    color: _resendCooldownSec > 0
                                        ? PlanoraColors.inkMuted
                                        : PlanoraColors.accentInk,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                onPressed: (_isResendingVerification ||
                                        _isSubmitting ||
                                        _resendCooldownSec > 0)
                                    ? null
                                    : _resendVerificationEmail,
                              ),
                            ),
                          ),
                        ],
                        PlanoraButton(
                          label: _isRegister ? 'Create Account' : 'Sign In',
                          loadingLabel: _isRegister
                              ? 'Creating account...'
                              : 'Signing in...',
                          successLabel:
                              _isRegister ? 'Account created!' : 'Signed in!',
                          variant: PlanoraButtonVariant.primary,
                          fullWidth: true,
                          isLoading: _isSubmitting,
                          isSuccess: _submitSuccess,
                          onPressed: _submitEmailAuth,
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            const Expanded(child: Divider()),
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 10),
                              child: Text(
                                'or continue with',
                                style: PlanoraTypography.bodySmall.copyWith(
                                  color: PlanoraColors.inkMuted,
                                  fontSize: 11.5,
                                ),
                              ),
                            ),
                            const Expanded(child: Divider()),
                          ],
                        ),
                        const SizedBox(height: 12),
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
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
