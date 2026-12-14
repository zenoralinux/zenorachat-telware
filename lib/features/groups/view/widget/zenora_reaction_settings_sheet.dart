import 'dart:math' as math;

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';

class ZenoraReactionSettingsSheet extends StatefulWidget {
  const ZenoraReactionSettingsSheet({
    super.key,
    required this.initialEnabled,
    required this.initialAllowedEmojis,
    required this.onSave,
  });

  final bool initialEnabled;
  final List<String> initialAllowedEmojis;
  final Future<void> Function(bool enabled, List<String> allowedEmojis) onSave;

  static Future<bool?> show(
    BuildContext context, {
    required bool initialEnabled,
    required List<String> initialAllowedEmojis,
    required Future<void> Function(bool enabled, List<String> allowedEmojis)
        onSave,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Palette.secondary,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => ZenoraReactionSettingsSheet(
        initialEnabled: initialEnabled,
        initialAllowedEmojis: initialAllowedEmojis,
        onSave: onSave,
      ),
    );
  }

  @override
  State<ZenoraReactionSettingsSheet> createState() =>
      _ZenoraReactionSettingsSheetState();
}

class _ZenoraReactionSettingsSheetState
    extends State<ZenoraReactionSettingsSheet> {
  late bool _enabled;
  late bool _allEmojis;
  late final Set<String> _selectedEmojis;
  final TextEditingController _emojiSearchController =
      TextEditingController();
  bool _isSaving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _enabled = widget.initialEnabled;
    _selectedEmojis = widget.initialAllowedEmojis
        .map((emoji) => emoji.trim())
        .where((emoji) => emoji.isNotEmpty)
        .take(64)
        .toSet();
    _allEmojis = _selectedEmojis.isEmpty;
  }

  @override
  void dispose() {
    _emojiSearchController.dispose();
    super.dispose();
  }

  Future<void> _openEmojiSelector() async {
    _emojiSearchController.clear();
    var pickerMessage = '';
    final pickerHeight =
        math.min(580.0, MediaQuery.sizeOf(context).height * 0.76).toDouble();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Palette.secondary,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (pickerContext) {
        return StatefulBuilder(
          builder: (context, setPickerState) {
            return SizedBox(
              height: pickerHeight,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 12, 12, 8),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Select allowed reactions',
                            style: TextStyle(
                              color: Palette.primaryText,
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          _selectedEmojis.length.toString() + '/64',
                          style: const TextStyle(
                            color: Palette.accentText,
                            fontSize: 12,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Done',
                          onPressed: () =>
                              Navigator.of(pickerContext).pop(),
                          icon: const Icon(Icons.check),
                        ),
                      ],
                    ),
                  ),
                  if (pickerMessage.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Text(
                        pickerMessage,
                        style: const TextStyle(
                          color: Palette.deactivated,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  Expanded(
                    child: EmojiPicker(
                      textEditingController: _emojiSearchController,
                      onEmojiSelected: (category, emoji) {
                        final value = emoji.emoji.trim();
                        if (value.isEmpty || _selectedEmojis.contains(value)) {
                          return;
                        }
                        if (_selectedEmojis.length >= 64) {
                          setPickerState(() {
                            pickerMessage =
                                'A maximum of 64 reactions can be selected.';
                          });
                          return;
                        }
                        setPickerState(() {
                          _selectedEmojis.add(value);
                          pickerMessage = '';
                        });
                        if (mounted) {
                          setState(() {
                            _allEmojis = false;
                            _error = null;
                          });
                        }
                      },
                      config: const Config(
                        checkPlatformCompatibility: true,
                        emojiViewConfig: EmojiViewConfig(
                          emojiSizeMax: 28,
                          backgroundColor: Palette.secondary,
                        ),
                        categoryViewConfig: CategoryViewConfig(
                          backgroundColor: Palette.secondary,
                          dividerColor: Palette.trinary,
                          iconColor: Palette.accentText,
                          extraTab: CategoryExtraTab.SEARCH,
                        ),
                        bottomActionBarConfig: BottomActionBarConfig(
                          backgroundColor: Palette.secondary,
                          buttonColor: Palette.trinary,
                          buttonIconColor: Palette.accentText,
                          showSearchViewButton: false,
                        ),
                        searchViewConfig: SearchViewConfig(
                          backgroundColor: Palette.secondary,
                          buttonIconColor: Palette.accentText,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
    if (mounted) setState(() {});
  }

  Future<void> _save() async {
    if (_isSaving || (!_allEmojis && _selectedEmojis.isEmpty)) return;
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      final values = _allEmojis
          ? const <String>[]
          : _selectedEmojis.toList(growable: false);
      await widget.onSave(_enabled, values);
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _error =
            'Could not save reaction settings. Check your connection and try again.';
      });
      debugPrint('[Zenora reaction settings] save failed: $error');
    }
  }

  Widget _sectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          title.toUpperCase(),
          style: const TextStyle(
            color: Palette.accentText,
            fontSize: 12,
            fontWeight: FontWeight.w600,
            letterSpacing: .45,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sheetHeight =
        math.min(690.0, MediaQuery.sizeOf(context).height * 0.88).toDouble();
    final selected = _selectedEmojis.toList(growable: false);

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SizedBox(
        height: sheetHeight,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 12, 8),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Reactions',
                      style: TextStyle(
                        color: Palette.primaryText,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: _isSaving
                        ? null
                        : () => Navigator.of(context).pop(false),
                    icon: const Icon(Icons.close, color: Palette.accentText),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(bottom: 12),
                children: [
                  SwitchListTile.adaptive(
                    value: _enabled,
                    onChanged: _isSaving
                        ? null
                        : (value) => setState(() {
                              _enabled = value;
                              _error = null;
                            }),
                    activeColor: Palette.primary,
                    title: const Text(
                      'Enable reactions',
                      style: TextStyle(
                        color: Palette.primaryText,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    subtitle: const Text(
                      'Allow members to react to messages in this room.',
                      style: TextStyle(
                        color: Palette.accentText,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  const Divider(height: 1, color: Palette.trinary),
                  _sectionTitle('Allowed emojis'),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('All emojis'),
                          selected: _allEmojis,
                          selectedColor: Palette.primary.withOpacity(.18),
                          backgroundColor: Palette.trinary,
                          side: BorderSide(
                            color: _allEmojis ? Palette.primary : Palette.trinary,
                          ),
                          labelStyle: TextStyle(
                            color: _allEmojis ? Palette.primary : Palette.primaryText,
                          ),
                          onSelected: _isSaving
                              ? null
                              : (_) => setState(() {
                                    _allEmojis = true;
                                    _error = null;
                                  }),
                        ),
                        ChoiceChip(
                          label: const Text('Selected emojis'),
                          selected: !_allEmojis,
                          selectedColor: Palette.primary.withOpacity(.18),
                          backgroundColor: Palette.trinary,
                          side: BorderSide(
                            color: !_allEmojis ? Palette.primary : Palette.trinary,
                          ),
                          labelStyle: TextStyle(
                            color: !_allEmojis ? Palette.primary : Palette.primaryText,
                          ),
                          onSelected: _isSaving
                              ? null
                              : (_) => setState(() {
                                    _allEmojis = false;
                                    _error = null;
                                  }),
                        ),
                      ],
                    ),
                  ),
                  if (_allEmojis)
                    const Padding(
                      padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: Text(
                        'Members can use any supported emoji reaction.',
                        style: TextStyle(
                          color: Palette.accentText,
                          fontSize: 13,
                          height: 1.4,
                        ),
                      ),
                    )
                  else ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Selected: ' + selected.length.toString() + '/64',
                              style: const TextStyle(
                                color: Palette.primaryText,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: _isSaving ? null : _openEmojiSelector,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Palette.primaryText,
                              side: const BorderSide(color: Palette.trinary),
                            ),
                            icon: const Icon(Icons.add, size: 18),
                            label: const Text('Add emojis'),
                          ),
                        ],
                      ),
                    ),
                    if (selected.isEmpty)
                      const Padding(
                        padding: EdgeInsets.fromLTRB(16, 8, 16, 12),
                        child: Text(
                          'Choose at least one emoji. An empty list means all emojis are allowed.',
                          style: TextStyle(
                            color: Palette.deactivated,
                            fontSize: 12,
                            height: 1.4,
                          ),
                        ),
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Wrap(
                          spacing: 7,
                          runSpacing: 7,
                          children: [
                            for (final emoji in selected)
                              InputChip(
                                label: Text(
                                  emoji,
                                  style: const TextStyle(
                                    color: Palette.primaryText,
                                    fontSize: 19,
                                  ),
                                ),
                                onDeleted: _isSaving
                                    ? null
                                    : () => setState(() {
                                          _selectedEmojis.remove(emoji);
                                          _error = null;
                                        }),
                                deleteIconColor: Palette.accentText,
                                backgroundColor: Palette.trinary,
                                materialTapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                              ),
                          ],
                        ),
                      ),
                  ],
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                      child: Text(
                        _error!,
                        style: const TextStyle(
                          color: Palette.error,
                          fontSize: 12,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const Divider(height: 1, color: Palette.trinary),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              child: Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: _isSaving
                          ? null
                          : () => Navigator.of(context).pop(false),
                      style: TextButton.styleFrom(
                        foregroundColor: Palette.accentText,
                      ),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: _isSaving ||
                              (!_allEmojis && _selectedEmojis.isEmpty)
                          ? null
                          : _save,
                      style: FilledButton.styleFrom(
                        backgroundColor: Palette.primary,
                        foregroundColor: Palette.background,
                        disabledBackgroundColor: Palette.trinary,
                        disabledForegroundColor: Palette.accentText,
                      ),
                      child: _isSaving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                              ),
                            )
                          : const Text('Save'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
