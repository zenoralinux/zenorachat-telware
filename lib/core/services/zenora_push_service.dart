import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart' as fln;
import 'package:hive/hive.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';

typedef ZenoraOpenNotificationChat = Future<void> Function(String roomId, String messageId);

const String _messageChannelId = 'zenora_messages';
const String _messageChannelName = 'Messages';

@pragma('vm:entry-point')
Future<void> zenoraFirebaseBackgroundHandler(RemoteMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp();
    await _ensurePushHive();
    await ZenoraPushService.instance.initializeLocalNotifications();
    await ZenoraPushService.instance.handlePushData(message.data);
  } catch (error, stackTrace) {
    debugPrint('Zenora background push failed: ' + error.toString());
    debugPrint(stackTrace.toString());
  }
}

@pragma('vm:entry-point')
void zenoraNotificationBackgroundResponse(fln.NotificationResponse response) {
  unawaited(_handleBackgroundNotificationResponse(response));
}

Future<void> _handleBackgroundNotificationResponse(
  fln.NotificationResponse response,
) async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await _ensurePushHive();
    await ZenoraPushService.instance.initializeLocalNotifications();
    await ZenoraPushService.instance.handleNotificationResponse(response);
  } catch (error, stackTrace) {
    debugPrint('Zenora notification action failed: ' + error.toString());
    debugPrint(stackTrace.toString());
  }
}

Future<void> _ensurePushHive() async {
  // Background isolates do not inherit main-isolate dotenv state. Load the
  // same API host configuration before constructing the shared Dio client.
  try {
    await dotenv.load(fileName: 'lib/.env');
  } catch (_) {
    // The API client has a safe production URL fallback when no file exists.
  }
  if (!Hive.isBoxOpen('zenora-session')) {
    await Hive.initFlutter();
    await Hive.openBox<String>('zenora-session');
  }
  if (!Hive.isBoxOpen('zenora-push-state')) {
    await Hive.openBox<String>('zenora-push-state');
  }
}

class ZenoraPushService {
  ZenoraPushService._();

  static final ZenoraPushService instance = ZenoraPushService._();

  final fln.FlutterLocalNotificationsPlugin _notifications =
      fln.FlutterLocalNotificationsPlugin();
  final ZenoraApiClient _api = ZenoraApiClient.instance;

  bool _firebaseAvailable = false;
  bool _localNotificationsReady = false;
  bool _authenticated = false;
  bool _foreground = true;
  bool _pollInProgress = false;
  bool _permissionRequested = false;
  String _activeRoomId = '';
  Timer? _pollTimer;
  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  StreamSubscription<RemoteMessage>? _openedSubscription;
  ZenoraOpenNotificationChat? _openChatHandler;
  Map<String, String>? _pendingOpenPayload;

  Box<String> get _box => Hive.box<String>('zenora-push-state');

  Future<void> initialize() async {
    try {
      await initializeLocalNotifications();
    } catch (error) {
      debugPrint('Zenora local notifications unavailable: ' + error.toString());
    }
    if (_firebaseAvailable) return;
    try {
      FirebaseMessaging.onBackgroundMessage(zenoraFirebaseBackgroundHandler);
      await Firebase.initializeApp();
      _firebaseAvailable = true;

      _foregroundSubscription ??= FirebaseMessaging.onMessage.listen(
        (message) => unawaited(handlePushData(message.data)),
      );
      _openedSubscription ??= FirebaseMessaging.onMessageOpenedApp.listen(
        (message) => _openFromPayload(_decodePayload(jsonEncode(message.data)) ?? <String, String>{}),
      );

      final initial = await FirebaseMessaging.instance.getInitialMessage();
      if (initial != null) {
        _pendingOpenPayload = _decodePayload(jsonEncode(initial.data));
      }
    } catch (error) {
      debugPrint('Zenora Firebase is not configured: ' + error.toString());
      _firebaseAvailable = false;
    }
  }

  Future<void> initializeLocalNotifications() async {
    if (_localNotificationsReady) return;
    await _notifications.initialize(
      const fln.InitializationSettings(
        android: fln.AndroidInitializationSettings('ic_launcher'),
      ),
      onDidReceiveNotificationResponse: (response) {
        unawaited(handleNotificationResponse(response));
      },
      onDidReceiveBackgroundNotificationResponse:
          zenoraNotificationBackgroundResponse,
    );

    final android = _notifications.resolvePlatformSpecificImplementation<
        fln.AndroidFlutterLocalNotificationsPlugin>();
    await android?.createNotificationChannel(
      const fln.AndroidNotificationChannel(
        _messageChannelId,
        _messageChannelName,
        description: 'New messages from your chats',
        importance: fln.Importance.high,
        playSound: true,
      ),
    );
    _localNotificationsReady = true;

    final launch = await _notifications.getNotificationAppLaunchDetails();
    final response = launch?.notificationResponse;
    if (launch?.didNotificationLaunchApp == true &&
        response?.payload != null &&
        response!.payload!.isNotEmpty) {
      _pendingOpenPayload = _decodePayload(response.payload!);
    }
  }

