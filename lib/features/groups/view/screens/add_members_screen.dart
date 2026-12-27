import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/sizes.dart';
import 'package:telware_cross_platform/core/view/widget/profile_avatar_widget.dart';
import 'package:telware_cross_platform/features/groups/repository/zenora_room_members_repository.dart';
import 'package:telware_cross_platform/features/groups/view/widget/zenora_add_member_tile.dart';

class AddMembersScreen extends StatefulWidget {
  static const String route = '/add-members';
  final String chatId;

  const AddMembersScreen({super.key, required this.chatId});

  @override
  State<AddMembersScreen> createState() => _AddMembersScreenState();
}

class _AddMembersScreenState extends State<AddMembersScreen> {
  final ZenoraRoomMembersRepository _repository =
      ZenoraRoomMembersRepository.instance;
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<Map<String, dynamic>> _candidates = <Map<String, dynamic>>[];
  final Set<int> _selectedIds = <int>{};
  final Map<int, Map<String, dynamic>> _selectedMembers = <int, Map<String, dynamic>>{};

  Timer? _searchDebounce;
  String _scope = 'contacts';
  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _isAdding = false;
  bool _hasMore = false;
  bool _requiresQuery = false;
  String? _error;
  int? _nextCursor;
  int _requestGeneration = 0;

