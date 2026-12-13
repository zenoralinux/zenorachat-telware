import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';

import '../../../../core/models/chat_model.dart';
import '../../../../core/routes/routes.dart';
import '../../../../core/theme/palette.dart';
import '../../../../core/theme/sizes.dart';
import '../../../user/repository/zenora_profile_repository.dart';
import '../../../user/view/widget/settings_option_widget.dart';
import '../widget/member_tile_with_options.dart';

class MembersScreen extends ConsumerStatefulWidget {
  static const String route = '/members-screen';
  final ChatModel chatModel;

  const MembersScreen({super.key, required this.chatModel});

  @override
  ConsumerState<MembersScreen> createState() => _MembersScreenState();
}

class _MembersScreenState extends ConsumerState<MembersScreen> {
  final ZenoraProfileRepository _profileRepository =
      ZenoraProfileRepository.instance;
  late Future<List<Map<String, dynamic>>> _membersFuture;

  int get _roomId => int.tryParse(widget.chatModel.id ?? '') ?? 0;

  bool _asBool(dynamic value) =>
      value == true || value == 1 || value.toString() == '1';

  @override
  void initState() {
    super.initState();
    _membersFuture = _loadRoomMembers();
  }

  Future<List<Map<String, dynamic>>> _loadRoomMembers() async {
    if (_roomId <= 0) return <Map<String, dynamic>>[];

    final members = <Map<String, dynamic>>[];
    Map<String, dynamic>? cursor;

    // Load every keyset page from the Zenora API. Regular channel members
    // retain the participants.php fallback enforced by the repository.
    for (var page = 0; page < 100; page++) {
      final result = await _profileRepository.fetchRoomMembersPage(
        roomId: _roomId,
        cursor: cursor,
        limit: 80,
      );
      final rawItems = result['items'];
      if (rawItems is List) {
        for (final item in rawItems) {
          if (item is Map) members.add(Map<String, dynamic>.from(item));
        }
      }
      final next = result['next_cursor'];
      if (!_asBool(result['has_more']) || next is! Map || next.isEmpty) {
        break;
      }
      cursor = Map<String, dynamic>.from(next);
    }
    return members;
  }

  void _openInviteLinks() {
    context.push(Routes.inviteLinksScreen, extra: widget.chatModel);
  }

  @override
  Widget build(BuildContext context) {
    final currentUserId = ref.read(userProvider)?.id ?? '';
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
              // Preserve the existing Members search action behavior.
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
              await context.push(
                Routes.addMembersScreen,
                extra: widget.chatModel.id ?? '',
              );
              if (mounted) {
                setState(() => _membersFuture = _loadRoomMembers());
              }
            },
            icon: Icons.person_add_outlined,
            iconColor: Palette.primary,
            text: 'Add Member',
            color: Palette.primary,
            showDivider: true,
          ),
          SettingsOptionWidget(
            onTap: _openInviteLinks,
            icon: Icons.link,
            iconColor: Palette.primary,
            text: 'Invite via Link',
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
          Expanded(
            child: FutureBuilder<List<Map<String, dynamic>>>(
              future: _membersFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                    child: TextButton.icon(
                      onPressed: () {
                        setState(() => _membersFuture = _loadRoomMembers());
                      },
                      icon: const Icon(Icons.refresh),
                      label: Text('Could not load members: ${snapshot.error}'),
                    ),
                  );
                }
                final members =
                    snapshot.data ?? const <Map<String, dynamic>>[];
                if (members.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.all(20),
                    child: Center(child: Text('No members to display.')),
                  );
                }
                // The roster is scrollable without changing the existing
                // MemberTile layout or menu behavior.
                return ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    for (final member in members)
                      Builder(
                        builder: (tileContext) {
                          final userId = (member['id'] ?? '').toString();
                          final displayName =
                              (member['display_name'] ?? '').toString().trim();
                          final username =
                              (member['username'] ?? '').toString().trim();
                          final title = displayName.isNotEmpty
                              ? displayName
                              : username.isNotEmpty
                                  ? username
                                  : 'ZenoraChat user';
                          final avatar = (member['avatar_path'] ??
                                  member['avatar_url'] ??
                                  '')
                              .toString()
                              .trim();
                          final presence =
                              _profileRepository.presenceLabel(member);
                          return Container(
                            color: Palette.secondary,
                            child: MemberTileWithOptions(
                              showMenu: userId.isNotEmpty &&
                                  userId != currentUserId,
                              imagePath: avatar.isEmpty ? null : avatar,
                              authenticatedImage: avatar.isNotEmpty,
                              text: title,
                              subtext: presence,
                              showDivider: false,
                              onTap: userId.isEmpty
                                  ? null
                                  : () {
                                      context.push(
                                        Routes.userProfile,
                                        extra: <String, dynamic>{
                                          'userId': userId,
                                          'presenceRoomId': _roomId,
                                        },
                                      );
                                    },
                              userId: userId,
                              chatId: widget.chatModel.id ?? '',
                              context: tileContext,
                            ),
                          );
                        },
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
