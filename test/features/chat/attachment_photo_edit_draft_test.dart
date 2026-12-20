import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/attachment_photo_edit_models.dart';
import 'package:telware_cross_platform/features/chat/view/widget/attachment_photo_editor_controller.dart';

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
      final cropped = AttachmentPhotoEditDraft.empty.copyWith(
        cropLeft: .1,
        cropTop: .08,
        cropRight: .9,
        cropBottom: .92,
      );
      final transformed = cropped.copyWith(
        rotationQuarterTurns: 1,
        mirrored: true,
        straighten: .08,
      );
      expect(cropped.isValid, isTrue);
      expect(cropped.hasEdits, isTrue);
      expect(transformed.hasEdits, isTrue);
      expect(transformed.rotationQuarterTurns, 1);
      expect(transformed.mirrored, isTrue);
    });

    test('tracks all adjustment parameters', () {
      final draft = AttachmentPhotoEditDraft.empty.copyWith(
        brightness: .25,
        contrast: -.15,
        saturation: .4,
        exposure: .3,
        temperature: -.2,
        tint: .1,
        highlights: -.5,
        shadows: .4,
        fade: .2,
        vignette: .3,
      );
      expect(draft.hasEdits, isTrue);
      expect(draft.isValid, isTrue);
    });

    test('tracks drawing, text, sticker, shape and blur layers', () {
      final draft = AttachmentPhotoEditDraft.empty.copyWith(
        strokes: const <AttachmentPhotoStroke>[
          AttachmentPhotoStroke(
            points: <AttachmentPhotoPoint>[
              AttachmentPhotoPoint(.1, .2),
              AttachmentPhotoPoint(.4, .6),
            ],
            colorValue: 0xFFFFFFFF,
            width: .01,
            type: AttachmentPhotoBrushType.neon,
          ),
        ],
        textOverlays: const <AttachmentPhotoTextOverlay>[
          AttachmentPhotoTextOverlay(
            text: 'Hello',
            x: .5,
            y: .5,
            colorValue: 0xFFFFFFFF,
            fontSize: .06,
            background: AttachmentPhotoTextBackground.rounded,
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
        shapeOverlays: const <AttachmentPhotoShapeOverlay>[
          AttachmentPhotoShapeOverlay(
            type: AttachmentPhotoShapeType.arrow,
            start: AttachmentPhotoPoint(.1, .1),
            end: AttachmentPhotoPoint(.9, .9),
            colorValue: 0xFFFF0000,
            strokeWidth: .01,
          ),
        ],
        blurMasks: const <AttachmentPhotoBlurMask>[
          AttachmentPhotoBlurMask(
            type: AttachmentPhotoBlurType.radial,
            center: AttachmentPhotoPoint(.5, .5),
            width: .4,
            height: .3,
          ),
        ],
      );
      expect(draft.hasEdits, isTrue);
      expect(draft.strokes, hasLength(1));
      expect(draft.textOverlays, hasLength(1));
      expect(draft.stickerOverlays, hasLength(1));
      expect(draft.shapeOverlays, hasLength(1));
      expect(draft.blurMasks, hasLength(1));
    });

    test('rejects invalid or excessively small crop rectangles', () {
      final invalid = AttachmentPhotoEditDraft.empty.copyWith(
        cropLeft: .8,
        cropRight: .84,
      );
      final outOfBounds = AttachmentPhotoEditDraft.empty.copyWith(cropTop: -.1);
      expect(invalid.isValid, isFalse);
      expect(outOfBounds.isValid, isFalse);
    });
  });

  group('AttachmentPhotoEditorController', () {
    test('supports undo and redo for committed edits', () {
      final controller = AttachmentPhotoEditorController();
      addTearDown(controller.dispose);

      controller.update((draft) => draft.copyWith(brightness: .4));
      expect(controller.draft.brightness, .4);
      expect(controller.canUndo, isTrue);

      controller.undo();
      expect(controller.draft.brightness, 0);
      expect(controller.canRedo, isTrue);

      controller.redo();
      expect(controller.draft.brightness, .4);
    });

    test('groups continuous pointer updates into one history entry', () {
      final controller = AttachmentPhotoEditorController();
      addTearDown(controller.dispose);

      controller.beginTransaction();
      controller.setDraftDuringTransaction(
        controller.draft.copyWith(brightness: .1),
      );
      controller.setDraftDuringTransaction(
        controller.draft.copyWith(brightness: .2),
      );
      controller.setDraftDuringTransaction(
        controller.draft.copyWith(brightness: .3),
      );
      controller.endTransaction();

      controller.undo();
      expect(controller.draft.brightness, 0);
      expect(controller.canUndo, isFalse);
    });

    test('enforces a bounded undo history', () {
      final controller = AttachmentPhotoEditorController(historyLimit: 2);
      addTearDown(controller.dispose);

      controller.update((draft) => draft.copyWith(brightness: .1));
      controller.update((draft) => draft.copyWith(brightness: .2));
      controller.update((draft) => draft.copyWith(brightness: .3));

      controller.undo();
      expect(controller.draft.brightness, .2);
      controller.undo();
      expect(controller.draft.brightness, .1);
      expect(controller.canUndo, isFalse);
    });
  });
}
