import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/auth/view_model/auth_state.dart';
import 'package:telware_cross_platform/features/auth/view_model/auth_view_model.dart';

class LogInScreen extends ConsumerStatefulWidget {
  static const String route = '/log-in';
  const LogInScreen({super.key});
  @override
  ConsumerState<LogInScreen> createState() => _LogInScreenState();
}

class _LogInScreenState extends ConsumerState<LogInScreen> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  String? _errorMessage;

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _handleAuthState(AuthState state) {
    if (!mounted) return;
    if (state.type == AuthStateType.authenticated) {
      context.go(Routes.home);
    } else if (state.type == AuthStateType.fail) {
      setState(() => _errorMessage =
          state.message ?? 'Sign in failed. Please try again.');
    }
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _errorMessage = null);
    await ref.read(authViewModelProvider.notifier).login(
      email: _usernameController.text.trim(),
      password: _passwordController.text,
    );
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
    ref.listen<AuthState>(
      authViewModelProvider,
      (_, state) => _handleAuthState(state),
    );
    final loading =
        ref.watch(authViewModelProvider).type == AuthStateType.loading;
    return Scaffold(
      backgroundColor: Palette.background,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 8),
                    Center(
                      child: Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          color: const Color(0xFF2B5278),
                          borderRadius: BorderRadius.circular(23),
                        ),
                        child: const Icon(
                          Icons.forum_rounded,
                          color: Colors.white,
                          size: 36,
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'Zenora Chat',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Palette.primaryText,
                        fontSize: 25,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -.4,
                      ),
                    ),
                    const SizedBox(height: 7),
                    const Text(
                      'Simple. Fast. Secure.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Palette.accentText, fontSize: 13),
                    ),
                    const SizedBox(height: 42),
                    const Text(
                      'Welcome back',
                      style: TextStyle(
                        color: Palette.primaryText,
                        fontSize: 21,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Sign in to continue to your conversations.',
                      style: TextStyle(
                        color: Palette.accentText,
                        fontSize: 13,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 26),
                    TextFormField(
                      controller: _usernameController,
                      keyboardType: TextInputType.text,
                      textInputAction: TextInputAction.next,
                      textCapitalization: TextCapitalization.none,
                      autocorrect: false,
                      enableSuggestions: false,
                      maxLength: 64,
                      style: const TextStyle(color: Palette.primaryText),
                      decoration: _decoration(
                        label: 'Username',
                        icon: Icons.person_outline_rounded,
                      ).copyWith(counterText: ''),
                      validator: (value) {
                        final username = (value ?? '').trim();
                        if (username.isEmpty) return 'Enter your username';
                        if (username.length > 64) return 'Username is too long';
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
                          tooltip: _obscurePassword ? 'Show password' : 'Hide password',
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
                      validator: (value) =>
                          (value ?? '').isEmpty ? 'Enter your password' : null,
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
                                'Log In',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Text(
                          'New to Zenora Chat?',
                          style: TextStyle(
                            color: Palette.accentText,
                            fontSize: 13,
                          ),
                        ),
                        TextButton(
                          onPressed: loading
                              ? null
                              : () => context.pushReplacement(Routes.signUp),
                          child: const Text(
                            'Create Account',
                            style: TextStyle(
                              color: Color(0xFF65A9ED),
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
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
