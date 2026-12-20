import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_media_upload_status_bar.dart';

void main() {
  testWidgets('shows real upload percentage and invokes cancel', (tester) async {
    var cancelled = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ZenoraMediaUploadStatusBar(
            isUploading: true,
            progress: .37,
            uploadFailed: false,
            onCancel: () => cancelled = true,
          ),
        ),
      ),
    );

    expect(find.text('Uploading · 37%'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pump();
    expect(cancelled, isTrue);
  });

  testWidgets('shows an actionable error and invokes retry', (tester) async {
    var retried = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ZenoraMediaUploadStatusBar(
            isUploading: false,
            progress: .24,
            uploadFailed: true,
            uploadError: 'NETWORK_TIMEOUT',
            onRetry: () => retried = true,
          ),
        ),
      ),
    );

    expect(find.text('Upload failed · NETWORK TIMEOUT'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);

    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(retried, isTrue);
  });

  testWidgets('does not render a status row after a completed send', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ZenoraMediaUploadStatusBar(
            isUploading: false,
            progress: 1,
            uploadFailed: false,
          ),
        ),
      ),
    );

    expect(find.byType(SizedBox), findsOneWidget);
    expect(find.textContaining('Uploading'), findsNothing);
    expect(find.text('Retry'), findsNothing);
  });
}
