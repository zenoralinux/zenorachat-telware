import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/services/attachment_video_editor_service.dart';

void main() {
  group('AttachmentVideoEditDraft', () {
    test('keeps the original full-duration video without exporting', () {
      const draft = AttachmentVideoEditDraft(
        startMilliseconds: 0,
        endMilliseconds: 18500,
        sourceDurationMilliseconds: 18500,
      );

      expect(draft.isValid, isTrue);
      expect(draft.requiresExport, isFalse);
      expect(draft.selectedDurationMilliseconds, 18500);
      expect(draft.durationSeconds, 19);
    });

    test('marks a trimmed range for export and retains selected duration', () {
      const draft = AttachmentVideoEditDraft(
        startMilliseconds: 2400,
        endMilliseconds: 12600,
        sourceDurationMilliseconds: 18500,
      );

      expect(draft.isValid, isTrue);
      expect(draft.requiresExport, isTrue);
      expect(draft.selectedDurationMilliseconds, 10200);
      expect(draft.durationSeconds, 10);
    });

    test('rejects a range shorter than one second', () {
      const draft = AttachmentVideoEditDraft(
        startMilliseconds: 3200,
        endMilliseconds: 4100,
        sourceDurationMilliseconds: 18500,
      );

      expect(draft.isValid, isFalse);
    });

    test('rejects end positions beyond the source duration', () {
      const draft = AttachmentVideoEditDraft(
        startMilliseconds: 1000,
        endMilliseconds: 19000,
        sourceDurationMilliseconds: 18500,
      );

      expect(draft.isValid, isFalse);
    });
  });
}
