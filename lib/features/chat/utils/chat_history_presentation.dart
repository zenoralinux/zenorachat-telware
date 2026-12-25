enum ChatHistoryPresentation {
  loading,
  error,
  empty,
  messages,
}

ChatHistoryPresentation resolveChatHistoryPresentation({
  required bool isLoading,
  required bool hasMessages,
  required bool hasError,
}) {
  // Cached messages are more useful than a loading/error overlay while the
  // server is reconnecting.
  if (hasMessages) return ChatHistoryPresentation.messages;
  if (isLoading) return ChatHistoryPresentation.loading;
  if (hasError) return ChatHistoryPresentation.error;
  return ChatHistoryPresentation.empty;
}
