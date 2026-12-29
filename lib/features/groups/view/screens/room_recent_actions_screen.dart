import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/core/view/widget/profile_avatar_widget.dart';
import 'package:telware_cross_platform/features/groups/repository/zenora_room_activity_repository.dart';

class RoomRecentActionsScreen extends StatefulWidget {
  static const String route = '/room-recent-actions';

  final ChatModel chatModel;

  const RoomRecentActionsScreen({
    super.key,
    required this.chatModel,
  });

  @override
  State<RoomRecentActionsScreen> createState() =>
      _RoomRecentActionsScreenState();
}

class _RoomRecentActionsScreenState extends State<RoomRecentActionsScreen> {
  final ZenoraRoomActivityRepository _repository =
      ZenoraRoomActivityRepository.instance;
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<ZenoraRoomActivityItem> _items = <ZenoraRoomActivityItem>[];

  Timer? _searchDebounce;
  Timer? _pollTimer;
  List<ZenoraRoomActivityActor> _actors = <ZenoraRoomActivityActor>[];

  Set<String>? _appliedEventTypes;
  Set<int>? _appliedActorIds;

  bool _isLoading = true;
  bool _isLoadingOlder = false;
  bool _isSearching = false;
  bool _hasMore = false;
  bool _hasLoadedOlderPages = false;
  bool _filterSheetOpen = false;
  bool _isPolling = false;
  String? _error;
  int? _nextCursor;
  int _requestGeneration = 0;
  int _retentionHours = 48;

