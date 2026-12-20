import 'package:flutter/foundation.dart';

import 'attachment_photo_edit_models.dart';

/// Owns the non-destructive edit draft and bounded undo/redo history.
class AttachmentPhotoEditorController extends ChangeNotifier {
  AttachmentPhotoEditorController({
    AttachmentPhotoEditDraft initialDraft = AttachmentPhotoEditDraft.empty,
    this.historyLimit = 60,
  }) : _draft = initialDraft;

  final int historyLimit;
  AttachmentPhotoEditDraft _draft;
  final List<AttachmentPhotoEditDraft> _undo = <AttachmentPhotoEditDraft>[];
  final List<AttachmentPhotoEditDraft> _redo = <AttachmentPhotoEditDraft>[];
  bool _transactionOpen = false;

  AttachmentPhotoEditDraft get draft => _draft;
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  void beginTransaction() {
    if (_transactionOpen) return;
    _rememberUndo();
    _transactionOpen = true;
  }

  void endTransaction() {
    _transactionOpen = false;
  }

  void apply(AttachmentPhotoEditDraft next, {bool recordUndo = true}) {
    if (identical(next, _draft)) return;
    if (recordUndo && !_transactionOpen) _rememberUndo();
    _draft = next;
    _redo.clear();
    notifyListeners();
  }

  void setDraftDuringTransaction(AttachmentPhotoEditDraft next) {
    _draft = next;
    notifyListeners();
  }

  void update(AttachmentPhotoEditDraft Function(AttachmentPhotoEditDraft) build) {
    apply(build(_draft));
  }

  void _rememberUndo() {
    _undo.add(_draft);
    if (_undo.length > historyLimit) _undo.removeAt(0);
    _redo.clear();
  }

  void undo() {
    if (_undo.isEmpty) return;
    _transactionOpen = false;
    _redo.add(_draft);
    _draft = _undo.removeLast();
    notifyListeners();
  }

  void redo() {
    if (_redo.isEmpty) return;
    _transactionOpen = false;
    _undo.add(_draft);
    if (_undo.length > historyLimit) _undo.removeAt(0);
    _draft = _redo.removeLast();
    notifyListeners();
  }

  void reset() {
    if (!_draft.hasEdits) return;
    apply(AttachmentPhotoEditDraft.empty);
    _transactionOpen = false;
  }

  void resetCrop() {
    update((draft) => draft.copyWith(
          cropLeft: 0,
          cropTop: 0,
          cropRight: 1,
          cropBottom: 1,
          rotationQuarterTurns: 0,
          mirrored: false,
          straighten: 0,
        ));
  }

  @override
  void dispose() {
    _undo.clear();
    _redo.clear();
    super.dispose();
  }
}
