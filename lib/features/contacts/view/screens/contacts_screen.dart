import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/view_model/chats_view_model.dart';
import 'package:telware_cross_platform/features/chat/view_model/chatting_controller.dart';
import 'package:telware_cross_platform/features/contacts/models/zenora_contact_model.dart';
import 'package:telware_cross_platform/features/contacts/repository/zenora_contacts_repository.dart';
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
  bool _searchVisible = false;
  String? _loadError;

  bool get _selectionMode => _selectedIds.isNotEmpty;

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
      final contacts = await _repository.fetchContacts(forceRefresh: forceRefresh);
      if (!mounted) return;
      final allowedIds = contacts.map((contact) => contact.userId).toSet();
      setState(() {
        _contacts = contacts;
        _selectedIds.removeWhere((id) => !allowedIds.contains(id));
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
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          backgroundColor: isError ? Theme.of(context).colorScheme.error : null,
        ),
      );
  }

  void _toggleSelection(int userId) {
    if (userId <= 0 || _busy) return;
    HapticFeedback.selectionClick();
    setState(() {
      if (_selectedIds.contains(userId)) {
        _selectedIds.remove(userId);
      } else {
        _selectedIds.add(userId);
      }
    });
  }

  void _toggleSelectAll() {
    final visibleIds = _visibleContacts.map((contact) => contact.userId).toList();
    if (visibleIds.isEmpty) return;
    final allSelected = visibleIds.every(_selectedIds.contains);
    setState(() {
      if (allSelected) {
        _selectedIds.removeAll(visibleIds);
      } else {
        _selectedIds.addAll(visibleIds);
      }
    });
    HapticFeedback.selectionClick();
  }

  Future<void> _deleteSelected() async {
    final ids = _selectedIds.toList(growable: false);
    if (ids.isEmpty || _busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove contacts?'),
        content: Text(
          ids.length == 1
              ? 'This person will be removed from your contacts.'
              : 'These ${ids.length} people will be removed from your contacts.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('CANCEL'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            child: const Text('REMOVE'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      final removed = await _repository.deleteContacts(ids);
      await _refreshChatListAfterContactChange();
      if (!mounted) return;
      setState(() {
        _selectedIds.clear();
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
    final added = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => _AddContactSheet(
        existingUserIds: _contacts.map((contact) => contact.userId).toSet(),
      ),
    );
    if (added == true && mounted) {
      await _refreshChatListAfterContactChange();
      await _loadContacts(forceRefresh: true);
      _showNotice('Contacts updated.');
    }
  }

  Future<void> _openContactChat(ZenoraContact contact) async {
    final currentUser = ref.read(userLocalRepositoryProvider).getUser();
    if (currentUser == null) {
      _showNotice('Your account is not ready yet. Please try again.', isError: true);
      return;
    }

    final otherUser = contact.toUserModel();
    final ChatModel chat = ref.read(chatsViewModelProvider.notifier).getChat(
          currentUser,
          otherUser,
          ChatType.private,
        );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.go(Routes.home);
      context.push(Routes.chatScreen, extra: chat);
    });
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visibleContacts;
    final allVisibleSelected = visible.isNotEmpty &&
        visible.every((contact) => _selectedIds.contains(contact.userId));
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        leading: _selectionMode
            ? IconButton(
                tooltip: 'Cancel selection',
                onPressed: () => setState(_selectedIds.clear),
                icon: const Icon(Icons.close),
              )
            : null,
        title: Text(
          _selectionMode ? '${_selectedIds.length} selected' : 'Contacts',
        ),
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
                  onPressed: _busy ? null : _deleteSelected,
                  icon: const Icon(Icons.delete_outline),
                ),
              ]
            : [
                IconButton(
                  tooltip: 'Search contacts',
                  onPressed: () {
                    setState(() {
                      _searchVisible = !_searchVisible;
                      if (!_searchVisible) _searchController.clear();
                    });
                  },
                  icon: const Icon(Icons.search),
                ),
                IconButton(
                  tooltip: 'Add contact',
                  onPressed: _openAddContact,
                  icon: const Icon(Icons.person_add_alt_1),
                ),
                PopupMenuButton<String>(
                  onSelected: (value) {
                    if (value == 'select') {
                      if (_contacts.isNotEmpty) {
                        _toggleSelection(_contacts.first.userId);
                      }
                    } else if (value == 'refresh') {
                      _loadContacts(forceRefresh: true);
                    }
                  },
                  itemBuilder: (context) => const [
                    PopupMenuItem(
                      value: 'select',
                      child: ListTile(
                        leading: Icon(Icons.checklist),
                        title: Text('Select contacts'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    PopupMenuItem(
                      value: 'refresh',
                      child: ListTile(
                        leading: Icon(Icons.refresh),
                        title: Text('Refresh'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ],
                ),
              ],
      ),
      body: Column(
        children: [
          if (_searchVisible && !_selectionMode)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: TextField(
                controller: _searchController,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Search contacts',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: IconButton(
                    tooltip: 'Clear search',
                    onPressed: () {
                      _searchController.clear();
                      setState(() {});
                    },
                    icon: const Icon(Icons.close),
                  ),
                  filled: true,
                  fillColor: colorScheme.surfaceContainerHighest.withOpacity(0.55),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _loadError != null
                    ? _ContactsErrorView(
                        message: _loadError!,
                        onRetry: () => _loadContacts(forceRefresh: true),
                      )
                    : _contacts.isEmpty
                        ? _ContactsEmptyView(onAddContact: _openAddContact)
                        : visible.isEmpty
                            ? const Center(
                                child: Text('No contacts match your search.'),
                              )
                            : RefreshIndicator(
                                onRefresh: () => _loadContacts(forceRefresh: true),
                                child: ListView.separated(
                                  physics: const AlwaysScrollableScrollPhysics(),
                                  padding: const EdgeInsets.only(top: 4, bottom: 24),
                                  itemCount: visible.length,
                                  separatorBuilder: (_, __) => const Divider(
                                    height: 1,
                                    indent: 76,
                                    endIndent: 16,
                                  ),
                                  itemBuilder: (context, index) {
                                    final contact = visible[index];
                                    final selected =
                                        _selectedIds.contains(contact.userId);
                                    return _ContactListTile(
                                      contact: contact,
                                      selected: selected,
                                      selectionMode: _selectionMode,
                                      onTap: () {
                                        if (_selectionMode) {
                                          _toggleSelection(contact.userId);
                                        } else {
                                          _openContactChat(contact);
                                        }
                                      },
                                      onLongPress: () =>
                                          _toggleSelection(contact.userId),
                                    );
                                  },
                                ),
                              ),
          ),
        ],
      ),
    );
  }
}

class _ContactListTile extends StatelessWidget {
  const _ContactListTile({
    required this.contact,
    required this.selected,
    required this.selectionMode,
    required this.onTap,
    required this.onLongPress,
  });

  final ZenoraContact contact;
  final bool selected;
  final bool selectionMode;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListTile(
      onTap: onTap,
      onLongPress: onLongPress,
      minVerticalPadding: 8,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
      leading: Stack(
        clipBehavior: Clip.none,
        children: [
          CircleAvatar(
            radius: 25,
            backgroundColor: colors.primaryContainer,
            child: ClipOval(
              child: contact.avatarUrl.isEmpty
                  ? _InitialAvatar(name: contact.title)
                  : Image.network(
                      contact.avatarUrl,
                      width: 50,
                      height: 50,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) =>
                          _InitialAvatar(name: contact.title),
                    ),
            ),
          ),
          if (contact.isOnline && !selectionMode)
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  color: Colors.green,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Theme.of(context).scaffoldBackgroundColor,
                    width: 2,
                  ),
                ),
              ),
            ),
          if (selectionMode)
            Positioned(
              right: -3,
              bottom: -3,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: selected ? colors.primary : colors.surface,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected ? colors.primary : colors.outline,
                    width: 1.5,
                  ),
                ),
                child: selected
                    ? Icon(Icons.check, size: 15, color: colors.onPrimary)
                    : null,
              ),
            ),
        ],
      ),
      title: Row(
        children: [
          Flexible(
            child: Text(
              contact.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          if (contact.isVerified) ...[
            const SizedBox(width: 4),
            Icon(Icons.verified, size: 16, color: colors.primary),
          ],
          if (contact.isBot) ...[
            const SizedBox(width: 6),
            const _SmallTag(label: 'BOT'),
          ],
        ],
      ),
      subtitle: Text(
        contact.isOnline
            ? 'online'
            : (contact.handle.isNotEmpty ? contact.handle : 'offline'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textDirection: TextDirection.ltr,
        style: TextStyle(
          color: contact.isOnline ? Colors.green : colors.onSurfaceVariant,
          fontSize: 13,
        ),
      ),
      trailing: selectionMode
          ? null
          : Icon(Icons.chevron_right, color: colors.onSurfaceVariant, size: 20),
    );
  }
}

