import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/view/widget/highlight_text_widget.dart';

void main() {
  Widget buildSubject(
    String text,
    TextDirection appDirection, {
    bool enableLinks = true,
    bool plainMatchedTextStyle = false,
  }) {
    return Directionality(
      textDirection: appDirection,
      child: Material(
        child: HighlightTextWidget(
          text: text,
          highlights: const <MapEntry<int, int>>[],
          normalStyle: const TextStyle(fontSize: 16, color: Colors.black),
          enableLinks: enableLinks,
          plainMatchedTextStyle: plainMatchedTextStyle,
        ),
      ),
    );
  }

  List<RichText> richTexts(WidgetTester tester) =>
      tester.widgetList<RichText>(find.byType(RichText)).toList();

  group('Message text bidi direction', () {
    testWidgets('English starts LTR even when the app is RTL', (tester) async {
      await tester.pumpWidget(
        buildSubject('Telegram update منتشر شد', TextDirection.rtl),
      );
      final rendered = richTexts(tester);
      expect(rendered, hasLength(1));
      expect(rendered.single.textDirection, TextDirection.ltr);
      expect(rendered.single.textAlign, TextAlign.start);
    });

    testWidgets('Persian starts RTL even when the app is LTR', (tester) async {
      await tester.pumpWidget(
        buildSubject('سلام، Telegram آپدیت شد', TextDirection.ltr),
      );
      final rendered = richTexts(tester);
      expect(rendered, hasLength(1));
      expect(rendered.single.textDirection, TextDirection.rtl);
      expect(rendered.single.textAlign, TextAlign.start);
    });

    testWidgets('each newline paragraph uses its own first strong direction',
        (tester) async {
      await tester.pumpWidget(
        buildSubject('سلام به همه\nTelegram update\nعدد ۱۲۳', TextDirection.ltr),
      );
      final rendered = richTexts(tester);
      expect(rendered, hasLength(3));
      expect(
        rendered.map((paragraph) => paragraph.textDirection).toList(),
        <TextDirection>[
          TextDirection.rtl,
          TextDirection.ltr,
          TextDirection.rtl,
        ],
      );
    });

    testWidgets('numbers and emoji inherit the surrounding direction',
        (tester) async {
      await tester.pumpWidget(buildSubject('12345 ✨ 👍', TextDirection.rtl));
      expect(richTexts(tester).single.textDirection, TextDirection.rtl);
    });

    testWidgets('URLs remain isolated LTR runs without losing tap handlers',
        (tester) async {
      await tester.pumpWidget(
        buildSubject('سلام https://example.com', TextDirection.ltr),
      );
      final richText = richTexts(tester).single;
      expect(richText.textDirection, TextDirection.rtl);
      final spans = <TextSpan>[];
      (richText.text as TextSpan).visitChildren((span) {
        if (span is TextSpan) spans.add(span);
        return true;
      });
      final link = spans.firstWhere(
        (span) => (span.text ?? '').contains('https://example.com'),
      );
      expect(link.text, contains('\u2066https://example.com\u2069'));
      expect(link.recognizer, isNotNull);
    });

    testWidgets('links stay visible but are not tappable when disabled',
        (tester) async {
      await tester.pumpWidget(
        buildSubject(
          'https://miladalizadw.ir/telegram/?joinchat=token',
          TextDirection.ltr,
          enableLinks: false,
        ),
      );
      final richText = richTexts(tester).single;
      final spans = <TextSpan>[];
      (richText.text as TextSpan).visitChildren((span) {
        if (span is TextSpan) spans.add(span);
        return true;
      });
      final link = spans.firstWhere(
        (span) => (span.text ?? '').contains('miladalizadw.ir'),
      );
      expect(link.recognizer, isNull);
    });

    testWidgets('URL and room username use the normal text style in previews',
        (tester) async {
      await tester.pumpWidget(
        buildSubject(
          'https://example.com @zenora_news',
          TextDirection.ltr,
          enableLinks: false,
          plainMatchedTextStyle: true,
        ),
      );

      final richText = richTexts(tester).single;
      final spans = <TextSpan>[];
      (richText.text as TextSpan).visitChildren((span) {
        if (span is TextSpan) spans.add(span);
        return true;
      });

      final url = spans.firstWhere(
        (span) => (span.text ?? '').contains('https://example.com'),
      );
      final username = spans.firstWhere(
        (span) => (span.text ?? '').contains('@zenora_news'),
      );
      for (final span in <TextSpan>[url, username]) {
        expect(span.style?.color, Colors.black);
        expect(span.style?.decoration, TextDecoration.none);
      }
    });

    for (final width in <double>[320, 360, 393]) {
      testWidgets('multiline mixed-direction text has no layout exception at $width px',
          (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          buildSubject(
            'سلام Telegram\nEnglish paragraph\nشماره ۱۲۳',
            TextDirection.rtl,
          ),
        );
        await tester.pump();
        expect(richTexts(tester), hasLength(3));
        expect(tester.takeException(), isNull);
      });
    }
  });
}
