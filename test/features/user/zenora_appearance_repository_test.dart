import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/theme/zenora_appearance_repository.dart';

void main() {
  group('ZenoraAppearanceRepository accent resolution', () {
    test('parses valid six-digit server hex colors', () {
      expect(
        ZenoraAppearanceRepository.parseAccentColor('#12ABef'),
        const Color(0xFF12ABEF),
      );
    });

    test('rejects malformed or unsupported color values', () {
      expect(ZenoraAppearanceRepository.parseAccentColor(null), isNull);
      expect(ZenoraAppearanceRepository.parseAccentColor('blue'), isNull);
      expect(ZenoraAppearanceRepository.parseAccentColor('#123'), isNull);
      expect(ZenoraAppearanceRepository.parseAccentColor('#12345G'), isNull);
    });

    test('uses the server custom accent when accentCustom is enabled', () {
      final color = ZenoraAppearanceRepository.resolveEffectiveAccent({
        'accentCustom': true,
        'accentColor': '#12ABEF',
        'preset': 'ocean',
        'mode': 'dark',
      });

      expect(color, const Color(0xFF12ABEF));
    });

    test('resolves preset dark and light accents from server preferences', () {
      expect(
        ZenoraAppearanceRepository.resolveEffectiveAccent({
          'accentCustom': false,
          'preset': 'ocean',
          'mode': 'dark',
          'accentColor': '#568af2',
        }),
        const Color(0xFF42B8C7),
      );
      expect(
        ZenoraAppearanceRepository.resolveEffectiveAccent({
          'accentCustom': false,
          'preset': 'ocean',
          'mode': 'light',
          'accentColor': '#568af2',
        }),
        const Color(0xFF168D9C),
      );
    });

    test('uses dark preset accent for system mode in the current dark app', () {
      expect(
        ZenoraAppearanceRepository.resolveEffectiveAccent({
          'accentCustom': false,
          'preset': 'emerald',
          'mode': 'system',
          'accentColor': '#568af2',
        }),
        const Color(0xFF4CC89A),
      );
    });
  });
}
