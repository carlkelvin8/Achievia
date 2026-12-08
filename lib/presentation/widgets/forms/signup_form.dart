import 'package:achievia/core/constants/routers/route_constants.dart';
import 'package:achievia/core/utils/helpers.dart';
import 'package:achievia/core/utils/name_capitalization_formatter.dart';
import 'package:achievia/core/utils/snack_bar_utils.dart';
import 'package:achievia/presentation/provider/affiliate/affiliate_provider.dart';
import 'package:achievia/presentation/provider/auth/event/auth_state_provider.dart';
import 'package:achievia/presentation/widgets/buttons/google_sign_in_button.dart';
import 'package:achievia/presentation/widgets/buttons/reusable_button.dart';
import 'package:achievia/presentation/widgets/dividers/auth_divider.dart';
import 'package:achievia/presentation/widgets/forms/birthday_field.dart';
import 'package:achievia/presentation/widgets/forms/school_picker_field.dart';
import 'package:achievia/presentation/widgets/forms/philippine_address_fields.dart';
import 'package:achievia/presentation/widgets/inputs/reusable_form_field.dart';
import 'package:achievia/presentation/widgets/placeholder_gestures/placeholder_gesture.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class SignupForm extends ConsumerStatefulWidget {
  const SignupForm({super.key});

  @override
  ConsumerState<SignupForm> createState() => _SignupFormState();
}

class _SignupFormState extends ConsumerState<SignupForm> {
  bool agreedToTerms = false;
  bool _isPasswordVisible = false;
  bool _isConfirmPasswordVisible = false;
  bool _checkingReferral = false;
  String? _referralStatusText;
  bool? _referralValid;
  int _referralRequest = 0;

