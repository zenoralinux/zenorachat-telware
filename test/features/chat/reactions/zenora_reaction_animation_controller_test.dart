import 'dart:ui' show Offset;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_reaction_animation_controller.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_animated_reaction_icon.dart';

void main() {
  group('Zenora local reaction animations', () {
    test('publishes transient events with increasing sequence numbers', () {
      ZenoraReactionAnimationEvent? received;
      void listener() => received = ZenoraReactionAnimationController.event.value;
      ZenoraReactionAnimationController.event.addListener(listener);
      addTearDown(
        () => ZenoraReactionAnimationController.event.removeListener(listener),
      );

      ZenoraReactionAnimationController.play(
        messageId: 42,
        emoji: ' 🔥 ',
        source: ZenoraReactionAnimationSource.local,
        sourceGlobalPosition: const Offset(120, 640),
      );
      expect(received, isNotNull);
      expect(received!.messageId, 42);
      expect(received!.emoji, '🔥');
      expect(received!.source, ZenoraReactionAnimationSource.local);
      expect(received!.sourceGlobalPosition, const Offset(120, 640));
      expect(ZenoraReactionAnimationController.claim(received!), isTrue);
      expect(ZenoraReactionAnimationController.claim(received!), isFalse);
      final firstSequence = received!.sequence;

      ZenoraReactionAnimationController.play(
        messageId: 42,
        emoji: '🔥',
        source: ZenoraReactionAnimationSource.remote,
      );
      expect(received!.sequence, greaterThan(firstSequence));
      expect(received!.source, ZenoraReactionAnimationSource.remote);
    });

    test('ignores invalid animation requests', () {
      final previous = ZenoraReactionAnimationController.event.value;
      ZenoraReactionAnimationController.play(
        messageId: 0,
        emoji: '🔥',
        source: ZenoraReactionAnimationSource.local,
      );
      ZenoraReactionAnimationController.play(
        messageId: 42,
        emoji: ' ',
        source: ZenoraReactionAnimationSource.local,
      );
      expect(ZenoraReactionAnimationController.event.value, same(previous));
    });

    testWidgets('keeps main emoji inside the chip and around effect separate',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: ZenoraAnimatedReactionIcon(messageId: 77, emoji: '👍'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('zenora-reaction-icon-77-👍')),
        findsOneWidget,
      );
      expect(find.text('👍'), findsNothing);

      ZenoraReactionAnimationController.play(
        messageId: 77,
        emoji: '👍',
        source: ZenoraReactionAnimationSource.local,
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('zenora-reaction-around-77-👍')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('zenora-reaction-icon-77-👍')),
        findsOneWidget,
      );

      await tester.pump(const Duration(milliseconds: 1100));
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('zenora-reaction-around-77-👍')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('zenora-reaction-icon-77-👍')),
        findsOneWidget,
      );
    });

    testWidgets('uses an in-slot animated fallback for unsupported reactions',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: ZenoraAnimatedReactionIcon(messageId: 88, emoji: '😮'),
            ),
          ),
        ),
      );
      expect(find.text('😮'), findsOneWidget);
      ZenoraReactionAnimationController.play(
        messageId: 88,
        emoji: '😮',
        source: ZenoraReactionAnimationSource.remote,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        find.byKey(const ValueKey<String>('zenora-reaction-icon-88-😮')),
        findsOneWidget,
      );
      expect(find.text('😮'), findsOneWidget);
    });
  });
}
