import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_utils.dart';

void main() {
  late Directory tempDirectory;

  setUp(() async {
    tempDirectory = await Directory.systemTemp.createTemp('zenora-audio-path-');
  });

  tearDown(() async {
    if (await tempDirectory.exists()) {
      await tempDirectory.delete(recursive: true);
    }
  });

  MessageModel audioMessage({String? filePath}) {
    return MessageModel(
      id: '42',
      senderId: '7',
      messageType: MessageType.normal,
      messageContentType: MessageContentType.audio,
      content: AudioContent(
        mediaUrl: 'https://example.test/media/voice.ogg',
        downloadUrl:
            'https://example.test/api/media_download.php?path=uploads/voice.ogg',
        fileName: 'voice.ogg',
        duration: 9,
        isMusic: false,
        filePath: filePath,
      ),
      timestamp: DateTime.utc(2026, 12, 6),
      userStates: <String, MessageState>{},
    );
  }

  test('downloaded path is attached without losing protected audio metadata',
      () async {
    final downloadedFile = File('${tempDirectory.path}/voice.ogg');
    await downloadedFile.writeAsBytes(<int>[1, 2, 3]);

    final updated = updateMessageIfFileMissing(
      audioMessage(),
      downloadedFile.path,
    );

    final content = updated.content! as AudioContent;
    expect(content.filePath, downloadedFile.path);
    expect(content.downloadUrl,
        'https://example.test/api/media_download.php?path=uploads/voice.ogg');
    expect(content.mediaUrl, 'https://example.test/media/voice.ogg');
    expect(content.duration, 9);
    expect(content.isMusic, isFalse);
  });

  test('existing cached audio path is not replaced by a new download path',
      () async {
    final cachedFile = File('${tempDirectory.path}/cached.ogg');
    final downloadedFile = File('${tempDirectory.path}/new-download.ogg');
    await cachedFile.writeAsBytes(<int>[1, 2, 3]);
    await downloadedFile.writeAsBytes(<int>[4, 5, 6]);

    final updated = updateMessageIfFileMissing(
      audioMessage(filePath: cachedFile.path),
      downloadedFile.path,
    );

    final content = updated.content! as AudioContent;
    expect(content.filePath, cachedFile.path);
  });
}
