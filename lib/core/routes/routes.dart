import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'telegram_swipe_page.dart';
import 'zenora_route_observer.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/core/feature_flags.dart';

import 'package:telware_cross_platform/core/view/screen/splash_screen.dart';
import 'package:telware_cross_platform/features/auth/view/screens/change_number_form_screen.dart';
import 'package:telware_cross_platform/features/auth/view/screens/log_in_screen.dart';
import 'package:telware_cross_platform/features/auth/view/screens/sign_up_screen.dart';
import 'package:telware_cross_platform/features/auth/view/screens/social_auth_loading_screen.dart';
import 'package:telware_cross_platform/features/auth/view/screens/verification_screen.dart';
import 'package:telware_cross_platform/features/auth/view_model/auth_view_model.dart';
import 'package:telware_cross_platform/features/chat/view/screens/call_screen.dart';
import 'package:telware_cross_platform/features/chat/view/screens/caption_screen.dart';
import 'package:telware_cross_platform/features/chat/view/screens/chat_info_screen.dart';
import 'package:telware_cross_platform/features/chat/view/screens/chat_screen.dart';
import 'package:telware_cross_platform/features/chat/view/screens/create_chat_screen.dart';
import 'package:telware_cross_platform/features/chat/view/screens/thread_screen.dart';
import 'package:telware_cross_platform/features/contacts/view/screens/contacts_screen.dart';
import 'package:telware_cross_platform/features/contacts/view/screens/add_contact_screen.dart';
import 'package:telware_cross_platform/features/groups/view/screens/channel_setting_screen.dart';
import 'package:telware_cross_platform/features/groups/view/screens/members_screen.dart';
import 'package:telware_cross_platform/features/groups/view/screens/add_members_screen.dart';
import 'package:telware_cross_platform/features/groups/view/screens/create_group_screen.dart';
import 'package:telware_cross_platform/features/groups/view/screens/group_creation_details.dart';
import 'package:telware_cross_platform/features/groups/view/screens/select_channel_members.dart';
import 'package:telware_cross_platform/features/home/view/screens/home_screen.dart';
import 'package:telware_cross_platform/features/home/view/screens/inbox_screen.dart';
import 'package:telware_cross_platform/features/stories/view/screens/add_my_image_screen.dart';
import 'package:telware_cross_platform/features/stories/view/screens/show_taken_image_screen.dart';
import 'package:telware_cross_platform/features/stories/view/screens/story_screen.dart';
import 'package:telware_cross_platform/features/user/view/screens/block_user.dart';
import 'package:telware_cross_platform/features/user/view/screens/blocked_users.dart';
import 'package:telware_cross_platform/features/user/view/screens/change_email_screen.dart';
import 'package:telware_cross_platform/features/user/view/screens/change_number_screen.dart';
import 'package:telware_cross_platform/features/user/view/screens/change_username_screen.dart';
import 'package:telware_cross_platform/features/user/view/screens/data_and_storage_screen.dart';
import 'package:telware_cross_platform/features/user/view/screens/data_usage_screen.dart';
import 'package:telware_cross_platform/features/user/view/screens/storage_usage_screen.dart';
import 'package:telware_cross_platform/features/user/view/screens/invites_permissions_screen.dart';
import 'package:telware_cross_platform/features/user/view/screens/last_seen_privacy_screen.dart';
import 'package:telware_cross_platform/features/user/view/screens/phone_privacy_screen.dart';
import 'package:telware_cross_platform/features/user/view/screens/privacy_and_security_screen.dart';
import 'package:telware_cross_platform/features/user/view/screens/change_password_screen.dart';
import 'package:telware_cross_platform/features/user/view/screens/delete_account_screen.dart';
import 'package:telware_cross_platform/features/user/view/screens/profile_info_screen.dart';
import 'package:telware_cross_platform/features/user/view/screens/profile_photo_privacy_screen.dart';
import 'package:telware_cross_platform/features/user/view/screens/privacy_exceptions_screen.dart';
import 'package:telware_cross_platform/features/user/view/screens/self_destruct_screen.dart';
import 'package:telware_cross_platform/features/user/view/screens/settings_screen.dart';
import 'package:telware_cross_platform/features/user/view/screens/user_profile_screen.dart';
import 'package:telware_cross_platform/features/user/view/screens/wifi_media_screen.dart';

