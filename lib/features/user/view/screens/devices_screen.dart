import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/routes/routes.dart';
import '../../../../core/theme/dimensions.dart';
import '../../../../core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import '../../../../core/view/widget/lottie_viewer.dart';
import '../../../auth/view_model/auth_view_model.dart';
import '../../view_model/devices_view_model.dart';
import '../../model/model.dart';
import '../widget/section_title_widget.dart';
import '../widget/toolbar_widget.dart';

class DevicesScreen extends ConsumerWidget {
  static const String route = '/devices';

  const DevicesScreen({super.key});

  Future<void> _handleOptionTap(
    BuildContext context,
    WidgetRef ref,
    SessionOption option,
  ) async {
    final action = option.action;
    if (action == 'terminate_other_sessions') {
      _confirm(
        context,
        title: 'Terminate other sessions',
        body:
            'All other devices will be signed out. This device will remain connected.',
        confirmationText: 'Terminate',
        onConfirmed: () async {
          await ref.read(devicesViewModelProvider.notifier)
              .revokeOtherSessions();
          if (context.mounted) _showNotice(context, 'Other sessions terminated');
        },
      );
      return;
    }

    if (action == 'terminate_all_sessions') {
      _confirm(
        context,
        title: 'Terminate all sessions',
        body:
            'All devices, including this device, will be signed out of your ZenoraChat account.',
        confirmationText: 'Terminate all',
        onConfirmed: () async {
          final completed =
              await ref.read(authViewModelProvider.notifier)
                  .terminateAllSessions();
          if (!completed) {
            throw Exception('The server could not terminate every session.');
          }
          if (context.mounted) context.go(Routes.logIn);
        },
      );
      return;
    }

    if (option.isCurrent) {
      _confirm(
        context,
        title: 'Log out from this device',
        body: 'This device will be signed out of your ZenoraChat account.',
        confirmationText: 'Log out',
        onConfirmed: () async {
          await ref.read(authViewModelProvider.notifier).logOut();
          if (context.mounted) context.go(Routes.logIn);
        },
      );
      return;
    }

    final sessionId = option.sessionId;
    if (sessionId == null || sessionId <= 0) return;
    _confirm(
      context,
      title: 'Terminate session',
      body: 'This device will no longer have access to your ZenoraChat account.',
      confirmationText: 'Terminate',
      onConfirmed: () async {
        await ref.read(devicesViewModelProvider.notifier)
            .revokeSession(sessionId);
        if (context.mounted) _showNotice(context, 'Session terminated');
      },
    );
  }

  void _confirm(
    BuildContext context, {
    required String title,
    required String body,
    required String confirmationText,
    required Future<void> Function() onConfirmed,
  }) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertTerminateSessionConformation(
        title: title,
        body: body,
        conformationText: confirmationText,
        functionOnConfirmed: () async {
          try {
            await onConfirmed();
          } catch (error) {
            if (context.mounted) {
              _showNotice(context, 'Operation failed: $error', isError: true);
            }
          }
        },
      ),
    );
  }

  static void _showNotice(
    BuildContext context,
    String message, {
    bool isError = false,
  }) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red.shade700 : null,
      ),
    );
  }

  String _formatDate(String value) {
    final raw = value.trim();
    if (raw.isEmpty) return '';
    final parsed = DateTime.tryParse(raw.replaceFirst(' ', 'T'));
    if (parsed == null) return raw;
    final local = parsed.toLocal();
    final two = (int number) => number.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessionsAsync = ref.watch(devicesViewModelProvider);

    return Scaffold(
      appBar: const ToolbarWidget(title: 'Devices'),
      body: sessionsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.error_outline, size: 36),
                const SizedBox(height: 12),
                Text('Could not load active sessions.'),
                const SizedBox(height: 8),
                Text(
                  error.toString(),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText),
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () => ref
                      .read(devicesViewModelProvider.notifier)
                      .fetchSessions(),
                  child: Text('Retry'),
                ),
              ],
            ),
          ),
        ),
        data: (sessions) {
          if (sessions.isEmpty) {
            return const Center(child: Text('No active sessions available'));
          }

          return SingleChildScrollView(
            child: Column(
              children: [
                Container(
                  color: ZenoraThemeColors.of(context).surface,
                  child: Column(
                    children: [
                      LottieViewer(
                        path: 'assets/tgs/laptop_devices_screen.tgs',
                        width: 125,
                        height: 125,
                      ),
                      Text(
                        'Track the current sessions of your account',
                        style: TextStyle(color: Colors.white),
                      ),
                      SizedBox(
                        height: Dimensions.sectionGaps,
                        width: double.infinity,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                ...sessions.asMap().entries.map((entry) {
                  final sectionIndex = entry.key;
                  final section = entry.value;
                  return Column(
                    key: Key('section_$sectionIndex'),
                    children: [
                      Container(
                        color: ZenoraThemeColors.of(context).surface,
                        child: Column(
                          children: [
                            SectionTitleWidget(
                              title: section.title,
                              key: Key('section_title_$sectionIndex'),
                            ),
                            Column(
                              children: List.generate(
                                section.options.length,
                                (index) {
                                  final option = section.options[index];
                                  return SessionTile(
                                    key: Key(
                                      'session_tile_${sectionIndex}_$index',
                                    ),
                                    icon: option.icon,
                                    text: option.phoneName,
                                    telegramPlatform: option.telegramVersion,
                                    location: option.location,
                                    ipAddress: option.ipAddress,
                                    createdAt: _formatDate(option.createdAt),
                                    lastActiveAt:
                                        _formatDate(option.lastActiveAt),
                                    isCurrent: option.isCurrent,
                                    color: option.color ?? ZenoraThemeColors.of(context).primaryText,
                                    iconColor:
                                        option.color ?? ZenoraThemeColors.of(context).secondaryText,
                                    showDivider:
                                        index != section.options.length - 1,
                                    showContainer: option.color == null,
                                    onTap: () =>
                                        _handleOptionTap(context, ref, option),
                                  );
                                },
                              ),
                            ),
                            const SizedBox(height: Dimensions.sectionGaps),
                          ],
                        ),
                      ),
                      if (section.trailing.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(11, 16, 11, 7),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              section.trailing,
                              key: Key('section_trailing_$sectionIndex'),
                              style: TextStyle(
                                fontSize: 14,
                                color: ZenoraThemeColors.of(context).secondaryText,
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                }),
              ],
            ),
          );
        },
      ),
    );
  }
}

class AlertTerminateSessionConformation extends StatelessWidget {
  final String body;
  final String title;
  final String conformationText;
  final Future<void> Function() functionOnConfirmed;

  const AlertTerminateSessionConformation({
    super.key,
    required this.body,
    required this.title,
    required this.conformationText,
    required this.functionOnConfirmed,
  });

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: ZenoraThemeColors.of(context).surface,
      title: Text(title),
      content: Text(body),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('Cancel'),
        ),
        TextButton(
          onPressed: () async {
            Navigator.of(context).pop();
            await functionOnConfirmed();
          },
          child: Text(
            conformationText,
            style: TextStyle(color: Colors.red),
          ),
        ),
      ],
    );
  }
}

