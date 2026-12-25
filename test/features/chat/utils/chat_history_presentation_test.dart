import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_history_presentation.dart';

void main() {
  test('shows cached messages while the initial request is still in flight', () {
    expect(
      resolveChatHistoryPresentation(
        isLoading: true,
        hasMessages: true,
        hasError: false,
      ),
      ChatHistoryPresentation.messages,
    );
  });

  test('shows skeleton while empty history is loading', () {
    expect(
      resolveChatHistoryPresentation(
        isLoading: true,
        hasMessages: false,
        hasError: false,
      ),
      ChatHistoryPresentation.loading,
    );
  });

  test('shows retry state after an empty history request fails', () {
    expect(
      resolveChatHistoryPresentation(
        isLoading: false,
        hasMessages: false,
        hasError: true,
      ),
      ChatHistoryPresentation.error,
    );
  });

  test('shows the greeting only after an empty history loads successfully', () {
    expect(
      resolveChatHistoryPresentation(
        isLoading: false,
        hasMessages: false,
        hasError: false,
      ),
      ChatHistoryPresentation.empty,
    );
  });
}
