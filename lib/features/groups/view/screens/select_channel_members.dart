import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/models/chat_model.dart';
import '../../../../core/models/message_model.dart';
import '../../../../core/models/user_model.dart';
import '../../../../core/utils/presence_status_label.dart';
import '../../../../core/theme/palette.dart';
import '../../../../core/theme/sizes.dart';
import '../../../auth/view/widget/auth_floating_action_button.dart';
import '../../../chat/enum/chatting_enums.dart';
import '../../../chat/view/screens/chat_screen.dart';
import '../../../chat/view/widget/member_tile_widget.dart';
import '../../../chat/view_model/chatting_controller.dart';
import '../../repository/zenora_room_contacts_repository.dart';
import '../../utils/room_creation_navigation.dart';
import '../../../../core/routes/routes.dart';

class SelectChannelMembers extends ConsumerStatefulWidget {
  static const String route = '/select-channel-members';
  final String channelName;
  final String channelDiscription;
  final String privacy;
  final File? channelImage;
  final String chatId;

  const SelectChannelMembers({
    super.key,
    required this.channelName,
    required this.privacy,
    required this.channelDiscription,
    required this.channelImage,
    required this.chatId,
  });

  @override
  ConsumerState<SelectChannelMembers> createState() => _SelectChannelMembersState();
}

class _SelectChannelMembersState extends ConsumerState<SelectChannelMembers> {
  final TextEditingController searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final ZenoraRoomContactsRepository _contactsRepository = ZenoraRoomContactsRepository();
  final List<UserModel> _availableUsers = <UserModel>[];
  final List<UserModel> _selectedUsers = <UserModel>[];

