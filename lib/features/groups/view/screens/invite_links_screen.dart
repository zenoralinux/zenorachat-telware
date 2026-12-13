import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/groups/repository/zenora_room_management_repository.dart';

class InviteLinksScreen extends StatefulWidget {
  static const String route = '/invite-links';

  final ChatModel chatModel;

  const InviteLinksScreen({super.key, required this.chatModel});

  @override
  State<InviteLinksScreen> createState() => _InviteLinksScreenState();
}

class _InviteLinksScreenState extends State<InviteLinksScreen> {
  final ZenoraRoomManagementRepository _repository =
      ZenoraRoomManagementRepository();
  final TextEditingController _labelController = TextEditingController();
  final TextEditingController _usageController =
      TextEditingController(text: '0');

  bool _loading = true;
  bool _creating = false;
  bool _saving = false;
  String? _loadError;
  String _visibility = 'private';
  String _publicUsername = '';
  List<Map<String, dynamic>> _invites = <Map<String, dynamic>>[];
  int _expiresInDays = 0;
  bool _requiresApproval = false;

  int get _roomId => int.tryParse(widget.chatModel.id ?? '') ?? 0;
  bool get _isPublic => _visibility == 'public';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _labelController.dispose();
    _usageController.dispose();
    super.dispose();
  }

  bool _asBool(dynamic value) =>
      value == true || value == 1 || value.toString() == '1';

  Future<void> _load() async {
    if (_roomId <= 0) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = 'ROOM_ID_REQUIRED';
        });
      }
      return;
    }
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final results = await Future.wait<dynamic>([
        _repository.fetchRoomProfile(_roomId),
        _repository.fetchInviteLinks(_roomId),
      ]);
      if (!mounted) return;
      final room = results[0] as Map<String, dynamic>;
      setState(() {
        _visibility =
            (room['visibility'] ?? 'private').toString().toLowerCase() ==
                    'public'
                ? 'public'
                : 'private';
        _publicUsername = (room['chat_id'] ?? '').toString().trim();
        _invites = results[1] as List<Map<String, dynamic>>;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = error.toString();
      });
    }
  }

  String _inviteUrl(Map<String, dynamic> invite) {
    final token = (invite['token'] ?? '').toString().trim();
    return token.isEmpty ? '' : _repository.buildInviteUrl(token);
  }

  bool _isExpired(Map<String, dynamic> invite) {
    final raw = (invite['expires_at'] ?? '').toString().trim();
    if (raw.isEmpty) return false;
    final expiry = DateTime.tryParse(raw);
    return expiry == null || !expiry.isAfter(DateTime.now());
  }

  bool _limitReached(Map<String, dynamic> invite) {
    final limit = int.tryParse((invite['usage_limit'] ?? '0').toString()) ?? 0;
    final used = int.tryParse((invite['usage_count'] ?? '0').toString()) ?? 0;
    return limit > 0 && used >= limit;
  }

  String _inviteStatus(Map<String, dynamic> invite) {
    if (_isExpired(invite)) return 'Expired';
    if (_limitReached(invite)) return 'Limit reached';
    final permanent = invite['expires_at'] == null &&
        invite['usage_limit'] == null &&
        _asBool(invite['is_primary']);
    if (permanent) return 'Permanent';
    return _asBool(invite['requires_approval'])
        ? 'Approval required'
        : 'Active';
  }

  String _usageLabel(Map<String, dynamic> invite) {
    final used = int.tryParse((invite['usage_count'] ?? '0').toString()) ?? 0;
    return used == 0 ? 'No one joined' : '$used joined';
  }

  Future<void> _copyText(String text, String successMessage) async {
    if (text.trim().isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(successMessage)),
    );
  }

  Future<void> _shareText(String text) async {
    if (text.trim().isEmpty) return;
    await Share.share(text);
  }

  Future<void> _createInvite() async {
    final uses = int.tryParse(_usageController.text.trim());
    if (uses == null || uses < 0 || uses > 100000) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid use limit.')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await _repository.createInviteLink(
        roomId: _roomId,
        label: _labelController.text.trim(),
        expiresInDays: _expiresInDays,
        usageLimit: uses,
        requiresApproval: _requiresApproval,
      );
      if (!mounted) return;
      setState(() {
        _creating = false;
        _saving = false;
        _labelController.clear();
        _usageController.text = '0';
        _expiresInDays = 0;
        _requiresApproval = false;
      });
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invite link created.')),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not create invite link: $error'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _revokeInvite(Map<String, dynamic> invite) async {
    final inviteId = int.tryParse((invite['id'] ?? '').toString()) ?? 0;
    if (inviteId <= 0) return;
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Palette.secondary,
        title: const Text('Revoke invite link?'),
        content: const Text(
          'Anyone using this link will no longer be able to join with it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Revoke', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    try {
      await _repository.revokeInviteLink(roomId: _roomId, inviteId: inviteId);
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not revoke invite link: $error'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Widget _sectionCard({required Widget child}) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Palette.secondary,
        borderRadius: BorderRadius.circular(20),
      ),
      child: child,
    );
  }

  Widget _buildPublicLinkCard() {
    final handle = '@$_publicUsername';
    return _sectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Public link',
            style: TextStyle(
              color: Palette.primary,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
            decoration: BoxDecoration(
              color: Palette.background,
              borderRadius: BorderRadius.circular(28),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    handle,
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(fontSize: 17),
                  ),
                ),
                IconButton(
                  tooltip: 'Copy public username',
                  onPressed: () => _copyText(
                    handle,
                    'Public username copied.',
                  ),
                  icon: const Icon(Icons.more_vert),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _copyText(
                    handle,
                    'Public username copied.',
                  ),
                  icon: const Icon(Icons.copy),
                  label: const Text('Copy'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _shareText(handle),
                  icon: const Icon(Icons.share),
                  label: const Text('Share'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Anyone on ZenoraChat can find this public group or channel by its username.',
            style: TextStyle(
              color: Palette.accentText.withOpacity(0.9),
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPrivateInfoCard() {
    return _sectionCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.lock_outline, color: Palette.accentText, size: 25),
          const SizedBox(width: 12),
          const Expanded(
            child: Text(
              'Private rooms can only be joined through an invite link or an invitation from a member who has permission to add people.',
              style: TextStyle(color: Palette.accentText, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInviteRow(Map<String, dynamic> invite, int index) {
    final url = _inviteUrl(invite);
    final status = _inviteStatus(invite);
    final expired = _isExpired(invite) || _limitReached(invite);
    final isPermanent = status == 'Permanent';
    final label = (invite['label'] ?? '').toString().trim();
    final title = label.isNotEmpty
        ? label
        : _asBool(invite['is_primary'])
            ? 'Main invite link'
            : 'Invite link';
    final color = expired
        ? Colors.redAccent
        : isPermanent
            ? Colors.green
            : Palette.primary;

    return Column(
      children: [
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 10),
          leading: CircleAvatar(
            backgroundColor: color,
            child: Icon(
              expired ? Icons.link_off : Icons.link,
              color: Colors.white,
            ),
          ),
          title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (url.isNotEmpty)
                Text(
                  url,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textDirection: TextDirection.ltr,
                ),
              const SizedBox(height: 3),
              Text(
                '${_usageLabel(invite)}  •  $status',
                style: TextStyle(
                  color: expired ? Colors.redAccent : Palette.accentText,
                  fontSize: 12,
                ),
              ),
              if (_asBool(invite['requires_approval']))
                const Text(
                  'New members require approval',
                  style: TextStyle(fontSize: 11, color: Palette.accentText),
                ),
            ],
          ),
          trailing: PopupMenuButton<String>(
            onSelected: (action) {
              if (action == 'copy') _copyText(url, 'Invite link copied.');
              if (action == 'share') _shareText(url);
              if (action == 'revoke') _revokeInvite(invite);
            },
            itemBuilder: (context) => [
              if (url.isNotEmpty)
                const PopupMenuItem(
                  value: 'copy',
                  child: Text('Copy link'),
                ),
              if (url.isNotEmpty)
                const PopupMenuItem(
                  value: 'share',
                  child: Text('Share link'),
                ),
              if (!expired)
                const PopupMenuItem(
                  value: 'revoke',
                  child: Text('Revoke link'),
                ),
            ],
          ),
        ),
        if (index != _invites.length - 1)
          const Divider(height: 1, indent: 64),
      ],
    );
  }

  Widget _buildCreateForm() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _sectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Create an invite link',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _labelController,
                maxLength: 80,
                decoration: const InputDecoration(
                  labelText: 'Link name (optional)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                value: _expiresInDays,
                decoration: const InputDecoration(
                  labelText: 'Expires in',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 0, child: Text('Never')),
                  DropdownMenuItem(value: 1, child: Text('1 day')),
                  DropdownMenuItem(value: 7, child: Text('1 week')),
                  DropdownMenuItem(value: 30, child: Text('1 month')),
                  DropdownMenuItem(value: 365, child: Text('1 year')),
                ],
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _expiresInDays = value ?? 0),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _usageController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Uses (0 = unlimited)',
                  border: OutlineInputBorder(),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Approve new members'),
                value: _requiresApproval,
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _requiresApproval = value),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: _saving ? null : _createInvite,
          child: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Create Link'),
        ),
      ],
    );
  }

  Widget _buildList() {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          const SizedBox(height: 28),
          Center(
            child: Container(
              width: 116,
              height: 116,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Palette.primary.withOpacity(0.14),
              ),
              child: const Icon(
                Icons.link_rounded,
                size: 62,
                color: Palette.primary,
              ),
            ),
          ),
          const SizedBox(height: 20),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 36),
            child: Text(
              _isPublic
                  ? 'Anyone on ZenoraChat can find and join your room by its public username.'
                  : 'Only people with an invite link or an invitation can join this private room.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Palette.accentText,
                fontSize: 14,
              ),
            ),
          ),
          const SizedBox(height: 20),
          if (_isPublic && _publicUsername.isNotEmpty)
            _buildPublicLinkCard()
          else
            _buildPrivateInfoCard(),
          _sectionCard(
            child: InkWell(
              onTap: () => setState(() => _creating = true),
              child: const Row(
                children: [
                  CircleAvatar(
                    radius: 16,
                    backgroundColor: Palette.primary,
                    child: Icon(Icons.add, color: Colors.white, size: 20),
                  ),
                  SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      'Create a New Link',
                      style: TextStyle(
                        color: Palette.primary,
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  Icon(Icons.chevron_right, color: Palette.accentText),
                ],
              ),
            ),
          ),
          _sectionCard(
            child: _invites.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 22),
                    child: Center(
                      child: Text(
                        'No invite links have been created yet.',
                        style: TextStyle(color: Palette.accentText),
                      ),
                    ),
                  )
                : Column(
                    children: [
                      for (var i = 0; i < _invites.length; i++)
                        _buildInviteRow(_invites[i], i),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Palette.background,
      appBar: AppBar(
        backgroundColor: Palette.background,
        title: Text(_creating ? 'Create Invite Link' : 'Invite Links'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            if (_creating) {
              setState(() => _creating = false);
            } else {
              context.pop();
            }
          },
        ),
        actions: [
          if (_creating)
            IconButton(
              tooltip: 'Create',
              onPressed: _saving ? null : _createInvite,
              icon: const Icon(Icons.check),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.link_off, size: 36),
                        const SizedBox(height: 12),
                        Text(_loadError!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: _load,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                )
              : _creating
                  ? _buildCreateForm()
                  : _buildList(),
    );
  }
}