  int get _roomId => int.tryParse(widget.chatModel.id ?? '') ?? 0;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _loadFiltersAndFirstPage();
    _pollTimer = Timer.periodic(
      const Duration(seconds: 20),
      (_) => _pollRecentActions(),
    );
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _pollTimer?.cancel();
    _searchController.dispose();
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients ||
        _isLoadingOlder ||
        !_hasMore ||
        _items.isEmpty) {
      return;
    }
    if (_scrollController.position.pixels < 180) {
      _loadOlder();
    }
  }

  Future<void> _loadFiltersAndFirstPage() async {
    if (_roomId <= 0) {
      setState(() {
        _isLoading = false;
        _error = 'This room could not be identified.';
      });
      return;
    }

    try {
      final actors = await _repository.fetchFilters(roomId: _roomId);
      if (!mounted) return;
      setState(() => _actors = actors);
      await _loadFirstPage();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = _errorMessage(error);
      });
    }
  }

  Future<void> _loadFirstPage({bool showSpinner = true}) async {
    if (_roomId <= 0) return;
    final generation = ++_requestGeneration;
    if (showSpinner && mounted) {
      setState(() {
        _isLoading = true;
        _error = null;
        _hasMore = false;
        _hasLoadedOlderPages = false;
        _isLoadingOlder = false;
        _nextCursor = null;
      });
    }

    try {
      final page = await _repository.fetchActivity(
        roomId: _roomId,
        query: _searchController.text.trim(),
        eventTypes: _appliedEventTypes,
        actorIds: _appliedActorIds,
        limit: 30,
      );
      if (!mounted || generation != _requestGeneration) return;

      setState(() {
        _items
          ..clear()
          ..addAll(_uniqueSorted(page.items));
        _nextCursor = page.nextCursor;
        _hasMore = page.hasMore;
        _retentionHours = page.retentionHours > 0 ? page.retentionHours : 48;
        _isLoading = false;
        _isLoadingOlder = false;
        _error = null;
      });

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scrollController.hasClients && showSpinner) {
          _scrollController.jumpTo(
            _scrollController.position.maxScrollExtent,
          );
        }
      });
    } catch (error) {
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _isLoading = false;
        _isLoadingOlder = false;
        _error = _errorMessage(error);
      });
    }
  }

  Future<void> _loadOlder() async {
    final cursor = _nextCursor;
    if (cursor == null || _isLoadingOlder || !_hasMore) return;

    final generation = _requestGeneration;
    final oldPixels = _scrollController.hasClients
        ? _scrollController.position.pixels
        : 0.0;
    final oldMax = _scrollController.hasClients
        ? _scrollController.position.maxScrollExtent
        : 0.0;

    setState(() => _isLoadingOlder = true);
    try {
      final page = await _repository.fetchActivity(
        roomId: _roomId,
        beforeId: cursor,
        query: _searchController.text.trim(),
        eventTypes: _appliedEventTypes,
        actorIds: _appliedActorIds,
        limit: 30,
      );
      if (!mounted || generation != _requestGeneration) return;

      setState(() {
        _items
          ..clear()
          ..addAll(_uniqueSorted(<ZenoraRoomActivityItem>[
            ...page.items,
            ..._items,
          ]));
        _nextCursor = page.nextCursor;
        _hasMore = page.hasMore;
        _hasLoadedOlderPages = true;
        _isLoadingOlder = false;
      });

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) return;
        final newMax = _scrollController.position.maxScrollExtent;
        final offset = oldPixels + (newMax - oldMax);
        _scrollController.jumpTo(offset.clamp(
          0.0,
          _scrollController.position.maxScrollExtent,
        ).toDouble());
      });
    } catch (error) {
      if (!mounted || generation != _requestGeneration) return;
      setState(() => _isLoadingOlder = false);
      _showMessage(_errorMessage(error));
    }
  }

  Future<void> _pollRecentActions() async {
    if (!mounted ||
        _isLoading ||
        _isLoadingOlder ||
        _isPolling ||
        _filterSheetOpen ||
        _roomId <= 0) {
      return;
    }
    _isPolling = true;
    final generation = _requestGeneration;
    final wasAtBottom = _scrollController.hasClients &&
        _scrollController.position.extentAfter < 100;
    try {
      final page = await _repository.fetchActivity(
        roomId: _roomId,
        query: _searchController.text.trim(),
        eventTypes: _appliedEventTypes,
        actorIds: _appliedActorIds,
        limit: 50,
      );
      if (!mounted || generation != _requestGeneration) return;

      final existing = <int, ZenoraRoomActivityItem>{
        for (final item in _items) item.id: item,
      };
      for (final item in page.items) {
        existing[item.id] = item;
      }
      final merged = existing.values.toList()
        ..sort((a, b) => a.id.compareTo(b.id));

      setState(() {
        _items
          ..clear()
          ..addAll(merged);
        if (!_hasLoadedOlderPages) {
          _nextCursor = page.nextCursor;
          _hasMore = page.hasMore;
        }
      });

      if (wasAtBottom) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _scrollController.hasClients) {
            _scrollController.jumpTo(
              _scrollController.position.maxScrollExtent,
            );
          }
        });
      }
    } catch (_) {
      // Polling is silent; explicit refresh and the next interval can retry.
    } finally {
      _isPolling = false;
    }
  }

  List<ZenoraRoomActivityItem> _uniqueSorted(
    List<ZenoraRoomActivityItem> items,
  ) {
    final unique = <int, ZenoraRoomActivityItem>{};
    for (final item in items) {
      unique[item.id] = item;
    }
    return unique.values.toList()
      ..sort((a, b) => a.id.compareTo(b.id));
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      _loadFirstPage();
    });
  }

  Future<void> _toggleSearch() async {
    setState(() {
      _isSearching = !_isSearching;
      if (!_isSearching) _searchController.clear();
    });
    if (!_isSearching) {
      _searchDebounce?.cancel();
      await _loadFirstPage();
    }
  }

  Future<void> _openFilters() async {
    if (_filterSheetOpen) return;
    _filterSheetOpen = true;

    final allTypes = ZenoraRoomActivityRepository.allEventTypes.toSet();
    final selectedTypes = <String>{
      ...(_appliedEventTypes ?? allTypes),
    };
    final allActors = _actors.map((actor) => actor.id).toSet();
    final selectedActors = <int>{
      ...(_appliedActorIds ?? allActors),
    };

    final result = await showModalBottomSheet<_ActivityFilterDraft>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, updateSheet) {
            final eventCount = selectedTypes.length;
            final actorCount = selectedActors.length;
            return SafeArea(
              child: Container(
                height: MediaQuery.of(context).size.height * 0.86,
                decoration: BoxDecoration(
                  color: ZenoraThemeColors.of(context).appBackground,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(26),
                  ),
                  border: Border.all(color: ZenoraThemeColors.of(context).surfaceSecondary),
                ),
                child: Column(
                  children: [
                    const SizedBox(height: 10),
                    Container(
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(
                        color: ZenoraThemeColors.of(context).secondaryText.withOpacity(0.45),
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 16, 10),
                      child: Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Filter Recent Actions',
                              style: TextStyle(
                                color: ZenoraThemeColors.of(context).primaryText,
                                fontSize: 19,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () {
                              updateSheet(() {
                                selectedTypes
                                  ..clear()
                                  ..addAll(allTypes);
                                selectedActors
                                  ..clear()
                                  ..addAll(allActors);
                              });
                            },
                            child: Text('Reset'),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                        children: [
                          _filterSectionHeader(
                            'Event types',
                            eventCount.toString() +
                                '/' +
                                allTypes.length.toString(),
                          ),
                          for (final category
                              in ZenoraRoomActivityRepository.eventCategories
                                  .entries)
                            _eventCategory(
                              title: _categoryTitle(category.key),
                              types: category.value,
                              selected: selectedTypes,
                              onChanged: (type, enabled) {
                                updateSheet(() {
                                  if (enabled) {
                                    selectedTypes.add(type);
                                  } else {
                                    selectedTypes.remove(type);
                                  }
                                });
                              },
                            ),
                          const SizedBox(height: 18),
                          _filterSectionHeader(
                            'Administrators',
                            actorCount.toString() +
                                '/' +
                                allActors.length.toString(),
                          ),
                          if (_actors.isEmpty)
                            const Padding(
                              padding: EdgeInsets.all(14),
                              child: Text(
                                'No administrator activity was recorded for this room.',
                                style: TextStyle(
                                  color: ZenoraThemeColors.of(context).secondaryText,
                                  fontSize: 13,
                                ),
                              ),
                            )
                          else ...[
                            CheckboxListTile(
                              value: selectedActors.length == allActors.length,
                              onChanged: (value) {
                                updateSheet(() {
                                  selectedActors
                                    ..clear()
                                    ..addAll(value == true
                                        ? allActors
                                        : <int>{});
                                });
                              },
                              activeColor: ZenoraThemeColors.of(context).primaryAccent,
                              title: Text(
                                'All administrators',
                                style: TextStyle(
                                  color: ZenoraThemeColors.of(context).primaryText,
                                  fontSize: 14,
                                ),
                              ),
                              contentPadding:
                                  const EdgeInsets.symmetric(horizontal: 6),
                            ),
                            for (final actor in _actors)
                              CheckboxListTile(
                                value: selectedActors.contains(actor.id),
                                onChanged: (value) {
                                  updateSheet(() {
                                    if (value == true) {
                                      selectedActors.add(actor.id);
                                    } else {
                                      selectedActors.remove(actor.id);
                                    }
                                  });
                                },
                                activeColor: ZenoraThemeColors.of(context).primaryAccent,
                                secondary: ProfileAvatarWidget(
                                  text: _actorName(actor),
                                  imagePath: actor.avatarPath,
                                  authenticatedImage: true,
                                  avatarIdentity: actor.id.toString(),
                                  imageWidth: 38,
                                  imageHeight: 38,
                                ),
                                title: Text(
                                  _actorName(actor),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: ZenoraThemeColors.of(context).primaryText,
                                    fontSize: 14,
                                  ),
                                ),
                                contentPadding:
                                    const EdgeInsets.symmetric(horizontal: 6),
                              ),
                          ],
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                      child: SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: FilledButton(
                          onPressed: () {
                            Navigator.of(sheetContext).pop(
                              _ActivityFilterDraft(
                                eventTypes: Set<String>.from(selectedTypes),
                                actorIds: Set<int>.from(selectedActors),
                              ),
                            );
                          },
                          style: FilledButton.styleFrom(
                            backgroundColor: ZenoraThemeColors.of(context).primaryAccent,
                            foregroundColor: Colors.white,
                          ),
                          child: Text(
                            'Apply filters',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    _filterSheetOpen = false;
    if (!mounted || result == null) return;

    final allActorIds = _actors.map((actor) => actor.id).toSet();
    setState(() {
      _appliedEventTypes = result.eventTypes.length == allTypes.length
          ? null
          : result.eventTypes;
      _appliedActorIds = result.actorIds.length == allActorIds.length
          ? null
          : result.actorIds;
    });
    await _loadFirstPage();
  }

  Widget _filterSectionHeader(String title, String count) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 14, 6, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title.toUpperCase(),
              style: TextStyle(
                color: ZenoraThemeColors.of(context).secondaryText,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
              ),
            ),
          ),
          Text(
            count,
            style: TextStyle(
              color: ZenoraThemeColors.of(context).secondaryText,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _eventCategory({
    required String title,
    required List<String> types,
    required Set<String> selected,
    required void Function(String type, bool enabled) onChanged,
  }) {
    final selectedCount = types.where(selected.contains).length;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: ZenoraThemeColors.of(context).surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: ZenoraThemeColors.of(context).surfaceSecondary),
      ),
      child: ExpansionTile(
        dense: true,
        tilePadding: const EdgeInsets.symmetric(horizontal: 14),
        childrenPadding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
        iconColor: ZenoraThemeColors.of(context).primaryAccent,
        collapsedIconColor: ZenoraThemeColors.of(context).secondaryText,
        title: Text(
          title,
          style: TextStyle(
            color: ZenoraThemeColors.of(context).primaryText,
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
        ),
        subtitle: Text(
          selectedCount.toString() +
              '/' +
              types.length.toString() +
              ' selected',
          style: TextStyle(
            color: ZenoraThemeColors.of(context).secondaryText,
            fontSize: 11,
          ),
        ),
        children: [
          for (final type in types)
            CheckboxListTile(
              value: selected.contains(type),
              onChanged: (value) => onChanged(type, value == true),
              dense: true,
              activeColor: ZenoraThemeColors.of(context).primaryAccent,
              title: Text(
                ZenoraRoomActivityRepository.eventLabels[type] ?? type,
                style: TextStyle(
                  color: ZenoraThemeColors.of(context).primaryText,
                  fontSize: 13,
                ),
              ),
              contentPadding: const EdgeInsets.symmetric(horizontal: 6),
            ),
        ],
      ),
    );
  }

  String _categoryTitle(String key) {
    switch (key) {
      case 'members':
        return 'Members';
      case 'administrators':
        return 'Administrators';
      case 'room_settings':
        return 'Group and channel settings';
      case 'messages':
        return 'Messages';
      default:
        return key;
    }
  }

  Widget _activityList() {
    if (_isLoading && _items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.cloud_off_outlined,
                color: ZenoraThemeColors.of(context).secondaryText,
                size: 36,
              ),
              const SizedBox(height: 12),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: ZenoraThemeColors.of(context).secondaryText,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 14),
              OutlinedButton(
                onPressed: () => _loadFirstPage(),
                child: Text('Try Again'),
              ),
            ],
          ),
        ),
      );
    }
    if (_items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const SizedBox(height: 92),
          Icon(
            Icons.history_toggle_off_outlined,
            color: ZenoraThemeColors.of(context).secondaryText,
            size: 48,
          ),
          const SizedBox(height: 14),
          const Center(
            child: Text(
              'No recent actions',
              style: TextStyle(
                color: ZenoraThemeColors.of(context).primaryText,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 6),
          const Center(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 28),
              child: Text(
                'There are no recorded admin actions for this room in the available period.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: ZenoraThemeColors.of(context).secondaryText,
                  fontSize: 13,
                ),
              ),
            ),
          ),
        ],
      );
    }

    final leadingLoader = _hasMore || _isLoadingOlder;
    return ListView.builder(
      controller: _scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: _items.length + (leadingLoader ? 1 : 0),
      itemBuilder: (context, index) {
        if (leadingLoader && index == 0) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Center(
              child: _isLoadingOlder
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : TextButton(
                      onPressed: _loadOlder,
                      child: Text('Load older actions'),
                    ),
            ),
          );
        }
        final itemIndex = leadingLoader ? index - 1 : index;
        final item = _items[itemIndex];
        final previous = itemIndex > 0 ? _items[itemIndex - 1] : null;
        final showDay = previous == null ||
            _dayKey(previous.createdAt) != _dayKey(item.createdAt);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showDay) _dayHeader(item.createdAt),
            _activityTile(item),
          ],
        );
      },
    );
  }

  Widget _dayHeader(String value) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
      child: Center(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: ZenoraThemeColors.of(context).surfaceSecondary.withOpacity(0.75),
            borderRadius: BorderRadius.circular(30),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
            child: Text(
              _dayLabel(value),
              style: TextStyle(
                color: ZenoraThemeColors.of(context).primaryText,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _activityTile(ZenoraRoomActivityItem item) {
    final actor = item.actorName.trim().isNotEmpty
        ? item.actorName.trim()
        : item.actorUsername.trim().isNotEmpty
            ? '@' + item.actorUsername.trim()
            : 'User ' + item.actorUserId.toString();
    final eventLabel =
        ZenoraRoomActivityRepository.eventLabels[item.eventType] ??
            'Admin activity';
    final isSystemEvent = const <String>{
      'member.joined',
      'member.left',
      'member.removed',
      'room.title_changed',
      'room.about_changed',
      'room.username_changed',
      'room.photo_changed',
      'message.pinned',
      'message.unpinned',
    }.contains(item.eventType);

    if (isSystemEvent) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
        child: Center(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 520),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              color: ZenoraThemeColors.of(context).surface.withOpacity(0.86),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: ZenoraThemeColors.of(context).surfaceSecondary),
            ),
            child: Column(
              children: [
                Text(
                  item.summary.isNotEmpty ? item.summary : eventLabel,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: ZenoraThemeColors.of(context).primaryText,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  _timeLabel(item.createdAt),
                  style: TextStyle(
                    color: ZenoraThemeColors.of(context).secondaryText,
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final changeWidgets = _changeWidgets(item);
    final target = item.targetName.trim();
    final message = item.messageSnapshot;
    final messageText = (message['text'] ?? '').toString().trim();
    final fileName = (message['file_name'] ?? '').toString().trim();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: Container(
        decoration: BoxDecoration(
          color: ZenoraThemeColors.of(context).surface,
          borderRadius: BorderRadius.circular(17),
          border: Border.all(color: ZenoraThemeColors.of(context).surfaceSecondary),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 11),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ProfileAvatarWidget(
                text: actor,
                imagePath: item.actorAvatarPath,
                authenticatedImage: true,
                avatarIdentity: item.actorUserId.toString(),
                imageWidth: 42,
                imageHeight: 42,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            actor,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: ZenoraThemeColors.of(context).primaryText,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _timeLabel(item.createdAt),
                          style: TextStyle(
                            color: ZenoraThemeColors.of(context).secondaryText,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      eventLabel,
                      style: TextStyle(
                        color: ZenoraThemeColors.of(context).primaryAccent,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (item.summary.trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        item.summary,
                        style: TextStyle(
                          color: ZenoraThemeColors.of(context).primaryText,
                          fontSize: 12,
                        ),
                      ),
                    ],
                    if (target.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Member: ' + target,
                        style: TextStyle(
                          color: ZenoraThemeColors.of(context).secondaryText,
                          fontSize: 11,
                        ),
                      ),
                    ],
                    if (changeWidgets.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      ...changeWidgets,
                    ],
                    if (messageText.isNotEmpty || fileName.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: ZenoraThemeColors.of(context).appBackground,
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.eventType == 'message.deleted'
                                  ? 'Deleted message snapshot'
                                  : 'Message snapshot',
                              style: TextStyle(
                                color: ZenoraThemeColors.of(context).secondaryText,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (messageText.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                messageText,
                                maxLines: 4,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: ZenoraThemeColors.of(context).primaryText,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                            if (fileName.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  Icon(
                                    Icons.attach_file,
                                    color: ZenoraThemeColors.of(context).secondaryText,
                                    size: 14,
                                  ),
                                  const SizedBox(width: 3),
                                  Expanded(
                                    child: Text(
                                      fileName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: ZenoraThemeColors.of(context).secondaryText,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _changeWidgets(ZenoraRoomActivityItem item) {
    final before = item.previousData;
    final after = item.newData;
    final keys = <String>{...before.keys, ...after.keys}.toList()..sort();
    final result = <Widget>[];

    for (final key in keys) {
      final oldValue = _valueLabel(before[key]);
      final newValue = _valueLabel(after[key]);
      if (oldValue == newValue || before[key] == null && after[key] == null) {
        continue;
      }
      result.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 106,
                child: Text(
                  _fieldLabel(key),
                  style: TextStyle(
                    color: ZenoraThemeColors.of(context).secondaryText,
                    fontSize: 11,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  oldValue + '  →  ' + newValue,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: ZenoraThemeColors.of(context).primaryText,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return result;
  }

  String _fieldLabel(String key) {
    const labels = <String, String>{
      'name': 'Name',
      'room_bio': 'Description',
      'room_chat_id': 'Public username',
      'avatar_path': 'Photo',
      'allow_messages': 'Send messages',
      'allow_stickers': 'Stickers',
      'allow_photos': 'Photos',
      'allow_videos': 'Videos',
      'allow_video_notes': 'Video messages',
      'allow_reactions': 'Reactions',
      'allow_gifs': 'GIFs',
      'allow_music': 'Music',
      'allow_voice': 'Voice messages',
      'allow_forwards': 'Forwarding',
      'allow_member_add': 'Add members',
      'title': 'Admin title',
      'can_manage_info': 'Change info',
      'can_ban': 'Ban users',
      'can_mute': 'Restrict users',
      'can_delete_messages': 'Delete messages',
      'can_pin_messages': 'Pin messages',
      'can_post_messages': 'Post messages',
      'can_edit_messages': 'Edit messages',
      'can_manage_admins': 'Manage admins',
      'can_invite_users': 'Invite users',
    };
    return labels[key] ?? key.replaceAll('_', ' ');
  }

  String _valueLabel(dynamic value) {
    if (value == true || value == 1 || value == '1') return 'Enabled';
    if (value == false || value == 0 || value == '0') return 'Disabled';
    if (value == null || value.toString().isEmpty) return '—';
    if (value is List) {
      return value.isEmpty ? 'None' : value.join(', ');
    }
    if (value is Map) return 'Updated';
    return value.toString();
  }

  DateTime? _dateTime(String value) {
    final raw = value.trim();
    if (raw.isEmpty) return null;
    return DateTime.tryParse(raw.contains('T') ? raw : raw.replaceFirst(' ', 'T'));
  }

  String _dayKey(String value) {
    final date = _dateTime(value);
    if (date == null) return 'unknown';
    return date.year.toString() +
        '-' +
        date.month.toString().padLeft(2, '0') +
        '-' +
        date.day.toString().padLeft(2, '0');
  }

  String _dayLabel(String value) {
    final date = _dateTime(value)?.toLocal();
    if (date == null) return 'Recent activity';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final eventDay = DateTime(date.year, date.month, date.day);
    if (eventDay == today) return 'Today';
    if (eventDay == today.subtract(const Duration(days: 1))) {
      return 'Yesterday';
    }
    const months = <String>[
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return date.day.toString() +
        ' ' +
        months[date.month - 1] +
        ' ' +
        date.year.toString();
  }

  String _timeLabel(String value) {
    final date = _dateTime(value)?.toLocal();
    if (date == null) return '';
    return date.hour.toString().padLeft(2, '0') +
        ':' +
        date.minute.toString().padLeft(2, '0');
  }

  String _actorName(ZenoraRoomActivityActor actor) {
    if (actor.name.trim().isNotEmpty) return actor.name.trim();
    if (actor.username.trim().isNotEmpty) {
      return '@' + actor.username.trim();
    }
    return 'User ' + actor.id.toString();
  }

  String _errorMessage(Object error) {
    final code = error is ZenoraApiException
        ? error.message
        : error.toString().replaceFirst('Exception: ', '');
    switch (code) {
      case 'FORBIDDEN':
        return 'You do not have permission to view this room activity.';
      case 'ROOM_NOT_FOUND':
        return 'This room is no longer available.';
      case 'ROOM_REQUIRED':
        return 'This room could not be identified.';
      default:
        return 'Could not load recent actions: ' + code;
    }
  }

  Future<void> _refresh() async {
    await _loadFirstPage();
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ZenoraThemeColors.of(context).appBackground,
      appBar: AppBar(
        backgroundColor: ZenoraThemeColors.of(context).surface,
        leading: IconButton(
          tooltip: 'Back',
          onPressed: () => context.pop(),
          icon: Icon(Icons.arrow_back, color: ZenoraThemeColors.of(context).primaryText),
        ),
        title: _isSearching
            ? TextField(
                controller: _searchController,
                autofocus: true,
                onChanged: _onSearchChanged,
                style: TextStyle(color: ZenoraThemeColors.of(context).primaryText),
                decoration: InputDecoration(
                  hintText: 'Search recent actions',
                  hintStyle: TextStyle(color: ZenoraThemeColors.of(context).secondaryText),
                  border: InputBorder.none,
                ),
              )
            : Text(
                'Recent Actions',
                style: TextStyle(
                  color: ZenoraThemeColors.of(context).primaryText,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
        actions: [
          IconButton(
            tooltip: 'Search',
            onPressed: _toggleSearch,
            icon: Icon(
              _isSearching ? Icons.close : Icons.search,
              color: ZenoraThemeColors.of(context).primaryText,
            ),
          ),
          IconButton(
            tooltip: 'Filter',
            onPressed: _openFilters,
            icon: Icon(
              Icons.filter_list,
              color: ZenoraThemeColors.of(context).primaryText,
            ),
          ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: _refresh,
            icon: Icon(
              Icons.refresh,
              color: ZenoraThemeColors.of(context).primaryText,
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: ZenoraThemeColors.of(context).surface,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            child: Row(
              children: [
                Icon(
                  Icons.info_outline,
                  color: ZenoraThemeColors.of(context).secondaryText,
                  size: 15,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    'Only the last ' +
                        _retentionHours.toString() +
                        ' hours of admin activity are retained.',
                    style: TextStyle(
                      color: ZenoraThemeColors.of(context).secondaryText,
                      fontSize: 11,
                    ),
                  ),
                ),
                if (_appliedEventTypes != null ||
                    _appliedActorIds != null ||
                    _searchController.text.trim().isNotEmpty)
                  TextButton(
                    onPressed: () async {
                      _searchDebounce?.cancel();
                      _searchController.clear();
                      setState(() {
                        _appliedEventTypes = null;
                        _appliedActorIds = null;
                      });
                      await _loadFirstPage();
                    },
                    child: Text(
                      'Clear',
                      style: TextStyle(fontSize: 11),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: _activityList(),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActivityFilterDraft {
  final Set<String> eventTypes;
  final Set<int> actorIds;

  const _ActivityFilterDraft({
    required this.eventTypes,
    required this.actorIds,
  });
}
