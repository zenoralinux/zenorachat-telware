import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/sizes.dart';
import 'package:telware_cross_platform/features/chat/view/widget/member_tile_widget.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_privacy_repository.dart';
import 'package:telware_cross_platform/features/user/view/widget/avatar_generator.dart';
import 'package:telware_cross_platform/features/user/view/widget/toolbar_widget.dart';

class PrivacyExceptionsScreen extends ConsumerStatefulWidget {
  const PrivacyExceptionsScreen({
    super.key,
    required this.policyKey,
    required this.effect,
  });

  static const route = '/privacy/exceptions/:policyKey/:effect';
  final String policyKey;
  final String effect;

  @override
  ConsumerState<PrivacyExceptionsScreen> createState() =>
      _PrivacyExceptionsScreenState();
}

class _PrivacyExceptionsScreenState
    extends ConsumerState<PrivacyExceptionsScreen> {
  final ZenoraPrivacyRepository _repository = ZenoraPrivacyRepository.instance;
  final TextEditingController _searchController = TextEditingController();
  List<Map<String, dynamic>> _existing = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _matches = <Map<String, dynamic>>[];
  final Set<int> _selected = <int>{};
  Timer? _searchDebounce;
  int _searchRequestGeneration = 0;
  bool _loading = true;
  bool _searching = false;
  bool _saving = false;
  bool _showPicker = false;
  String? _error;

  bool get _isAllow => widget.effect == 'allow';

  String get _title {
    if (widget.policyKey == ZenoraPrivacyPolicies.lastSeen) {
      return _isAllow ? 'Always Share With' : 'Never Share With';
    }
    return _isAllow ? 'Always Allow' : 'Never Allow';
  }

  int _userId(Map<String, dynamic> row) =>
      int.tryParse((row['user_id'] ?? row['id'] ?? '').toString()) ?? 0;

  String _userName(Map<String, dynamic> row) {
    final name = (row['display_name'] ?? '').toString().trim();
    if (name.isNotEmpty) return name;
    final handle = (row['chat_id'] ?? '').toString().trim();
    return handle.isNotEmpty ? '@$handle' : 'ZenoraChat user';
  }

  String _friendlyError(Object error) {
    final raw = error.toString().replaceFirst(RegExp(r'^Exception:\\s*'), '').trim();
    if (raw.contains('PRIVACY_EXCEPTIONS_SCHEMA_UNAVAILABLE')) {
      return 'The privacy list database needs to be updated on the server. Your selection is kept; try again after the server update.';
    }
    if (raw.contains('PRIVACY_EXCEPTION_WRITE_NOT_CONFIRMED')) {
      return 'The server did not confirm every selected user. Nothing was marked as saved; please try again.';
    }
    if (raw.contains('CSRF_INVALID') || raw.contains('419')) {
      return 'Your session expired. Please try again.';
    }
    if (raw.contains('USER_NOT_FOUND_OR_UNAVAILABLE')) {
      return 'One or more selected users are no longer available.';
    }
    if (raw.contains('PRIVACY_EXCEPTIONS_UPDATE_FAILED')) {
      return 'Could not update your privacy list. Your selection is kept so you can retry.';
    }
    return raw.isEmpty ? 'Something went wrong. Please try again.' : raw;
  }

  @override
  void initState() {
    super.initState();
    _loadExisting();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadExisting() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final users = await _repository.fetchExceptions(
        policyKey: widget.policyKey,
        effect: widget.effect,
      );
      if (!mounted) return;
      setState(() {
        _existing = users;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _friendlyError(error);
      });
    }
  }

  void _onSearchChanged(String query) {
    _searchDebounce?.cancel();
    final generation = ++_searchRequestGeneration;
    setState(() {
      _searching = true;
      _matches = <Map<String, dynamic>>[];
      _error = null;
    });
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted && generation == _searchRequestGeneration) {
        _search(query);
      }
    });
  }

  Future<void> _search(String query) async {
    final generation = ++_searchRequestGeneration;
    final normalizedQuery = query.trim();
    // Match Add Subscribers: show contacts by default and switch to global
    // search once the user has entered at least two characters.
    final scope = normalizedQuery.length >= 2 ? 'all' : 'contacts';

    setState(() {
      _searching = true;
      _error = null;
    });

    try {
      final users = await _repository.searchTargets(
        query: normalizedQuery,
        scope: scope,
      );
      if (!mounted ||
          generation != _searchRequestGeneration ||
          normalizedQuery != _searchController.text.trim()) {
        return;
      }
      final existingIds = _existing.map(_userId).toSet();
      setState(() {
        _matches = users
            .where(
              (user) =>
                  _userId(user) > 0 && !existingIds.contains(_userId(user)),
            )
            .toList(growable: false);
        _searching = false;
      });
    } catch (error) {
      if (!mounted || generation != _searchRequestGeneration) return;
      setState(() {
        _searching = false;
        _error = _friendlyError(error);
      });
    }
  }

  void _openPicker() {
    _searchDebounce?.cancel();
    ++_searchRequestGeneration;
    setState(() {
      _showPicker = true;
      _selected.clear();
      _matches = <Map<String, dynamic>>[];
      _searchController.clear();
      _error = null;
    });
    _search('');
  }

  void _closePicker() {
    _searchDebounce?.cancel();
    ++_searchRequestGeneration;
    setState(() {
      _showPicker = false;
      _selected.clear();
      _matches = <Map<String, dynamic>>[];
      _searchController.clear();
      _searching = false;
      _error = null;
    });
  }

  void _toggleUser(int userId) {
    if (userId <= 0) return;
    if (_selected.contains(userId)) {
      setState(() => _selected.remove(userId));
      return;
    }
    if (_selected.length >= 100) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('You can select up to 100 users.')),
      );
      return;
    }
    setState(() => _selected.add(userId));
  }

  Future<void> _saveSelected() async {
    if (_selected.isEmpty || _saving) return;
    final userIds = _selected.toList(growable: false);
    setState(() => _saving = true);
    try {
      final response = await _repository.updateExceptions(
        policyKey: widget.policyKey,
        effect: widget.effect,
        action: 'add',
        userIds: userIds,
      );
      final appliedCount =
          int.tryParse((response['applied_count'] ?? '').toString()) ?? -1;
      if (appliedCount != userIds.length) {
        throw const ZenoraApiException('PRIVACY_EXCEPTION_WRITE_NOT_CONFIRMED', 502);
      }
      await ref.read(zenoraPrivacyControllerProvider.notifier).refreshCounts();
      if (!mounted) return;
      setState(() {
        _selected.clear();
        _matches = <Map<String, dynamic>>[];
        _searchController.clear();
        _showPicker = false;
        _searching = false;
        _saving = false;
      });
      await _loadExisting();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            userIds.length == 1
                ? '1 user added to the privacy list'
                : '${userIds.length} users added to the privacy list',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _removeUser(int userId) async {
    if (userId <= 0 || _saving) return;
    setState(() => _saving = true);
    try {
      await _repository.updateExceptions(
        policyKey: widget.policyKey,
        effect: widget.effect,
        action: 'remove',
        userIds: [userId],
      );
      await ref.read(zenoraPrivacyControllerProvider.notifier).refreshCounts();
      await _loadExisting();
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = _friendlyError(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _avatar(Map<String, dynamic> user) {
    final avatarSource = (user['avatar_url'] ??
            user['avatar_path'] ??
            user['photo'] ??
            '')
        .toString()
        .trim();
    final displayName = _userName(user);
    final fallback = AvatarGenerator(
      name: displayName,
      backgroundColor: Theme.of(context).colorScheme.primary,
      size: 44,
    );

    if (avatarSource.isEmpty) return fallback;

    // Zenora avatars are protected by the PHP session and privacy policy.
    // Reuse the shared authenticated downloader/cache instead of NetworkImage.
    return FutureBuilder<Uint8List?>(
      future: ZenoraApiClient.instance.downloadAvatarBytes(avatarSource),
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (snapshot.hasError || bytes == null || bytes.isEmpty) {
          return fallback;
        }
        return CircleAvatar(
          radius: 22,
          backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
          backgroundImage: MemoryImage(bytes),
        );
      },
    );
  }

  Widget _buildPickerUsers() {
    if (_searching && _matches.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_matches.isEmpty) {
      final hasQuery = _searchController.text.trim().length >= 2;
      return Center(
        child: Text(
          hasQuery ? 'No users found' : 'No contacts found',
          style: const TextStyle(color: Palette.accentText),
        ),
      );
    }

    return ListView.builder(
      itemCount: _matches.length,
      itemBuilder: (context, index) {
        final user = _matches[index];
        final id = _userId(user);
        final chatId = (user['chat_id'] ?? '').toString().trim();
        final avatarSource = (user['avatar_url'] ??
                user['avatar_path'] ??
                user['photo'] ??
                '')
            .toString()
            .trim();

        return MemberTileWidget(
          text: _userName(user),
          subtext: chatId.isEmpty ? 'ZenoraChat user' : '@$chatId',
          imagePath: avatarSource.isEmpty ? null : avatarSource,
          showSelected: _selected.contains(id),
          onTap: () => _toggleUser(id),
        );
      },
    );
  }

  Widget _buildPickerErrorBanner() {
    if (_error == null) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            Icons.error_outline_rounded,
            color: Theme.of(context).colorScheme.onErrorContainer,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _error!,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onErrorContainer,
                fontSize: 13,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Dismiss',
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() => _error = null),
            icon: Icon(
              Icons.close,
              color: Theme.of(context).colorScheme.onErrorContainer,
              size: 18,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPickerScreen() {
    return Scaffold(
      backgroundColor: Palette.background,
      appBar: AppBar(
        backgroundColor: Palette.secondary,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: _saving ? null : _closePicker,
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Add Users',
              style: TextStyle(
                color: Palette.primaryText,
                fontSize: Sizes.primaryText,
                fontWeight: FontWeight.w500,
              ),
            ),
            Text(
              '${_selected.length} selected',
              style: const TextStyle(
                color: Palette.accentText,
                fontSize: Sizes.secondaryText,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: _saving || _selected.isEmpty ? null : _saveSelected,
            icon: const Icon(Icons.check_rounded),
            label: const Text('Done'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10.0),
            child: TextField(
              controller: _searchController,
              onChanged: _onSearchChanged,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                hintText: 'Add contacts to your privacy list',
                hintStyle: TextStyle(color: Palette.accentText),
                prefixIcon: Icon(Icons.search, color: Palette.accentText),
                border: InputBorder.none,
                focusedBorder: InputBorder.none,
                enabledBorder: InputBorder.none,
              ),
            ),
          ),
          _buildPickerErrorBanner(),
          Expanded(child: _buildPickerUsers()),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_showPicker) return _buildPickerScreen();

    return Scaffold(
      appBar: ToolbarWidget(
        title: _title,
        actions: [
          IconButton(
            tooltip: 'Add users',
            onPressed: _saving || _loading ? null : _openPicker,
            icon: const Icon(Icons.person_add_alt_1_outlined),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_loading) const LinearProgressIndicator(minHeight: 2),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                _error!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _existing.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(28),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.people_outline_rounded,
                                size: 42,
                                color: Palette.accentText,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'No users added',
                                style: theme.textTheme.titleMedium,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Add people whose access should override this privacy setting.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Palette.accentText),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.separated(
                        itemCount: _existing.length,
                        separatorBuilder: (_, __) =>
                            const Divider(height: 1, indent: 72),
                        itemBuilder: (context, index) {
                          final user = _existing[index];
                          final id = _userId(user);
                          return ListTile(
                            leading: _avatar(user),
                            title: Text(
                              _userName(user),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle:
                                (user['chat_id'] ?? '').toString().trim().isEmpty
                                    ? null
                                    : Text('@${user['chat_id']}'),
                            trailing: IconButton(
                              tooltip: 'Remove',
                              onPressed:
                                  _saving ? null : () => _removeUser(id),
                              icon: const Icon(Icons.close),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