import '../../features/chat/view/screens/pinned_messages_screen.dart';
import '../../features/groups/view/screens/create_channel_screen.dart';
import '../../features/groups/view/screens/edit_group.dart';
import '../../features/groups/view/screens/room_type_screen.dart';
import '../../features/groups/view/screens/room_invite_links_screen.dart';
import '../../features/groups/view/screens/premissions_screen.dart';
import '../../features/groups/view/screens/room_admins_screen.dart';
import '../../features/groups/view/screens/room_recent_actions_screen.dart';
import '../../features/stories/view/screens/crop_image_screen.dart';
import '../../features/user/view/screens/devices_screen.dart';

class Routes {
  static const String home = HomeScreen.route;
  static const String splash = SplashScreen.route;
  static const String logIn = LogInScreen.route;
  static const String signUp = SignUpScreen.route;
  static const String verification = VerificationScreen.route;
  static const String socialAuthLoading = SocialAuthLoadingScreen.route;
  static const String inboxScreen = InboxScreen.route;
  static const String archiveChatsScreen = '/archived-chats';
  static const String addMyStory = AddMyImageScreen.route;
  static const String createChannel = CreateChannelScreen.route;
  static const String showTakenStory = ShowTakenImageScreen.route;
  static const String storyScreen = StoryScreen.route;
  static const String devicesScreen = DevicesScreen.route;
  static const String settings = SettingsScreen.route;
  static const String contactsScreen = ContactsScreen.route;
  static const String addContactScreen = AddContactScreen.route;
  static const String changeNumber = ChangeNumberScreen.route;
  static const String changeNumberForm = ChangeNumberFormScreen.route;
  static const String changeUsername = ChangeUsernameScreen.route;
  static const String profileInfo = ProfileInfoScreen.route;
  static const String blockUser = BlockUserScreen.route;
  static const String blockedUser = BlockedUsersScreen.route;
  static const String userProfile = UserProfileScreen.route;
  static const String privacySettings = PrivacySettingsScreen.route;
  static const String changePassword = ChangePasswordScreen.route;
  static const String deleteAccount = DeleteAccountScreen.route;
  static const String phonePrivacySettings = PhonePrivacyScreen.route;
  static const String lastSeenPrivacySettings = LastSeenPrivacyScreen.route;
  static const String profilePhotoPrivacySettings =
      ProfilePhotoPrivacyScreen.route;
  static const String invitePermissionsSettings = InvitesPermissionScreen.route;
  static String privacyExceptions(String policyKey, String effect) =>
      '/privacy/exceptions/$policyKey/$effect';
  static const String selfDestructTimer = SelfDestructScreen.route;
  static const String changeEmail = ChangeEmailScreen.route;
  static const String chatScreen = ChatScreen.route;
  static const String pinnedMessagesScreen = PinnedMessagesScreen.route;
  static const String cropImageScreen = CropImageScreen.route;
  static const String createChatScreen = CreateChatScreen.route;
  static const String chatInfoScreen = ChatInfoScreen.route;
  static const String createGroupScreen = CreateGroupScreen.route;
  static const String groupCreationDetails = GroupCreationDetails.route;
  static const String channelSettingsScreen = ChannelSettingScreen.route;
  static const String threadScreen = ThreadScreen.route;
  static const String selectChannelMembers = SelectChannelMembers.route;
  static const String callScreen = CallScreen.route;
  static const String editGroupScreen = EditGroup.route;
  static const String roomTypeScreen = RoomTypeScreen.route;
  static const String roomInviteLinksScreen = RoomInviteLinksScreen.route;
  static const String groupPermissionsScreen = GroupPermissionsScreen.route;
  static const String addMembersScreen = AddMembersScreen.route;
  static const String membersScreen = MembersScreen.route;
  static const String roomAdminsScreen = RoomAdminsScreen.route;
  static const String roomAdminRightsScreen = RoomAdminRightsScreen.route;
  static const String roomRecentActionsScreen = RoomRecentActionsScreen.route;
  static const String captionScreen = CaptionScreen.route;
  static const String dataAndStorageScreen = DataAndStorageScreen.route;
  static const String storageUsageScreen = StorageUsageScreen.route;
  static const String dataUsageScreen = DataUsageScreen.route;
  static const String wifiMediaScreen = WifiMediaScreen.route;

