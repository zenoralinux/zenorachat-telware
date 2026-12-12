import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:telware_cross_platform/features/groups/repository/zenora_room_management_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';

import '../../../../core/constants/keys.dart';
import '../../../../core/models/chat_model.dart';
import '../../../../core/models/user_model.dart';
import '../../../../core/routes/routes.dart';
import '../../../../core/theme/palette.dart';
import '../../../../core/theme/sizes.dart';
import '../widget/member_tile_with_options.dart';
import '../../../user/view/widget/settings_option_widget.dart';
import '../../../chat/view_model/chats_view_model.dart';
import '../../../chat/view/widget/member_tile_widget.dart';

class MembersScreen extends ConsumerStatefulWidget {
  static const String route = '/members-screen';
  final ChatModel chatModel;
  const MembersScreen({super.key, required this.chatModel});

  @override
  ConsumerState<MembersScreen> createState() => _MembersScreenState();
}

class _MembersScreenState extends ConsumerState<MembersScreen> {
  late final Future<List<UserModel?>> usersInfoFuture;
  final ZenoraRoomManagementRepository _roomManagement =
      ZenoraRoomManagementRepository();

  Future<List<UserModel?>> getUsersInfo() async {
    final ChatModel chat = widget.chatModel;
    final List<UserModel?> users = [];
    for (final String userId in chat.userIds) {
      final UserModel? user =
          await ref.read(chatsViewModelProvider.notifier).getUser(userId);
      users.add(user);
    }
    return users;
  }

  @override
  void initState() {
    super.initState();
    usersInfoFuture = getUsersInfo();
  }

  Future<void> _showInviteLinks() async {
    final roomId = int.tryParse(widget.chatModel.id ?? '') ?? 0;
    if (roomId <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This room does not have a valid ID.')),
      );
      return;
    }

    final labelController = TextEditingController();
    final usageController = TextEditingController(text: '0');
    var expiresInDays = 0;
    var requiresApproval = false;
    var loading = true;
    var creating = false;
    var loadError = '';
    var createdUrl = '';
    var invites = <Map<String, dynamic>>[];
    var firstLoadStarted = false;

