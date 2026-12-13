import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/groups/repository/zenora_room_profile_repository.dart';

/// Native invite-link manager backed by Zenora's room_invites.php contract.
class RoomInviteLinksScreen extends StatefulWidget {
  static const String route = '/room-invite-links';

  final ChatModel chatModel;

  const RoomInviteLinksScreen({super.key, required this.chatModel});

  @override
  State<RoomInviteLinksScreen> createState() => _RoomInviteLinksScreenState();
}

class _RoomInviteLinksScreenState extends State<RoomInviteLinksScreen> {
  final ZenoraRoomProfileRepository _repository =
      ZenoraRoomProfileRepository.instance;
  final TextEditingController _labelController = TextEditingController();
  final TextEditingController _usageLimitController = TextEditingController();

  bool _loading = true;
  bool _creating = false;
  bool _canManage = false;
  bool _requiresApproval = false;
  int _expiresInDays = 0;
  String? _loadError;
  String? _statusMessage;
  bool _statusIsError = false;
  String _createdUrl = '';
  bool _createdTokenRecoverable = true;
  List<Map<String, dynamic>> _invites = <Map<String, dynamic>>[];

  int get _roomId => int.tryParse(widget.chatModel.id ?? '') ?? 0;
  bool get _isChannel => widget.chatModel.type == ChatType.channel;
  String get _roomLabel => _isChannel ? 'channel' : 'group';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _labelController.dispose();
    _usageLimitController.dispose();
    super.dispose();
  }

  bool _asBool(dynamic value) {
    if (value == true) return true;
    if (value == false || value == null) return false;
    return const <String>{'1', 'true', 'yes'}
        .contains(value.toString().trim().toLowerCase());
  }

  Future<void> _load() async {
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
    });
    try {
      final profile = await _repository.fetchRoomProfile(roomId: _roomId);
      if (!ZenoraRoomProfileRepository.canManageVisibility(profile)) {
        throw const ZenoraApiException('FORBIDDEN', 403);
      }
      final invites = await _repository.fetchInviteLinks(roomId: _roomId);
      if (!mounted) return;
      setState(() {
        _canManage = true;
        _invites = invites;
        _loading = false;
        _loadError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _canManage = false;
        _loading = false;
        _loadError =
            error is ZenoraApiException ? error.message : error.toString();
      });
    }
  }

  Future<void> _refreshInvites() async {
    try {
      final invites = await _repository.fetchInviteLinks(roomId: _roomId);
      if (!mounted) return;
      setState(() => _invites = invites);
    } catch (error) {
      if (!mounted) return;
      _showStatus(
        error is ZenoraApiException
            ? error.message
            : 'Could not refresh invite links.',
        isError: true,
      );
    }
  }

  Future<void> _copy(String value) async {
    if (value.trim().isEmpty) return;
    await Clipboard.setData(ClipboardData(text: value));
    if (mounted) _showStatus('Invite link copied to clipboard.');
  }

  Future<void> _share(String value) async {
    if (value.trim().isEmpty) return;
    try {
      await Share.share(
        value,
        subject: 'Join ${widget.chatModel.title}',
      );
    } catch (error) {
      if (mounted) {
        _showStatus('Could not open the system share sheet: $error',
            isError: true);
      }
    }
  }

  Future<void> _createInvite() async {
    if (_creating || !_canManage) return;
    final usageLimit = int.tryParse(_usageLimitController.text.trim()) ?? 0;
    if (usageLimit < 0 || usageLimit > 100000) {
      _showStatus('Enter a usage limit from 1 to 100000, or leave it empty.',
          isError: true);
      return;
    }

    setState(() {
      _creating = true;
      _statusMessage = null;
      _createdUrl = '';
    });
    try {
      final invite = await _repository.createInviteLink(
        roomId: _roomId,
        label: _labelController.text.trim(),
        expiresInDays: _expiresInDays,
        usageLimit: usageLimit,
        requiresApproval: _requiresApproval,
      );
      final token = (invite['token'] ?? '').toString();
      final url = _repository.buildInviteUrl(token);
      if (url.isEmpty) {
        throw const ZenoraApiException('INVITE_TOKEN_MISSING', 502);
      }
      if (!mounted) return;
      setState(() {
        _createdUrl = url;
        _createdTokenRecoverable = _asBool(invite['token_recoverable']);
        _labelController.clear();
        _usageLimitController.clear();
        _requiresApproval = false;
        _expiresInDays = 0;
      });
      _showStatus('Invite link created.');
      await _refreshInvites();
    } catch (error) {
      if (!mounted) return;
      final code =
          error is ZenoraApiException ? error.message : error.toString();
      _showStatus(_createErrorMessage(code), isError: true);
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  String _createErrorMessage(String code) {
    switch (code) {
      case 'INVITE_EXPIRY_INVALID':
        return 'Choose a supported expiry period.';
      case 'INVITE_USAGE_LIMIT_INVALID':
        return 'The usage limit must be between 1 and 100000.';
      case 'FORBIDDEN':
        return 'Your permission to manage invite links has been revoked.';
      case 'ROOM_BLOCKED':
        return 'Invite links are unavailable while this room is blocked.';
      case 'ROOM_PRIVACY_SCHEMA_UNAVAILABLE':
        return 'Invite links are temporarily unavailable. Try again later.';
      default:
        return 'Could not create invite link: $code';
    }
  }

  Future<void> _revokeInvite(Map<String, dynamic> invite) async {
    final inviteId = int.tryParse((invite['id'] ?? '').toString()) ?? 0;
    if (inviteId <= 0 || _creating) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Palette.secondary,
        title: const Text('Revoke invite link?'),
        content: const Text(
          'Anyone using this link will no longer be able to join with it. Pending requests created through this link will also be cancelled.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(
              'Revoke',
              style: TextStyle(color: Colors.redAccent),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _creating = true;
      _statusMessage = null;
    });
    try {
      await _repository.revokeInviteLink(
        roomId: _roomId,
        inviteId: inviteId,
      );
      _showStatus('Invite link revoked.');
      await _refreshInvites();
    } catch (error) {
      if (!mounted) return;
      _showStatus(
        error is ZenoraApiException
            ? error.message
            : 'Could not revoke this invite link.',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  void _showStatus(String message, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      _statusMessage = message;
      _statusIsError = isError;
    });
  }

  String _inviteState(Map<String, dynamic> invite) {
    final expiresAt = (invite['expires_at'] ?? '').toString();
    if (expiresAt.isNotEmpty) {
      final expiry = DateTime.tryParse(expiresAt.replaceFirst(' ', 'T'));
      if (expiry != null && !expiry.isAfter(DateTime.now())) {
        return 'Expired';
      }
    }
    final usageLimit =
        int.tryParse((invite['usage_limit'] ?? '0').toString()) ?? 0;
    final usageCount =
        int.tryParse((invite['usage_count'] ?? '0').toString()) ?? 0;
    if (usageLimit > 0 && usageCount >= usageLimit) return 'Limit reached';
    return 'Active';
  }

  String _inviteUsage(Map<String, dynamic> invite) {
    final count =
        int.tryParse((invite['usage_count'] ?? '0').toString()) ?? 0;
    final limit =
        int.tryParse((invite['usage_limit'] ?? '0').toString()) ?? 0;
    return limit > 0 ? '$count of $limit uses' : '$count uses';
  }

  String _inviteExpiry(Map<String, dynamic> invite) {
    final value = (invite['expires_at'] ?? '').toString();
    if (value.isEmpty) return 'No expiry';
    return 'Expires $value';
  }

  Widget _sectionTitle(String title, {String? subtitle}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 20, 2, 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: Palette.primaryText,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: const TextStyle(
                color: Palette.accentText,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCreatedLinkCard() {
    if (_createdUrl.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Palette.secondary,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Palette.primary.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.check_circle, color: Colors.green, size: 19),
              SizedBox(width: 8),
              Text(
                'New invite link created',
                style: TextStyle(
                  color: Palette.primaryText,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SelectableText(
            _createdUrl,
            textDirection: TextDirection.ltr,
            style: const TextStyle(
              color: Palette.primaryText,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 8),
          if (!_createdTokenRecoverable)
            const Text(
              'For security, this link cannot be recovered after leaving this screen. Copy it now and keep it somewhere safe.',
              style: TextStyle(
                color: Palette.accentText,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Wrap(
              spacing: 4,
              children: [
                TextButton.icon(
                  onPressed: () => _share(_createdUrl),
                  icon: const Icon(Icons.share, size: 16),
                  label: const Text('Share'),
                ),
                TextButton.icon(
                  onPressed: () => _copy(_createdUrl),
                  icon: const Icon(Icons.copy, size: 16),
                  label: const Text('Copy link'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCreateForm() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Palette.secondary,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _labelController,
            enabled: !_creating,
            maxLength: 80,
            decoration: InputDecoration(
              labelText: 'Link name (optional)',
              hintText: 'For example: Website promotion',
              counterText: '',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(9),
              ),
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            value: _expiresInDays,
            decoration: InputDecoration(
              labelText: 'Expiry date',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(9),
              ),
            ),
            items: const [
              DropdownMenuItem(value: 0, child: Text('Never')),
              DropdownMenuItem(value: 1, child: Text('1 day')),
              DropdownMenuItem(value: 7, child: Text('1 week')),
              DropdownMenuItem(value: 30, child: Text('1 month')),
              DropdownMenuItem(value: 365, child: Text('1 year')),
            ],
            onChanged: _creating
                ? null
                : (value) {
                    if (value != null) setState(() => _expiresInDays = value);
                  },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _usageLimitController,
            enabled: !_creating,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              labelText: 'Maximum uses (optional)',
              hintText: '0 means unlimited',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(9),
              ),
            ),
          ),
          const SizedBox(height: 5),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: _requiresApproval,
            activeColor: Palette.primary,
            onChanged: _creating
                ? null
                : (value) => setState(() => _requiresApproval = value),
            title: const Text(
              'Request admin approval',
              style: TextStyle(color: Palette.primaryText, fontSize: 14),
            ),
            subtitle: const Text(
              'People request access instead of joining immediately.',
              style: TextStyle(color: Palette.accentText, fontSize: 12),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _creating ? null : _createInvite,
              icon: _creating
                  ? const SizedBox(
                      width: 17,
                      height: 17,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.add_link),
              label: Text(_creating ? 'Please wait…' : 'Create Invite Link'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInviteCard(Map<String, dynamic> invite) {
    final id = int.tryParse((invite['id'] ?? '').toString()) ?? 0;
    final token = (invite['token'] ?? '').toString();
    final url = _repository.buildInviteUrl(token);
    final state = _inviteState(invite);
    final primary = _asBool(invite['is_primary']);
    final approvalRequired = _asBool(invite['requires_approval']);
    final label = (invite['label'] ?? '').toString().trim();
    final title =
        primary ? 'Primary invite link' : (label.isNotEmpty ? label : 'Invite link');
    final details = _inviteUsage(invite) +
        ' · ' +
        _inviteExpiry(invite) +
        (approvalRequired ? ' · Approval required' : '');

    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Palette.secondary,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: Palette.primaryText,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
              ),
              Text(
                state,
                style: TextStyle(
                  color: state == 'Active' ? Colors.green : Palette.accentText,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            details,
            style: const TextStyle(
              color: Palette.accentText,
              fontSize: 12,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 8),
          if (url.isNotEmpty)
            SelectableText(
              url,
              textDirection: TextDirection.ltr,
              style: const TextStyle(
                color: Palette.primaryText,
                fontSize: 12,
              ),
            )
          else
            const Text(
              'This token cannot be recovered by the server. Create a new link to get a copyable invite URL.',
              style: TextStyle(
                color: Palette.accentText,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          const SizedBox(height: 5),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (url.isNotEmpty) ...[
                TextButton.icon(
                  onPressed: () => _share(url),
                  icon: const Icon(Icons.share, size: 16),
                  label: const Text('Share'),
                ),
                TextButton.icon(
                  onPressed: () => _copy(url),
                  icon: const Icon(Icons.copy, size: 16),
                  label: const Text('Copy'),
                ),
              ],
              TextButton.icon(
                onPressed: _creating || id <= 0
                    ? null
                    : () => _revokeInvite(invite),
                style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
                icon: const Icon(Icons.link_off, size: 16),
                label: const Text('Revoke'),
              ),
            ],
          ),
        ],
      ),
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
              color: Palette.accentText,
            ),
            const SizedBox(height: 12),
            Text(
              denied
                  ? 'Only the room owner or main site administrator can manage invite links.'
                  : 'Could not load invite links for this $_roomLabel.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Palette.primaryText,
                fontSize: 14,
                height: 1.4,
              ),
            ),
            if (!denied) ...[
              const SizedBox(height: 14),
              OutlinedButton(
                onPressed: _loading ? null : _load,
                child: const Text('Try Again'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Palette.background,
      appBar: AppBar(
        backgroundColor: Palette.secondary,
        elevation: 0,
        title: const Text(
          'Invite Links',
          style: TextStyle(
            color: Palette.primaryText,
            fontSize: 19,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : !_canManage
              ? _buildUnavailable()
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                  children: [
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Palette.secondary,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.link, color: Palette.primary, size: 22),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Text(
                              'Invite people to this $_roomLabel with links. You can set an expiry date, limit how many times a link can be used, require admin approval, or revoke a link at any time.',
                              style: const TextStyle(
                                color: Palette.accentText,
                                fontSize: 13,
                                height: 1.4,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_createdUrl.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      _buildCreatedLinkCard(),
                    ],
                    _sectionTitle(
                      'Create a new link',
                      subtitle:
                          'Choose how long the link works and who can use it.',
                    ),
                    _buildCreateForm(),
                    _sectionTitle(
                      'Active invite links',
                      subtitle:
                          'Revoked links are removed from this list. Expired and exhausted links remain visible for reference.',
                    ),
                    if (_invites.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: Palette.secondary,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Center(
                          child: Text(
                            'No invite links have been created yet.',
                            style: TextStyle(color: Palette.accentText),
                          ),
                        ),
                      )
                    else
                      ..._invites.map(_buildInviteCard),
                    if (_statusMessage != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _statusMessage!,
                        style: TextStyle(
                          color: _statusIsError
                              ? Colors.redAccent
                              : Palette.accentText,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ],
                ),
    );
  }
}
