import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';
import 'package:telware_cross_platform/features/chat/view_model/chats_view_model.dart';
import 'package:telware_cross_platform/features/chat/view_model/chatting_controller.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_controller.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_transition.dart';
import 'package:telware_cross_platform/core/theme/sizes.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/features/user/view/screens/user_profile_screen.dart';

class AppDrawer extends ConsumerWidget {
  const AppDrawer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeColors = ZenoraThemeColors.of(context);
    final themeToggleKey = GlobalKey();

    return Drawer(
      elevation: 20,
      backgroundColor: themeColors.drawerBackground,
      child: ListView(
        padding: EdgeInsets.zero,
        children: <Widget>[
          _header(context, ref, themeToggleKey),
          _drawerItems(context, ref),
        ],
      ),
    );
  }

  Widget _header(BuildContext context, WidgetRef ref, GlobalKey themeToggleKey) {
    final themeColors = ZenoraThemeColors.of(context);
    final user = ref.watch(userProvider);
    final userImageBytes = user?.photoBytes;
    return Container(
      // margin: EdgeInsets.zero,
      padding: EdgeInsets.only(
          top: 12 + MediaQuery.of(context).padding.top,
          right: 12,
          left: 18,
          bottom: 8),
      color: themeColors.drawerHeaderBackground,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              CircleAvatar(
                minRadius: 34,
                backgroundImage:
                    userImageBytes != null ? MemoryImage(userImageBytes) : null,
                backgroundColor:
                    userImageBytes == null ? themeColors.incomingReplyAccent : null,
                child: userImageBytes == null
                    ? Text(
                        getInitials('${user!.screenFirstName} ${user.screenLastName}'),
                        style: TextStyle(
                          fontWeight: FontWeight.w500,
                          color: themeColors.drawerText,
                        ),
                      )
                    : null,
              ),
              const SizedBox(height: 18),
              // todo: take real user name and number
              Text(
                '${user!.screenFirstName} ${user.screenLastName}',
                style: TextStyle(
                    color: themeColors.drawerText, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 2),
              Text(
                user.phone ,
                style: TextStyle(
                    color: themeColors.drawerSecondaryText, fontSize: Sizes.infoText),
              ),
            ],
          ),
          Column(
            mainAxisAlignment: MainAxisAlignment.start,
            children: <Widget>[
              IconButton(
                key: themeToggleKey,
                tooltip: Theme.of(context).brightness == Brightness.light
                    ? 'Switch to Dark Mode'
                    : 'Switch to Light Mode',
                onPressed: () {
                  final renderObject =
                      themeToggleKey.currentContext?.findRenderObject();
                  if (renderObject is RenderBox) {
                    final globalPosition = renderObject.localToGlobal(
                      renderObject.size.center(Offset.zero),
                    );
                    final transition =
                        ZenoraThemeTransitionScope.maybeOf(context);
                    if (transition != null) {
                      unawaited(transition.toggleFrom(globalPosition));
                    } else {
                      unawaited(
                        ref.read(zenoraThemeModeProvider.notifier).toggle(),
                      );
                    }
                  }
                },
                icon: Icon(
                  Theme.of(context).brightness == Brightness.light
                      ? Icons.dark_mode_rounded
                      : Icons.light_mode_rounded,
                  color: themeColors.drawerIcon,
                ),
              )
            ],
          ),
        ],
      ),
    );
  }

  Widget _drawerItems(BuildContext context, WidgetRef ref) {
    return Wrap(
      children: <Widget>[
        // todo(ahmed): add routes to the drawer items when available
        _drawerItem(context, Icons.account_circle_outlined, 'My Profile',
            verticalPadding: 5, route: UserProfileScreen.route),
        Divider(thickness: 0.3, color: Theme.of(context).dividerColor, height: 0),
        _drawerItem(context, Icons.people_alt_outlined, 'New Group', route: Routes.createGroupScreen),
        _drawerItem(context, Icons.campaign, 'New Channel', route: Routes.createChannel),
        _drawerItem(context, Icons.person_outline_rounded, 'Contacts', route: Routes.contactsScreen),
        _drawerItem(context, Icons.call_outlined, 'Calls'),
        _drawerItem(context, Icons.bookmark_outline_rounded, 'Saved Messages',
            onTap: () async {
              try {
                final selectedSavedChat = await ref
                    .read(chattingControllerProvider)
                    .ensureSavedMessagesChat();
                if (!context.mounted) return;
                context.pop();
                if (selectedSavedChat == null ||
                    (selectedSavedChat.id?.trim().isEmpty ?? true)) {
                  showToastMessage('Saved Messages is not available right now.');
                  return;
                }
                context.push(Routes.chatScreen, extra: selectedSavedChat);
              } catch (error) {
                debugPrint('Could not open Zenora Saved Messages: $error');
                if (!context.mounted) return;
                context.pop();
                showToastMessage('Could not open Saved Messages. Please try again.');
              }
            }),
        _drawerItem(context, Icons.settings_outlined, 'Settings',
            route: Routes.settings),
        const Divider(thickness: 0.3, color: Palette.black, height: 0),
        _drawerItem(context, Icons.person_add_outlined, 'Invite Friends'),
        _drawerItem(context, Icons.info_outlined, 'Zenora chat Features'),
      ],
    );
  }

  Widget _drawerItem(BuildContext context, IconData icon, String title,
      {double verticalPadding = 0, String? route, VoidCallback? onTap}) {
    final themeColors = ZenoraThemeColors.of(context);
    return ListTile(
      contentPadding:
          EdgeInsets.symmetric(vertical: verticalPadding, horizontal: 19),
      leading: Icon(icon, size: 28, color: themeColors.drawerIcon),
      title: Row(
        children: [
          const SizedBox(width: 10),
          Text(
            title,
            style: TextStyle(
              color: themeColors.drawerText,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
      onTap: onTap ?? () {
        if (route != null) {
          context.pop();
          context.push(route);
        } else {
          showToastMessage('Coming Soon...');
        }
      },
    );
  }
}
