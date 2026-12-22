import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/sizes.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/view/widget/member_tile_widget.dart';
import 'package:telware_cross_platform/features/chat/view_model/chats_view_model.dart';
import 'package:telware_cross_platform/features/chat/view_model/chatting_controller.dart';
import 'package:telware_cross_platform/features/contacts/models/zenora_contact_model.dart';
import 'package:telware_cross_platform/features/contacts/repository/zenora_contacts_repository.dart';
import 'package:telware_cross_platform/features/contacts/view/widget/zenora_contact_dialogs.dart';
import 'package:telware_cross_platform/features/user/repository/user_local_repository.dart';

class ContactsScreen extends ConsumerStatefulWidget {
  const ContactsScreen({super.key});

  static const String route = '/contacts';

  @override
  ConsumerState<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends ConsumerState<ContactsScreen> {
  final ZenoraContactsRepository _repository = ZenoraContactsRepository.instance;
  final TextEditingController _searchController = TextEditingController();
  final Set<int> _selectedIds = <int>{};

  List<ZenoraContact> _contacts = <ZenoraContact>[];
  bool _loading = true;
  bool _busy = false;
  bool _selectionMode = false;
  String? _loadError;

  List<ZenoraContact> get _visibleContacts {
    final query = _normalize(_searchController.text);
    if (query.isEmpty) return _contacts;
    return _contacts.where((contact) {
      final values = <String>[
        contact.title,
        contact.username,
        contact.chatId,
        contact.handle,
      ];
      return values.any((value) => _normalize(value).contains(query));
    }).toList(growable: false);
  }

  String _normalize(String value) => value
      .trim()
      .toLowerCase()
      .replaceAll('ي', 'ی')
      .replaceAll('ك', 'ک');

  @override
  void initState() {
    super.initState();
    _loadContacts();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadContacts({bool forceRefresh = false}) async {
    if (_busy) return;
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final contacts =
          await _repository.fetchContacts(forceRefresh: forceRefresh);
      if (!mounted) return;
      final allowedIds = contacts.map((contact) => contact.userId).toSet();
      setState(() {
        _contacts = contacts;
        _selectedIds.removeWhere((id) => !allowedIds.contains(id));
        if (_selectedIds.isEmpty) _selectionMode = false;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = _friendlyError(error, 'Could not load contacts.');
        _loading = false;
      });
    }
  }

  String _friendlyError(Object error, String fallback) {
    final message = error.toString().replaceFirst('Exception: ', '').trim();
    if (message.isEmpty) return fallback;
    return message.replaceAll('_', ' ');
  }

  Future<void> _refreshChatListAfterContactChange() async {
    try {
      await ref.read(chattingControllerProvider).getUserChats(forceRefresh: true);
    } catch (error) {
      debugPrint('[Zenora contacts] chat list refresh skipped: $error');
    }
  }

  void _showNotice(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            style: const TextStyle(color: Palette.primaryText),
          ),
          behavior: SnackBarBehavior.floating,
          backgroundColor: isError ? Palette.error : Palette.secondary,
        ),
      );
  }

  void _toggleSelection(int userId) {
    if (userId <= 0 || _busy) return;
    HapticFeedback.selectionClick();
    setState(() {
      _selectionMode = true;
      if (_selectedIds.contains(userId)) {
        _selectedIds.remove(userId);
      } else {
        _selectedIds.add(userId);
      }
      if (_selectedIds.isEmpty) _selectionMode = false;
    });
  }

  void _toggleSelectAll() {
    final visibleIds =
        _visibleContacts.map((contact) => contact.userId).toList();
    if (visibleIds.isEmpty) return;
    final allSelected = visibleIds.every(_selectedIds.contains);
    setState(() {
      if (allSelected) {
        _selectedIds.removeAll(visibleIds);
        if (_selectedIds.isEmpty) _selectionMode = false;
      } else {
        _selectionMode = true;
        _selectedIds.addAll(visibleIds);
      }
    });
    HapticFeedback.selectionClick();
  }

  void _enterSelectionMode() {
    if (_contacts.isEmpty) return;
    setState(() => _selectionMode = true);
  }

  void _cancelSelection() {
    setState(() {
      _selectionMode = false;
      _selectedIds.clear();
    });
  }

  Future<void> _deleteSelected() async {
    final ids = _selectedIds.toList(growable: false);
    if (ids.isEmpty || _busy) return;
    final confirmed = await showZenoraContactConfirmationDialog(
      context: context,
      title: ids.length == 1 ? 'Remove contact?' : 'Remove contacts?',
      message: ids.length == 1
          ? 'This person will be removed from your contacts. The conversation and messages will remain.'
          : 'These ${ids.length} people will be removed from your contacts. Their conversations and messages will remain.',
      confirmLabel: 'REMOVE',
    );
    if (!confirmed || !mounted) return;

    setState(() => _busy = true);
    try {
      final removed = await _repository.deleteContacts(ids);
      await _refreshChatListAfterContactChange();
      if (!mounted) return;
      setState(() {
        _selectedIds.clear();
        _selectionMode = false;
        _contacts.removeWhere((contact) => ids.contains(contact.userId));
        _busy = false;
      });
      _showNotice(
        removed == 1 ? 'Contact removed.' : '$removed contacts removed.',
      );
      await _loadContacts(forceRefresh: true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      _showNotice(
        'Could not remove all selected contacts. The list has been refreshed.',
        isError: true,
      );
      await _loadContacts(forceRefresh: true);
    }
  }

  Future<void> _openAddContact() async {
    if (_busy) return;
    final added = await context.push<bool>(
      Routes.addContactScreen,
      extra: _contacts.map((contact) => contact.userId).toSet(),
    );
    if (added == true && mounted) {
      await _refreshChatListAfterContactChange();
      await _loadContacts(forceRefresh: true);
      _showNotice('Contacts updated.');
    }
  }

  void _openContactChat(ZenoraContact contact) {
    final currentUser = ref.read(userLocalRepositoryProvider).getUser();
    if (currentUser == null) {
      _showNotice(
        'Your account is not ready yet. Please try again.',
        isError: true,
      );
      return;
    }

    final otherUser = contact.toUserModel();
    final ChatModel chat = ref.read(chatsViewModelProvider.notifier).getChat(
          currentUser,
          otherUser,
          ChatType.private,
        );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.go(Routes.home);
      context.push(Routes.chatScreen, extra: chat);
    });
  }

  Widget _buildBody(List<ZenoraContact> visible) {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: Palette.accent),
      );
    }
    if (_loadError != null) {
      return _ContactsErrorView(
        message: _loadError!,
        onRetry: () => _loadContacts(forceRefresh: true),
      );
    }
    if (_contacts.isEmpty) {
      return _ContactsEmptyView(onAddContact: _openAddContact);
    }
    if (visible.isEmpty) {
      return const Center(
        child: Text(
          'No contacts match your search.',
          style: TextStyle(color: Palette.accentText),
        ),
      );
    }

    return RefreshIndicator(
      color: Palette.accent,
      backgroundColor: Palette.secondary,
      onRefresh: () => _loadContacts(forceRefresh: true),
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 4, bottom: 24),
        itemCount: visible.length,
        itemBuilder: (context, index) {
          final contact = visible[index];
          final selected = _selectedIds.contains(contact.userId);
          return MemberTileWidget(
            text: contact.title,
            subtext: contact.presenceLabel,
            imagePath: contact.avatarUrl,
            avatarIdentity: contact.userId.toString(),
            isOnline: contact.isOnline,
            isVerified: contact.isVerified,
            subtextColor:
                contact.isOnline ? Palette.valid : Palette.accentText,
            showSelected: _selectionMode && selected,
            showDivider: index < visible.length - 1,
            onTap: () {
              if (_selectionMode) {
                _toggleSelection(contact.userId);
              } else {
                _openContactChat(contact);
              }
            },
            onLongPress: () => _toggleSelection(contact.userId),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visibleContacts;
    final allVisibleSelected = visible.isNotEmpty &&
        visible.every((contact) => _selectedIds.contains(contact.userId));

    return Scaffold(
      backgroundColor: Palette.background,
      appBar: AppBar(
        backgroundColor: Palette.secondary,
        iconTheme: const IconThemeData(color: Palette.primaryText),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _selectionMode ? '${_selectedIds.length} selected' : 'Contacts',
              style: const TextStyle(
                color: Palette.primaryText,
                fontSize: Sizes.primaryText,
                fontWeight: FontWeight.w500,
              ),
            ),
            Text(
              _selectionMode
                  ? 'Select people to remove'
                  : '${_contacts.length} contacts',
              style: const TextStyle(
                color: Palette.accentText,
                fontSize: Sizes.secondaryText,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        leading: _selectionMode
            ? IconButton(
                tooltip: 'Cancel selection',
                onPressed: _cancelSelection,
                icon: const Icon(Icons.close),
              )
            : null,
        actions: _selectionMode
            ? [
                IconButton(
                  tooltip: allVisibleSelected ? 'Deselect all' : 'Select all',
                  onPressed: _toggleSelectAll,
                  icon: Icon(
                    allVisibleSelected
                        ? Icons.deselect_rounded
                        : Icons.select_all_rounded,
                  ),
                ),
                IconButton(
                  tooltip: 'Remove selected contacts',
                  onPressed: _busy || _selectedIds.isEmpty
                      ? null
                      : _deleteSelected,
                  icon: const Icon(Icons.delete_outline_rounded),
                ),
              ]
            : [
                IconButton(
                  tooltip: 'Add contact',
                  onPressed: _openAddContact,
                  icon: const Icon(Icons.person_add_alt_1_rounded),
                ),
                PopupMenuButton<String>(
                  color: Palette.secondary,
                  iconColor: Palette.primaryText,
                  onSelected: (value) {
                    if (value == 'select') {
                      _enterSelectionMode();
                    } else if (value == 'refresh') {
                      _loadContacts(forceRefresh: true);
                    }
                  },
                  itemBuilder: (context) => const [
                    PopupMenuItem(
                      value: 'select',
                      child: Text(
                        'Select contacts',
                        style: TextStyle(color: Palette.primaryText),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'refresh',
                      child: Text(
                        'Refresh',
                        style: TextStyle(color: Palette.primaryText),
                      ),
                    ),
                  ],
                ),
              ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: TextField(
              controller: _searchController,
              onChanged: (_) => setState(() {}),
              style: const TextStyle(color: Palette.primaryText),
              cursorColor: Palette.accent,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                hintText: 'Search contacts',
                hintStyle: TextStyle(color: Palette.accentText),
                prefixIcon: Icon(Icons.search, color: Palette.accentText),
                border: InputBorder.none,
                focusedBorder: InputBorder.none,
                enabledBorder: InputBorder.none,
              ),
            ),
          ),
          Expanded(child: _buildBody(visible)),
        ],
      ),
    );
  }
}

