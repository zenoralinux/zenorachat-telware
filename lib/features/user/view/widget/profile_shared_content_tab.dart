import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_music_playback_service.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_music_track_row.dart';
import 'package:open_file/open_file.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_profile_repository.dart';

typedef ProfileSharedMediaTap = Future<void> Function(
  Map<String, dynamic> item,
);
typedef ProfileCommonGroupTap = Future<void> Function(
  Map<String, dynamic> group,
);
typedef ProfileMemberTap = Future<void> Function(
  Map<String, dynamic> member,
);

/// Content for the existing Telegram-style profile tabs. The widget only
/// supplies data to Telware's existing page; it does not add a route or page.
class ProfileSharedContentTab extends StatefulWidget {
  final String type;
  final int roomId;
  final int profileUserId;
  final bool enabled;
  final ProfileSharedMediaTap? onOpenMedia;
  final ProfileCommonGroupTap? onOpenGroup;
  final ProfileMemberTap? onOpenUser;

  const ProfileSharedContentTab({
    super.key,
    required this.type,
    required this.roomId,
    required this.profileUserId,
    this.enabled = true,
    this.onOpenMedia,
    this.onOpenGroup,
    this.onOpenUser,
  });

  @override
  State<ProfileSharedContentTab> createState() =>
      _ProfileSharedContentTabState();
}