  void setOpenChatHandler(ZenoraOpenNotificationChat handler) {
    _openChatHandler = handler;
    final pending = _pendingOpenPayload;
    if (pending == null) return;
    _pendingOpenPayload = null;
    _openFromPayload(pending);
  }

  void setActiveRoom(String roomId) => _activeRoomId = roomId.trim();

  void clearActiveRoom(String roomId) {
    if (_activeRoomId == roomId.trim()) _activeRoomId = '';
  }

  void setAppForeground(bool value) {
    if (_foreground == value) return;
    _foreground = value;
    if (!_foreground) {
      _pollTimer?.cancel();
      _pollTimer = null;
      return;
    }
    _startPolling();
    unawaited(syncTopics());
    unawaited(_pollMessages());
  }

  Future<void> onAuthenticated() async {
    _authenticated = true;
    if (!_localNotificationsReady || !_firebaseAvailable) await initialize();

    try {
      final android = _notifications.resolvePlatformSpecificImplementation<
          fln.AndroidFlutterLocalNotificationsPlugin>();
      await android?.requestNotificationsPermission();
      if (_firebaseAvailable) {
        await FirebaseMessaging.instance.requestPermission(
          alert: true,
          badge: true,
          sound: true,
        );
      }
      _permissionRequested = true;
    } catch (error) {
      debugPrint('Zenora notification permission failed: ' + error.toString());
    }

    // One five-second HTTP cursor poll is used only while the UI is visible.
    _startPolling();
    if (_firebaseAvailable) unawaited(syncTopics(force: true));
    unawaited(_pollMessages());
  }

  Future<void> onUnauthenticated() async {
    _authenticated = false;
    _pollTimer?.cancel();
    _pollTimer = null;
    if (!Hive.isBoxOpen('zenora-push-state')) return;

    if (_firebaseAvailable) {
      final topics = _cachedTopics();
      try {
        await _runTopicChanges(topics.map(
          (topic) => FirebaseMessaging.instance.unsubscribeFromTopic(topic),
        ));
      } catch (error) {
        debugPrint('Zenora FCM topic cleanup failed: ' + error.toString());
      }
    }
    await _box.put('topics', jsonEncode(<String>[]));
    await _box.delete('notification_cursor');
    await _box.delete('seen_message_ids');
  }

