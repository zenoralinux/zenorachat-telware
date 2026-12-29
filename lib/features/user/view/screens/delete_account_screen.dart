import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/features/auth/view_model/auth_view_model.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_security_repository.dart';
import 'package:telware_cross_platform/features/user/view/widget/toolbar_widget.dart';

class DeleteAccountScreen extends ConsumerStatefulWidget {
  static const String route = '/delete-account';

  const DeleteAccountScreen({super.key});

  @override
  ConsumerState<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends ConsumerState<DeleteAccountScreen> {
  final _formKey = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  final _repository = ZenoraSecurityRepository();

  bool _loadingPolicy = true;
  bool _deletionEnabled = false;
  bool _deleting = false;
  bool _hidePassword = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadPolicy();
  }

  @override
  void dispose() {
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _loadPolicy() async {
    if (mounted) {
      setState(() {
        _loadingPolicy = true;
        _error = null;
      });
    }
    try {
      final enabled = await _repository.fetchAccountDeletionEnabled();
      if (!mounted) return;
      setState(() {
        _deletionEnabled = enabled;
        _loadingPolicy = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _deletionEnabled = false;
        _loadingPolicy = false;
        _error = 'Could not verify account deletion availability. Try again.';
      });
      debugPrint('[Zenora account deletion] setting check failed: $error');
    }
  }

  String _friendlyError(Object error) {
    final code = error is ZenoraApiException ? error.message : error.toString();
    switch (code) {
      case 'ACCOUNT_DELETION_DISABLED':
        return 'Account deletion is currently disabled by the administrator.';
      case 'INVALID_PASSWORD':
        return 'The password is incorrect.';
      case 'ADMIN_ACCOUNT_PROTECTED':
        return 'Administrator accounts cannot be deleted.';
      case 'DELETE_FAILED':
        return 'The account could not be deleted. Please try again later.';
      default:
        return 'Could not delete your account. Please try again.';
    }
  }

  Future<bool> _confirmDeletion() async {
    _confirmation.clear();
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            final canConfirm = _confirmation.text.trim() == 'DELETE';
            return AlertDialog(
              title: Text('Confirm account deletion'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'This action cannot be undone. Type DELETE below to confirm.',
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _confirmation,
                    autofocus: true,
                    onChanged: (_) => setDialogState(() {}),
                    decoration: InputDecoration(
                      labelText: 'Type DELETE',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  child: Text('Cancel'),
                ),
                TextButton(
                  onPressed: canConfirm
                      ? () => Navigator.of(dialogContext).pop(true)
                      : null,
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.redAccent,
                  ),
                  child: Text('Delete account'),
                ),
              ],
            );
          },
        );
      },
    );
    _confirmation.clear();
    return result == true;
  }

  Future<void> _submit() async {
    if (_deleting ||
        !_deletionEnabled ||
        !(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    final confirmed = await _confirmDeletion();
    if (!confirmed || !mounted) return;

    setState(() {
      _deleting = true;
      _error = null;
    });
    try {
      await _repository.deleteAccount(password: _password.text);
      // The endpoint has already revoked every server session and logged out.
      // Only local credentials, caches and controllers are cleared here.
      await ref.read(authViewModelProvider.notifier).completeAccountDeletion();
      if (!mounted) return;
      showToastMessage('Your account has been deleted.');
      context.go(Routes.logIn);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = _friendlyError(error));
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const ToolbarWidget(title: 'Delete Account'),
      backgroundColor: ZenoraThemeColors.of(context).surface,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.redAccent.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.redAccent.withOpacity(0.28)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.warning_amber_rounded, color: Colors.redAccent),
                        SizedBox(width: 8),
                        Text(
                          'This action is permanent',
                          style: TextStyle(
                            color: Colors.redAccent,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 10),
                    Text(
                      'Your account profile will be anonymized and all active sessions will be revoked. Previous messages may remain in conversations under a deleted-account label.',
                      style: TextStyle(color: ZenoraThemeColors.of(context).primaryText, height: 1.45),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              if (_loadingPolicy)
                const Center(child: CircularProgressIndicator())
              else if (!_deletionEnabled)
                Text(
                  'Account deletion is disabled by the administrator.',
                  style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText, height: 1.4),
                )
              else
                Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextFormField(
                        controller: _password,
                        obscureText: _hidePassword,
                        textInputAction: TextInputAction.done,
                        autofillHints: [AutofillHints.password],
                        decoration: InputDecoration(
                          labelText: 'Current password',
                          filled: true,
                          fillColor: ZenoraThemeColors.of(context).appBackground,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide.none,
                          ),
                          suffixIcon: IconButton(
                            tooltip: _hidePassword ? 'Show password' : 'Hide password',
                            onPressed: () => setState(() => _hidePassword = !_hidePassword),
                            icon: Icon(
                              _hidePassword ? Icons.visibility_off : Icons.visibility,
                            ),
                          ),
                        ),
                        validator: (value) => value == null || value.isEmpty
                            ? 'Enter your current password.'
                            : null,
                      ),
                      const SizedBox(height: 18),
                      SizedBox(
                        height: 48,
                        child: ElevatedButton(
                          onPressed: _deleting ? null : _submit,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.redAccent,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: _deleting
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Text('Delete my account'),
                        ),
                      ),
                    ],
                  ),
                ),
              if (_error != null) ...[
                const SizedBox(height: 16),
                Text(_error!, style: TextStyle(color: Colors.redAccent)),
                if (_error!.startsWith('Could not verify'))
                  TextButton(
                    onPressed: _loadPolicy,
                    child: Text('Retry'),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