    Future<void> loadLinks(StateSetter setModalState, BuildContext modalContext) async {
      setModalState(() {
        loading = true;
        loadError = '';
      });
      try {
        final result = await _roomManagement.fetchInviteLinks(roomId);
        if (!mounted || !modalContext.mounted) return;
        setModalState(() {
          invites = result;
          loading = false;
        });
      } catch (error) {
        if (!mounted || !modalContext.mounted) return;
        setModalState(() {
          loading = false;
          loadError = error.toString();
        });
      }
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Palette.secondary,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setModalState) {
          if (!firstLoadStarted) {
            firstLoadStarted = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (sheetContext.mounted) loadLinks(setModalState, sheetContext);
            });
          }
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                12,
                16,
                MediaQuery.of(sheetContext).viewInsets.bottom + 16,
              ),
              child: SizedBox(
                height: MediaQuery.of(sheetContext).size.height * 0.72,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Palette.accentText.withOpacity(0.5),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Invite Links',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: labelController,
                      decoration: const InputDecoration(
                        labelText: 'Link name (optional)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            value: expiresInDays,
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
                            onChanged: (value) => setModalState(
                              () => expiresInDays = value ?? 0,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: usageController,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Uses (0 = unlimited)',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Approve new members'),
                      value: requiresApproval,
                      onChanged: (value) =>
                          setModalState(() => requiresApproval = value),
                    ),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: creating
                            ? null
                            : () async {
                                final uses =
                                    int.tryParse(usageController.text.trim()) ?? -1;
                                if (uses < 0 || uses > 100000) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Enter a valid use limit.'),
                                    ),
                                  );
                                  return;
                                }
                                setModalState(() => creating = true);
                                try {
                                  final result =
                                      await _roomManagement.createInviteLink(
                                    roomId: roomId,
                                    label: labelController.text,
                                    expiresInDays: expiresInDays,
                                    usageLimit: uses,
                                    requiresApproval: requiresApproval,
                                  );
                                  final invite = result['invite'] is Map
                                      ? Map<String, dynamic>.from(
                                          result['invite'] as Map,
                                        )
                                      : <String, dynamic>{};
                                  final token = (invite['token'] ?? '').toString();
                                  setModalState(() {
                                    createdUrl = _roomManagement.buildInviteUrl(token);
                                    creating = false;
                                  });
                                  await loadLinks(setModalState, sheetContext);
                                } catch (error) {
                                  setModalState(() => creating = false);
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text('Could not create invite link: $error'),
                                        backgroundColor: Colors.red,
                                      ),
                                    );
                                  }
                                }
                              },
                        icon: creating
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.add_link),
                        label: const Text('Create Invite Link'),
                      ),
                    ),
                    if (createdUrl.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      SelectableText(
                        createdUrl,
                        style: const TextStyle(color: Palette.primary),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: createdUrl),
                            );
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Invite link copied.')),
                              );
                            }
                          },
                          icon: const Icon(Icons.copy),
                          label: const Text('Copy new link'),
                        ),
                      ),
                    ],
                    const Divider(),
                    const Text(
                      'Existing links',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: loading
                          ? const Center(child: CircularProgressIndicator())
                          : loadError.isNotEmpty
                              ? Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(loadError, textAlign: TextAlign.center),
                                      TextButton(
                                        onPressed: () => loadLinks(setModalState, sheetContext),
                                        child: const Text('Retry'),
                                      ),
                                    ],
                                  ),
                                )
                              : invites.isEmpty
                                  ? const Center(
                                      child: Text('No invite links have been created yet.'),
                                    )
                                  : ListView.separated(
                                      itemCount: invites.length,
                                      separatorBuilder: (_, __) =>
                                          const Divider(height: 1),
                                      itemBuilder: (context, index) {
                                        final invite = invites[index];
                                        final id = int.tryParse(
                                              (invite['id'] ?? '').toString(),
                                            ) ??
                                            0;
                                        final token =
                                            (invite['token'] ?? '').toString();
                                        final url =
                                            _roomManagement.buildInviteUrl(token);
                                        final isRevoked =
                                            invite['revoked_at'] != null;
                                        final limit =
                                            int.tryParse((invite['usage_limit'] ?? '0').toString()) ?? 0;
                                        final uses =
                                            int.tryParse((invite['usage_count'] ?? '0').toString()) ?? 0;
                                        final status = isRevoked
                                            ? 'Revoked'
                                            : (limit > 0 && uses >= limit
                                                ? 'Limit reached'
                                                : (_boolInviteApproval(invite)
                                                    ? 'Approval required'
                                                    : 'Active'));
                                        return ListTile(
                                          contentPadding: EdgeInsets.zero,
                                          leading: Icon(
                                            isRevoked ? Icons.link_off : Icons.link,
                                            color: isRevoked
                                                ? Palette.accentText
                                                : Palette.primary,
                                          ),
                                          title: Text(
                                            (invite['label'] ?? '').toString().isEmpty
                                                ? (_asPrimaryInvite(invite)
                                                    ? 'Main invite link'
                                                    : 'Invite link')
                                                : invite['label'].toString(),
                                          ),
                                          subtitle: Text(
                                            status + ' · ' + uses.toString() + ' uses',
                                          ),
                                          trailing: Wrap(
                                            spacing: 0,
                                            children: [
                                              if (url.isNotEmpty)
                                                IconButton(
                                                  tooltip: 'Copy link',
                                                  onPressed: () async {
                                                    await Clipboard.setData(
                                                      ClipboardData(text: url),
                                                    );
                                                    if (mounted) {
                                                      ScaffoldMessenger.of(context)
                                                          .showSnackBar(
                                                        const SnackBar(
                                                          content: Text('Invite link copied.'),
                                                        ),
                                                      );
                                                    }
                                                  },
                                                  icon: const Icon(Icons.copy),
                                                ),
                                              if (!isRevoked)
                                                IconButton(
                                                  tooltip: 'Revoke link',
                                                  onPressed: () async {
                                                    try {
                                                      await _roomManagement.revokeInviteLink(
                                                        roomId: roomId,
                                                        inviteId: id,
                                                      );
                                                      await loadLinks(setModalState, sheetContext);
                                                    } catch (error) {
                                                      if (mounted) {
                                                        ScaffoldMessenger.of(context)
                                                            .showSnackBar(
                                                          SnackBar(
                                                            content: Text(
                                                              'Could not revoke link: $error',
                                                            ),
                                                            backgroundColor: Colors.red,
                                                          ),
                                                        );
                                                      }
                                                    }
                                                  },
                                                  icon: const Icon(
                                                    Icons.link_off,
                                                    color: Colors.red,
                                                  ),
                                                ),
                                            ],
                                          ),
                                        );
                                      },
                                    ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    labelController.dispose();
    usageController.dispose();
  }

  bool _boolInviteApproval(Map<String, dynamic> invite) =>
      invite['requires_approval'] == true ||
      invite['requires_approval'] == 1 ||
      invite['requires_approval'].toString() == '1';

  bool _asPrimaryInvite(Map<String, dynamic> invite) =>
      invite['is_primary'] == true ||
      invite['is_primary'] == 1 ||
      invite['is_primary'].toString() == '1';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Palette.secondary,
        title: const Text(
          'Members',
          style: TextStyle(
            color: Palette.primaryText,
            fontSize: Sizes.primaryText,
            fontWeight: FontWeight.w500,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.search),
            onPressed: () {
              // make the logic
              context.pop();
            },
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SettingsOptionWidget(
            onTap: () async {
              context.push(Routes.addMembersScreen, extra: widget.chatModel.id ?? '');
            },
            icon: Icons.person_add_outlined,
            iconColor: Palette.primary,
            text: "Add Member",
            color: Palette.primary,
            showDivider: true,
          ),
          SettingsOptionWidget(
            onTap: _showInviteLinks,
            icon: Icons.link,
            iconColor: Palette.primary,
            text: "Invite via Link",
            color: Palette.primary,
            showDivider: true,
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 15),
            child: Text(
              'Contacts in this group',
              style: TextStyle(fontSize: 13),
            ),
          ),
          FutureBuilder(
            future: usersInfoFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.done) {
                final List<UserModel?> users =
                    snapshot.data as List<UserModel?>;
                return Column(
                  children: [
                    for (final UserModel? user in users) ...[
                      user == null
                          ? const SizedBox.shrink()
                          : Container(
                              color: Palette.secondary,
                              child: MemberTileWithOptions(
                                showMenu: user.id != ref.read(userProvider)?.id
                                    ? true
                                    : false,
                                imagePath: user.photo,
                                text:
                                    '${user.screenFirstName} ${user.screenLastName}',
                                subtext: user.status,
                                showDivider: false,
                                onTap: () {
                                  context.push(
                                    Routes.userProfile,
                                    extra: <String, dynamic>{
                                      'userId': user.id,
                                      'presenceRoomId':
                                          int.tryParse(widget.chatModel.id ?? '') ?? 0,
                                    },
                                  );
                                },
                                userId: user.id ?? '',
                                chatId: widget.chatModel.id ?? "", context: context,
                              ),
                            ),
                    ],
                  ],
                );
              } else if (snapshot.hasError) {
                return Center(child: Text('Error: ${snapshot.error}'));
              } else {
                return const Center(child: CircularProgressIndicator());
              }
            },
          ),
        ],
      ),
    );
  }
}