class _ProfileSharedContentTabState extends State<ProfileSharedContentTab>
    with AutomaticKeepAliveClientMixin<ProfileSharedContentTab> {
  final ZenoraProfileRepository _repository =
      ZenoraProfileRepository.instance;
  List<Map<String, dynamic>> _items = <Map<String, dynamic>>[];
  Map<String, dynamic>? _cursor;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  String? _error;
  String _memberQuery = '';
  Timer? _memberSearchTimer;
  final ScrollController _scrollController = ScrollController();
  int _requestGeneration = 0;
  bool _hasLoaded = false;
  bool _paginationError = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
    if (widget.enabled) _load(reset: true);
  }

  @override
  void dispose() {
    _memberSearchTimer?.cancel();
    _scrollController
      ..removeListener(_handleScroll)
      ..dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ProfileSharedContentTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    final identityChanged = oldWidget.type != widget.type ||
        oldWidget.roomId != widget.roomId ||
        oldWidget.profileUserId != widget.profileUserId;
    if (identityChanged) {
      _requestGeneration++;
      _hasLoaded = false;
      _items = <Map<String, dynamic>>[];
      _cursor = null;
      _hasMore = false;
      _loading = false;
      _loadingMore = false;
      _error = null;
      _paginationError = false;
      if (widget.enabled) _load(reset: true);
    } else if (!oldWidget.enabled && widget.enabled && !_hasLoaded) {
      _load(reset: true);
    }
  }

  String _cursorIdentity(Map<String, dynamic>? cursor) {
    if (cursor == null) return '';
    return [
      cursor['message_id'] ?? '',
      cursor['sort_order'] ?? '',
      cursor['upload_id'] ?? '',
      cursor['before_id'] ?? '',
    ].join(':');
  }

  void _handleScroll() {
    if (!widget.enabled || !_scrollController.hasClients ||
        _loading || _loadingMore || !_hasMore || _paginationError) {
      return;
    }
    if (_scrollController.position.extentAfter < 480) {
      _load(reset: false);
    }
  }

  void _checkViewportForMore() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _handleScroll();
    });
  }

  Future<void> _load({required bool reset}) async {
    if (!widget.enabled) return;
    if (!reset &&
        (_loading || _loadingMore || !_hasMore || _cursor == null)) {
      return;
    }
    if (widget.type != 'groups' && widget.roomId <= 0) {
      if (!mounted) return;
      setState(() {
        _items = <Map<String, dynamic>>[];
        _cursor = null;
        _hasMore = false;
        _loading = false;
        _loadingMore = false;
        _error = null;
        _hasLoaded = true;
      });
      return;
    }

    final requestGeneration = ++_requestGeneration;
    final requestCursor = reset || _cursor == null
        ? null
        : Map<String, dynamic>.from(_cursor!);
    if (mounted) {
      setState(() {
        _loading = reset;
        _loadingMore = !reset;
        _error = null;
        _paginationError = false;
      });
    }
    try {
      final result = widget.type == 'groups'
          ? <String, dynamic>{
              'items': await _repository.fetchCommonGroups(
                widget.profileUserId,
              ),
              'has_more': false,
              'next_cursor': null,
            }
          : await _repository.fetchContentPage(
              roomId: widget.roomId,
              type: widget.type,
              cursor: requestCursor,
              search: widget.type == 'members' ? _memberQuery : null,
            );
      final nextItems = (result['items'] as List? ?? const <dynamic>[])
          .whereType<Map>()
          .map((item) => item.map(
                (key, value) => MapEntry(key.toString(), value),
              ))
          .toList();
      final rawCursor = result['next_cursor'];
      final nextCursor = rawCursor is Map
          ? rawCursor.map((key, value) => MapEntry(key.toString(), value))
          : null;
      final cursorAdvanced = nextCursor != null &&
          _cursorIdentity(nextCursor) != _cursorIdentity(requestCursor);
      if (!mounted || requestGeneration != _requestGeneration) return;
      setState(() {
        if (reset) {
          _items = nextItems;
        } else {
          final known = _items.map(_itemKey).toSet();
          for (final item in nextItems) {
            if (known.add(_itemKey(item))) _items.add(item);
          }
        }
        _cursor = nextCursor;
        _hasMore = result['has_more'] == true && cursorAdvanced;
        _loading = false;
        _loadingMore = false;
        _error = null;
        _hasLoaded = true;
        _paginationError = false;
      });
      if (_hasMore) _checkViewportForMore();
    } catch (error) {
      if (!mounted || requestGeneration != _requestGeneration) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        _error = reset || _items.isEmpty
            ? 'Could not load this section. Tap to retry.'
            : null;
        _paginationError = !reset && _items.isNotEmpty;
      });
      debugPrint('[Zenora profile] ' + widget.type + ' tab failed: ' + error.toString());
    }
  }

  String _itemKey(Map<String, dynamic> item) {
    return [
      item['message_id'] ?? item['id'] ?? '',
      item['sort_order'] ?? '',
      item['upload_id'] ?? '',
    ].join(':');
  }

  String _emptyText() {
    switch (widget.type) {
      case 'media':
        return 'No photos or videos in this conversation.';
      case 'files':
        return 'No shared files.';
      case 'music':
        return 'No music shared.';
      case 'voice':
        return 'No voice messages or video messages.';
      case 'gifs':
        return 'No GIFs shared.';
      case 'groups':
        return 'No common groups.';
      case 'members':
        return _memberQuery.isEmpty
            ? 'No members to display.'
            : 'No members match this search.';
      default:
        return 'Nothing to show.';
    }
  }

  String _fileName(Map<String, dynamic> item) {
    if (widget.type == 'music') {
      final title = (item['title'] ?? '').toString().trim();
      if (title.isNotEmpty) return title;
    }
    final name = (item['original_name'] ?? item['name'] ?? '').toString().trim();
    return name.isEmpty ? 'Shared file' : name;
  }

  String _formatSize(dynamic value) {
    final bytes = int.tryParse((value ?? '').toString()) ?? 0;
    if (bytes <= 0) return '';
    if (bytes < 1024) return bytes.toString() + ' B';
    if (bytes < 1024 * 1024) {
      return (bytes / 1024).toStringAsFixed(1) + ' KB';
    }
    return (bytes / (1024 * 1024)).toStringAsFixed(1) + ' MB';
  }

  String _formatDuration(dynamic value) {
    final seconds = (value is num
            ? value.toInt()
            : int.tryParse((value ?? '').toString()) ?? 0)
        .clamp(0, 86400);
    final minutes = seconds ~/ 60;
    final remainder = seconds % 60;
    return minutes.toString().padLeft(2, '0') +
        ':' +
        remainder.toString().padLeft(2, '0');
  }

  bool _isVideo(Map<String, dynamic> item) {
    final kind = (item['media_kind'] ?? '').toString().toLowerCase();
    final mime = (item['mime'] ?? item['mime_type'] ?? '')
        .toString()
        .toLowerCase();
    return kind == 'video' ||
        kind == 'video_note' ||
        mime.startsWith('video/');
  }

  Future<void> _openFile(Map<String, dynamic> item) async {
    try {
      final path = await _repository.downloadSharedFile(
        item,
        roomId: widget.roomId,
      );
      await OpenFile.open(path);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Download failed. Please try again.')),
        );
      }
      debugPrint('[Zenora profile] shared file download failed: ' + error.toString());
    }
  }

  Widget _buildMediaGrid({required bool gifs}) {
    return GridView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.all(3),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 3,
        mainAxisSpacing: 3,
      ),
      itemCount: _items.length,
      itemBuilder: (context, index) {
        final item = _items[index];
        return InkWell(
          onTap: () async {
            if (widget.onOpenMedia != null) {
              await widget.onOpenMedia!(item);
            } else {
              await _openFile(item);
            }
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              FutureBuilder<Uint8List?>(
                future: _repository.downloadItemThumbnail(item),
                builder: (context, snapshot) {
                  if (snapshot.data != null) {
                    return Image.memory(
                      snapshot.data!,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                    );
                  }
                  return Container(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                    child: const Center(
                      child: Icon(Icons.image_outlined, size: 28),
                    ),
                  );
                },
              ),
              if (_isVideo(item))
                const Positioned(
                  right: 6,
                  bottom: 6,
                  child: Icon(
                    Icons.play_circle_fill_rounded,
                    color: Colors.white,
                    shadows: <Shadow>[
                      Shadow(color: Colors.black54, blurRadius: 5),
                    ],
                  ),
                ),
              if (gifs)
                const Positioned(
                  left: 5,
                  bottom: 5,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.all(Radius.circular(4)),
                    ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                      child: Text(
                        'GIF',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildFileList() {
    return ListView.separated(
      controller: _scrollController,
      padding: widget.type == 'music'
          ? EdgeInsets.zero
          : const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      itemCount: _items.length,
      separatorBuilder: (_, __) => widget.type == 'music'
          ? const Divider(height: 1, indent: 90, endIndent: 16,
              color: Palette.background)
          : const Divider(height: 1),
      itemBuilder: (context, index) {
        final item = _items[index];
        if (widget.type == 'music') {
          final track = ZenoraMusicTrack.fromApi(
            item,
            ZenoraApiClient.instance,
            fallbackRoomId: widget.roomId.toString(),
          );
          return ZenoraMusicTrackRow(track: track);
        }
        final name = _fileName(item);
        final size = _formatSize(item['size_bytes']);
        final date = (item['created_at'] ?? '').toString();
        final duration = _formatDuration(item['media_duration']);
        final artist = (item['artist'] ?? '').toString().trim();
        final album = (item['album'] ?? '').toString().trim();
        final kind = (item['media_kind'] ?? '').toString().toLowerCase();
        final isVideoNote = kind == 'video_note';
        return ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
          leading: CircleAvatar(
            backgroundColor: Theme.of(context).colorScheme.primaryContainer,
            child: Icon(
              widget.type == 'voice'
                  ? Icons.mic_none_rounded
                  : widget.type == 'music'
                      ? Icons.music_note_rounded
                      : Icons.insert_drive_file_outlined,
              color: Theme.of(context).colorScheme.onPrimaryContainer,
            ),
          ),
          title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            <String>[
              if (widget.type == 'music' && artist.isNotEmpty) artist,
              if (widget.type == 'music' && album.isNotEmpty) album,
              size,
              duration,
              date,
            ].where((value) => value.isNotEmpty).join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: widget.type == 'voice'
              ? (isVideoNote && widget.onOpenMedia != null
                  ? IconButton(
                      tooltip: 'Open video message',
                      onPressed: () => widget.onOpenMedia!(item),
                      icon: const Icon(Icons.play_circle_outline_rounded),
                    )
                  : _VoicePlaybackButton(
                      item: item,
                      roomId: widget.roomId,
                      repository: _repository,
                    ))
              : widget.type == 'music'
                  ? _VoicePlaybackButton(
                      item: item,
                      roomId: widget.roomId,
                      repository: _repository,
                      isMusic: true,
                    )
                  : const Icon(Icons.download_rounded),
          onTap: widget.type == 'voice' || widget.type == 'music'
              ? null
              : () => _openFile(item),
        );
      },
    );
  }

  Widget _buildGroups() {
    return ListView.separated(
      controller: _scrollController,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      itemCount: _items.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final group = _items[index];
        final title = (group['name'] ?? '').toString().trim();
        final members = (group['member_count'] ?? '').toString();
        return ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
          leading: CircleAvatar(
            backgroundColor: Theme.of(context).colorScheme.primaryContainer,
            child: Icon(
              Icons.group_rounded,
              color: Theme.of(context).colorScheme.onPrimaryContainer,
            ),
          ),
          title: Text(title.isEmpty ? 'Group' : title),
          subtitle: members.isEmpty ? null : Text(members + ' members'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: widget.onOpenGroup == null
              ? null
              : () => widget.onOpenGroup!(group),
        );
      },
    );
  }

  Widget _buildMemberSearchField() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: TextField(
        key: const ValueKey<String>('profile-member-search'),
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: 'Search members',
          prefixIcon: const Icon(Icons.search_rounded),
          isDense: true,
          filled: true,
          fillColor: Theme.of(context).colorScheme.surfaceContainerHighest,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
        ),
        onChanged: (value) {
          _memberSearchTimer?.cancel();
          setState(() => _memberQuery = value.trim());
          _memberSearchTimer = Timer(
            const Duration(milliseconds: 350),
            () {
              if (mounted) _load(reset: true);
            },
          );
        },
      ),
    );
  }

  Widget _buildMembers() {
    return ListView.separated(
      controller: _scrollController,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      itemCount: _items.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final member = _items[index];
        final userId = (member['id'] ?? '').toString();
        final username = (member['username'] ?? '').toString().trim();
        final displayName = (member['display_name'] ?? '').toString().trim();
        final title = displayName.isNotEmpty
            ? displayName
            : username.isNotEmpty ? username : 'ZenoraChat user';
        final presence = _repository.presenceLabel(member);
        final isOwner = member['is_owner'] == true ||
            member['is_owner'] == 1 ||
            member['is_owner'] == '1';
        final isAdmin = member['is_room_admin'] == true ||
            member['is_room_admin'] == 1 ||
            member['is_room_admin'] == '1' ||
            (member['is_site_admin'] == true ||
                member['is_site_admin'] == 1 ||
                member['is_site_admin'] == '1');
        final roleLabel = isOwner ? 'Owner' : isAdmin ? 'Admin' : '';
        return ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
          leading: FutureBuilder<Uint8List?>(
            future: _repository.downloadMemberAvatar(member),
            builder: (context, snapshot) {
              final bytes = snapshot.data;
              return CircleAvatar(
                backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                backgroundImage: bytes == null ? null : MemoryImage(bytes),
                child: bytes == null
                    ? Text(title.isEmpty ? '?' : title.substring(0, 1).toUpperCase())
                    : null,
              );
            },
          ),
          title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            roleLabel.isEmpty ? presence : '$roleLabel · $presence',
            style: TextStyle(
              color: presence == 'online'
                  ? Colors.green
                  : Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12,
            ),
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: userId.isEmpty || widget.onOpenUser == null
              ? null
              : () => widget.onOpenUser!(member),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (!widget.enabled && !_hasLoaded) return const SizedBox.shrink();
    if (widget.type == 'members') {
      Widget content;
      if (_loading) {
        content = const Center(child: CircularProgressIndicator());
      } else if (_error != null && _items.isEmpty) {
        content = Center(
          child: TextButton.icon(
            onPressed: () => _load(reset: true),
            icon: const Icon(Icons.refresh_rounded),
            label: Text(_error!),
          ),
        );
      } else if (_items.isEmpty) {
        content = Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              _emptyText(),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        );
      } else {
        content = _buildMembers();
      }
      return Column(
        children: [
          _buildMemberSearchField(),
          Expanded(child: content),
          if (_hasMore)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: _loadingMore ? null : () => _load(reset: false),
                  child: _loadingMore
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(_paginationError ? 'Retry loading members' : 'Load older members'),
                ),
              ),
            ),
        ],
      );
    }

    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _items.isEmpty) {
      return Center(
        child: TextButton.icon(
          onPressed: () => _load(reset: true),
          icon: const Icon(Icons.refresh_rounded),
          label: Text(_error!),
        ),
      );
    }
    if (_items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _emptyText(),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }

    return Column(
      children: [
        Expanded(
          child: widget.type == 'groups'
              ? _buildGroups()
              : widget.type == 'files' ||
                      widget.type == 'voice' ||
                      widget.type == 'music'
                  ? _buildFileList()
                  : _buildMediaGrid(gifs: widget.type == 'gifs'),
        ),
        if (_hasMore)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: _loadingMore ? null : () => _load(reset: false),
                child: _loadingMore
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(_paginationError ? 'Retry loading items' : 'Load older items'),
              ),
            ),
          ),
      ],
    );
  }
}