  static TelegramSwipePage<void> _telegramPage(
    GoRouterState state,
    Widget child, {
    TelegramSwipeBackMode swipeBackMode = TelegramSwipeBackMode.fullScreen,
  }) {
    return TelegramSwipePage<void>(
      key: state.pageKey,
      child: child,
      swipeBackMode: swipeBackMode,
    );
  }

  static GoRouter appRouter(WidgetRef ref) => GoRouter(
        initialLocation: Routes.splash,
        observers: <NavigatorObserver>[zenoraRouteObserver],
        redirect: (context, state) {
          final isAuthorized =
              ref.read(authViewModelProvider.notifier).isAuthorized();
          // debugPrint('fullPath: ${state.fullPath}');
          if (!isAuthorized) {
            if ((state.fullPath?.startsWith(Routes.socialAuthLoading) ??
                false)) {
              return null;
            }
            if (state.fullPath != Routes.logIn &&
                state.fullPath != Routes.signUp &&
                state.fullPath != Routes.verification &&
                state.fullPath != Routes.splash) {
              return Routes.logIn;
            }
          }
          return null;
        },
        routes: [
          GoRoute(
            path: Routes.splash,
            pageBuilder: (context, state) => _telegramPage(state, const SplashScreen()),
          ),
          GoRoute(
            path: Routes.logIn,
            pageBuilder: (context, state) => _telegramPage(state, const LogInScreen()),
          ),
          GoRoute(
            path: Routes.signUp,
            pageBuilder: (context, state) =>
                _telegramPage(state, const SignUpScreen()),
          ),
          GoRoute(
            path: Routes.verification,
            pageBuilder: (context, state) => _telegramPage(
              state,
              VerificationScreen(
                sendVerificationCode: (state.extra
                            as Map<String, dynamic>?)?['sendVerificationCode']
                        as bool? ??
                    false,
              ),
            ),
          ),
          GoRoute(
            path: '${Routes.socialAuthLoading}/:secretSessionId',
            pageBuilder: (context, state) {
              final secretSessionId = state.pathParameters['secretSessionId']!;
              return _telegramPage(
                state,
                SocialAuthLoadingScreen(secretSessionId: secretSessionId),
              );
            },
          ),
          GoRoute(
            path: home,
            pageBuilder: (context, state) => _telegramPage(
              state,
              const HomeScreen(),
              swipeBackMode: TelegramSwipeBackMode.disabled,
            ),
          ),
          GoRoute(
            path: Routes.inboxScreen,
            pageBuilder: (context, state) {
              final extra = state.extra;
              if (extra is Map) {
                final rawMessages = extra['forward_messages'];
                final forwardMessages = rawMessages is List
                    ? rawMessages.whereType<MessageModel>().toList()
                    : null;
                return _telegramPage(
                  state,
                  InboxScreen(
                    onChatSelected: (_) {},
                    forwardMessages: forwardMessages,
                    forwardMusicTrack: extra['forward_music_track'] is Map
                        ? (extra['forward_music_track'] as Map).map(
                            (key, value) => MapEntry(key.toString(), value),
                          )
                        : null,
                    excludedChatId: extra['excluded_chat_id']?.toString(),
                    initializeController: false,
                  ),
                );
              }
              final Function(ChatModel) onChatSelected =
                  extra as Function(ChatModel);
              return _telegramPage(
                state,
                InboxScreen(onChatSelected: onChatSelected),
              );
            },
          ),
          GoRoute(
            path: Routes.archiveChatsScreen,
            pageBuilder: (context, state) {
              final extra = state.extra;
              if (extra is Map) {
                final rawMessages = extra['forward_messages'];
                final forwardMessages = rawMessages is List
                    ? rawMessages.whereType<MessageModel>().toList()
                    : null;
                return _telegramPage(
                  state,
                  InboxScreen(
                    onChatSelected: (_) {},
                    archivedOnly: true,
                    forwardMessages: forwardMessages,
                    forwardMusicTrack: extra['forward_music_track'] is Map
                        ? (extra['forward_music_track'] as Map).map(
                            (key, value) => MapEntry(key.toString(), value),
                          )
                        : null,
                    excludedChatId: extra['excluded_chat_id']?.toString(),
                    initializeController: false,
                  ),
                  swipeBackMode: TelegramSwipeBackMode.fullScreen,
                );
              }
              final Function(ChatModel) onChatSelected =
                  extra as Function(ChatModel);
              return _telegramPage(
                state,
                InboxScreen(
                  onChatSelected: (chat) {
                    if (MediaQuery.sizeOf(context).width > 600 &&
                        context.canPop()) {
                      context.pop();
                    }
                    onChatSelected(chat);
                  },
                  archivedOnly: true,
                ),
                // The row recognizer rejects only Restore-direction drags;
                // route-level Back therefore remains available from anywhere.
                swipeBackMode: TelegramSwipeBackMode.fullScreen,
              );
            },
          ),
          GoRoute(
            path: Routes.addMyStory,
            redirect: (context, state) {
              final destination = state.extra as String? ?? 'story';
              if (!FeatureFlags.storiesEnabled &&
                  destination != 'user-profile') {
                return Routes.home;
              }
              return null;
            },
            pageBuilder: (context, state) => _telegramPage(
              state,
              AddMyImageScreen(destination: state.extra as String? ?? 'story'),
              swipeBackMode: TelegramSwipeBackMode.edgeOnly,
            ),
          ),
          GoRoute(
            path: Routes.showTakenStory,
            redirect: (context, state) {
              final extra = state.extra;
              final destination = extra is Map
                  ? extra['destination'] as String? ?? 'story'
                  : 'story';
              if (!FeatureFlags.storiesEnabled &&
                  destination != 'user-profile') {
                return Routes.home;
              }
              return null;
            },
            pageBuilder: (context, state) {
              final extra = state.extra;
              final File image = extra is Map<String, dynamic>
                  ? extra['image'] as File
                  : extra as File;
              final String destination = extra is Map<String, dynamic>
                  ? extra['destination'] as String? ?? 'story'
                  : 'story';
              return _telegramPage(
                state,
                ShowTakenImageScreen(image: image, destination: destination),
                swipeBackMode: TelegramSwipeBackMode.disabled,
              );
            },
          ),
          GoRoute(
            path: Routes.storyScreen,
            redirect: (context, state) =>
                FeatureFlags.storiesEnabled ? null : Routes.home,
            pageBuilder: (context, state) {
              final extra = state.extra as Map<String, dynamic>;
              return _telegramPage(
                state,
                StoryScreen(
                  userId: extra['userId'] as String,
                  showSeens: extra['showSeens'] as bool,
                ),
                swipeBackMode: TelegramSwipeBackMode.disabled,
              );
            },
          ),
          GoRoute(
            path: Routes.settings,
            pageBuilder: (context, state) => _telegramPage(state, const SettingsScreen()),
          ),
          GoRoute(
            path: Routes.contactsScreen,
            pageBuilder: (context, state) => _telegramPage(
              state,
              const ContactsScreen(),
            ),
          ),
          GoRoute(
            path: Routes.addContactScreen,
            pageBuilder: (context, state) {
              final extra = state.extra;
              final existingIds = extra is Set<int>
                  ? extra
                  : extra is Iterable
                      ? extra.map((value) => int.tryParse(value.toString()))
                          .whereType<int>()
                          .toSet()
                      : <int>{};
              return _telegramPage(
                state,
                AddContactScreen(existingUserIds: existingIds),
              );
            },
          ),
          GoRoute(
            path: Routes.changeNumber,
            pageBuilder: (context, state) => _telegramPage(state, const ChangeNumberScreen()),
          ),
          GoRoute(
            path: Routes.changeNumberForm,
            pageBuilder: (context, state) => _telegramPage(state, const ChangeNumberFormScreen()),
          ),
          GoRoute(
            path: Routes.profileInfo,
            pageBuilder: (context, state) => _telegramPage(state, const ProfileInfoScreen()),
          ),
          GoRoute(
            path: Routes.blockUser,
            pageBuilder: (context, state) => _telegramPage(state, const BlockUserScreen()),
          ),
          GoRoute(
            path: Routes.blockedUser,
            pageBuilder: (context, state) => _telegramPage(state, const BlockedUsersScreen()),
          ),
          GoRoute(
              path: Routes.userProfile,
              pageBuilder: (context, state) {
                final extra = state.extra;
                final UserModel? initialUser =
                    extra is UserModel ? extra : null;
                final String? userId = extra is Map
                    ? extra['userId']?.toString()
                    : extra is UserModel
                        ? extra.id
                        : extra as String?;
                final int? presenceRoomId = extra is Map
                    ? int.tryParse((extra['presenceRoomId'] ?? '').toString())
                    : null;
                return _telegramPage(
                  state,
                  UserProfileScreen(
                    userId: userId,
                    initialUser: initialUser,
                    presenceRoomId: presenceRoomId,
                  ),
                );
              }),
          GoRoute(
            path: Routes.privacySettings,
            pageBuilder: (context, state) => _telegramPage(state, const PrivacySettingsScreen()),
          ),
          GoRoute(
            path: Routes.devicesScreen,
            pageBuilder: (context, state) => _telegramPage(state, const DevicesScreen()),
          ),
          GoRoute(
            path: Routes.changePassword,
            pageBuilder: (context, state) => _telegramPage(state, const ChangePasswordScreen()),
          ),
          GoRoute(
            path: Routes.deleteAccount,
            pageBuilder: (context, state) => _telegramPage(state, const DeleteAccountScreen()),
          ),
          GoRoute(
            path: Routes.changeUsername,
            pageBuilder: (context, state) => _telegramPage(state, const ChangeUsernameScreen()),
          ),
          GoRoute(
            path: Routes.phonePrivacySettings,
            pageBuilder: (context, state) => _telegramPage(state, const PhonePrivacyScreen()),
          ),
          GoRoute(
            path: Routes.lastSeenPrivacySettings,
            pageBuilder: (context, state) => _telegramPage(state, const LastSeenPrivacyScreen()),
          ),
          GoRoute(
            path: Routes.profilePhotoPrivacySettings,
            pageBuilder: (context, state) => _telegramPage(state, const ProfilePhotoPrivacyScreen()),
          ),
          GoRoute(
            path: Routes.invitePermissionsSettings,
            pageBuilder: (context, state) => _telegramPage(state, const InvitesPermissionScreen()),
          ),
          GoRoute(
            path: PrivacyExceptionsScreen.route,
            pageBuilder: (context, state) => _telegramPage(
              state,
              PrivacyExceptionsScreen(
                policyKey: state.pathParameters['policyKey'] ?? '',
                effect: state.pathParameters['effect'] ?? '',
              ),
            ),
          ),
          GoRoute(
            path: Routes.selfDestructTimer,
            pageBuilder: (context, state) => _telegramPage(state, const SelfDestructScreen()),
          ),
          GoRoute(
            path: Routes.changeEmail,
            pageBuilder: (context, state) => _telegramPage(state, const ChangeEmailScreen()),
          ),
          GoRoute(
              path: Routes.chatScreen,
              pageBuilder: (context, state) {
                if (state.extra is Map) {
                  final extra = (state.extra as Map).map(
                    (key, value) => MapEntry(key.toString(), value),
                  );
                  final chat = extra['chat'];
                  if (chat is ChatModel) {
                    final forwarded = extra['forwarded_messages'];
                    return _telegramPage(
                      state,
                      ChatScreen(
                        chatModel: chat,
                        chatId: chat.id ?? '',
                        initialMessageId: extra['message_id']?.toString(),
                        initialUploadId: int.tryParse(
                          (extra['upload_id'] ?? '').toString(),
                        ),
                        isRoomPreview: extra['is_room_preview'] == true,
                        forwardedMessages: forwarded is List
                            ? forwarded.whereType<MessageModel>().toList()
                            : null,
                      ),
                    );
                  }
                  final chatId = (extra['chat_id'] ?? '').toString().trim();
                  if (chatId.isNotEmpty) {
                    return _telegramPage(
                      state,
                      ChatScreen(
                        chatId: chatId,
                        initialMessageId: extra['message_id']?.toString(),
                        initialUploadId: int.tryParse(
                          (extra['upload_id'] ?? '').toString(),
                        ),
                      ),
                    );
                  }
                }
                if (state.extra is List) {
                  final chat = (state.extra as List)[0] as ChatModel;
                  final forwardedMessages = (state.extra != null &&
                          (state.extra as List).length > 1 &&
                          (state.extra as List)[1] is List)
                      ? (state.extra as List)[1] as List<MessageModel>?
                      : null;
                  return _telegramPage(
                    state,
                    ChatScreen(
                      chatModel: chat,
                      chatId: chat.id ?? '',
                      forwardedMessages: forwardedMessages,
                    ),
                  );
                }
                if (state.extra is ChatModel) {
                  final chat = state.extra as ChatModel;
                  return _telegramPage(
                    state,
                    ChatScreen(chatModel: chat, chatId: chat.id ?? ''),
                  );
                }
                final String chatId = state.extra as String;
                return _telegramPage(state, ChatScreen(chatId: chatId));
              }),
          GoRoute(
              path: Routes.pinnedMessagesScreen,
              pageBuilder: (context, state) {
                if (state.extra is ChatModel) {
                  return _telegramPage(
                    state,
                    PinnedMessagesScreen(chatModel: state.extra as ChatModel),
                  );
                }
                final String chatId = state.extra as String;
                return _telegramPage(
                  state,
                  PinnedMessagesScreen(chatId: chatId),
                );
              }),
          GoRoute(
              path: Routes.cropImageScreen,
              pageBuilder: (context, state) {
                final String path = state.extra as String;
                return _telegramPage(
                  state,
                  CropImageScreen(path: path),
                  swipeBackMode: TelegramSwipeBackMode.disabled,
                );
              }),
          GoRoute(
            path: Routes.createChatScreen,
            pageBuilder: (context, state) {
              final forwardedMessages = state.extra as List<MessageModel>?;
              return _telegramPage(
                state,
                CreateChatScreen(forwardedMessages: forwardedMessages),
              );
            },
          ),
          GoRoute(
            path: Routes.chatInfoScreen,
            pageBuilder: (context, state) {
              final ChatModel chatModel = state.extra as ChatModel;
              return _telegramPage(state, ChatInfoScreen(chatModel: chatModel));
            },
          ),
          GoRoute(
            path: Routes.createGroupScreen,
            pageBuilder: (context, state) => _telegramPage(state, const CreateGroupScreen()),
          ),
          GoRoute(
              path: Routes.groupCreationDetails,
              pageBuilder: (context, state) {
                final List<UserModel> members = state.extra as List<UserModel>;
                return _telegramPage(
                  state,
                  GroupCreationDetails(members: members),
                );
              }),
          GoRoute(
            path: Routes.callScreen,
            pageBuilder: (context, state) {
              final Map<String, dynamic>? extra =
                  state.extra as Map<String, dynamic>?;
              return _telegramPage(
                state,
                CallScreen(
                  chatId: extra?['chatId'] as String?,
                  callee: extra?['user'] as UserModel?,
                  voiceCallId: extra?['voiceCallId'] as String?,
                ),
                swipeBackMode: TelegramSwipeBackMode.disabled,
              );
            },
          ),
          GoRoute(
            path: Routes.captionScreen,
            pageBuilder: (context, state) {
              final String filePath =
                  (state.extra as Map<String, dynamic>)['filePath'];
              final void Function(
                      {required String caption,
                      required String filePath}) sendCaptionMedia =
                  (state.extra as Map<String, dynamic>)['sendCaptionMedia'];
              return _telegramPage(
                state,
                CaptionScreen(
                  filePath: filePath,
                  sendCaptionMedia: sendCaptionMedia,
                ),
                swipeBackMode: TelegramSwipeBackMode.edgeOnly,
              );
            },
          ),
          GoRoute(
            path: Routes.editGroupScreen,
            pageBuilder: (context, state) {
              final ChatModel chat = state.extra as ChatModel;
              return _telegramPage(state, EditGroup(chatModel: chat));
            },
          ),
          GoRoute(
            path: Routes.roomTypeScreen,
            pageBuilder: (context, state) {
              final ChatModel chat = state.extra as ChatModel;
              return _telegramPage(
                state,
                RoomTypeScreen(chatModel: chat),
              );
            },
          ),
          GoRoute(
            path: Routes.roomInviteLinksScreen,
            pageBuilder: (context, state) {
              final ChatModel chat = state.extra as ChatModel;
              return _telegramPage(
                state,
                RoomInviteLinksScreen(chatModel: chat),
              );
            },
          ),
          GoRoute(
            path: Routes.groupPermissionsScreen,
            pageBuilder: (context, state) {
              final ChatModel chat = state.extra as ChatModel;
              return _telegramPage(
                state,
                GroupPermissionsScreen(chatModel: chat),
              );
            },
          ),
          GoRoute(
            path: Routes.addMembersScreen,
            pageBuilder: (context, state) {
              final String chat = state.extra as String;
              return _telegramPage(state, AddMembersScreen(chatId: chat));
            },
          ),
          GoRoute(
            path: Routes.membersScreen,
            pageBuilder: (context, state) {
              final ChatModel chat = state.extra as ChatModel;
              return _telegramPage(state, MembersScreen(chatModel: chat));
            },
          ),
          GoRoute(
            path: Routes.roomAdminsScreen,
            pageBuilder: (context, state) {
              final ChatModel chat = state.extra as ChatModel;
              return _telegramPage(state, RoomAdminsScreen(chatModel: chat));
            },
          ),
          GoRoute(
            path: Routes.roomAdminRightsScreen,
            pageBuilder: (context, state) {
              final args = state.extra as RoomAdminRightsArgs;
              return _telegramPage(state, RoomAdminRightsScreen(args: args));
            },
          ),
          GoRoute(
            path: Routes.roomRecentActionsScreen,
            pageBuilder: (context, state) {
              final ChatModel chat = state.extra as ChatModel;
              return _telegramPage(
                state,
                RoomRecentActionsScreen(chatModel: chat),
              );
            },
          ),
          GoRoute(
            path: Routes.createChannel,
            pageBuilder: (context, state) => _telegramPage(state, CreateChannelScreen()),
          ),
          GoRoute(
            path: Routes.channelSettingsScreen,
            pageBuilder: (context, state) {
              final Map<String, dynamic> channelInfo =
                  state.extra as Map<String, dynamic>;
              return _telegramPage(
                state,
                ChannelSettingScreen(
                  channelName: channelInfo['channelName']!,
                  channelDescription: channelInfo['channelDescription']!,
                  channelImage: channelInfo['channelImage'],
                ),
              );
            },
          ),
          GoRoute(
            path: Routes.selectChannelMembers,
            pageBuilder: (context, state) {
              final Map<String, dynamic> channelInfo =
                  state.extra as Map<String, dynamic>;
              return _telegramPage(
                state,
                SelectChannelMembers(
                  channelName: channelInfo['name']!,
                  privacy: channelInfo['privacy']!,
                  channelDiscription: channelInfo['channelDiscription']!,
                  channelImage: channelInfo['channelImage'] as File?,
                  chatId: (channelInfo['chatId'] ?? '').toString(),
                ),
              );
            },
          ),
          GoRoute(
            path: Routes.threadScreen,
            pageBuilder: (context, state) {
              final Map<String, dynamic> thread =
                  state.extra as Map<String, dynamic>;
              return _telegramPage(
                state,
                ThreadScreen(
                  announcement: thread['announcement'],
                  thread: thread['thread'],
                  chatId: thread['chatId'],
                  chatModel: thread['chatModel'],
                ),
              );
            },
          ),
          GoRoute(
            path: Routes.dataAndStorageScreen,
            pageBuilder: (context, state) => _telegramPage(state, const DataAndStorageScreen()),
          ),
          GoRoute(
            path: Routes.storageUsageScreen,
            pageBuilder: (context, state) => _telegramPage(state, const StorageUsageScreen()),
          ),
          GoRoute(
            path: Routes.dataUsageScreen,
            pageBuilder: (context, state) => _telegramPage(state, const DataUsageScreen()),
          ),
          GoRoute(
            path: Routes.wifiMediaScreen,
            pageBuilder: (context, state) => _telegramPage(state, WifiMediaScreen(network: (state.extra ?? 'wifi').toString())),
          )
        ],
      );
}