  Timer? _searchDebounce;
  int _searchRequestGeneration = 0;
  int? _nextCursor;
  bool _hasMore = false;
  bool _isLoading = false;
  bool _isCreating = false;
  int _maxSelection = 50;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadUsers(reset: true);
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    ++_searchRequestGeneration;
    setState(() {
      _isLoading = true;
      _availableUsers.clear();
      _nextCursor = null;
      _hasMore = false;
      _loadError = null;
    });
    final generation = _searchRequestGeneration;
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted && generation == _searchRequestGeneration) _loadUsers(reset: true);
    });
  }

  void _handleScroll() {
    if (!_scrollController.hasClients || _isLoading || !_hasMore) return;
    if (_scrollController.position.extentAfter < 260) _loadUsers();
  }

  Future<void> _loadUsers({bool reset = false}) async {
    if (_isLoading && !reset) return;
    if (!reset && !_hasMore) return;
    final generation = reset ? ++_searchRequestGeneration : _searchRequestGeneration;
    final query = searchController.text.trim();
    final scope = query.length >= 2 ? 'all' : 'contacts';
    final beforeId = reset ? null : _nextCursor;

    setState(() {
      _isLoading = true;
      _loadError = null;
      if (reset) {
        _availableUsers.clear();
        _nextCursor = null;
        _hasMore = false;
      }
    });

    try {
      final page = await _contactsRepository.fetchPage(
        scope: scope,
        query: query,
        beforeId: beforeId,
      );
      if (!mounted || generation != _searchRequestGeneration) return;
      setState(() {
        if (reset) {
          _availableUsers..clear()..addAll(page.users);
        } else {
          final knownIds = _availableUsers.map((user) => user.id)
              .whereType<String>().toSet();
          _availableUsers.addAll(page.users.where(
            (user) => user.id != null && !knownIds.contains(user.id),
          ));
        }
        _nextCursor = page.nextCursor;
        _hasMore = page.hasMore;
        _maxSelection = page.maxSelection;
      });
    } catch (error) {
      if (!mounted || generation != _searchRequestGeneration) return;
      setState(() => _loadError = error.toString());
    } finally {
      if (mounted && generation == _searchRequestGeneration) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _toggleSelectUser(UserModel user) {
    final userId = user.id;
    if (userId == null || userId.isEmpty) return;
    final existingIndex = _selectedUsers.indexWhere((selected) => selected.id == userId);
    if (existingIndex >= 0) {
      setState(() => _selectedUsers.removeAt(existingIndex));
      return;
    }
    if (_selectedUsers.length >= _maxSelection) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('You can add up to $_maxSelection subscribers.')),
      );
      return;
    }
    setState(() => _selectedUsers.add(user));
  }

  Future<void> _createChannel() async {
    if (_isCreating) return;
    final memberIds = _selectedUsers.map((user) => user.id)
        .whereType<String>().where((id) => id.trim().isNotEmpty).toList();
    setState(() => _isCreating = true);
    try {
      await ref.read(chattingControllerProvider).createGroup(
        type: 'channel',
        name: widget.channelName,
        members: memberIds,
        visibility: widget.privacy.toLowerCase() == 'public' ? 'public' : 'private',
        chatId: widget.privacy.toLowerCase() == 'public' ? widget.chatId : '',
        description: widget.channelDiscription,
        avatar: widget.channelImage,
        onEventComplete: (res) async {
          if (!mounted) return;
          if (res['success'] == true) {
            final members = res['data']['members'] as List? ?? const [];
            final userIds = members.whereType<Map>()
                .map((member) => (member['user'] ?? '').toString())
                .where((id) => id.isNotEmpty).toList();
            final avatarError = (res['data']['avatar_error'] ?? '').toString().trim();
            Uint8List? imageBytes;
            if (widget.channelImage != null && avatarError.isEmpty) {
              imageBytes = await widget.channelImage!.readAsBytes();
            }
            if (!mounted) return;
            if (avatarError.isNotEmpty) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Channel created, but its photo could not be uploaded. Add it from Channel Info.',
                  ),
                ),
              );
            }
            final chat = ChatModel(
              title: (res['data']['name'] ?? widget.channelName).toString(),
              userIds: userIds,
              type: ChatType.channel,
              messages: [],
              photoBytes: imageBytes,
              id: (res['data']['_id'] ?? '').toString(),
            );
            resetRoomCreationAndOpenChat(
              context,
              homeLocation: Routes.home,
              chatLocation: ChatScreen.route,
              chat: chat,
            );
          } else {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text((res['error'] ?? 'Failed to create channel').toString()),
                backgroundColor: Colors.red,
              ),
            );
          }
        },
      );
    } finally {
      if (mounted) setState(() => _isCreating = false);
    }
  }

  Widget _buildUsersList() {
    if (_isLoading && _availableUsers.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_loadError != null && _availableUsers.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, color: Palette.accentText, size: 30),
              const SizedBox(height: 10),
              const Text('Could not load contacts.'),
              const SizedBox(height: 8),
              TextButton(onPressed: () => _loadUsers(reset: true), child: const Text('Retry')),
            ],
          ),
        ),
      );
    }
    if (_availableUsers.isEmpty) {
      return const Center(child: Text('No contacts found',
        style: TextStyle(color: Palette.accentText)));
    }
    return ListView.builder(
      controller: _scrollController,
      itemCount: _availableUsers.length + (_isLoading ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= _availableUsers.length) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          );
        }
        final user = _availableUsers[index];
        return MemberTileWidget(
          text: [user.screenFirstName, user.screenLastName]
              .where((part) => part.trim().isNotEmpty).join(' '),
          subtext: presenceStatusLabel(
            isOnline: user.status.toLowerCase() == 'online',
            lastSeenAt: user.lastSeenAt,
          ),
          imagePath: user.photo,
          avatarIdentity: user.id,
          isOnline: user.status.toLowerCase() == 'online',
          onTap: () => _toggleSelectUser(user),
          showSelected: _selectedUsers.any((selected) => selected.id == user.id),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Palette.background,
      appBar: AppBar(
        backgroundColor: Palette.secondary,
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => context.pop()),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Add Subscribers', style: TextStyle(
              color: Palette.primaryText, fontSize: Sizes.primaryText,
              fontWeight: FontWeight.w500,
            )),
            Text('${_selectedUsers.length} members', style: const TextStyle(
              color: Palette.accentText, fontSize: Sizes.secondaryText,
              fontWeight: FontWeight.w500,
            )),
          ],
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10.0),
            child: TextField(
              controller: searchController,
              onChanged: _onSearchChanged,
              decoration: const InputDecoration(
                hintText: 'Add contacts to your channel',
                hintStyle: TextStyle(color: Palette.accentText),
                prefixIcon: Icon(Icons.search, color: Palette.accentText),
                border: InputBorder.none,
                focusedBorder: InputBorder.none,
                enabledBorder: InputBorder.none,
              ),
            ),
          ),
          Expanded(child: _buildUsersList()),
        ],
      ),
      floatingActionButton: AuthFloatingActionButton(
        isLoading: _isCreating,
        onSubmit: () { if (!_isCreating) _createChannel(); },
      ),
    );
  }
}
