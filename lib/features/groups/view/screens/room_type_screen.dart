import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/view_model/chatting_controller.dart';
import 'package:telware_cross_platform/features/groups/repository/zenora_room_profile_repository.dart';
import 'package:telware_cross_platform/features/groups/view/screens/room_invite_links_screen.dart';

/// Telegram-style, dedicated Public / Private settings page for a room.
class RoomTypeScreen extends ConsumerStatefulWidget {
  static const String route = '/room-type';

  final ChatModel chatModel;

  const RoomTypeScreen({super.key, required this.chatModel});

  @override
  ConsumerState<RoomTypeScreen> createState() => _RoomTypeScreenState();
}

class _RoomTypeScreenState extends ConsumerState<RoomTypeScreen> {
  final ZenoraRoomProfileRepository _repository =
      ZenoraRoomProfileRepository.instance;
  final TextEditingController _usernameController = TextEditingController();

  Timer? _usernameDebounce;
  int _usernameRequestGeneration = 0;

  bool _loading = true;
  bool _saving = false;
  bool _canManage = false;
  bool _checkingUsername = false;
  bool? _usernameAvailable;
  String? _usernameError;
  String? _loadError;
  String? _statusMessage;
  bool _statusIsError = false;

  String _persistedVisibility = 'private';
  String _selectedVisibility = 'private';
  String _persistedUsername = '';

  int get _roomId => int.tryParse(widget.chatModel.id ?? '') ?? 0;
  bool get _isChannel => widget.chatModel.type == ChatType.channel;
  String get _roomLabel => _isChannel ? 'channel' : 'group';
  String get _roomTitle => _isChannel ? 'Channel Type' : 'Group Type';
  String get _username =>
      ZenoraRoomProfileRepository.normalizePublicUsername(
        _usernameController.text,
      );

  bool get _isDirty {
    if (_loading || !_canManage) return false;
    return _selectedVisibility != _persistedVisibility ||
        (_selectedVisibility == 'public' &&
            _username != _persistedUsername);
  }

  bool get _canSave {
    if (_loading || _saving || !_canManage || !_isDirty) return false;
    if (_selectedVisibility == 'private') return true;
    if (!ZenoraRoomProfileRepository.isValidPublicUsername(_username)) {
      return false;
    }
    final unchangedCurrentUsername =
        _persistedVisibility == 'public' && _username == _persistedUsername;
    return unchangedCurrentUsername || _usernameAvailable == true;
  }

  @override
  void initState() {
    super.initState();
    _loadRoomProfile();
  }

  @override
  void dispose() {
    _usernameDebounce?.cancel();
    _usernameController.dispose();
    super.dispose();
  }

  bool _asBool(dynamic value) {
    if (value == true) return true;
    if (value == false || value == null) return false;
    return const <String>{'1', 'true', 'yes'}
        .contains(value.toString().trim().toLowerCase());
  }

  String _visibilityFrom(dynamic value) =>
      value.toString().trim().toLowerCase() == 'private'
          ? 'private'
          : 'public';