  void _startPolling() {
    if (!_authenticated ||
        !_foreground ||
        _pollTimer != null) return;
    _pollTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => unawaited(_pollMessages()),
    );
  }

  Future<void> syncTopics({bool force = false}) async {
    if (!_firebaseAvailable ||
        !_authenticated ||
        !Hive.isBoxOpen('zenora-push-state')) return;

    final lastSync = int.tryParse(_box.get('topics_synced_at') ?? '') ?? 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (!force &&
        lastSync > 0 &&
        now - lastSync < const Duration(minutes: 10).inMilliseconds) return;

    try {
      final response = await _api.dio.get<dynamic>('push_topics.php');
      final payload = _stringMap(response.data);
      final configured = payload['push_configured'] == true ||
          payload['push_configured'].toString() == '1';
      final raw = payload['topics'];
      final next = configured && raw is List
          ? raw.map((entry) => entry.toString())
              .where((entry) => entry.isNotEmpty).take(2000).toSet()
          : <String>{};
      final previous = _cachedTopics().toSet();

      await _runTopicChanges(previous.difference(next).map(
        (topic) => FirebaseMessaging.instance.unsubscribeFromTopic(topic),
      ));
      await _runTopicChanges(next.difference(previous).map(
        (topic) => FirebaseMessaging.instance.subscribeToTopic(topic),
      ));
      await _box.put('topics', jsonEncode(next.toList()));
      await _box.put('topics_synced_at', now.toString());
    } catch (error) {
      debugPrint('Zenora FCM topic sync failed: ' + error.toString());
    }
  }

  List<String> _cachedTopics() {
    final raw = _box.get('topics');
    if (raw == null || raw.isEmpty) return <String>[];
    try {
      final value = jsonDecode(raw);
      if (value is List) {
        return value.map((entry) => entry.toString())
            .where((entry) => entry.isNotEmpty).toList();
      }
    } catch (_) {}
    return <String>[];
  }

  Future<void> _runTopicChanges(Iterable<Future<void>> source) async {
    final operations = source.toList(growable: false);
    const size = 20;
    for (var start = 0; start < operations.length; start += size) {
      final end = (start + size < operations.length)
          ? start + size
          : operations.length;
      await Future.wait(operations.sublist(start, end));
    }
  }

  Future<void> _pollMessages({bool allowBackground = false}) async {
    if ((!_authenticated && !allowBackground) ||
        (!_foreground && !allowBackground) ||
        _pollInProgress ||
        !Hive.isBoxOpen('zenora-push-state')) return;

    _pollInProgress = true;
    try {
      // Foreground polls are one lightweight page every five seconds. A
      // background FCM wake-up may drain up to four pages, without a timer,
      // so batched/forwarded messages are not silently missed.
      for (var page = 0; page < (allowBackground ? 4 : 1); page++) {
        final cursor =
            int.tryParse(_box.get('notification_cursor') ?? '') ?? 0;
        final response = await _api.dio.get<dynamic>(
          'push_poll.php',
          queryParameters: <String, dynamic>{
            'after_id': cursor,
            'exclude_room_id': _foreground ? (int.tryParse(_activeRoomId) ?? 0) : 0,
          },
        );
        final payload = _stringMap(response.data);
        if (payload['ok'] != true) return;

        final rows = payload['items'];
        if (rows is List) {
          for (final row in rows) {
            if (row is Map) await _showMessage(_stringMap(row));
          }
        }
        final next = int.tryParse((payload['next_cursor'] ?? '').toString());
        if (next == null || next < cursor) return;
        await _box.put('notification_cursor', next.toString());
        if (rows is! List || rows.length < 25 || next == cursor) return;
      }
    } on DioException catch (error) {
      debugPrint('Zenora push poll failed: ' + error.message.toString());
    } catch (error) {
      debugPrint('Zenora push poll failed: ' + error.toString());
    } finally {
      _pollInProgress = false;
    }
  }

  Future<void> handlePushData(Map<String, dynamic> data) async {
    if (!_firebaseAvailable && !Hive.isBoxOpen('zenora-session')) return;
    await initializeLocalNotifications();
    final roomId = (data['room_id'] ?? '').toString();
    final messageId = (data['message_id'] ?? '').toString();
    if (roomId.isEmpty || messageId.isEmpty) return;

    if (_foreground && _activeRoomId == roomId) {
      await _rememberMessage(messageId);
      return;
    }

    // A data-only FCM wake-up performs one authenticated cursor sync. This
    // also retrieves messages preceding the trigger (for example a bulk
    // forward) and avoids a second detail request for the triggering message.
    await _pollMessages(allowBackground: true);
    if (_readSeenIds().contains(messageId)) return;

    // If the cursor was initialized between the message insert and delivery,
    // use the exact message endpoint as a safe one-message fallback.
    try {
      final response = await _api.dio.get<dynamic>(
        'push_notification_payload.php',
        queryParameters: <String, dynamic>{
          'room_id': roomId,
          'message_id': messageId,
        },
      );
      final payload = _stringMap(response.data);
      if (payload['ok'] == true && payload['message'] is Map) {
        await _showMessage(_stringMap(payload['message']));
      }
    } on DioException catch (error) {
      debugPrint('Zenora Push payload unavailable: ' +
          (error.response?.statusCode ?? 0).toString());
    } catch (error) {
      debugPrint('Zenora Push payload failed: ' + error.toString());
    }
  }

  Future<void> _showMessage(Map<String, dynamic> item) async {
    if (!_localNotificationsReady) await initializeLocalNotifications();
    final roomId = (item['room_id'] ?? '').toString();
    final messageId = (item['message_id'] ?? '').toString();
    if (roomId.isEmpty || messageId.isEmpty) return;

    if (_foreground && _activeRoomId == roomId) {
      await _rememberMessage(messageId);
      return;
    }
    if (_readSeenIds().contains(messageId)) return;

    final sender = (item['sender_name'] ?? 'New message').toString();
    final title = (item['title'] ?? sender).toString();
    final body = (item['body'] ?? 'New message').toString();
    final isGroup = item['is_group'] == true ||
        item['is_group'].toString() == '1';
    final seconds = int.tryParse((item['sent_at'] ?? '').toString()) ??
        DateTime.now().millisecondsSinceEpoch ~/ 1000;
    // Android Reply must reply to the notification's message, even when that message is itself a reply.
    final replyTo = messageId;

    final history = _readHistory(roomId);
    history.add(<String, dynamic>{
      'body': body,
      'sender': sender,
      'sent_at': seconds,
    });
    if (history.length > 8) history.removeRange(0, history.length - 8);
    await _box.put('history:' + roomId, jsonEncode(history));

    final messages = history.map((entry) {
      final timestamp =
          int.tryParse((entry['sent_at'] ?? '').toString()) ?? seconds;
      return fln.Message(
        (entry['body'] ?? '').toString(),
        DateTime.fromMillisecondsSinceEpoch(timestamp * 1000),
        fln.Person(name: (entry['sender'] ?? sender).toString()),
      );
    }).toList(growable: false);

    final payload = jsonEncode(<String, String>{
      'room_id': roomId,
      'message_id': messageId,
      'reply_to_id': replyTo,
    });
    final notificationId = int.tryParse(roomId);
    if (notificationId == null || notificationId <= 0) return;

    final details = fln.AndroidNotificationDetails(
      _messageChannelId,
      _messageChannelName,
      channelDescription: 'New messages from your chats',
      importance: fln.Importance.high,
      priority: fln.Priority.high,
      category: fln.AndroidNotificationCategory.message,
      visibility: fln.NotificationVisibility.private,
      autoCancel: true,
      showWhen: true,
      number: history.length,
      subText: isGroup ? sender : null,
      styleInformation: fln.MessagingStyleInformation(
        fln.Person(name: 'You'),
        conversationTitle: isGroup ? title : null,
        groupConversation: isGroup,
        messages: messages,
      ),
      actions: <fln.AndroidNotificationAction>[
        fln.AndroidNotificationAction(
          'reply',
          'Reply',
          inputs: <fln.AndroidNotificationActionInput>[
            const fln.AndroidNotificationActionInput(label: 'Message'),
          ],
          allowGeneratedReplies: true,
          showsUserInterface: false,
          cancelNotification: false,
        ),
      ],
    );

    await _notifications.show(
      notificationId,
      isGroup ? title : sender,
      body,
      fln.NotificationDetails(android: details),
      payload: payload,
    );
    await _rememberMessage(messageId);
  }

  List<Map<String, dynamic>> _readHistory(String roomId) {
    final raw = _box.get('history:' + roomId);
    if (raw == null || raw.isEmpty) return <Map<String, dynamic>>[];
    try {
      final value = jsonDecode(raw);
      if (value is List) {
        return value.whereType<Map>().map(_stringMap).toList();
      }
    } catch (_) {}
    return <Map<String, dynamic>>[];
  }

  List<String> _readSeenIds() {
    final raw = _box.get('seen_message_ids');
    if (raw == null || raw.isEmpty) return <String>[];
    try {
      final value = jsonDecode(raw);
      if (value is List) return value.map((entry) => entry.toString()).toList();
    } catch (_) {}
    return <String>[];
  }

  Future<void> _rememberMessage(String messageId) async {
    if (messageId.isEmpty || !Hive.isBoxOpen('zenora-push-state')) return;
    final seen = _readSeenIds();
    if (seen.contains(messageId)) return;
    seen.add(messageId);
    if (seen.length > 500) seen.removeRange(0, seen.length - 500);
    await _box.put('seen_message_ids', jsonEncode(seen));
  }

  Future<void> handleNotificationResponse(
    fln.NotificationResponse response,
  ) async {
    final payload = _decodePayload(response.payload ?? '');
    if (payload == null) return;

    if (response.actionId == 'reply') {
      final text = (response.input ?? '').trim();
      if (text.isEmpty) return;
      final roomId = payload['room_id'] ?? '';
      final replyTo = payload['reply_to_id'] ?? payload['message_id'] ?? '';
      try {
        final result = await _api.postRoomManagementForm(
          'message_send.php',
          <String, dynamic>{
            'room_id': int.tryParse(roomId) ?? 0,
            'body': text,
            'reply_to_id': int.tryParse(replyTo) ?? 0,
          },
        );
        if (result['ok'] != true) {
          throw StateError((result['error'] ?? 'MESSAGE_SEND_FAILED').toString());
        }
      } catch (error) {
        debugPrint('Zenora notification Reply failed: ' + error.toString());
      }
      return;
    }
    _openFromPayload(payload);
  }

  void _openFromPayload(Map<String, String> payload) {
    final roomId = payload['room_id'] ?? '';
    final messageId = payload['message_id'] ?? '';
    if (roomId.isEmpty || messageId.isEmpty) return;
    final handler = _openChatHandler;
    if (handler == null) {
      _pendingOpenPayload = payload;
      return;
    }
    unawaited(handler(roomId, messageId));
  }

  Map<String, String>? _decodePayload(String raw) {
    if (raw.isEmpty) return null;
    try {
      final value = jsonDecode(raw);
      if (value is Map) {
        return value.map((key, item) => MapEntry(key.toString(), item.toString()));
      }
    } catch (_) {}
    return null;
  }

  Map<String, dynamic> _stringMap(dynamic value) {
    if (value is Map) {
      return value.map((key, item) => MapEntry(key.toString(), item));
    }
    return <String, dynamic>{};
  }
}