  int get _roomId => int.tryParse(widget.chatId) ?? 0;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _loadCandidates(reset: true);
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients || _isLoadingMore || !_hasMore) return;
    if (_scrollController.position.extentAfter < 320) {
      _loadCandidates(reset: false);
    }
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      _loadCandidates(reset: true);
    });
  }

  Future<void> _loadCandidates({required bool reset}) async {
    if (_roomId <= 0) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = 'This room could not be identified.';
      });
      return;
    }
    if (!reset && (_isLoadingMore || !_hasMore || _nextCursor == null)) return;

    final generation = reset ? ++_requestGeneration : _requestGeneration;
    final cursor = reset ? null : _nextCursor;
    setState(() {
      if (reset) {
        _isLoading = true;
        _hasMore = false;
        _nextCursor = null;
        _error = null;
      } else {
        _isLoadingMore = true;
      }
    });

    try {
      final page = await _repository.searchAddableMembers(
        roomId: _roomId,
        scope: _scope,
        query: _searchController.text.trim(),
        beforeId: cursor,
        limit: 40,
      );
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        if (reset) _candidates.clear();
        final seen = _candidates.map((item) => _asInt(item['id'])).toSet();
        for (final user in page.users) {
          final id = _asInt(user['id']);
          if (id > 0 && _selectedIds.contains(id)) {
            _selectedMembers[id] = Map<String, dynamic>.from(user);
          }
          if (id > 0 && !seen.contains(id)) {
            _candidates.add(user);
            seen.add(id);
          }
        }
        _hasMore = page.hasMore;
        _nextCursor = page.nextCursor;
        _requiresQuery = page.requiresQuery;
        _isLoading = false;
        _isLoadingMore = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _isLoading = false;
        _isLoadingMore = false;
        _hasMore = false;
        _error = _errorMessage(error);
      });
    }
  }

  Future<void> _setScope(String scope) async {
    if (_scope == scope || _isAdding) return;
    setState(() => _scope = scope);
    await _loadCandidates(reset: true);
  }

  void _toggleSelection(Map<String, dynamic> user) {
    final id = _asInt(user['id']);
    if (id <= 0 || _isAdding) return;
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
        _selectedMembers.remove(id);
      } else if (_selectedIds.length < 50) {
        _selectedIds.add(id);
        _selectedMembers[id] = Map<String, dynamic>.from(user);
      } else {
        _showMessage('You can add up to 50 people at once.');
      }
    });
  }

  Future<void> _addSelectedMembers() async {
    if (_selectedIds.isEmpty || _isAdding) return;
    setState(() => _isAdding = true);
    try {
      final result = await _repository.addMembers(
        roomId: _roomId,
        userIds: _selectedIds.toList(growable: false),
      );
      if (!mounted) return;
      final addedCount = _asInt(result['added_count']);
      final already = result['already_member_user_ids'] is List
          ? (result['already_member_user_ids'] as List).length
          : 0;
      _showMessage(
        addedCount > 0
            ? '$addedCount ${addedCount == 1 ? 'member' : 'members'} added.'
            : already > 0
                ? 'These people are already members.'
                : 'No members were added.',
      );
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      _showMessage(_errorMessage(error));
    } finally {
      if (mounted) setState(() => _isAdding = false);
    }
  }

  Widget _candidateTile(
    Map<String, dynamic> user, {
    required bool showDivider,
  }) {
    final id = _asInt(user['id']);
    return ZenoraAddMemberTile(
      user: user,
      selected: _selectedIds.contains(id),
      showDivider: showDivider,
      onTap: () => _toggleSelection(user),
    );
  }

  Widget _selectedMembersStrip() {
    final selected = _selectedIds
        .where(_selectedMembers.containsKey)
        .map((id) => MapEntry(id, _selectedMembers[id]!))
        .toList(growable: false);
    if (selected.isEmpty) return const SizedBox.shrink();

    return Container(
      height: 82,
      color: Palette.secondary,
      padding: const EdgeInsetsDirectional.fromSTEB(12, 7, 12, 7),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: selected.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final entry = selected[index];
          final id = entry.key;
          final user = entry.value;
          final displayName = (user['display_name'] ?? '').toString().trim();
          final username = (user['username'] ?? '').toString().trim();
          final name = displayName.isNotEmpty
              ? displayName
              : username.isNotEmpty
                  ? '@$username'
                  : 'User $id';
          return InkWell(
            onTap: _isAdding ? null : () => _toggleSelection(user),
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: 58,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      ProfileAvatarWidget(
                        text: name,
                        imagePath: (user['avatar_path'] ?? '').toString(),
                        avatarIdentity: id.toString(),
                        authenticatedImage: true,
                        imageWidth: 42,
                        imageHeight: 42,
                      ),
                      Positioned(
                        top: -3,
                        right: -3,
                        child: Container(
                          width: 17,
                          height: 17,
                          decoration: BoxDecoration(
                            color: Palette.primary,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Palette.secondary,
                              width: 1.5,
                            ),
                          ),
                          child: const Icon(
                            Icons.close,
                            size: 11,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Palette.primaryText,
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _candidateList() {
    if (_requiresQuery) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(28),
          child: Text(
            'Enter at least 2 characters to search all users.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Palette.accentText),
          ),
        ),
      );
    }
    if (_isLoading && _candidates.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _candidates.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Palette.accentText),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => _loadCandidates(reset: true),
                child: const Text('Try Again'),
              ),
            ],
          ),
        ),
      );
    }
    if (_candidates.isEmpty) {
      return const Center(
        child: Text(
          'No people available to add.',
          style: TextStyle(color: Palette.accentText),
        ),
      );
    }
    return ListView.builder(
      controller: _scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: _candidates.length + (_isLoadingMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= _candidates.length) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        return _candidateTile(_candidates[index], showDivider: index < _candidates.length - 1);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Palette.background,
      appBar: AppBar(
        backgroundColor: Palette.secondary,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Palette.primaryText),
          onPressed: _isAdding ? null : () => context.pop(false),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Add Members',
              style: TextStyle(
                color: Palette.primaryText,
                fontSize: Sizes.primaryText,
                fontWeight: FontWeight.w500,
              ),
            ),
            Text(
              '${_selectedIds.length}/50 selected',
              style: const TextStyle(
                color: Palette.accentText,
                fontSize: 11,
                fontWeight: FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 14, 4),
            child: TextField(
              controller: _searchController,
              onChanged: _onSearchChanged,
              enabled: !_isAdding,
              style: const TextStyle(color: Palette.primaryText),
              decoration: InputDecoration(
                hintText: _scope == 'all'
                    ? 'Search all users'
                    : 'Search your contacts',
                hintStyle: const TextStyle(color: Palette.accentText),
                prefixIcon: const Icon(Icons.search, color: Palette.accentText),
                suffixIcon: _searchController.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          _searchController.clear();
                          _loadCandidates(reset: true);
                        },
                      ),
                border: InputBorder.none,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Row(
              children: [
                ChoiceChip(
                  label: const Text('Contacts'),
                  selected: _scope == 'contacts',
                  onSelected: (_) => _setScope('contacts'),
                  showCheckmark: false,
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('All Users'),
                  selected: _scope == 'all',
                  onSelected: (_) => _setScope('all'),
                  showCheckmark: false,
                ),
              ],
            ),
          ),
          if (_selectedIds.isNotEmpty) _selectedMembersStrip(),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => _loadCandidates(reset: true),
              child: _candidateList(),
            ),
          ),
        ],
      ),
      floatingActionButton: _selectedIds.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: _isAdding ? null : _addSelectedMembers,
              backgroundColor: Palette.primary,
              foregroundColor: Colors.white,
              icon: _isAdding
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.person_add_alt_1),
              label: Text(_isAdding ? 'Adding...' : 'Add (${_selectedIds.length})'),
            ),
    );
  }

  String _errorMessage(Object error) {
    final code = error is ZenoraApiException
        ? error.message
        : error.toString().replaceFirst('Exception: ', '');
    switch (code) {
      case 'FORBIDDEN':
        return 'You do not have permission to add people to this room.';
      case 'USER_PRIVACY_RESTRICTED':
        return 'One or more selected users do not allow being added to groups or channels.';
      case 'USER_BANNED_FROM_ROOM':
        return 'A selected person is banned from this room.';
      case 'TOO_MANY_USERS':
        return 'You can add up to 50 people at once.';
      case 'CANNOT_ADD_SELF':
        return 'You cannot add yourself to the room.';
      default:
        return 'Could not add members: $code';
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  static int _asInt(dynamic value) {
    if (value == true) return 1;
    if (value == false || value == null) return 0;
    return int.tryParse(value.toString()) ?? 0;
  }
}