class _ContactsEmptyView extends StatelessWidget {
  const _ContactsEmptyView({required this.onAddContact});

  final VoidCallback onAddContact;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.contacts_outlined,
              size: 58,
              color: Palette.accentText,
            ),
            const SizedBox(height: 14),
            const Text(
              'No contacts yet',
              style: TextStyle(
                color: Palette.primaryText,
                fontSize: 19,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Add people to your Zenora contacts to find them here and start a chat.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Palette.accentText, height: 1.4),
            ),
            const SizedBox(height: 22),
            FilledButton.icon(
              onPressed: onAddContact,
              style: FilledButton.styleFrom(
                backgroundColor: Palette.primary,
                foregroundColor: Palette.primaryText,
              ),
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('Add contact'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ContactsErrorView extends StatelessWidget {
  const _ContactsErrorView({
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_outlined,
                  size: 48, color: Palette.accentText),
              const SizedBox(height: 12),
              const Text(
                'Contacts could not be loaded',
                style: TextStyle(
                  color: Palette.primaryText,
                  fontWeight: FontWeight.w600,
                  fontSize: 17,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Palette.accentText),
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: onRetry,
                style: FilledButton.styleFrom(
                  backgroundColor: Palette.primary,
                  foregroundColor: Palette.primaryText,
                ),
                icon: const Icon(Icons.refresh),
                label: const Text('Try again'),
              ),
            ],
          ),
        ),
      );
}
