import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/models/signup_result.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/auth/view_model/auth_state.dart';
import 'package:telware_cross_platform/features/auth/view_model/auth_view_model.dart';

class SignUpScreen extends ConsumerStatefulWidget {
  static const String route = '/sign-up';
  const SignUpScreen({super.key});
  @override
  ConsumerState<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends ConsumerState<SignUpScreen> {
  final _formKey = GlobalKey<FormState>();
  final _displayNameController = TextEditingController();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  String? _errorMessage;

  @override
  void dispose() {
    _displayNameController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _errorMessage = null);
    final SignupResult result =
        await ref.read(authViewModelProvider.notifier).createZenoraAccount(
              displayName: _displayNameController.text.trim(),
              username: _usernameController.text.trim(),
              password: _passwordController.text,
            );
    if (!mounted) return;
    if (result.state.type == AuthStateType.authenticated) {
      context.go(Routes.home);
      return;
    }
    setState(() {
      _errorMessage = result.error?.error ??
          result.state.message ??
          'Could not create your account. Please try again.';
    });
  }

  InputDecoration _decoration({
    required String label,
    required IconData icon,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon, color: Palette.accentText),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: Palette.secondary,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 17),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Palette.primary, width: 1.2),
      ),
      labelStyle: const TextStyle(color: Palette.accentText),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loading =
        ref.watch(authViewModelProvider).type == AuthStateType.loading;
    return Scaffold(
      backgroundColor: Palette.background,
      appBar: AppBar(
        backgroundColor: Palette.background,
        elevation: 0,
        leading: IconButton(
          tooltip: 'Back to sign in',
          onPressed: loading ? null : () => context.go(Routes.logIn),
          icon: const Icon(Icons.arrow_back_rounded),
          color: Palette.primaryText,
        ),
        title: const Text(
          'Create Account',
          style: TextStyle(
            color: Palette.primaryText,
            fontSize: 17,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        top: false,
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 8),
                    const Text(
                      'Join Zenora Chat',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Palette.primaryText,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 7),
                    const Text(
                      'Create your account and start messaging.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Palette.accentText,
                        fontSize: 13,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 30),
                    TextFormField(
                      controller: _displayNameController,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      maxLength: 64,
                      style: const TextStyle(color: Palette.primaryText),
                      decoration: _decoration(
                        label: 'Display Name',
                        icon: Icons.person_outline_rounded,
                      ).copyWith(counterText: ''),
                      validator: (value) {
                        final name = (value ?? '').trim();
                        if (name.isEmpty) return 'Enter your display name';
                        if (name.length > 64) return 'Use 64 characters or fewer';
                        return null;
                      },
                    ),
                    const SizedBox(height: 15),
                    TextFormField(
                      controller: _usernameController,
                      keyboardType: TextInputType.text,
                      textInputAction: TextInputAction.next,
                      textCapitalization: TextCapitalization.none,
                      autocorrect: false,
                      enableSuggestions: false,
                      maxLength: 32,
                      style: const TextStyle(color: Palette.primaryText),
                      decoration: _decoration(
                        label: 'Username',
                        icon: Icons.alternate_email_rounded,
                      ).copyWith(
                        counterText: '',
                        hintText: 'Letters, numbers and underscores',
                      ),
                      validator: (value) {
                        final username = (value ?? '').trim();
                        if (!RegExp(r'^[A-Za-z0-9_]{3,32}$').hasMatch(username)) {
                          return 'Use 3–32 letters, numbers or underscores';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 15),
                    TextFormField(
                      controller: _passwordController,
                      obscureText: _obscurePassword,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _submit(),
                      maxLength: 128,
                      style: const TextStyle(color: Palette.primaryText),
                      decoration: _decoration(
                        label: 'Password',
                        icon: Icons.lock_outline_rounded,
                        suffixIcon: IconButton(
                          tooltip:
                              _obscurePassword ? 'Show password' : 'Hide password',
                          onPressed: () => setState(
                            () => _obscurePassword = !_obscurePassword,
                          ),
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            color: Palette.accentText,
                          ),
                        ),
                      ).copyWith(counterText: ''),
                      validator: (value) {
                        final password = value ?? '';
                        if (password.length < 8) return 'Use at least 8 characters';
                        if (password.length > 128) return 'Use 128 characters or fewer';
                        return null;
                      },
                    ),
                    if (_errorMessage != null) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color: Palette.error.withOpacity(.10),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Palette.error.withOpacity(.35),
                          ),
                        ),
                        child: Text(
                          _errorMessage!,
                          style: const TextStyle(
                            color: Color(0xFFFF9999),
                            fontSize: 12,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 22),
                    SizedBox(
                      height: 52,
                      child: ElevatedButton(
                        onPressed: loading ? null : _submit,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF2B7DE9),
                          disabledBackgroundColor:
                              const Color(0xFF2B7DE9).withOpacity(.65),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: loading
                            ? const SizedBox(
                                width: 21,
                                height: 21,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text(
                                'Create Account',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: 19),
                    const Text(
                      'A standard account is created immediately. You can start chatting right away.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Palette.accentText,
                        fontSize: 11,
                        height: 1.7,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Text(
                          'Already have an account?',
                          style: TextStyle(
                            color: Palette.accentText,
                            fontSize: 13,
                          ),
                        ),
                        TextButton(
                          onPressed: loading ? null : () => context.go(Routes.logIn),
                          child: const Text(
                            'Log In',
                            style: TextStyle(
                              color: Color(0xFF65A9ED),
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
