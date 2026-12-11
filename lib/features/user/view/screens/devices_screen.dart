import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/theme/dimensions.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/view/widget/lottie_viewer.dart';
import 'package:telware_cross_platform/features/auth/view_model/auth_view_model.dart';
import 'package:telware_cross_platform/features/user/model/zenora_security_models.dart';
import '../../view_model/devices_view_model.dart';
import '../widget/section_title_widget.dart';
import '../widget/toolbar_widget.dart';

class DevicesScreen extends ConsumerStatefulWidget {
  static const String route = '/devices';

  const DevicesScreen({super.key});

  @override
  ConsumerState<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends ConsumerState<DevicesScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(devicesViewModelProvider.notifier).fetchSessions();
    });
  }

  String _date(String raw) {
    final date = DateTime.tryParse(raw.trim().replaceFirst(' ', 'T'));
    if (date == null) return raw.isEmpty ? 'Unknown' : raw;
    return DateFormat('d MMM yyyy, HH:mm').format(date.toLocal());
  }

  IconData _icon(ActiveSession session) {
    final value = '${session.platform} ${session.browser}'.toLowerCase();
    if (value.contains('android')) return FontAwesomeIcons.android;
    if (value.contains('ios') || value.contains('iphone') || value.contains('ipad') || value.contains('mac')) {
      return FontAwesomeIcons.apple;
    }
    if (value.contains('edge')) return FontAwesomeIcons.edge;
    return FontAwesomeIcons.laptop;
  }

  Future<void> _confirm({
    required String title,
    required String message,
    required Future<void> Function() action,
  }) async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Palette.secondary,
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Terminate', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    try {
      await action();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Operation failed: $error')));
    }
  }

  Future<void> _logoutAfterRevocation() async {
    await ref.read(authViewModelProvider.notifier).handleExternalSessionRevoked();
    if (mounted) context.go(Routes.logIn);
  }

  Future<void> _revokeSession(ActiveSession session) async {
    final revokedCurrent = await ref.read(devicesViewModelProvider.notifier).revokeSession(session.id);
    if (revokedCurrent) {
      await _logoutAfterRevocation();
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('The selected session was terminated.')));
    }
  }

  Future<void> _revokeOthers() async {
    final count = await ref.read(devicesViewModelProvider.notifier).revokeOtherSessions();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$count other session(s) terminated.')));
    }
  }

  Future<void> _revokeAll() async {
    await ref.read(devicesViewModelProvider.notifier).revokeAllSessions();
    await _logoutAfterRevocation();
  }

  Widget _sessionTile(ActiveSession session, {required bool divider}) {
    final title = session.deviceName.trim().isNotEmpty ? session.deviceName : session.platform;
    final platform = [session.platform, session.browser].where((value) => value.trim().isNotEmpty).join(' · ');
    final details = <String>[
      if (session.ipAddress.isNotEmpty) 'IP: ${session.ipAddress}',
      'First login: ${_date(session.createdAt)}',
      'Last active: ${_date(session.lastActiveAt)}',
    ].join('   •   ');
    return SessionTile(
      icon: _icon(session),
      text: title.isEmpty ? 'Unknown device' : title,
      telegramPlatform: platform,
      location: details,
      isCurrent: session.isCurrent,
      showDivider: divider,
      onTap: () => _confirm(
        title: session.isCurrent ? 'Terminate this session?' : 'Terminate session?',
        message: session.isCurrent
            ? 'You will be signed out of ZenoraChat on this device.'
            : 'This device will no longer have access to your account.',
        action: () => _revokeSession(session),
      ),
    );
  }

  Widget _actionTile({
    required IconData icon,
    required String title,
    required String description,
    required VoidCallback onTap,
    bool divider = true,
  }) {
    return SessionTile(
      icon: icon,
      text: title,
      telegramPlatform: description,
      color: Colors.redAccent,
      iconColor: Colors.redAccent,
      showContainer: false,
      showDivider: divider,
      onTap: onTap,
    );
  }

  Widget _content(List<ActiveSession> sessions) {
    final current = sessions.where((item) => item.isCurrent).toList();
    final others = sessions.where((item) => !item.isCurrent).toList();
    return RefreshIndicator(
      onRefresh: () => ref.read(devicesViewModelProvider.notifier).fetchSessions(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          Container(
            color: Palette.secondary,
            child: const Column(
              children: [
                LottieViewer(path: 'assets/tgs/laptop_devices_screen.tgs', width: 125, height: 125),
                Text('Track the current sessions of your account', style: TextStyle(color: Colors.white)),
                SizedBox(height: Dimensions.sectionGaps, width: double.infinity),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (current.isNotEmpty) ...[
            const SectionTitleWidget(title: 'Current session'),
            ...current.asMap().entries.map((entry) => _sessionTile(entry.value, divider: entry.key != current.length - 1)),
          ],
          if (others.isNotEmpty) ...[
            const SectionTitleWidget(title: 'Active sessions'),
            ...others.asMap().entries.map((entry) => _sessionTile(entry.value, divider: entry.key != others.length - 1)),
            _actionTile(
              icon: FontAwesomeIcons.hand,
              title: 'Terminate All Other Sessions',
              description: 'Keep this device signed in and end every other session.',
              onTap: () => _confirm(
                title: 'Terminate other sessions',
                message: 'All other devices will be signed out. This device will remain connected.',
                action: _revokeOthers,
              ),
            ),
          ],
          _actionTile(
            icon: FontAwesomeIcons.xmark,
            title: 'Terminate All Sessions',
            description: 'Sign out this device and every other device.',
            divider: false,
            onTap: () => _confirm(
              title: 'Terminate all sessions',
              message: 'Every device, including this one, will be signed out of your account.',
              action: _revokeAll,
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(11, 16, 11, 20),
            child: Text(
              'Terminate sessions you do not recognize. Your current device is identified above.',
              style: TextStyle(fontSize: 14, color: Palette.accentText),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final asyncSessions = ref.watch(devicesViewModelProvider);
    return Scaffold(
      appBar: const ToolbarWidget(title: 'Devices'),
      body: asyncSessions.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline, color: Colors.redAccent, size: 36),
                const SizedBox(height: 12),
                const Text('Could not load active sessions.'),
                TextButton(
                  onPressed: () => ref.read(devicesViewModelProvider.notifier).fetchSessions(),
                  child: const Text('Try again'),
                ),
              ],
            ),
          ),
        ),
        data: _content,
      ),
    );
  }
}

class LeadingIcon extends StatelessWidget {
  const LeadingIcon({super.key, required this.icon, this.iconColor = Colors.white, this.showContainer = true});
  final IconData icon;
  final Color iconColor;
  final bool showContainer;

  @override
  Widget build(BuildContext context) {
    final background = icon == FontAwesomeIcons.android || icon == FontAwesomeIcons.apple
        ? Colors.green
        : Colors.pinkAccent;
    return showContainer
        ? Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(30)),
            child: Center(child: FaIcon(icon, color: iconColor, size: 30)),
          )
        : Center(child: FaIcon(icon, color: iconColor, size: 26));
  }
}