class _VoicePlaybackButton extends StatefulWidget {
  final Map<String, dynamic> item;
  final int roomId;
  final ZenoraProfileRepository repository;
  final bool isMusic;

  const _VoicePlaybackButton({
    required this.item,
    required this.roomId,
    required this.repository,
    this.isMusic = false,
  });

  @override
  State<_VoicePlaybackButton> createState() => _VoicePlaybackButtonState();
}

class _VoicePlaybackButtonState extends State<_VoicePlaybackButton> {
  final AudioPlayer _player = AudioPlayer();
  bool _busy = false;
  String? _localPath;

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_busy) return;
    if (_player.playing) {
      await _player.pause();
      if (mounted) setState(() {});
      return;
    }
    setState(() => _busy = true);
    try {
      _localPath ??= await widget.repository.downloadSharedFile(
        widget.item,
        roomId: widget.roomId,
      );
      if (_player.processingState == ProcessingState.idle) {
        await _player.setFilePath(_localPath!);
      }
      await _player.play();
    } catch (error) {
      debugPrint('[Zenora profile] voice playback failed: ' + error.toString());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Voice message could not be played.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<PlayerState>(
      stream: _player.playerStateStream,
      builder: (context, snapshot) {
        final playing = snapshot.data?.playing ?? false;
        return IconButton(
          tooltip: playing
              ? (widget.isMusic ? 'Pause music' : 'Pause voice message')
              : (widget.isMusic ? 'Play music' : 'Play voice message'),
          onPressed: _busy ? null : _toggle,
          icon: _busy
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(playing
                  ? Icons.pause_rounded
                  : widget.isMusic
                      ? Icons.music_note_rounded
                      : Icons.play_arrow_rounded),
        );
      },
    );
  }
}