class _InitialAvatar extends StatelessWidget {
  const _InitialAvatar({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final initial = name.trim().isEmpty ? '?' : name.trim().characters.first;
    return Center(
      child: Text(
        initial.toUpperCase(),
        style: TextStyle(
          color: colors.onPrimaryContainer,
          fontSize: 19,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _SmallTag extends StatelessWidget {
  const _SmallTag({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(
          label,
          style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700),
        ),
      );
}

class _ContactsEmptyView extends StatelessWidget {
  const _ContactsEmptyView({required this.onAddContact});

  final VoidCallback onAddContact;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.contacts_outlined, size: 58, color: colors.primary),
            const SizedBox(height: 18),
            const Text(
              'No contacts yet',
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              'Add people to your Zenora contacts to find them here and start a chat.',
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 22),
            FilledButton.icon(
              onPressed: onAddContact,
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
              const Icon(Icons.cloud_off_outlined, size: 48),
              const SizedBox(height: 12),
              const Text(
                'Contacts could not be loaded',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 17),
              ),
              const SizedBox(height: 8),
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('Try again'),
              ),
            ],
          ),
        ),
      );
}

class _AddContactSheet extends StatefulWidget {
  const _AddContactSheet({required this.existingUserIds});

  final Set<int> existingUserIds;

