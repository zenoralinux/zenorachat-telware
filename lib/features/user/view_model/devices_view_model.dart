import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../model/model.dart';
import '../repository/zenora_security_repository.dart';

class DevicesViewModel extends StateNotifier<AsyncValue<List<Session>>> {
  DevicesViewModel({
    ZenoraSecurityRepository? repository,
    bool autoLoad = true,
  })  : _repository = repository ?? ZenoraSecurityRepository(),
        super(const AsyncValue.loading()) {
    if (autoLoad) unawaited(fetchSessions());
  }

  final ZenoraSecurityRepository _repository;
  bool _loading = false;

  Future<void> fetchSessions() async {
    if (_loading) return;
    _loading = true;
    state = const AsyncValue.loading();
    try {
      final serverSessions = await _repository.fetchActiveSessions();
      if (serverSessions.isEmpty) {
        state = const AsyncValue.data(<Session>[]);
        return;
      }

      final current = serverSessions.where((item) => item.isCurrent).toList();
      final others = serverSessions.where((item) => !item.isCurrent).toList();
      final currentOptions = <SessionOption>[
        ...current.map(_toOption),
      ];

      if (others.isNotEmpty) {
        currentOptions.add(_actionOption(
          icon: FontAwesomeIcons.hand,
          title: 'Terminate All Other Sessions',
          action: 'terminate_other_sessions',
        ));
      }
      currentOptions.add(_actionOption(
        icon: FontAwesomeIcons.xmark,
        title: 'Terminate All Sessions',
        action: 'terminate_all_sessions',
      ));

      final sections = <Session>[
        Session(
          title: 'Current session',
          options: currentOptions,
          trailing:
              'This device is the current ZenoraChat session. Other sessions can be terminated without signing out here.',
        ),
      ];

      if (others.isNotEmpty) {
        sections.add(Session(
          title: 'Active sessions',
          options: others.map(_toOption).toList(growable: false),
          trailing:
              'These sessions have access to your ZenoraChat account. Terminate any session you do not recognize.',
        ));
      }

      state = AsyncValue.data(sections);
    } catch (error, stackTrace) {
      state = AsyncValue.error(error, stackTrace);
    } finally {
      _loading = false;
    }
  }

  SessionOption _toOption(ZenoraActiveSession session) {
    final platform = session.platform.toString();
    final lowerPlatform = platform.toLowerCase();
    final icon = lowerPlatform.contains('android')
        ? FontAwesomeIcons.android
        : lowerPlatform.contains('ios') ||
                lowerPlatform.contains('iphone') ||
                lowerPlatform.contains('ipad') ||
                lowerPlatform.contains('mac')
            ? FontAwesomeIcons.apple
            : FontAwesomeIcons.laptop;
    final deviceName = session.deviceName.toString().trim();
    final browser = session.browser.toString().trim();
    final metadata = <String>[
      if (platform.trim().isNotEmpty) platform.trim(),
      if (browser.isNotEmpty &&
          !browser.toLowerCase().contains('zenorachat android'))
        browser,
    ].join(' · ');

    return SessionOption(
      icon: icon,
      phoneName: deviceName.isEmpty ? 'Unknown device' : deviceName,
      telegramVersion: metadata,
      location: '',
      state: session.isCurrent ? 'This device' : '',
      sessionId: session.id,
      isCurrent: session.isCurrent,
      ipAddress: session.ipAddress.toString(),
      createdAt: session.createdAt.toString(),
      lastActiveAt: session.lastActiveAt.toString(),
    );
  }

  SessionOption _actionOption({
    required IconData icon,
    required String title,
    required String action,
  }) {
    return SessionOption(
      icon: icon,
      phoneName: title,
      telegramVersion: '',
      location: '',
      state: '',
      color: Colors.red,
      action: action,
    );
  }

  Future<void> revokeSession(int sessionId) async {
    await _repository.revokeSession(sessionId);
    await fetchSessions();
    if (state.hasError) {
      throw state.error ?? Exception('Could not reload active sessions');
    }
  }

  Future<void> revokeOtherSessions() async {
    await _repository.revokeOtherSessions();
    await fetchSessions();
    if (state.hasError) {
      throw state.error ?? Exception('Could not reload active sessions');
    }
  }
}

final devicesViewModelProvider =
    StateNotifierProvider<DevicesViewModel, AsyncValue<List<Session>>>((ref) {
  return DevicesViewModel();
});
