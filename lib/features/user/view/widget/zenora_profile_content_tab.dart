import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:open_file/open_file.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_voice_playback_service.dart';
import 'package:telware_cross_platform/features/chat/view/screens/chat_screen.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_media_viewer.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_profile_repository.dart';

/// Content body used by the existing profile TabBarView. It is not a route or
/// a new page: the original Telware profile surface and tab navigation remain.
class ZenoraProfileContentTab extends ConsumerStatefulWidget {
  const ZenoraProfileContentTab({
    super.key,
    required this.kind,
    required this.roomId,
    required this.otherUserId,
    required this.localChats,
  });

  final String kind;
  final int roomId;
  final String otherUserId;
  final List<ChatModel> localChats;

  @override
  ConsumerState<ZenoraProfileContentTab> createState() =>
      _ZenoraProfileContentTabState();
}

class _ZenoraProfileContentTabState
    extends ConsumerState<ZenoraProfileContentTab> {
  static final Map<String, Future<Uint8List?>> _previewCache =
      <String, Future<Uint8List?>>{};

  final ScrollController _scrollController = ScrollController();
  final List<Map<String, dynamic>> _items = <Map<String, dynamic>>[];
  Map<String, dynamic>? _cursor;
  bool _loading = false;
  bool _hasMore = true;
  Object? _error;
  String? _playingVoiceKey;

  ZenoraProfileRepository get _repository =>
      ref.read(zenoraProfileRepositoryProvider);

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(covariant ZenoraProfileContentTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.kind != widget.kind ||
        oldWidget.roomId != widget.roomId ||
        oldWidget.otherUserId != widget.otherUserId) {
      _items.clear();
      _cursor = null;
      _hasMore = true;
      _error = null;
      _load();
    }
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients || _loading || !_hasMore) return;
    if (_scrollController.position.extentAfter < 480) _load();
  }

  Future<void> _load() async {
    if (_loading || !_hasMore) return;
    if (widget.kind != 'groups' && widget.roomId <= 0) {
      setState(() {
        _hasMore = false;
        _loading = false;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      late final List<Map<String, dynamic>> incoming;
      late final bool more;
      if (widget.kind == 'groups') {
        incoming = await _repository.fetchCommonGroups(
          otherUserId: widget.otherUserId,
          localChats: widget.localChats,
        );
        more = false;
      } else if (widget.kind == 'media') {
        final response = await _repository.fetchMediaPage(
          roomId: widget.roomId,
          cursor: _cursor,
        );
        incoming = _asRows(response['items']);
        more = response['has_before'] == true;
        if (incoming.isNotEmpty) {
          final last = incoming.last;
          _cursor = <String, dynamic>{
            'message_id': last['message_id'],
            'sort_order': last['sort_order'],
            'upload_id': last['upload_id'],
          };
        }
      } else {
        final response = await _repository.fetchSharedPage(
          roomId: widget.roomId,
          type: widget.kind,
          cursor: _cursor,
          limit: 30,
        );
        incoming = _asRows(response['items']);
        more = response['has_more'] == true;
        final next = response['next_cursor'];
        if (next is Map) _cursor = Map<String, dynamic>.from(next);
      }
      if (!mounted) return;
      setState(() {
        _items.addAll(incoming);
        _hasMore = more;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
        _hasMore = false;
      });
    }
  }

  List<Map<String, dynamic>> _asRows(dynamic value) {
    if (value is! List) return <Map<String, dynamic>>[];
    return value.whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  String _text(dynamic value) => (value ?? '').toString().trim();

  String _formatBytes(dynamic raw) {
    final bytes = int.tryParse(_text(raw)) ?? 0;
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  String _formatDate(dynamic raw) {
    final value = _text(raw);
    if (value.isEmpty) return '';
    final date = DateTime.tryParse(value.replaceFirst(' ', 'T'));
    if (date == null) return value;
    return '${date.year}/${date.month.toString().padLeft(2, '0')}/${date.day.toString().padLeft(2, '0')}';
  }

  Future<Uint8List?> _loadPreview(String url) {
    final key = url.trim();
    if (key.isEmpty) return Future<Uint8List?>.value(null);
    final existing = _previewCache[key];
    if (existing != null) return existing;
    final future = _repository.downloadPreview(key);
    _previewCache[key] = future;
    while (_previewCache.length > 180) {
      _previewCache.remove(_previewCache.keys.first);
    }
    return future;
  }

  Widget _preview(String url, {BoxFit fit = BoxFit.cover}) {
    return FutureBuilder<Uint8List?>(
      future: _loadPreview(url),
      builder: (context, snapshot) {
        if (snapshot.hasData && snapshot.data != null) {
          return Image.memory(snapshot.data!, fit: fit, gaplessPlayback: true);
        }
        if (snapshot.hasError) {
          return const Center(child: Icon(Icons.broken_image_outlined));
        }
        return const Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        );
      },
    );
  }

  String _mediaDownloadUrl(Map<String, dynamic> item) =>
      _repository.secureMediaUrl(item['file_url']);

  List<Map<String, dynamic>> _viewerItems() {
    return _items.map((item) {
      final name = _text(item['original_name']).isEmpty
          ? 'media'
          : _text(item['original_name']);
      return <String, dynamic>{
        'uploadId': item['upload_id'] ?? item['id'] ?? 0,
        'message_id': item['message_id'] ?? 0,
        'fileName': name,
        'mime': item['mime'] ?? 'application/octet-stream',
        'mediaKind': item['media_kind'] ?? '',
        'thumbnailUrl': item['thumbnail_url'] ?? '',
        'downloadUrl': _mediaDownloadUrl(item),
        'caption': item['caption'] ?? '',
        'sender_display_name': item['sender_display_name'] ?? '',
        'sender_username': item['sender_username'] ?? '',
        'created_at': item['created_at'] ?? '',
      };
    }).toList();
  }

  Future<void> _openMedia(int index) async {
    final items = _viewerItems();
    if (items.isEmpty) return;
    final item = _items[index];
    await showZenoraMediaViewer(
      context: context,
      items: items,
      initialIndex: index,
      caption: _text(item['caption']),
      senderName: _text(item['sender_display_name']).isNotEmpty
          ? _text(item['sender_display_name'])
          : _text(item['sender_username']),
      timestamp: DateTime.tryParse(_text(item['created_at'])) ?? DateTime.now(),
      messageKey: 'profile-${widget.roomId}-${item['message_id']}',
      roomId: widget.roomId,
      messageId: int.tryParse(_text(item['message_id'])) ?? 0,
      uploadId: int.tryParse(_text(item['upload_id'])) ?? 0,
    );
  }

  Future<String> _downloadItem(Map<String, dynamic> item) async {
    final url = _mediaDownloadUrl(item);
    if (url.isEmpty) throw const ZenoraApiException('Media URL is unavailable.', 404);
    final rawName = _text(item['original_name']);
    final safeName = rawName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final fileName = safeName.isEmpty ? 'zenora-media' : safeName;
    final key = 'profile-${widget.roomId}-${item['message_id']}-${item['upload_id']}';
    return ZenoraApiClient.instance.downloadProtectedMedia(
      url: url,
      fileName: fileName,
      cacheKey: key,
    );
  }

  Future<void> _openFile(Map<String, dynamic> item) async {
    try {
      final path = await _downloadItem(item);
      await OpenFile.open(path);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open file: $error')),
      );
    }
  }

  Future<void> _toggleVoice(Map<String, dynamic> item) async {
    final key = 'profile-voice-${item['message_id']}-${item['upload_id']}';
    try {
      final path = await _downloadItem(item);
      await ZenoraVoicePlaybackService.instance.togglePlay(
        messageKey: key,
        filePath: path,
      );
      if (mounted) setState(() => _playingVoiceKey = key);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Voice message could not be played: $error')),
      );
    }
  }

  Widget _buildMediaGrid() {
    return GridView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.all(4),
      itemCount: _items.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 3,
        mainAxisSpacing: 3,
      ),
      itemBuilder: (context, index) {
        final item = _items[index];
        return InkWell(
          onTap: () => _openMedia(index),
          child: Stack(
            fit: StackFit.expand,
            children: [
              _preview(_text(item['thumbnail_url']).isNotEmpty
                  ? _text(item['thumbnail_url'])
                  : _text(item['file_url'])),
              if (_text(item['mime']).startsWith('video/'))
                const Align(
                  alignment: Alignment.center,
                  child: Icon(Icons.play_circle_fill, color: Colors.white, size: 36),
                ),
              if (item['is_album'] == true)
                const Positioned(
                  right: 6,
                  top: 6,
                  child: Icon(Icons.collections, color: Colors.white, size: 18),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildGifGrid() {
    return GridView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.all(8),
      itemCount: _items.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
      ),
      itemBuilder: (context, index) {
        final item = _items[index];
        return InkWell(
          onTap: () => _openMedia(index),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: _preview(
              _text(item['thumbnail_url']).isNotEmpty
                  ? _text(item['thumbnail_url'])
                  : _text(item['file_url']),
              fit: BoxFit.contain,
            ),
          ),
        );
      },
    );
  }

  Widget _buildRows() {
    if (widget.kind == 'groups') {
      return ListView.builder(
        controller: _scrollController,
        itemCount: _items.length,
        itemBuilder: (context, index) {
          final item = _items[index];
          final id = _text(item['id']);
          final chat = widget.localChats.cast<ChatModel?>().firstWhere(
            (entry) => entry?.id == id,
            orElse: () => null,
          );
          return ListTile(
            leading: CircleAvatar(
              child: _text(item['avatar_path']).isEmpty
                  ? const Icon(Icons.group_outlined)
                  : ClipOval(
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: _preview(
                          ZenoraApiClient.instance.avatarThumbnailUrl(item['avatar_path']),
                        ),
                      ),
                    ),
            ),
            title: Text(_text(item['name']).isEmpty ? 'Group' : _text(item['name'])),
            subtitle: Text('${_text(item['member_count'])} members'),
            trailing: const Icon(Icons.chevron_right),
            onTap: chat == null
                ? null
                : () => context.push(ChatScreen.route, extra: chat),
          );
        },
      );
    }

    return ListView.separated(
      controller: _scrollController,
      itemCount: _items.length,
      separatorBuilder: (_, __) => const Divider(height: 1, indent: 64),
      itemBuilder: (context, index) {
        final item = _items[index];
        final name = _text(item['original_name']).isEmpty
            ? _text(item['label']).isEmpty ? 'File' : _text(item['label'])
            : _text(item['original_name']);
        if (widget.kind == 'voice') {
          final key = 'profile-voice-${item['message_id']}-${item['upload_id']}';
          return ListTile(
            leading: StreamBuilder(
              stream: ZenoraVoicePlaybackService.instance.playerStateStream,
              builder: (context, snapshot) {
                final active = ZenoraVoicePlaybackService.instance.activeMessageKey.value == key;
                final playing = active && (snapshot.data?.playing ?? false);
                return IconButton(
                  icon: Icon(playing ? Icons.pause_circle : Icons.play_circle),
                  onPressed: () => _toggleVoice(item),
                );
              },
            ),
            title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text([
              _formatDate(item['created_at']),
              if (_text(item['media_duration']).isNotEmpty) _text(item['media_duration']) + ' sec',
            ].where((part) => part.isNotEmpty).join(' · ')),
            trailing: const Icon(Icons.graphic_eq),
          );
        }
        return ListTile(
          leading: const CircleAvatar(child: Icon(Icons.insert_drive_file_outlined)),
          title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text([
            _formatBytes(item['size_bytes']),
            _formatDate(item['created_at']),
          ].where((part) => part.isNotEmpty).join(' · ')),
          trailing: const Icon(Icons.download_outlined),
          onTap: () => _openFile(item),
        );
      },
    );
  }

  String _emptyLabel() {
    switch (widget.kind) {
      case 'media': return 'No media shared in this conversation yet.';
      case 'files': return 'No files shared in this conversation yet.';
      case 'voice': return 'No voice messages in this conversation yet.';
      case 'gifs': return 'No GIFs shared in this conversation yet.';
      case 'groups': return 'No groups in common.';
      default: return 'No content available.';
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null && _items.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_outlined, size: 36),
            const SizedBox(height: 8),
            const Text('Could not load content.'),
            TextButton(onPressed: () {
              _hasMore = true;
              _load();
            }, child: const Text('Retry')),
          ],
        ),
      );
    }
    if (_items.isEmpty && _loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_items.isEmpty && !_loading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.folder_open_outlined, size: 42),
            const SizedBox(height: 10),
            Text(_emptyLabel()),
          ],
        ),
      );
    }

    return Stack(
      children: [
        if (widget.kind == 'media') _buildMediaGrid()
        else if (widget.kind == 'gifs') _buildGifGrid()
        else _buildRows(),
        if (_loading)
          const Positioned(
            left: 0,
            right: 0,
            bottom: 8,
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          ),
      ],
    );
  }
}