  Future<void> _loadRoomProfile() async {
    _usernameDebounce?.cancel();
    _usernameRequestGeneration++;
    if (_roomId <= 0) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = 'ROOM_ID_REQUIRED';
      });
      return;
    }

    setState(() {
      _loading = true;
      _loadError = null;
      _statusMessage = null;
    });

    try {
      final profile = await _repository.fetchRoomProfile(roomId: _roomId);
      if (!mounted) return;
      if (!ZenoraRoomProfileRepository.canManageVisibility(profile)) {
        throw const ZenoraApiException('FORBIDDEN', 403);
      }

      final visibility = _visibilityFrom(profile['visibility'] ?? 'public');
      final username = visibility == 'public'
          ? ZenoraRoomProfileRepository.normalizePublicUsername(
              (profile['chat_id'] ?? '').toString(),
            )
          : '';

      _usernameDebounce?.cancel();
      _usernameController.text = username;
      setState(() {
        _canManage = true;
        _persistedVisibility = visibility;
        _selectedVisibility = visibility;
        _persistedUsername = username;
        _usernameAvailable = null;
        _usernameError = null;
        _checkingUsername = false;
        _loadError = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      final code =
          error is ZenoraApiException ? error.message : error.toString();
      setState(() {
        _loading = false;
        _canManage = false;
        _loadError = code;
      });
    }
  }

  void _selectVisibility(String value) {
    if (_saving || _loading || !_canManage || value == _selectedVisibility) {
      return;
    }
    _usernameDebounce?.cancel();
    // Invalidate any in-flight availability response from the previous mode.
    _usernameRequestGeneration++;
    setState(() {
      _selectedVisibility = value;
      _usernameAvailable = null;
      _usernameError = null;
      _checkingUsername = false;
      _statusMessage = null;
    });

    if (value == 'public' && _username.isNotEmpty) {
      _onUsernameChanged(_usernameController.text);
    }
  }

  void _onUsernameChanged(String value) {
    _usernameDebounce?.cancel();
    final generation = ++_usernameRequestGeneration;
    setState(() {
      _usernameAvailable = null;
      _usernameError = null;
      _checkingUsername = false;
      _statusMessage = null;
    });

    if (_selectedVisibility != 'public') return;
    final username =
        ZenoraRoomProfileRepository.normalizePublicUsername(value);
    if (username.isEmpty) return;

    if (!ZenoraRoomProfileRepository.isValidPublicUsername(username)) {
      setState(() {
        _usernameAvailable = false;
        _usernameError =
            'Use 4–32 characters, start with a letter, and do not end with _.';
      });
      return;
    }

    if (_persistedVisibility == 'public' &&
        username == _persistedUsername) {
      setState(() => _usernameAvailable = true);
      return;
    }

    _usernameDebounce = Timer(const Duration(milliseconds: 450), () {
      if (mounted && generation == _usernameRequestGeneration) {
        unawaited(_checkUsernameAvailability(generation));
      }
    });
  }

  Future<bool> _checkUsernameAvailability([int? generation]) async {
    _usernameDebounce?.cancel();
    final requestGeneration = generation ?? ++_usernameRequestGeneration;
    final username = _username;

    if (!ZenoraRoomProfileRepository.isValidPublicUsername(username)) {
      if (mounted) {
        setState(() {
          _checkingUsername = false;
          _usernameAvailable = false;
          _usernameError = 'Enter a valid public username.';
        });
      }
      return false;
    }

    if (_persistedVisibility == 'public' &&
        username == _persistedUsername) {
      if (mounted) {
        setState(() {
          _checkingUsername = false;
          _usernameAvailable = true;
          _usernameError = null;
        });
      }
      return true;
    }

    if (mounted) {
      setState(() {
        _checkingUsername = true;
        _usernameAvailable = null;
        _usernameError = null;
      });
    }

    try {
      final result = await _repository.checkPublicUsername(
        roomId: _roomId,
        username: username,
      );
      if (!mounted || requestGeneration != _usernameRequestGeneration) {
        return false;
      }
      final available =
          _asBool(result['valid']) && _asBool(result['available']);
      setState(() {
        _checkingUsername = false;
        _usernameAvailable = available;
        _usernameError =
            available ? null : 'This public username is already in use.';
      });
      return available;
    } catch (error) {
      if (!mounted || requestGeneration != _usernameRequestGeneration) {
        return false;
      }
      setState(() {
        _checkingUsername = false;
        _usernameAvailable = false;
        _usernameError = error is ZenoraApiException
            ? error.message
            : 'Could not verify this username. Check your connection.';
      });
      return false;
    }
  }

  String _saveErrorMessage(Object error) {
    final code =
        error is ZenoraApiException ? error.message : error.toString();
    switch (code) {
      case 'PUBLIC_USERNAME_REQUIRED':
      case 'USERNAME_INVALID':
      case 'INVALID_CHAT_ID':
        return 'Choose a valid public username before making this room public.';
      case 'CHAT_ID_TAKEN':
        return 'This public username is already in use. Choose another one.';
      case 'FORBIDDEN':
        return 'Your permission to change this room type has been revoked.';
      case 'ROOM_NOT_FOUND':
        return 'This room could not be found. Refresh and try again.';
      case 'USERNAME_CHECK_UNAVAILABLE':
        return 'Could not verify the public username. Check your connection and try again.';
      case 'SERVER_STATE_MISMATCH':
        return 'The server returned a different room type or username. Refresh and try again.';
      case 'ROOM_PRIVACY_SCHEMA_UNAVAILABLE':
        return 'Invite and room privacy services are temporarily unavailable.';
      default:
        return 'Could not save room type: $code';
    }
  }

  Future<void> _save() async {
    if (!_canSave) return;

    final visibility = _selectedVisibility;
    final username = visibility == 'public' ? _username : '';
    _usernameDebounce?.cancel();
    final requestGeneration = ++_usernameRequestGeneration;

    // Lock the form before the final server-side availability check. Without
    // this, a user could edit the field while an older username was in flight
    // and accidentally save the stale value captured above.
    setState(() {
      _saving = true;
      _statusMessage = null;
    });

    try {
      if (visibility == 'public') {
        final available =
            await _checkUsernameAvailability(requestGeneration);
        if (!mounted) return;
        if (!available) {
          _showStatus(
            _usernameError ?? 'Choose an available public username.',
            isError: true,
          );
          return;
        }
      }

      final result = await _repository.updateVisibility(
        roomId: _roomId,
        visibility: visibility,
        chatId: username,
      );
      final confirmedVisibility = _visibilityFrom(result['visibility']);
      final confirmedUsername =
          ZenoraRoomProfileRepository.normalizePublicUsername(
        (result['chat_id'] ?? '').toString(),
      );
      final confirmedRoomId =
          int.tryParse((result['room_id'] ?? '').toString()) ?? 0;
      final usernameEnabled = _asBool(result['username_enabled']);
      if (confirmedRoomId != _roomId ||
          confirmedVisibility != visibility ||
          (visibility == 'public' && confirmedUsername != username) ||
          (visibility == 'private' && confirmedUsername.isNotEmpty) ||
          usernameEnabled != (visibility == 'public')) {
        throw const ZenoraApiException('SERVER_STATE_MISMATCH', 502);
      }

      _persistedVisibility = confirmedVisibility;
      _selectedVisibility = confirmedVisibility;
      _persistedUsername =
          confirmedVisibility == 'public' ? confirmedUsername : '';
      _usernameController.text = _persistedUsername;
      _usernameAvailable = null;
      _usernameError = null;
      _checkingUsername = false;

      // Re-read the canonical profile before leaving this Telegram-style page.
      final latest = await _repository.fetchRoomProfile(roomId: _roomId);
      final latestVisibility = _visibilityFrom(latest['visibility']);
      final latestUsername = latestVisibility == 'public'
          ? ZenoraRoomProfileRepository.normalizePublicUsername(
              (latest['chat_id'] ?? '').toString(),
            )
          : '';
      if (latestVisibility != confirmedVisibility ||
          latestUsername != _persistedUsername) {
        throw const ZenoraApiException('SERVER_STATE_MISMATCH', 502);
      }

      try {
        await ref.read(chattingControllerProvider).getUserChats();
      } catch (error) {
        debugPrint('[Zenora room type] chat list refresh failed: $error');
      }

      if (mounted) context.pop(true);
    } catch (error) {
      debugPrint('[Zenora room type] save failed: $error');
      if (!mounted) return;
      await _restoreServerState();
      if (!mounted) return;
      _showStatus(_saveErrorMessage(error), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _restoreServerState() async {
    _usernameDebounce?.cancel();
    _usernameRequestGeneration++;
    try {
      final profile = await _repository.fetchRoomProfile(roomId: _roomId);
      if (!mounted) return;
      final visibility = _visibilityFrom(profile['visibility'] ?? 'public');
      final username = visibility == 'public'
          ? ZenoraRoomProfileRepository.normalizePublicUsername(
              (profile['chat_id'] ?? '').toString(),
            )
          : '';
      _usernameController.text = username;
      setState(() {
        _persistedVisibility = visibility;
        _selectedVisibility = visibility;
        _persistedUsername = username;
        _usernameAvailable = null;
        _usernameError = null;
        _checkingUsername = false;
      });
    } catch (error) {
      debugPrint('[Zenora room type] server state recovery failed: $error');
    }
  }

  Future<void> _openInviteLinks() async {
    if (_saving || _loading || !_canManage) return;
    await context.push<void>(
      RoomInviteLinksScreen.route,
      extra: widget.chatModel,
    );
  }

  Future<void> _copyText(String value) async {
    if (value.trim().isEmpty) return;
    await Clipboard.setData(ClipboardData(text: value));
    if (mounted) _showStatus('Copied to clipboard.');
  }

  void _showStatus(String message, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      _statusMessage = message;
      _statusIsError = isError;
    });
  }

  Widget _optionCard({
    required String value,
    required String title,
    required String subtitle,
    required IconData icon,
  }) {
    final selected = _selectedVisibility == value;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: ZenoraThemeColors.of(context).surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: selected ? ZenoraThemeColors.of(context).primaryAccent : ZenoraThemeColors.of(context).surfaceSecondary,
          width: selected ? 1.4 : 0.7,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: _loading || _saving ? null : () => _selectVisibility(value),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                icon,
                size: 23,
                color: selected ? ZenoraThemeColors.of(context).primaryAccent : ZenoraThemeColors.of(context).secondaryText,
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: ZenoraThemeColors.of(context).primaryText,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: ZenoraThemeColors.of(context).secondaryText,
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Radio<String>(
                value: value,
                groupValue: _selectedVisibility,
                activeColor: ZenoraThemeColors.of(context).primaryAccent,
                onChanged: _loading || _saving
                    ? null
                    : (next) {
                        if (next != null) _selectVisibility(next);
                      },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildUsernameStatus() {
    if (_checkingUsername) {
      return Text(
        'Checking username availability…',
        style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText, fontSize: 12),
      );
    }
    if (_usernameError != null) {
      return Text(
        _usernameError!,
        style: TextStyle(color: Colors.redAccent, fontSize: 12),
      );
    }
    if (_usernameAvailable == true) {
      return Text(
        'This username is available.',
        style: TextStyle(color: Colors.green, fontSize: 12),
      );
    }
    return Text(
      '4–32 characters. Use English letters, numbers and underscores. Start with a letter.',
      style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText, fontSize: 12, height: 1.35),
    );
  }

  Widget _buildUsernamePanel() {
    return Container(
      margin: const EdgeInsets.only(top: 6, bottom: 14),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: ZenoraThemeColors.of(context).surface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.alternate_email, color: ZenoraThemeColors.of(context).primaryAccent, size: 20),
              SizedBox(width: 9),
              Text(
                'Public username',
                style: TextStyle(
                  color: ZenoraThemeColors.of(context).primaryText,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            'People can find this room in search and open it using this unique username.',
            style: TextStyle(
              color: ZenoraThemeColors.of(context).secondaryText,
              fontSize: 13,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _usernameController,
            enabled: !_saving,
            textDirection: TextDirection.ltr,
            textCapitalization: TextCapitalization.none,
            autocorrect: false,
            enableSuggestions: false,
            maxLength: 32,
            onChanged: _onUsernameChanged,
            decoration: InputDecoration(
              counterText: '',
              filled: true,
              fillColor: ZenoraThemeColors.of(context).appBackground,
              prefixText: '@',
              prefixStyle: TextStyle(color: ZenoraThemeColors.of(context).primaryAccent, fontSize: 16),
              hintText: 'your_group_name',
              hintStyle: TextStyle(color: ZenoraThemeColors.of(context).secondaryText),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(9),
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(9),
                borderSide: BorderSide(color: ZenoraThemeColors.of(context).surfaceSecondary),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(9),
                borderSide: BorderSide(color: ZenoraThemeColors.of(context).primaryAccent),
              ),
              suffixIcon: _checkingUsername
                  ? const Padding(
                      padding: EdgeInsets.all(13),
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : _usernameAvailable == true
                      ? Icon(Icons.check_circle, color: Colors.green)
                      : null,
            ),
          ),
          const SizedBox(height: 8),
          _buildUsernameStatus(),
          if (_username.isNotEmpty &&
              ZenoraRoomProfileRepository.isValidPublicUsername(_username)) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(Icons.link, size: 17, color: ZenoraThemeColors.of(context).secondaryText),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    '@$_username',
                    textDirection: TextDirection.ltr,
                    style: TextStyle(
                      color: ZenoraThemeColors.of(context).primaryText,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: _saving ? null : () => _copyText('@$_username'),
                  icon: Icon(Icons.copy, size: 16),
                  label: Text('Copy'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPrivatePanel() {
    final removesPublicUsername = _persistedVisibility == 'public' &&
        _selectedVisibility == 'private';
    return Column(
      children: [
        Container(
          margin: const EdgeInsets.only(top: 6, bottom: 12),
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: ZenoraThemeColors.of(context).surface,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.lock_outline, color: ZenoraThemeColors.of(context).primaryAccent, size: 23),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Private access only',
                      style: TextStyle(
                        color: ZenoraThemeColors.of(context).primaryText,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(height: 5),
                    Text(
                      'This room is hidden from public search and discovery. People can join only when an admin adds them or through an active invite link.',
                      style: TextStyle(
                        color: ZenoraThemeColors.of(context).secondaryText,
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (removesPublicUsername)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: ZenoraThemeColors.of(context).surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: ZenoraThemeColors.of(context).surfaceSecondary),
            ),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline, color: ZenoraThemeColors.of(context).secondaryText, size: 19),
                SizedBox(width: 9),
                Expanded(
                  child: Text(
                    'Saving this change permanently removes the public username. If you make the room public again later, you must choose a new available username.',
                    style: TextStyle(
                      color: ZenoraThemeColors.of(context).secondaryText,
                      fontSize: 12,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
        Container(
          decoration: BoxDecoration(
            color: ZenoraThemeColors.of(context).surface,
            borderRadius: BorderRadius.circular(11),
          ),
          child: ListTile(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
            leading: Icon(Icons.link, color: ZenoraThemeColors.of(context).primaryAccent),
            title: Text(
              'Manage Invite Links',
              style: TextStyle(color: ZenoraThemeColors.of(context).primaryText, fontSize: 15),
            ),
            subtitle: Text(
              'Create, copy and revoke links for this room',
              style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText, fontSize: 12),
            ),
            trailing:
                Icon(Icons.chevron_right, color: ZenoraThemeColors.of(context).secondaryText),
            onTap: _saving ? null : _openInviteLinks,
          ),
        ),
      ],
    );
  }

  Widget _buildUnavailable() {
    final denied = _loadError == 'FORBIDDEN';
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              denied ? Icons.lock_outline : Icons.cloud_off_outlined,
              size: 42,
              color: ZenoraThemeColors.of(context).secondaryText,
            ),
            const SizedBox(height: 14),
            Text(
              denied
                  ? 'Only the room owner or main site administrator can change its type.'
                  : 'Could not load this room type settings.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: ZenoraThemeColors.of(context).primaryText,
                fontSize: 14,
                height: 1.4,
              ),
            ),
            if (!denied) ...[
              const SizedBox(height: 14),
              OutlinedButton(
                onPressed: _loading ? null : _loadRoomProfile,
                child: Text('Try Again'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentStateLabel = _persistedVisibility == 'public'
        ? 'Public'
        : 'Private';

    return Scaffold(
      backgroundColor: ZenoraThemeColors.of(context).appBackground,
      appBar: AppBar(
        backgroundColor: ZenoraThemeColors.of(context).surface,
        elevation: 0,
        title: Text(
          _roomTitle,
          style: TextStyle(
            color: ZenoraThemeColors.of(context).primaryText,
            fontSize: 19,
            fontWeight: FontWeight.w600,
          ),
        ),
        actions: [
          TextButton(
            onPressed: _canSave ? _save : null,
            child: _saving
                ? const SizedBox(
                    width: 19,
                    height: 19,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(
                    'Done',
                    style: TextStyle(
                      color: _canSave ? ZenoraThemeColors.of(context).primaryAccent : ZenoraThemeColors.of(context).secondaryText,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : !_canManage
              ? _buildUnavailable()
              : AbsorbPointer(
                  absorbing: _saving,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
                    children: [
                      Text(
                        'Choose whether this $_roomLabel should be public or private.',
                        style: TextStyle(
                          color: ZenoraThemeColors.of(context).secondaryText,
                          fontSize: 13,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 14),
                      _optionCard(
                        value: 'public',
                        title: _isChannel ? 'Public Channel' : 'Public Group',
                        subtitle:
                            'Anyone can find this $_roomLabel in search and open it using its public username.',
                        icon: Icons.public,
                      ),
                      if (_selectedVisibility == 'public') _buildUsernamePanel(),
                      _optionCard(
                        value: 'private',
                        title: _isChannel ? 'Private Channel' : 'Private Group',
                        subtitle:
                            'This $_roomLabel is not shown in public search. People need an invitation or a private invite link to join.',
                        icon: Icons.lock_outline,
                      ),
                      if (_selectedVisibility == 'private') _buildPrivatePanel(),
                      if (_statusMessage != null) ...[
                        const SizedBox(height: 14),
                        Text(
                          _statusMessage!,
                          style: TextStyle(
                            color: _statusIsError
                                ? Colors.redAccent
                                : ZenoraThemeColors.of(context).secondaryText,
                            fontSize: 13,
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          Icon(
                            _persistedVisibility == 'public'
                                ? Icons.public
                                : Icons.lock_outline,
                            size: 16,
                            color: ZenoraThemeColors.of(context).secondaryText,
                          ),
                          const SizedBox(width: 7),
                          Text(
                            'Current server state: $currentStateLabel',
                            style: TextStyle(
                              color: ZenoraThemeColors.of(context).secondaryText,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
    );
  }
}