class LeadingIcon extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final bool showContainer;

  const LeadingIcon({
    super.key,
    required this.icon,
    this.iconColor = Colors.white,
    this.showContainer = true,
  });

  @override
  Widget build(BuildContext context) {
    final backgroundColor =
        (icon == FontAwesomeIcons.android || icon == FontAwesomeIcons.apple)
            ? Colors.green
            : Colors.pinkAccent;

    return showContainer
        ? Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              color: backgroundColor,
              borderRadius: BorderRadius.circular(30),
            ),
            child: Center(
              child: FaIcon(icon, color: Colors.white, size: 30),
            ),
          )
        : Center(
            child: FaIcon(icon, color: Colors.red, size: 30),
          );
  }
}

class SessionTile extends StatelessWidget {
  final IconData? icon;
  final String text;
  final String telegramPlatform;
  final String location;
  final String ipAddress;
  final String createdAt;
  final String lastActiveAt;
  final bool isCurrent;
  final double fontSize;
  final Color? iconColor;
  final Color? color;
  final bool showDivider;
  final bool showContainer;
  final VoidCallback onTap;

  SessionTile({
    super.key,
    this.icon,
    required this.text,
    this.telegramPlatform = '',
    this.location = '',
    this.ipAddress = '',
    this.createdAt = '',
    this.lastActiveAt = '',
    this.isCurrent = false,
    this.fontSize = 14,
    this.color,
    this.iconColor,
    this.showDivider = true,
    this.showContainer = true,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final themeColors = ZenoraThemeColors.of(context);
    final effectiveColor = color ?? themeColors.primaryText;
    final effectiveIconColor = iconColor ?? themeColors.secondaryText;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          LeadingIcon(
            icon: icon!,
            iconColor: effectiveIconColor,
            showContainer: showContainer,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              children: [
                ListTile(
                  title: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              text,
                              style: TextStyle(
                                color: effectiveColor,
                                fontSize: fontSize,
                                fontWeight: FontWeight.normal,
                              ),
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                            ),
                          ),
                          if (isCurrent)
                            Text(
                              'THIS DEVICE',
                              style: TextStyle(
                                color: ZenoraThemeColors.of(context).primaryAccent,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                        ],
                      ),
                      if (telegramPlatform.isNotEmpty)
                        Text(
                          telegramPlatform,
                          style: TextStyle(
                            color: themeColors.secondaryText,
                            fontSize: fontSize * 0.8,
                          ),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                        ),
                      if (ipAddress.isNotEmpty)
                        Text(
                          'IP: $ipAddress',
                          style: TextStyle(
                            color: ZenoraThemeColors.of(context).secondaryText,
                            fontSize: fontSize * 0.8,
                          ),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                        ),
                      if (createdAt.isNotEmpty)
                        Text(
                          'First login: $createdAt',
                          style: TextStyle(
                            color: ZenoraThemeColors.of(context).secondaryText,
                            fontSize: fontSize * 0.8,
                          ),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                        ),
                      if (lastActiveAt.isNotEmpty)
                        Text(
                          'Last active: $lastActiveAt',
                          style: TextStyle(
                            color: ZenoraThemeColors.of(context).secondaryText,
                            fontSize: fontSize * 0.8,
                          ),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                        ),
                      if (location.isNotEmpty)
                        Text(
                          location,
                          style: TextStyle(
                            color: ZenoraThemeColors.of(context).secondaryText,
                            fontSize: fontSize * 0.8,
                          ),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                        ),
                    ],
                  ),
                  onTap: onTap,
                ),
                if (showDivider) Divider(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
