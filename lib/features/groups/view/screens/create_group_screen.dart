import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/core/utils/presence_status_label.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/core/theme/sizes.dart';
import 'package:telware_cross_platform/features/auth/view/widget/auth_floating_action_button.dart';
import 'package:telware_cross_platform/features/chat/view/widget/member_tile_widget.dart';
import 'package:telware_cross_platform/features/groups/repository/zenora_room_contacts_repository.dart';

import '../../../../core/routes/routes.dart';

class CreateGroupScreen extends ConsumerStatefulWidget {
  static const String route = '/create-group';

  const CreateGroupScreen({super.key});

  @override
  ConsumerState<CreateGroupScreen> createState() => _CreateGroupScreenState();
}

class _CreateGroupScreenState extends ConsumerState<CreateGroupScreen> {
  final ZenoraRoomContactsRepository _contactsRepository =
      ZenoraRoomContactsRepository();
  final TextEditingController searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<UserModel> _availableUsers = <UserModel>[];
  final List<UserModel> _selectedUsers = <UserModel>[];

  Timer? _searchDebounce;
  int _requestGeneration = 0;
  int? _nextCursor;
  int _maxSelection = 50;
  bool _hasMore = false;
  bool _isLoading = false;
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
    final generation = ++_requestGeneration;
    setState(() {
      _isLoading = true;
      _availableUsers.clear();
      _nextCursor = null;
      _hasMore = false;
      _loadError = null;
    });
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted && generation == _requestGeneration) {
        _loadUsers(reset: true);
      }
    });
  }

  void _handleScroll() {
    if (!_scrollController.hasClients || _isLoading || !_hasMore) return;
    if (_scrollController.position.extentAfter < 260) {
      _loadUsers();
    }
  }

  Future<void> _loadUsers({bool reset = false}) async {
    if (_isLoading && !reset) return;
    if (!reset && !_hasMore) return;

    final generation = reset ? ++_requestGeneration : _requestGeneration;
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
      if (!mounted || generation != _requestGeneration) return;

      setState(() {
        if (reset) {
          _availableUsers
            ..clear()
            ..addAll(page.users);
        } else {
          final knownIds = _availableUsers
              .map((user) => user.id)
              .whereType<String>()
              .toSet();
          _availableUsers.addAll(page.users.where(
            (user) => user.id != null && !knownIds.contains(user.id),
          ));
        }
        _nextCursor = page.nextCursor;
        _hasMore = page.hasMore;
        _maxSelection = page.maxSelection;
      });
    } catch (error) {
      if (!mounted || generation != _requestGeneration) return;
      setState(() => _loadError = error.toString());
    } finally {
      if (mounted && generation == _requestGeneration) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _toggleSelectUser(UserModel user) {
    final userId = user.id?.trim() ?? '';
    if (userId.isEmpty) return;

    final selectedIndex =
        _selectedUsers.indexWhere((selected) => selected.id == userId);
    if (selectedIndex >= 0) {
      setState(() => _selectedUsers.removeAt(selectedIndex));
      return;
    }

    if (_selectedUsers.length >= _maxSelection) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('You can add up to $_maxSelection members.')),
      );
      return;
    }

    setState(() => _selectedUsers.add(user));
  }

  void _continue() {
    if (_selectedUsers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Select at least one member.')),
      );
      return;
    }
    context.push(
      Routes.groupCreationDetails,
      extra: List<UserModel>.unmodifiable(_selectedUsers),
    );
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
              Icon(Icons.cloud_off, color: ZenoraThemeColors.of(context).secondaryText, size: 30),
              const SizedBox(height: 10),
              Text('Could not load contacts.'),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => _loadUsers(reset: true),
                child: Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }
    if (_availableUsers.isEmpty) {
      return Center(
        child: Text(
          searchController.text.trim().length >= 2
              ? 'No users found'
              : 'No contacts or recent chats found',
          style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText),
        ),
      );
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
        final displayName = [
          user.screenFirstName,
          user.screenLastName,
        ].where((part) => part.trim().isNotEmpty).join(' ');
        final isOnline = user.status.toLowerCase() == 'online';
        return MemberTileWidget(
          text: displayName.isNotEmpty ? displayName : user.username,
          subtext: presenceStatusLabel(isOnline: isOnline, lastSeenAt: user.lastSeenAt),
          imagePath: user.photo,
          isOnline: isOnline,
          subtextColor: isOnline ? ZenoraThemeColors.of(context).success : ZenoraThemeColors.of(context).secondaryText,
          avatarIdentity: user.id,
          onTap: () => _toggleSelectUser(user),
          showSelected: _selectedUsers.any((selected) => selected.id == user.id),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ZenoraThemeColors.of(context).appBackground,
      appBar: AppBar(
        backgroundColor: ZenoraThemeColors.of(context).surface,
        leading: IconButton(
          icon: Icon(Icons.arrow_back),
          onPressed: () => context.pop(),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'New Group',
              style: TextStyle(
                color: ZenoraThemeColors.of(context).primaryText,
                fontSize: Sizes.primaryText,
                fontWeight: FontWeight.w500,
              ),
            ),
            Text(
              _selectedUsers.isEmpty
                  ? 'up to $_maxSelection members'
                  : '${_selectedUsers.length} of $_maxSelection selected',
              style: TextStyle(
                color: ZenoraThemeColors.of(context).secondaryText,
                fontSize: Sizes.secondaryText,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: TextField(
              controller: searchController,
              onChanged: _onSearchChanged,
              decoration: InputDecoration(
                hintText: 'Who would you like to add?',
                hintStyle: TextStyle(color: ZenoraThemeColors.of(context).secondaryText),
                prefixIcon: Icon(Icons.search, color: ZenoraThemeColors.of(context).secondaryText),
                border: InputBorder.none,
                focusedBorder: InputBorder.none,
                enabledBorder: InputBorder.none,
              ),
            ),
          ),
          Expanded(child: _buildUsersList()),
        ],
      ),
      floatingActionButton: AuthFloatingActionButton(onSubmit: _continue),
    );
  }
}
