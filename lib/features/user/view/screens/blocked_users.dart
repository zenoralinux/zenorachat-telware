import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/theme/dimensions.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_section.dart';
import 'package:telware_cross_platform/features/user/view/widget/toolbar_widget.dart';
import 'package:telware_cross_platform/features/user/view_model/blocked_users_view_model.dart';

class BlockedUsersScreen extends ConsumerStatefulWidget {
  static const String route = '/blocked-users';

  const BlockedUsersScreen({super.key});

  @override
  ConsumerState<BlockedUsersScreen> createState() => _BlockedUsersScreenState();
}

class _BlockedUsersScreenState extends ConsumerState<BlockedUsersScreen> {
  late final List<Map<String, dynamic>> _fixedSections;

  @override
  void initState() {
    super.initState();
    _fixedSections = [
      {
        'trailingFontSize': 13.0,
        'padding': const EdgeInsets.fromLTRB(25, 12, 9, 7),
        'lineHeight': 1.2,
        'options': <Map<String, dynamic>>[
          {
            'imagePath': 'assets/imgs/invite.png',
            'imageHeight': 16.0,
            'imageWidth': 16.0,
            'imageRadius': 0.0,
            'color': ZenoraThemeColors.of(context).primaryAccent,
            'fontSize': 15.5,
            'text': 'Block user',
            'routes': Routes.blockUser,
            'tileKey': GlobalKeyCategoryManager.addKey('goToBlockUserScreenButton'),
          }
        ],
        'trailing':
            "Blocked users can't send you messages or add you to groups. They will not see your profile photos, stories, online and last seen status."
      },
    ];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(blockedUsersViewModelProvider.notifier).refresh();
    });
  }

  void _showUnblockMenu(
    GlobalKey anchorKey,
    GlobalKey menuKey, {
    required String userId,
  }) {
    final renderObject = anchorKey.currentContext?.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return;

    final position = renderObject.localToGlobal(Offset.zero);
    final size = renderObject.size;
    showMenu<int>(
      context: context,
      color: ZenoraThemeColors.of(context).divider,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      menuPadding: EdgeInsets.zero,
      elevation: 0,
      position: RelativeRect.fromLTRB(
        position.dx,
        position.dy + size.height,
        position.dx + size.width,
        0,
      ),
      items: <PopupMenuEntry<int>>[
        PopupMenuItem<int>(
          key: menuKey,
          value: 0,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.person_remove_alt_1, size: 18),
              SizedBox(width: 10),
              Text('Unblock user'),
            ],
          ),
        ),
      ],
    ).then((result) async {
      if (result != 0 || !mounted) return;
      try {
        await ref.read(blockedUsersViewModelProvider.notifier)
            .unblockUser(userId);
        if (mounted) showToastMessage('User unblocked');
      } catch (error) {
        if (mounted) showToastMessage('Could not unblock user: $error');
      }
    });
  }

  List<Map<String, dynamic>> _blockedUserOptions(List<UserModel> users) {
    return users.map((user) {
      final fullName =
          '${user.screenFirstName} ${user.screenLastName}'.trim();
      final displayName = fullName.isEmpty || fullName == 'No Name'
          ? user.username
          : fullName;
      final tileKey = GlobalKey();
      final menuKey = GlobalKey();
      final userId = user.id ?? '';

      return <String, dynamic>{
        'text': displayName.isEmpty ? 'ZenoraChat user' : displayName,
        'imageMemory': user.photoBytes,
        'avatar': true,
        'imageWidth': 47.0,
        'imageHeight': 47.0,
        'subtext': user.username.isEmpty ? '' : '@${user.username}',
        'userId': userId,
        'tileKey': tileKey,
        'iconKey': tileKey,
        'color': ZenoraThemeColors.of(context).primaryText,
        'fontSize': 18.0,
        'subtextFontSize': 14.0,
        'fontWeight': FontWeight.w500,
        'trailingIcon': Icons.more_vert_rounded,
        'trailingColor': ZenoraThemeColors.of(context).secondaryText,
        'trailingIconAction': () => _showUnblockMenu(
          tileKey,
          menuKey,
          userId: userId,
        ),
        'onLongPress': () => _showUnblockMenu(
          tileKey,
          menuKey,
          userId: userId,
        ),
        'onTap': () {
          if (userId.isNotEmpty) {
            context.push(Routes.userProfile, extra: user);
          }
        },
      };
    }).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final blockedState = ref.watch(blockedUsersViewModelProvider);
    final users = blockedState.valueOrNull ?? <UserModel>[];
    final options = blockedState.isLoading && users.isEmpty
        ? <Map<String, dynamic>>[
            {'text': 'Loading blocked users...', 'fontSize': 14.0}
          ]
        : blockedState.hasError
            ? <Map<String, dynamic>>[
                {
                  'text': 'Could not load blocked users. Tap to retry.',
                  'fontSize': 14.0,
                  'onTap': () => ref
                      .read(blockedUsersViewModelProvider.notifier)
                      .refresh(),
                }
              ]
            : _blockedUserOptions(users);

    final sections = <Map<String, dynamic>>[
      ..._fixedSections,
      {
        'title': users.length == 1
            ? '1 blocked user'
            : '${users.length} blocked users',
        'titleFontSize': 15.0,
        'options': options,
      },
    ];

    return Scaffold(
      appBar: const ToolbarWidget(title: 'Blocked Users'),
      body: SingleChildScrollView(
        child: Column(
          children: [
            ...List.generate(sections.length, (index) {
              final section = sections[index];
              return Column(
                children: [
                  SettingsSection(
                    titleFontSize: section['titleFontSize'],
                    title: section['title'] ?? '',
                    padding: section['padding'],
                    trailingFontSize: section['trailingFontSize'],
                    trailingLineHeight: section['lineHeight'],
                    settingsOptions:
                        section['options'] as List<Map<String, dynamic>>,
                    trailing: section['trailing'] ?? '',
                  ),
                  SizedBox(height: Dimensions.sectionGaps),
                ],
              );
            }),
          ],
        ),
      ),
    );
  }
}