  final _formKey = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final pending = ref.read(pendingReferralCodeProvider);
      final ctrl = ref.read(loginFormProvider.notifier).referralCodeController;
      if (pending != null && ctrl.text.isEmpty) {
        ctrl.text = pending;
      }
    });
  }

  Future<void> _verifyReferralCode() async {
    final request = ++_referralRequest;
    final code = ref
        .read(loginFormProvider.notifier)
        .referralCodeController
        .text
        .trim()
        .toUpperCase();
    if (code.isEmpty) {
      setState(() {
        _referralStatusText = null;
        _referralValid = null;
      });
      return;
    }
    setState(() => _checkingReferral = true);
    try {
      final res = await ref
          .read(affiliateRepositoryProvider)
          .validateReferralCode(code);
      if (!mounted || request != _referralRequest) return;
      setState(() {
        _referralValid = res.valid;
        _referralStatusText = res.valid
            ? 'Referral code verified.'
            : (res.reason == 'program_disabled'
                  ? 'Affiliate program is currently paused.'
                  : 'Referral code not found.');
      });
    } catch (_) {
      if (!mounted || request != _referralRequest) return;
      setState(() {
        _referralValid = false;
        _referralStatusText = 'Could not verify code right now.';
      });
    } finally {
      if (mounted && request == _referralRequest) {
        setState(() => _checkingReferral = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final loginNotifier = ref.read(loginFormProvider.notifier);
    final loginState = ref.watch(loginFormProvider);
    ref.listen(pendingReferralCodeProvider, (_, code) {
      if (code != null && loginNotifier.referralCodeController.text.isEmpty) {
        loginNotifier.referralCodeController.text = code;
      }
    });

    return Form(
      key: _formKey,
      child: Column(
        children: [
          ReusableField(
            hintText: 'First Name',
            controller: loginNotifier.firstNameController,
            inputFormatters: const [NameCapitalizationFormatter()],
            validator: (val) =>
                validate('First Name', val, loginNotifier.firstNameController),
          ),
          const SizedBox(height: 10),

          ReusableField(
            hintText: 'Middle Name',
            controller: loginNotifier.middleNameController,
            inputFormatters: const [NameCapitalizationFormatter()],
            validator: (val) => validate(
              'Middle Name',
              val,
              loginNotifier.middleNameController,
            ),
          ),
          const SizedBox(height: 10),

          ReusableField(
            hintText: 'Surname',
            controller: loginNotifier.lastNameController,
            inputFormatters: const [NameCapitalizationFormatter()],
            validator: (val) =>
                validate('Surname', val, loginNotifier.lastNameController),
          ),
          const SizedBox(height: 10),

          BirthdayField(
            controller: loginNotifier.birthdayController,
            onPicked: (date) => loginNotifier.birthDate = date,
            validator: (val) {
              if ((val ?? '').trim().isEmpty) return 'Birthday is required';
              final birth = BirthdayField.parse(val ?? '');
              if (birth == null) return 'Enter a valid date as MM/DD/YYYY';
              loginNotifier.birthDate = birth;
              if (LoginNotifier.ageOn(birth, DateTime.now()) <
                  BirthdayField.minimumAge) {
                return 'You must be at least 18 years old to use Achievia';
              }
              return null;
            },
          ),
          const SizedBox(height: 10),

          ReusableField(
            hintText: 'Username',
            controller: loginNotifier.userNameControllerSignup,
            validator: (val) => validate(
              'Username',
              val,
              loginNotifier.userNameControllerSignup,
            ),
          ),
          const SizedBox(height: 10),

          SchoolPickerField(
            controller: loginNotifier.schoolController,
            validator: (val) => validate(
              'University / School',
              val,
              loginNotifier.schoolController,
            ),
          ),
          const SizedBox(height: 10),

          PhilippineAddressFields(controller: loginNotifier.addressController),
          const SizedBox(height: 10),

          ReusableField(
            hintText: 'Email',
            controller: loginNotifier.emailController,
            validator: (val) =>
                validate('Email', val, loginNotifier.emailController),
            errorText: loginState.emailError,
          ),
          const SizedBox(height: 10),

          ReusableField(
            validator: (val) => validate(
              'Password',
              val,
              loginNotifier.passwordControllerSignup,
            ),
            hintText: 'Password',
            controller: loginNotifier.passwordControllerSignup,
            isObscure: !_isPasswordVisible,
            suffixIcon: IconButton(
              key: const ValueKey('signup-password-visibility'),
              tooltip: _isPasswordVisible ? 'Hide password' : 'Show password',
              onPressed: () {
                setState(() {
                  _isPasswordVisible = !_isPasswordVisible;
                });
              },
              icon: Icon(
                _isPasswordVisible ? Icons.visibility : Icons.visibility_off,
              ),
            ),
          ),
          const SizedBox(height: 10),

          ReusableField(
            validator: (val) => validate(
              'Confirm Password',
              val,
              loginNotifier.confirmPasswordControllerSignup,
            ),
            suffixIcon: IconButton(
              key: const ValueKey('signup-confirm-password-visibility'),
              tooltip: _isConfirmPasswordVisible
                  ? 'Hide confirm password'
                  : 'Show confirm password',
              onPressed: () {
                setState(() {
                  _isConfirmPasswordVisible = !_isConfirmPasswordVisible;
                });
              },
              icon: Icon(
                _isConfirmPasswordVisible
                    ? Icons.visibility
                    : Icons.visibility_off,
              ),
            ),
            hintText: 'Confirm Password',
            controller: loginNotifier.confirmPasswordControllerSignup,
            isObscure: !_isConfirmPasswordVisible,
          ),
          const SizedBox(height: 10),
          ReusableField(
            hintText: 'Referral Code (Optional)',
            controller: loginNotifier.referralCodeController,
            onChanged: (_) {
              _referralRequest++;
              setState(() {
                _checkingReferral = false;
                _referralStatusText = null;
                _referralValid = null;
              });
            },
            suffixIcon: TextButton(
              key: const ValueKey('signup-verify-referral'),
              onPressed: _checkingReferral ? null : _verifyReferralCode,
              child: _checkingReferral
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Verify'),
            ),
          ),
          if (_referralStatusText != null)
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  _referralStatusText!,
                  style: TextStyle(
                    fontSize: 12,
                    color: _referralValid == true
                        ? Colors.green.shade700
                        : Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
            ),
          const SizedBox(height: 16),
          _TermsAgreement(
            value: agreedToTerms,
            onChanged: (value) => setState(() => agreedToTerms = value),
          ),
          const SizedBox(height: 30),
          ReusableButton(
            title: 'Create Account',
            isLoading: loginState.isLoading,
            onPressed: () async {
              if (!_formKey.currentState!.validate()) {
                return;
              }
              // Terms section 2: registration needs an affirmative,
              // never preselected agreement.
              if (!agreedToTerms) {
                AppToast.showError(
                  context,
                  'Please agree to the Terms of Service and Privacy Policy.',
                );
                return;
              }

              final result = await loginNotifier.submitSignup();
              if (!context.mounted) {
                return;
              }

              final signupState = ref.read(loginFormProvider);
              if (result == null) {
                AppToast.showError(
                  context,
                  signupState.errorMessage ?? 'Unable to create the account.',
                );
                return;
              }

              if (result.requiresEmailConfirmation) {
                AppToast.showInfo(
                  context,
                  'Check your email to confirm your account.',
                );
                context.go(RouteConstants.login);
                return;
              }

              AppToast.showSuccess(context, 'Account created successfully.');
              context.go(RouteConstants.main);
            },
            width: MediaQuery.of(context).size.width,
            height: 50,
            backgroundColor: const Color.fromARGB(255, 0, 219, 248),
            textColor: Colors.white,
          ),
          const SizedBox(height: 20),
          const AuthDivider(),
          const SizedBox(height: 16),
          GoogleSignInButton(
            onPressed: () async {
              final started = await loginNotifier.signInWithGoogle();
              if (!context.mounted) return;
              if (!started) {
                AppToast.showError(
                  context,
                  ref.read(loginFormProvider).errorMessage ??
                      'Unable to start Google sign in.',
                );
                return;
              }
              AppToast.showInfo(
                context,
                'Finish signing in with Google in your browser.',
              );
            },
          ),
          const SizedBox(height: 20),
          Placeholdergesture(
            onTap: () {
              context.push(RouteConstants.login);
            },
            text: "Already have an account?  ",
            gesture: 'Log in',
          ),
        ],
      ),
    );
  }
}

/// The required sign-up checkbox, with links to both legal documents.
class _TermsAgreement extends StatefulWidget {
  final bool value;
  final ValueChanged<bool> onChanged;

  const _TermsAgreement({required this.value, required this.onChanged});

  @override
  State<_TermsAgreement> createState() => _TermsAgreementState();
}

class _TermsAgreementState extends State<_TermsAgreement> {
  late final TapGestureRecognizer _termsTap;
  late final TapGestureRecognizer _privacyTap;

  @override
  void initState() {
    super.initState();
    _termsTap = TapGestureRecognizer()
      ..onTap = () => context.push(RouteConstants.termsOfService);
    _privacyTap = TapGestureRecognizer()
      ..onTap = () => context.push(RouteConstants.privacyPolicy);
  }

  @override
  void dispose() {
    _termsTap.dispose();
    _privacyTap.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const linkStyle = TextStyle(
      color: Color.fromRGBO(8, 199, 247, 1),
      fontWeight: FontWeight.w600,
      decoration: TextDecoration.underline,
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Checkbox(
          key: const ValueKey('signup-terms-agreement'),
          value: widget.value,
          onChanged: (value) => widget.onChanged(value ?? false),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text.rich(
              TextSpan(
                style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
                children: [
                  const TextSpan(text: 'I agree to the '),
                  TextSpan(
                    text: 'Terms of Service',
                    style: linkStyle,
                    recognizer: _termsTap,
                  ),
                  const TextSpan(text: ' and acknowledge the '),
                  TextSpan(
                    text: 'Privacy Policy',
                    style: linkStyle,
                    recognizer: _privacyTap,
                  ),
                  const TextSpan(
                    text:
                        '. My registered full name and ranking will be visible '
                        'to other ACHIEVIA users on in-app leaderboards.',
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
