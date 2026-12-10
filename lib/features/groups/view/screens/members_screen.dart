import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_profile_repository.dart';
import '../../repository/zenora_room_repository.dart';

import '../../../../core/constants/keys.dart';
import '../../../../core/models/chat_model.dart';
import '../../../../core/models/user_model.dart';
import '../../../../core/routes/routes.dart';
import '../../../../core/theme/palette.dart';
import '../../../../core/theme/sizes.dart';
import '../widget/member_tile_with_options.dart';
import '../../../user/view/widget/settings_option_widget.dart';

class MembersScreen extends ConsumerStatefulWidget {
  static const String route = '/members-screen';
  final ChatModel chatModel;
  const MembersScreen({super.key, required this.chatModel});

  @override
  ConsumerState<MembersScreen> createState() => _MembersScreenState();
}

class _MembersScreenState extends ConsumerState<MembersScreen> {
  late Future<List<UserModel?>> usersInfoFuture;
  final ZenoraProfileRepository _profileRepository = ZenoraProfileRepository.instance;
  final ZenoraRoomRepository _roomRepository = ZenoraRoomRepository.instance;

  Future<List<UserModel?>> getUsersInfo() async {
    final roomId = int.tryParse(widget.chatModel.id ?? '') ?? 0;
    final members = await _profileRepository.fetchRoomMemberModels(
      roomId: roomId,
      limit: 80,
    );
    return members.cast<UserModel?>();
  }

  void _reloadMembers() {
    if (!mounted) return;
    setState(() {
      usersInfoFuture = getUsersInfo();
    });
  }

  @override
  void initState() {
    super.initState();
    usersInfoFuture = getUsersInfo();
  }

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
            onTap: () async {
              final roomId = int.tryParse(widget.chatModel.id ?? '') ?? 0;
              try {
                final payload = await _roomRepository.fetchInvites(roomId);
                final invites = payload['invites'] is List
                    ? (payload['invites'] as List)
                        .whereType<Map>()
                        .map((item) => Map<String, dynamic>.from(item))
                        .toList()
                    : <Map<String, dynamic>>[];
                final reusable = invites.firstWhere(
                  (invite) => (invite['token'] ?? '').toString().isNotEmpty,
                  orElse: () => <String, dynamic>{},
                );

                Map<String, dynamic> invite = reusable;
                if (invite.isEmpty) {
                  if (!mounted) return;
                  final createNew = await showDialog<bool>(
                    context: context,
                    builder: (dialogContext) => AlertDialog(
                      title: const Text('Create invite link?'),
                      content: const Text(
                        'No copyable active invite link is available. Create a new link for this room?',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(dialogContext, false),
                          child: const Text('Cancel'),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(dialogContext, true),
                          child: const Text('Create'),
                        ),
                      ],
                    ),
                  );
                  if (createNew != true) return;
                  final created = await _roomRepository.createInvite(
                    roomId: roomId,
                    label: 'Telware invite',
                  );
                  invite = created['invite'] is Map
                      ? Map<String, dynamic>.from(created['invite'] as Map)
                      : <String, dynamic>{};
                }

                final token = (invite['token'] ?? '').toString().trim();
                if (token.isEmpty) {
                  throw const ZenoraApiException(
                    'The server did not return a recoverable invite token. Check the Zenora app_key configuration.',
                    503,
                  );
                }
                final base = Uri.parse(ZenoraApiClient.instance.webBaseUrl);
                final inviteUrl = base.replace(
                  queryParameters: <String, String>{'joinchat': token},
                ).toString();
                await Clipboard.setData(ClipboardData(text: inviteUrl));
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Invite link copied')),
                );
              } catch (error) {
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Could not create invite link: $error')),
                );
              }
            },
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
              if (snapshot.hasError) {
                return Center(child: Text('Error: ${snapshot.error}'));
              } else if (snapshot.connectionState == ConnectionState.done) {
                final List<UserModel?> users =
                    (snapshot.data as List<UserModel?>?) ?? <UserModel?>[];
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
                                imageMemory: user.photoBytes,
                                onMutation: _reloadMembers,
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
