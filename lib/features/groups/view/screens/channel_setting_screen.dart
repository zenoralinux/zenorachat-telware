import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/features/groups/repository/zenora_room_contacts_repository.dart';

import '../../../../core/theme/palette.dart';

import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
class ChannelSettingScreen extends StatefulWidget {
  static const String route = '/channel-setting-screen';
  final String channelName;
  final String channelDescription;
  final File? channelImage;

  const ChannelSettingScreen({
    super.key,
    required this.channelDescription,
    required this.channelName,
    required this.channelImage,
  });

  @override
  State<ChannelSettingScreen> createState() => _ChannelSettingScreenState();
}

class _ChannelSettingScreenState extends State<ChannelSettingScreen> {
  String _channelType = 'Private';
  final TextEditingController _controller = TextEditingController();
  final ZenoraRoomContactsRepository _repository = ZenoraRoomContactsRepository();
  Timer? _usernameCheckDebounce;
  int _usernameCheckGeneration = 0;
  bool _isCheckingUsername = false;
  bool? _usernameAvailable;
  String? _usernameError;

  String get _normalizedUsername =>
      _controller.text.trim().replaceFirst(RegExp(r'^@'), '').toLowerCase();

  bool _isValidUsername(String username) =>
      RegExp(r'^[a-z][a-z0-9_]{3,31}$').hasMatch(username) &&
      !username.endsWith('_');

  @override
  void dispose() {
    _usernameCheckDebounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onUsernameChanged(String value) {
    _usernameCheckDebounce?.cancel();
    final generation = ++_usernameCheckGeneration;
    setState(() {
      _usernameAvailable = null;
      _usernameError = null;
      _isCheckingUsername = false;
    });
    if (_channelType != 'Public') return;

    final username = value.trim().replaceFirst(RegExp(r'^@'), '').toLowerCase();
    if (!_isValidUsername(username)) {
      if (username.isNotEmpty) {
        setState(() => _usernameError =
            'Use 4–32 characters: lowercase letters, numbers and underscores.');
      }
      return;
    }
    _usernameCheckDebounce = Timer(const Duration(milliseconds: 450), () {
      if (mounted && generation == _usernameCheckGeneration) {
        _checkUsername(generation: generation);
      }
    });
  }

  Future<bool> _checkUsername({int? generation}) async {
    _usernameCheckDebounce?.cancel();
    final requestGeneration = generation ?? ++_usernameCheckGeneration;
    final username = _normalizedUsername;
    if (!_isValidUsername(username)) {
      if (mounted) {
        setState(() {
          _isCheckingUsername = false;
          _usernameAvailable = false;
          _usernameError = 'Enter a valid public link username.';
        });
      }
      return false;
    }
    if (mounted) {
      setState(() {
        _isCheckingUsername = true;
        _usernameAvailable = null;
        _usernameError = null;
      });
    }
    try {
      final result = await _repository.checkPublicUsername(username);
      if (!mounted || requestGeneration != _usernameCheckGeneration) return false;
      final available = result['valid'] == true && result['available'] == true;
      setState(() {
        _isCheckingUsername = false;
        _usernameAvailable = available;
        _usernameError = available
            ? null
            : result['error'] == 'CHAT_ID_TAKEN'
                ? 'This public link is already in use.'
                : 'This public link username is not valid.';
      });
      return available;
    } catch (error) {
      if (!mounted || requestGeneration != _usernameCheckGeneration) return false;
      setState(() {
        _isCheckingUsername = false;
        _usernameAvailable = false;
        _usernameError = 'Could not verify this public link. Check your connection.';
      });
      debugPrint('Public channel username validation failed: $error');
      return false;
    }
  }

  void _onChannelTypeChanged(String value) {
    _usernameCheckDebounce?.cancel();
    ++_usernameCheckGeneration;
    setState(() {
      _channelType = value;
      _isCheckingUsername = false;
      _usernameAvailable = null;
      _usernameError = null;
    });
    if (value == 'Public' && _controller.text.trim().isNotEmpty) {
      _onUsernameChanged(_controller.text);
    }
  }

  Future<void> _continue() async {
    var chatId = '';
    if (_channelType == 'Public') {
      final available = await _checkUsername();
      if (!mounted) return;
      if (!available) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_usernameError ?? 'Choose an available public link.'),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }
      chatId = _normalizedUsername;
    }
    if (!mounted) return;
    context.push(Routes.selectChannelMembers, extra: {
      'name': widget.channelName,
      'privacy': _channelType,
      'channelDiscription': widget.channelDescription,
      'channelImage': widget.channelImage,
      'chatId': chatId,
    });
  }

  @override
  Widget build(BuildContext context) {
    final showPublicLink = _channelType == 'Public';
    return Scaffold(
      appBar: AppBar(
        title: Text('Channel Settings'),
        actions: [
          IconButton(
            icon: Icon(Icons.check, color: ZenoraThemeColors.of(context).primaryText),
            onPressed: _isCheckingUsername ? null : _continue,
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Channel type',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: ZenoraThemeColors.of(context).primaryAccent,
              ),
            ),
            const SizedBox(height: 8),
            RadioListTile(
              activeColor: ZenoraThemeColors.of(context).primaryAccent,
              title: Text('Public Channel'),
              subtitle: Text(
                'Public channels can be found in search, anyone can join them.',
                style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText, fontSize: 11.5),
              ),
              value: 'Public',
              groupValue: _channelType,
              onChanged: (value) => _onChannelTypeChanged(value.toString()),
            ),
            RadioListTile(
              activeColor: ZenoraThemeColors.of(context).primaryAccent,
              title: Text('Private Channel'),
              subtitle: Text(
                'Private channels can only be joined via an invite link.',
                style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText, fontSize: 11.5),
              ),
              value: 'Private',
              groupValue: _channelType,
              onChanged: (value) => _onChannelTypeChanged(value.toString()),
            ),
            if (showPublicLink) ...[
              const SizedBox(height: 16),
              Text('Permanent link', style: TextStyle(
                fontSize: 15, fontWeight: FontWeight.bold, color: ZenoraThemeColors.of(context).primaryAccent,
              )),
              const SizedBox(height: 8),
              TextFormField(
                controller: _controller,
                onChanged: _onUsernameChanged,
                textCapitalization: TextCapitalization.none,
                autocorrect: false,
                decoration: InputDecoration(
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.link),
                  prefixText: '@',
                  hintText: 'channel_username',
                ),
              ),
              const SizedBox(height: 8),
              if (_isCheckingUsername)
                const Row(children: [
                  SizedBox(width: 14, height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2)),
                  SizedBox(width: 8),
                  Text('Checking availability...', style: TextStyle(
                    color: ZenoraThemeColors.of(context).secondaryText, fontSize: 11.5,
                  )),
                ])
              else if (_usernameAvailable == true)
                Text('This public link is available.',
                  style: TextStyle(color: Colors.green, fontSize: 11.5))
              else if (_usernameError != null)
                Text(_usernameError!,
                  style: TextStyle(color: Colors.red, fontSize: 11.5))
              else
                Text(
                  'Use 4–32 lowercase letters, numbers or underscores. The username must start with a letter and cannot end with an underscore.',
                  style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText, fontSize: 11.5),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