class SessionTile extends StatelessWidget {
  const SessionTile({
    super.key,
    required this.icon,
    required this.text,
    required this.onTap,
    this.telegramPlatform = '',
    this.location = '',
    this.fontSize = 14,
    this.iconColor = Palette.accentText,
    this.color = Palette.primaryText,
    this.showDivider = true,
    this.showContainer = true,
    this.isCurrent = false,
  });

  final IconData icon;
  final String text;
  final String telegramPlatform;
  final String location;
  final double fontSize;
  final Color iconColor;
  final Color color;
  final bool showDivider;
  final bool showContainer;
  final bool isCurrent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          LeadingIcon(icon: icon, iconColor: iconColor, showContainer: showContainer),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              children: [
                ListTile(
                  onTap: onTap,
                  title: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(text, style: TextStyle(color: color, fontSize: fontSize), overflow: TextOverflow.ellipsis, maxLines: 1),
                          ),
                          if (isCurrent)
                            const Padding(
                              padding: EdgeInsets.only(left: 8),
                              child: Text('This device', style: TextStyle(color: Palette.primary, fontSize: 11, fontWeight: FontWeight.w600)),
                            ),
                        ],
                      ),
                      if (telegramPlatform.isNotEmpty)
                        Text(telegramPlatform, style: TextStyle(color: Palette.accentText, fontSize: fontSize * .85), maxLines: 1, overflow: TextOverflow.ellipsis),
                      if (location.isNotEmpty)
                        Text(location, style: TextStyle(color: Palette.accentText, fontSize: fontSize * .78, height: 1.25), maxLines: 3, overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
                if (showDivider) const Divider(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
