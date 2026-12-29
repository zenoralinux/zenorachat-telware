import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/core/theme/sizes.dart';
import 'package:telware_cross_platform/features/auth/view/widget/auth_floating_action_button.dart';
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

  Timer? _searchDebounce;
  String _scope = 'contacts';
  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _isAdding = false;
  bool _hasMore = false;
  bool _requiresQuery = false;
  String? _error;
  int? _nextCursor;
  int _maxSelection = 50;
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
    final query = value.trim();
    final generation = ++_requestGeneration;

    setState(() {
      // Match New Group: contacts by default, all users from two characters.
      _scope = query.length >= 2 ? 'all' : 'contacts';
      _isLoading = true;
      _isLoadingMore = false;
      _candidates.clear();
      _nextCursor = null;
      _hasMore = false;
      _requiresQuery = false;
      _error = null;
    });

    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted && generation == _requestGeneration) {
        _loadCandidates(reset: true);
      }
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
        _isLoadingMore = false;
        _hasMore = false;
        _nextCursor = null;
        _requiresQuery = false;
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
          if (id > 0 && !seen.contains(id)) {
            _candidates.add(user);
            seen.add(id);
          }
        }
        _maxSelection = page.maxSelection > 0 ? page.maxSelection : 50;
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

  void _toggleSelection(Map<String, dynamic> user) {
    final id = _asInt(user['id']);
    if (id <= 0 || _isAdding) return;
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else if (_selectedIds.length < _maxSelection) {
        _selectedIds.add(id);
      } else {
        _showMessage('You can add up to $_maxSelection people at once.');
      }
    });
  }

  Future<void> _addSelectedMembers() async {
    if (_isAdding) return;
    if (_selectedIds.isEmpty) {
      _showMessage('Select at least one member.');
      return;
    }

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

  Widget _candidateTile(Map<String, dynamic> user) {
    final id = _asInt(user['id']);
    return ZenoraAddMemberTile(
      user: user,
      selected: _selectedIds.contains(id),
      onTap: () => _toggleSelection(user),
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
            style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText),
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
                style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => _loadCandidates(reset: true),
                child: Text('Try Again'),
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
          style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText),
        ),
      );
    }
    return ListView.builder(
      controller: _scrollController,
      itemCount: _candidates.length + (_isLoadingMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= _candidates.length) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          );
        }
        return _candidateTile(_candidates[index]);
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
          onPressed: _isAdding ? null : () => context.pop(false),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Add Members',
              style: TextStyle(
                color: ZenoraThemeColors.of(context).primaryText,
                fontSize: Sizes.primaryText,
                fontWeight: FontWeight.w500,
              ),
            ),
            Text(
              _selectedIds.isEmpty
                  ? 'up to $_maxSelection members'
                  : '${_selectedIds.length} of $_maxSelection selected',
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
              controller: _searchController,
              onChanged: _onSearchChanged,
              enabled: !_isAdding,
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
          Expanded(child: _candidateList()),
        ],
      ),
      floatingActionButton: AuthFloatingActionButton(
        onSubmit: _addSelectedMembers,
        isLoading: _isAdding,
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
