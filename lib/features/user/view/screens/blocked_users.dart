import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/theme/dimensions.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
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
  final Map<int, GlobalKey> _rowKeys = <int, GlobalKey>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(blockedUsersViewModelProvider.notifier).load();
    });
  }

  GlobalKey _keyFor(int id) => _rowKeys.putIfAbsent(id, () => GlobalKey());

  Future<void> _showUnblockMenu(GlobalKey rowKey, int userId) async {
    final rowContext = rowKey.currentContext;
    final renderObject = rowContext?.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return;
    final offset = renderObject.localToGlobal(Offset.zero);
    final size = renderObject.size;

    final selected = await showMenu<int>(
      context: context,
      color: Palette.quaternary,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      elevation: 0,
      position: RelativeRect.fromLTRB(
        offset.dx,
        offset.dy + size.height / 2,
        offset.dx + size.width,
        0,
      ),
      items: const [
        PopupMenuItem<int>(value: 1, child: Text('Unblock user')),
      ],
    );
    if (selected == 1) await _unblock(userId);
  }

  Future<void> _unblock(int userId) async {
    try {
      await ref.read(blockedUsersViewModelProvider.notifier).unblockUser(userId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('User unblocked.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not unblock user: $error')),
      );
    }
  }

  List<Map<String, dynamic>> _options(List users) {
    return users.map((dynamic user) {
      final int id = user.id as int;
      final rowKey = _keyFor(id);
      return <String, dynamic>{
        'text': user.title as String,
        'subtext': user.handle as String,
        'imageMemory': user.avatarBytes,
        'avatar': user.avatarBytes == null ? true : null,
        'imageWidth': 48.0,
        'imageHeight': 48.0,
        'fontSize': 17.0,
        'fontWeight': FontWeight.w500,
        'subtextFontSize': 13.0,
        'color': Palette.primaryText,
        'subtextColor': Palette.accentText,
        'tileKey': rowKey,
        'onTap': () => context.push(
          Routes.userProfile,
          extra: <String, String>{'userId': id.toString()},
        ),
        'onLongPress': () => _showUnblockMenu(rowKey, id),
        'trailingIcon': Icons.more_vert_rounded,
        'trailingColor': Palette.accentText,
        'trailingIconAction': () => _showUnblockMenu(rowKey, id),
      };
    }).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final asyncUsers = ref.watch(blockedUsersViewModelProvider);
    final users = asyncUsers.asData?.value ?? const <dynamic>[];
    final topOptions = <Map<String, dynamic>>[
      <String, dynamic>{
        'imagePath': 'assets/imgs/invite.png',
        'imageHeight': 16.0,
        'imageWidth': 16.0,
        'imageRadius': 0.0,
        'color': Palette.primary,
        'fontSize': 15.5,
        'text': 'Block user',
        'onTap': () async {
          await context.push(Routes.blockUser);
          if (mounted) {
            await ref.read(blockedUsersViewModelProvider.notifier).load();
          }
        },
      },
    ];
    final options = _options(users);
    final count = users.length;

    return Scaffold(
      appBar: const ToolbarWidget(title: 'Blocked Users'),
      body: RefreshIndicator(
        onRefresh: () => ref.read(blockedUsersViewModelProvider.notifier).load(),
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Column(
            children: [
              SettingsSection(
                padding: const EdgeInsets.fromLTRB(25, 12, 9, 7),
                trailingFontSize: 13,
                trailingLineHeight: 1.2,
                settingsOptions: topOptions,
                trailing: "Blocked users can't send you messages or add you to groups. They will not see your profile photos, stories, online and last seen status.",
              ),
              const SizedBox(height: Dimensions.sectionGaps),
              SettingsSection(
                title: count == 1 ? '1 blocked user' : '$count blocked users',
                titleFontSize: 15,
                settingsOptions: options,
              ),
              asyncUsers.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (error, stack) => Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      const Text('Could not load blocked users.'),
                      TextButton(
                        onPressed: () => ref.read(blockedUsersViewModelProvider.notifier).load(),
                        child: const Text('Try again'),
                      ),
                    ],
                  ),
                ),
                data: (items) => items.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.fromLTRB(20, 12, 20, 30),
                        child: Text('No blocked users', style: TextStyle(color: Palette.accentText)),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