  @override
  State<_AddContactSheet> createState() => _AddContactSheetState();
}

class _AddContactSheetState extends State<_AddContactSheet> {
  final ZenoraContactsRepository _repository = ZenoraContactsRepository.instance;
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounce;
  List<ZenoraContact> _results = <ZenoraContact>[];
  bool _searching = false;
  bool _saving = false;
  String _query = '';
  String? _error;
  int _requestGeneration = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _scheduleSearch(String value) {
    _debounce?.cancel();
    _requestGeneration++;
    _query = value.trim();
    _error = null;
    if (_query.replaceFirst(RegExp(r'^@'), '').length < 2) {
      setState(() {
        _results = <ZenoraContact>[];
        _searching = false;
      });
      return;
    }
    setState(() => _searching = true);
    _debounce = Timer(const Duration(milliseconds: 300), _performSearch);
  }

  Future<void> _performSearch() async {
    final query = _query;
    final generation = ++_requestGeneration;
    try {
      final results = await _repository.searchPeople(query);
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _results = results
            .where((contact) => !widget.existingUserIds.contains(contact.userId))
            .toList(growable: false);
        _searching = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _results = <ZenoraContact>[];
        _searching = false;
        _error = error.toString().replaceAll('_', ' ');
      });
    }
  }

  Future<String?> _askContactName(ZenoraContact contact) async {
    final controller = TextEditingController(text: contact.title);
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Contact name'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 64,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Name shown in your contacts',
            hintText: 'Enter a name',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('CANCEL'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('ADD'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  Future<void> _addUser(ZenoraContact contact) async {
    if (_saving) return;
    final name = await _askContactName(contact);
    if (name == null || !mounted) return;
    setState(() => _saving = true);
    try {
      await _repository.addContact(contact.userId, name);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not add contact: ${error.toString().replaceAll('_', ' ')}'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _importPreviousContacts() async {
    if (_saving) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Import previous contacts?'),
        content: const Text(
          'People you have previously chatted with will be added to your contacts. This import can only be done once.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('CANCEL'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('IMPORT'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _saving = true);
    try {
      final result = await _repository.importPreviousContacts();
      if (!mounted) return;
      final message = result.alreadyImported
          ? 'Previous contacts were already imported.'
          : '${result.importedCount} previous contacts imported.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Import failed: ${error.toString().replaceAll('_', ' ')}'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.82,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: const [
                        Text(
                          'Add Contact',
                          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
                        ),
                        SizedBox(height: 3),
                        Text('Search for a Zenora user'),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: _searchController,
                autofocus: true,
                onChanged: _scheduleSearch,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Name, username or public ID',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: IconButton(
                    tooltip: 'Clear',
                    onPressed: () {
                      _searchController.clear();
                      _scheduleSearch('');
                    },
                    icon: const Icon(Icons.close),
                  ),
                  filled: true,
                  fillColor: colors.surfaceContainerHighest.withOpacity(0.55),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(15),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
              child: ListTile(
                onTap: _saving ? null : _importPreviousContacts,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                tileColor: colors.surfaceContainerHighest.withOpacity(0.42),
                leading: const Icon(Icons.history),
                title: const Text('Import previous contacts'),
                subtitle: const Text('People you have chatted with before'),
                trailing: const Icon(Icons.chevron_right),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: _searching
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(_error!, textAlign: TextAlign.center),
                          ),
                        )
                      : _query.trim().replaceFirst(RegExp(r'^@'), '').length < 2
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(28),
                                child: Text(
                                  'Enter at least 2 characters to search for people.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: colors.onSurfaceVariant),
                                ),
                              ),
                            )
                          : _results.isEmpty
                              ? Center(
                                  child: Text(
                                    'No new users found.',
                                    style: TextStyle(color: colors.onSurfaceVariant),
                                  ),
                                )
                              : ListView.separated(
                                  itemCount: _results.length,
                                  separatorBuilder: (_, __) => const Divider(
                                    height: 1,
                                    indent: 72,
                                  ),
                                  itemBuilder: (context, index) {
                                    final contact = _results[index];
                                    return ListTile(
                                      enabled: !_saving,
                                      onTap: () => _addUser(contact),
                                      leading: CircleAvatar(
                                        backgroundColor: colors.primaryContainer,
                                        child: ClipOval(
                                          child: contact.avatarUrl.isEmpty
                                              ? _InitialAvatar(name: contact.title)
                                              : Image.network(
                                                  contact.avatarUrl,
                                                  width: 44,
                                                  height: 44,
                                                  fit: BoxFit.cover,
                                                  errorBuilder: (_, __, ___) =>
                                                      _InitialAvatar(name: contact.title),
                                                ),
                                        ),
                                      ),
                                      title: Row(
                                        children: [
                                          Flexible(
                                            child: Text(
                                              contact.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          if (contact.isVerified) ...[
                                            const SizedBox(width: 4),
                                            Icon(Icons.verified, size: 16, color: colors.primary),
                                          ],
                                        ],
                                      ),
                                      subtitle: Text(
                                        contact.handle.isEmpty ? 'Zenora user' : contact.handle,
                                        textDirection: TextDirection.ltr,
                                      ),
                                      trailing: const Icon(Icons.person_add_alt_1),
                                    );
                                  },
                                ),
            ),
            if (_saving)
              const LinearProgressIndicator(minHeight: 2),
          ],
        ),
      ),
    );
  }
}
