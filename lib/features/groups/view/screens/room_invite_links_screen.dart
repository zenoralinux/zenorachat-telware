import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:ui' as ui;
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/core/view/widget/profile_avatar_widget.dart';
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
  List<Map<String, dynamic>> _joinRequests = <Map<String, dynamic>>[];
  final Set<int> _busyRequestIds = <int>{};
  int _pendingRequestCount = 0;
  int? _joinRequestCursor;
  bool _joinRequestsHasMore = false;
  bool _joinRequestsLoading = false;
  String? _joinRequestsError;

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
      final snapshot =
          await _repository.fetchInviteLinksSnapshot(roomId: _roomId);
      ZenoraRoomJoinRequestPage? requestPage;
      String? requestError;
      if (snapshot.pendingRequests > 0) {
        try {
          requestPage = await _repository.fetchJoinRequests(
            roomId: _roomId,
            afterId: 0,
            limit: 30,
          );
        } catch (error) {
          requestError = error is ZenoraApiException
              ? error.message
              : 'ROOM_JOIN_REQUESTS_FETCH_FAILED';
        }
      }
      if (!mounted) return;
      setState(() {
        _canManage = true;
        _invites = snapshot.invites;
        _pendingRequestCount = snapshot.pendingRequests;
        _joinRequests = requestPage?.requests ?? <Map<String, dynamic>>[];
        _joinRequestCursor = requestPage?.nextCursor;
        _joinRequestsHasMore = requestPage?.hasMore ?? false;
        _joinRequestsError = requestError;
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
      final snapshot =
          await _repository.fetchInviteLinksSnapshot(roomId: _roomId);
      if (!mounted) return;
      setState(() {
        _invites = snapshot.invites;
        _pendingRequestCount = snapshot.pendingRequests;
      });
      if (snapshot.pendingRequests > 0) {
        await _refreshJoinRequests(reset: true);
      } else {
        setState(() {
          _joinRequests = <Map<String, dynamic>>[];
          _joinRequestCursor = null;
          _joinRequestsHasMore = false;
          _joinRequestsError = null;
        });
      }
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

  Future<void> _refreshJoinRequests({required bool reset}) async {
    if (_joinRequestsLoading || !_canManage) return;
    if (!reset && (!_joinRequestsHasMore || _joinRequestCursor == null)) {
      return;
    }
    final cursor = reset ? 0 : _joinRequestCursor!;
    setState(() {
      _joinRequestsLoading = true;
      _joinRequestsError = null;
    });
    try {
      final page = await _repository.fetchJoinRequests(
        roomId: _roomId,
        afterId: cursor,
        limit: 30,
      );
      if (!mounted) return;
      setState(() {
        if (reset) _joinRequests = <Map<String, dynamic>>[];
        final known = _joinRequests
            .map((item) => int.tryParse((item['id'] ?? '').toString()) ?? 0)
            .where((id) => id > 0)
            .toSet();
        for (final request in page.requests) {
          final id =
              int.tryParse((request['id'] ?? '').toString()) ?? 0;
          if (id > 0 && !known.contains(id)) {
            _joinRequests.add(request);
            known.add(id);
          }
        }
        _pendingRequestCount = page.total;
        _joinRequestCursor = page.nextCursor;
        _joinRequestsHasMore = page.hasMore;
        _joinRequestsLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _joinRequestsLoading = false;
        _joinRequestsError = error is ZenoraApiException
            ? error.message
            : 'ROOM_JOIN_REQUESTS_FETCH_FAILED';
      });
    }
  }

  Future<void> _decideJoinRequest(
    Map<String, dynamic> request,
    String decision,
  ) async {
    final requestId =
        int.tryParse((request['id'] ?? '').toString()) ?? 0;
    if (!_canManage ||
        _creating ||
        requestId <= 0 ||
        _busyRequestIds.contains(requestId)) {
      return;
    }
    setState(() => _busyRequestIds.add(requestId));
    try {
      await _repository.decideJoinRequest(
        roomId: _roomId,
        requestId: requestId,
        decision: decision,
      );
      if (!mounted) return;
      setState(() {
        _joinRequests.removeWhere(
          (item) =>
              (int.tryParse((item['id'] ?? '').toString()) ?? 0) ==
              requestId,
        );
        _pendingRequestCount =
            (_pendingRequestCount - 1).clamp(0, 1 << 30).toInt();
      });
      _showStatus(
        decision == 'approve'
            ? 'Join request approved.'
            : 'Join request declined.',
      );
      await _refreshInvites();
    } catch (error) {
      if (!mounted) return;
      final code =
          error is ZenoraApiException ? error.message : error.toString();
      _showStatus(_joinRequestErrorMessage(code), isError: true);
    } finally {
      if (mounted) setState(() => _busyRequestIds.remove(requestId));
    }
  }

  String _joinRequestErrorMessage(String code) {
    switch (code) {
      case 'JOIN_REQUEST_NOT_PENDING':
        return 'This request has already been handled. Refresh the list.';
      case 'BANNED_FROM_ROOM':
        return 'This person is banned from the room and cannot be approved.';
      case 'INVITE_EXPIRED':
      case 'INVITE_REVOKED':
      case 'INVITE_LIMIT_REACHED':
        return 'The invite link is no longer valid. Revoke or replace it first.';
      case 'FORBIDDEN':
        return 'Your permission to manage requests has been revoked.';
      default:
        return 'Could not process the join request: $code';
    }
  }

  String _requestDate(Map<String, dynamic> request) {
    final raw = (request['requested_at'] ?? '').toString().trim();
    final parsed = DateTime.tryParse(raw.replaceFirst(' ', 'T'));
    if (parsed == null) return raw;
    return DateFormat('MMM d, HH:mm').format(parsed.toLocal());
  }

  String _requestDisplayName(Map<String, dynamic> request) {
    final display = (request['display_name'] ?? '').toString().trim();
    if (display.isNotEmpty) return display;
    final username = (request['username'] ?? '').toString().trim();
    return 'User ${request['user_id'] ?? ''}';
  }

  Widget _buildJoinRequestCard(Map<String, dynamic> request) {
    final id = int.tryParse((request['id'] ?? '').toString()) ?? 0;
    final username = (request['username'] ?? '').toString().trim();
    final busy = _busyRequestIds.contains(id);
    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      decoration: BoxDecoration(
        color: ZenoraThemeColors.of(context).surface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Row(
            children: [
              ProfileAvatarWidget(
                text: _requestDisplayName(request),
                imagePath: (request['avatar_path'] ?? '').toString(),
                authenticatedImage: true,
                imageWidth: 46,
                imageHeight: 46,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _requestDisplayName(request),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: ZenoraThemeColors.of(context).primaryText,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      (username.isEmpty ? '' : '@$username · ') +
                          _requestDate(request),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: ZenoraThemeColors.of(context).secondaryText,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              if (busy)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: busy
                      ? null
                      : () => _decideJoinRequest(request, 'decline'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.redAccent,
                    side: BorderSide(color: Colors.redAccent),
                  ),
                  child: Text('Decline'),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: FilledButton(
                  onPressed: busy
                      ? null
                      : () => _decideJoinRequest(request, 'approve'),
                  child: Text('Approve'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildJoinRequestsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle(
          'Join Requests',
          subtitle: _pendingRequestCount == 0
              ? 'No pending requests'
              : '$_pendingRequestCount people are waiting for approval.',
        ),
        if (_joinRequestsError != null)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: ZenoraThemeColors.of(context).surface,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Could not load join requests: $_joinRequestsError',
                  style: TextStyle(
                    color: ZenoraThemeColors.of(context).secondaryText,
                    fontSize: 12,
                  ),
                ),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton.icon(
                    onPressed: _joinRequestsLoading
                        ? null
                        : () => _refreshJoinRequests(reset: true),
                    icon: Icon(Icons.refresh, size: 16),
                    label: Text('Retry'),
                  ),
                ),
              ],
            ),
          )
        else if (_pendingRequestCount == 0)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: ZenoraThemeColors.of(context).surface,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Row(
              children: [
                Icon(Icons.check_circle_outline,
                    color: ZenoraThemeColors.of(context).secondaryText, size: 20),
                SizedBox(width: 9),
                Expanded(
                  child: Text(
                    'There are no pending membership requests.',
                    style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText, fontSize: 13),
                  ),
                ),
              ],
            ),
          )
        else if (_joinRequests.isEmpty && _joinRequestsLoading)
          const Padding(
            padding: EdgeInsets.all(20),
            child: Center(child: CircularProgressIndicator()),
          )
        else ...[
          ..._joinRequests.map(_buildJoinRequestCard),
          if (_joinRequestsLoading)
            const Padding(
              padding: EdgeInsets.all(14),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            ),
          if (_joinRequestsHasMore && !_joinRequestsLoading)
            Align(
              alignment: AlignmentDirectional.center,
              child: TextButton(
                onPressed: () => _refreshJoinRequests(reset: false),
                child: Text('Load more requests'),
              ),
            ),
        ],
      ],
    );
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
        backgroundColor: ZenoraThemeColors.of(context).surface,
        title: Text('Revoke invite link?'),
        content: Text(
          'Anyone using this link will no longer be able to join with it. Pending requests created through this link will also be cancelled.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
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
            style: TextStyle(
              color: ZenoraThemeColors.of(context).primaryText,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: TextStyle(
                color: ZenoraThemeColors.of(context).secondaryText,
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
        color: ZenoraThemeColors.of(context).surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: ZenoraThemeColors.of(context).primaryAccent.withValues(alpha: 0.55)),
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
                  color: ZenoraThemeColors.of(context).primaryText,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SelectableText(
            _createdUrl,
            textDirection: ui.TextDirection.ltr,
            style: TextStyle(
              color: ZenoraThemeColors.of(context).primaryText,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 8),
          if (!_createdTokenRecoverable)
            Text(
              'For security, this link cannot be recovered after leaving this screen. Copy it now and keep it somewhere safe.',
              style: TextStyle(
                color: ZenoraThemeColors.of(context).secondaryText,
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
                  icon: Icon(Icons.share, size: 16),
                  label: Text('Share'),
                ),
                TextButton.icon(
                  onPressed: () => _copy(_createdUrl),
                  icon: Icon(Icons.copy, size: 16),
                  label: Text('Copy link'),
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
        color: ZenoraThemeColors.of(context).surface,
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
            items: [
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
            activeColor: ZenoraThemeColors.of(context).primaryAccent,
            onChanged: _creating
                ? null
                : (value) => setState(() => _requiresApproval = value),
            title: Text(
              'Request admin approval',
              style: TextStyle(color: ZenoraThemeColors.of(context).primaryText, fontSize: 14),
            ),
            subtitle: Text(
              'People request access instead of joining immediately.',
              style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText, fontSize: 12),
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
                  : Icon(Icons.add_link),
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
        color: ZenoraThemeColors.of(context).surface,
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
                  style: TextStyle(
                    color: ZenoraThemeColors.of(context).primaryText,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
              ),
              Text(
                state,
                style: TextStyle(
                  color: state == 'Active' ? Colors.green : ZenoraThemeColors.of(context).secondaryText,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            details,
            style: TextStyle(
              color: ZenoraThemeColors.of(context).secondaryText,
              fontSize: 12,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 8),
          if (url.isNotEmpty)
            SelectableText(
              url,
              textDirection: ui.TextDirection.ltr,
              style: TextStyle(
                color: ZenoraThemeColors.of(context).primaryText,
                fontSize: 12,
              ),
            )
          else
            Text(
              'This token cannot be recovered by the server. Create a new link to get a copyable invite URL.',
              style: TextStyle(
                color: ZenoraThemeColors.of(context).secondaryText,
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
                  icon: Icon(Icons.share, size: 16),
                  label: Text('Share'),
                ),
                TextButton.icon(
                  onPressed: () => _copy(url),
                  icon: Icon(Icons.copy, size: 16),
                  label: Text('Copy'),
                ),
              ],
              TextButton.icon(
                onPressed: _creating || id <= 0
                    ? null
                    : () => _revokeInvite(invite),
                style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
                icon: Icon(Icons.link_off, size: 16),
                label: Text('Revoke'),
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
              color: ZenoraThemeColors.of(context).secondaryText,
            ),
            const SizedBox(height: 12),
            Text(
              denied
                  ? 'Only the room owner or main site administrator can manage invite links.'
                  : 'Could not load invite links for this $_roomLabel.',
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
                onPressed: _loading ? null : _load,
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
    return Scaffold(
      backgroundColor: ZenoraThemeColors.of(context).appBackground,
      appBar: AppBar(
        backgroundColor: ZenoraThemeColors.of(context).surface,
        elevation: 0,
        title: Text(
          'Invite Links',
          style: TextStyle(
            color: ZenoraThemeColors.of(context).primaryText,
            fontSize: 19,
            fontWeight: FontWeight.w600,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _creating ? null : _refreshInvites,
            icon: Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : !_canManage
              ? _buildUnavailable()
              : RefreshIndicator(
                  onRefresh: _refreshInvites,
                  child: NotificationListener<ScrollNotification>(
                    onNotification: (notification) {
                      if (notification is ScrollUpdateNotification &&
                          notification.metrics.extentAfter < 260 &&
                          _joinRequestsHasMore &&
                          !_joinRequestsLoading) {
                        _refreshJoinRequests(reset: false);
                      }
                      return false;
                    },
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                      children: [
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: ZenoraThemeColors.of(context).surface,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.link, color: ZenoraThemeColors.of(context).primaryAccent, size: 22),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Text(
                              'Invite people to this $_roomLabel with links. You can set an expiry date, limit how many times a link can be used, require admin approval, or revoke a link at any time.',
                              style: TextStyle(
                                color: ZenoraThemeColors.of(context).secondaryText,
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
                    _buildJoinRequestsSection(),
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
                          color: ZenoraThemeColors.of(context).surface,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Center(
                          child: Text(
                            'No invite links have been created yet.',
                            style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText),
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
                              : ZenoraThemeColors.of(context).secondaryText,
                          fontSize: 13,
                        ),
                      ),
                    ],
                      ],
                    ),
                  ),
                ),
    );
  }
}
