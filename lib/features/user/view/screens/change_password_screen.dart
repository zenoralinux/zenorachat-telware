import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_security_repository.dart';
import 'package:telware_cross_platform/features/user/view/widget/toolbar_widget.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';

class ChangePasswordScreen extends StatefulWidget {
  static const String route = '/change-password';

  const ChangePasswordScreen({super.key});

  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _currentPassword = TextEditingController();
  final _newPassword = TextEditingController();
  final _confirmPassword = TextEditingController();
  final _repository = ZenoraSecurityRepository();

  bool _hideCurrent = true;
  bool _hideNew = true;
  bool _hideConfirm = true;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _currentPassword.dispose();
    _newPassword.dispose();
    _confirmPassword.dispose();
    super.dispose();
  }

  String _friendlyError(Object error) {
    final code = error is ZenoraApiException ? error.message : error.toString();
    switch (code) {
      case 'CURRENT_PASSWORD_REQUIRED':
        return 'Enter your current password.';
      case 'CURRENT_PASSWORD_INVALID':
        return 'Your current password is incorrect.';
      case 'PASSWORD_TOO_SHORT':
        return 'The new password must contain at least 8 characters.';
      case 'PASSWORD_TOO_LONG':
        return 'The new password must not exceed 128 characters.';
      case 'PASSWORD_CONFIRM_MISMATCH':
        return 'The new passwords do not match.';
      case 'PASSWORD_UNCHANGED':
        return 'Choose a password different from your current password.';
      default:
        return 'Could not change your password. Please try again.';
    }
  }

  Widget _passwordField({
    required String label,
    required TextEditingController controller,
    required bool obscureText,
    required VoidCallback onToggle,
    required String? Function(String?) validator,
    TextInputAction textInputAction = TextInputAction.next,
  }) {
    return TextFormField(
      controller: controller,
      obscureText: obscureText,
      textInputAction: textInputAction,
      autofillHints: [AutofillHints.password],
      decoration: InputDecoration(
        labelText: label,
        filled: true,
        fillColor: ZenoraThemeColors.of(context).appBackground,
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
          borderSide: BorderSide(color: ZenoraThemeColors.of(context).primaryAccent, width: 1.4),
        ),
        suffixIcon: IconButton(
          tooltip: obscureText ? 'Show password' : 'Hide password',
          onPressed: onToggle,
          icon: Icon(obscureText ? Icons.visibility_off : Icons.visibility),
        ),
      ),
      validator: validator,
    );
  }

  Future<void> _submit() async {
    if (_saving || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      await _repository.changePassword(
        currentPassword: _currentPassword.text,
        newPassword: _newPassword.text,
        confirmPassword: _confirmPassword.text,
      );
      if (!mounted) return;
      _currentPassword.clear();
      _newPassword.clear();
      _confirmPassword.clear();
      setState(() => _error = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Password changed successfully.')),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = _friendlyError(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const ToolbarWidget(title: 'Change Password'),
      backgroundColor: ZenoraThemeColors.of(context).surface,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Update the password used to sign in to your ZenoraChat account.',
                  style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText, height: 1.45),
                ),
                const SizedBox(height: 22),
                _passwordField(
                  label: 'Current password',
                  controller: _currentPassword,
                  obscureText: _hideCurrent,
                  onToggle: () => setState(() => _hideCurrent = !_hideCurrent),
                  validator: (value) => value == null || value.isEmpty
                      ? 'Enter your current password.'
                      : null,
                ),
                const SizedBox(height: 14),
                _passwordField(
                  label: 'New password',
                  controller: _newPassword,
                  obscureText: _hideNew,
                  onToggle: () => setState(() => _hideNew = !_hideNew),
                  validator: (value) {
                    if (value == null || value.length < 8) {
                      return 'Use at least 8 characters.';
                    }
                    if (value.length > 128) return 'Use at most 128 characters.';
                    if (value == _currentPassword.text) {
                      return 'Choose a different password.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                _passwordField(
                  label: 'Confirm new password',
                  controller: _confirmPassword,
                  obscureText: _hideConfirm,
                  onToggle: () => setState(() => _hideConfirm = !_hideConfirm),
                  textInputAction: TextInputAction.done,
                  validator: (value) => value != _newPassword.text
                      ? 'The new passwords do not match.'
                      : null,
                ),
                const SizedBox(height: 12),
                Text(
                  'Use at least 8 characters. Your current device will remain signed in.',
                  style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText, fontSize: 12),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 14),
                  Text(
                    _error!,
                    style: TextStyle(color: Colors.redAccent),
                  ),
                ],
                const SizedBox(height: 24),
                SizedBox(
                  height: 48,
                  child: ElevatedButton(
                    onPressed: _saving ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: ZenoraThemeColors.of(context).primaryAccent,
                      foregroundColor: ZenoraThemeColors.of(context).primaryText,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: _saving
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text('Save Password'),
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
