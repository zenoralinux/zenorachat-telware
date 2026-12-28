/// Shared validation for composer text submission and send-button visibility.
/// The original text is not mutated; trimming is used only to detect emptiness.
bool hasSendableComposerText(String text) => text.trim().isNotEmpty;
