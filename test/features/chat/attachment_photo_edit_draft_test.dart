import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/attachment_photo_editor.dart';

void main() {
  group('AttachmentPhotoEditDraft', () {
    test('starts clean and valid without changing the source photo', () {
      const draft = AttachmentPhotoEditDraft.empty;

      expect(draft.isValid, isTrue);
      expect(draft.hasEdits, isFalse);
      expect(draft.cropLeft, 0);
      expect(draft.cropTop, 0);
      expect(draft.cropRight, 1);
      expect(draft.cropBottom, 1);
    });

    test('tracks crop, rotation and mirror changes as edits', () {
      const crop = AttachmentPhotoEditDraft.empty;
      final cropped = crop.copyWith(
        cropLeft: .1,
        cropTop: .08,
        cropRight: .9,
        cropBottom: .92,
      );
      final transformed = cropped.copyWith(
        rotationQuarterTurns: 1,
        mirrored: true,
      );

      expect(cropped.isValid, isTrue);
      expect(cropped.hasEdits, isTrue);
      expect(transformed.hasEdits, isTrue);
      expect(transformed.rotationQuarterTurns, 1);
      expect(transformed.mirrored, isTrue);
    });

    test('tracks brightness, contrast and saturation adjustments', () {
      final draft = AttachmentPhotoEditDraft.empty.copyWith(
        brightness: .25,
        contrast: -.15,
        saturation: .4,
      );

      expect(draft.hasEdits, isTrue);
      expect(draft.isValid, isTrue);
    });

    test('tracks drawing, text and sticker overlays', () {
      final draft = AttachmentPhotoEditDraft.empty.copyWith(
        strokes: const <AttachmentPhotoStroke>[
          AttachmentPhotoStroke(
            points: <AttachmentPhotoPoint>[
              AttachmentPhotoPoint(.1, .2),
              AttachmentPhotoPoint(.4, .6),
            ],
            colorValue: 0xFFFFFFFF,
            width: .01,
          ),
        ],
        textOverlays: const <AttachmentPhotoTextOverlay>[
          AttachmentPhotoTextOverlay(
            text: 'Hello',
            x: .5,
            y: .5,
            colorValue: 0xFFFFFFFF,
            fontSize: .06,
          ),
        ],
        stickerOverlays: const <AttachmentPhotoStickerOverlay>[
          AttachmentPhotoStickerOverlay(
            emoji: '🔥',
            x: .8,
            y: .2,
            size: .12,
          ),
        ],
      );

      expect(draft.hasEdits, isTrue);
      expect(draft.strokes, hasLength(1));
      expect(draft.textOverlays, hasLength(1));
      expect(draft.stickerOverlays, hasLength(1));
    });

    test('rejects invalid or excessively small crop rectangles', () {
      final invalid = AttachmentPhotoEditDraft.empty.copyWith(
        cropLeft: .8,
        cropRight: .84,
      );
      final outOfBounds = AttachmentPhotoEditDraft.empty.copyWith(
        cropTop: -.1,
      );

      expect(invalid.isValid, isFalse);
      expect(outOfBounds.isValid, isFalse);
    });
  });
}
