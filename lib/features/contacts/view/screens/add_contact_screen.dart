import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/sizes.dart';
import 'package:telware_cross_platform/features/chat/view/widget/member_tile_widget.dart';
import 'package:telware_cross_platform/features/contacts/models/zenora_contact_model.dart';
import 'package:telware_cross_platform/features/contacts/repository/zenora_contacts_repository.dart';
import 'package:telware_cross_platform/features/contacts/view/widget/zenora_contact_dialogs.dart';

class AddContactScreen extends StatefulWidget {
  const AddContactScreen({
    super.key,
    required this.existingUserIds,
  });

  static const String route = '/contacts/add';

  final Set<int> existingUserIds;

  @override
  State<AddContactScreen> createState() => _AddContactScreenState();
}

class _AddContactScreenState extends State<AddContactScreen> {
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
    final generation = ++_requestGeneration;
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
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted && generation == _requestGeneration) {
        _performSearch(generation);
      }
    });
  }

  Future<void> _performSearch(int generation) async {
    final query = _query;
    try {
      final results = await _repository.searchPeople(query);
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _results = results
            .where(
              (contact) =>
                  !contact.isReservedSystemAccount &&
                  !widget.existingUserIds.contains(contact.userId),
            )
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

  Future<void> _addUser(ZenoraContact contact) async {
    if (_saving || contact.isReservedSystemAccount) return;
    final name = await showZenoraContactNameDialog(
      context: context,
      title: 'Add to contacts',
      initialName: contact.title,
      confirmLabel: 'ADD',
    );
    if (name == null || !mounted) return;

    setState(() => _saving = true);
    try {
      await _repository.addContact(
        contact.userId,
        name,
        username: contact.username,
        chatId: contact.chatId,
        accountType: contact.accountType,
        isBot: contact.isBot,
      );
      if (!mounted) return;
      context.pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showNotice(
        'Could not add contact: ${error.toString().replaceAll('_', ' ')}',
        isError: true,
      );
    }
  }

  Future<void> _importPreviousContacts() async {
    if (_saving) return;
    final confirmed = await showZenoraContactConfirmationDialog(
      context: context,
      title: 'Import previous contacts?',
      message:
          'People you have previously chatted with will be added to your contacts. This import can only be done once.',
      confirmLabel: 'IMPORT',
      destructive: false,
    );
    if (!confirmed || !mounted) return;

    setState(() => _saving = true);
    try {
      await _repository.importPreviousContacts();
      if (!mounted) return;
      context.pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showNotice(
        'Import failed: ${error.toString().replaceAll('_', ' ')}',
        isError: true,
      );
    }
  }

  Widget _buildResults() {
    if (_searching) {
      return const Center(
        child: CircularProgressIndicator(color: Palette.accent),
      );
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _error!,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Palette.accentText),
          ),
        ),
      );
    }
    if (_query.replaceFirst(RegExp(r'^@'), '').length < 2) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(28),
          child: Text(
            'Enter at least 2 characters to search for people.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Palette.accentText, height: 1.4),
          ),
        ),
      );
    }
    if (_results.isEmpty) {
      return const Center(
        child: Text(
          'No new users found.',
          style: TextStyle(color: Palette.accentText),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.only(top: 4, bottom: 24),
      itemCount: _results.length,
      itemBuilder: (context, index) {
        final contact = _results[index];
        return MemberTileWidget(
          text: contact.title,
          subtext: contact.presenceLabel,
          imagePath: contact.avatarUrl,
          avatarIdentity: contact.userId.toString(),
          isOnline: contact.isOnline,
          isVerified: contact.isVerified,
          subtextColor:
              contact.isOnline ? Palette.valid : Palette.accentText,
          showDivider: index < _results.length - 1,
          onTap: _saving ? null : () => _addUser(contact),
          trailing: Icon(
            Icons.person_add_alt_1_rounded,
            color: _saving ? Palette.accentText : Palette.accent,
            size: 22,
          ),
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
        iconTheme: const IconThemeData(color: Palette.primaryText),
        leading: IconButton(
          tooltip: 'Back',
          onPressed: _saving ? null : () => context.pop(),
          icon: const Icon(Icons.arrow_back),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: const [
            Text(
              'Add Contact',
              style: TextStyle(
                color: Palette.primaryText,
                fontSize: Sizes.primaryText,
                fontWeight: FontWeight.w500,
              ),
            ),
            Text(
              'Search for a Zenora user',
              style: TextStyle(
                color: Palette.accentText,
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
              autofocus: true,
              onChanged: _scheduleSearch,
              textInputAction: TextInputAction.search,
              style: const TextStyle(color: Palette.primaryText),
              cursorColor: Palette.accent,
              decoration: const InputDecoration(
                hintText: 'Name, username or public ID',
                hintStyle: TextStyle(color: Palette.accentText),
                prefixIcon: Icon(Icons.search, color: Palette.accentText),
                border: InputBorder.none,
                focusedBorder: InputBorder.none,
                enabledBorder: InputBorder.none,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 2, 14, 10),
            child: Material(
              color: Palette.trinary,
              borderRadius: BorderRadius.circular(13),
              child: InkWell(
                borderRadius: BorderRadius.circular(13),
                onTap: _saving ? null : _importPreviousContacts,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.history_rounded,
                        color: Palette.accent,
                        size: 22,
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Import previous contacts',
                              style: TextStyle(
                                color: Palette.primaryText,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            SizedBox(height: 3),
                            Text(
                              'People you have chatted with before',
                              style: TextStyle(
                                color: Palette.accentText,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(
                        Icons.chevron_right_rounded,
                        color: Palette.accentText,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const Divider(height: 1, color: Palette.secondary),
          Expanded(child: _buildResults()),
          if (_saving)
            const LinearProgressIndicator(
              minHeight: 2,
              color: Palette.accent,
              backgroundColor: Palette.trinary,
            ),
        ],
      ),
    );
  }
}
