import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/theme/zenora_appearance_repository.dart';

void main() {
  group('ZenoraAppearanceRepository server accent contract', () {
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

    test('uses the exact effective accent returned by the server', () {
      final color = ZenoraAppearanceRepository.resolveServerAccentResponse({
        'ok': true,
        'preferences': {
          'mode': 'dark',
          'preset': 'ocean',
          'accentCustom': false,
        },
        'resolvedMode': 'dark',
        'effectiveAccentColor': '#42B8C7',
      });

      expect(color, const Color(0xFF42B8C7));
    });

    test('accepts a custom accent resolved by the server', () {
      final color = ZenoraAppearanceRepository.resolveServerAccentResponse({
        'ok': true,
        'preferences': {
          'mode': 'system',
          'preset': 'graphite',
          'accentCustom': true,
          'accentColor': '#12ABEF',
        },
        'resolvedMode': 'dark',
        'effectiveAccentColor': '#12ABEF',
      });

      expect(color, const Color(0xFF12ABEF));
    });

    test('rejects responses that omit the new server contract', () {
      expect(
        () => ZenoraAppearanceRepository.resolveServerAccentResponse({
          'ok': true,
          'preferences': {
            'mode': 'dark',
            'preset': 'ocean',
            'accentCustom': false,
          },
        }),
        throwsFormatException,
      );
    });

    test('rejects invalid resolved modes and malformed server colors', () {
      expect(
        () => ZenoraAppearanceRepository.resolveServerAccentResponse({
          'ok': true,
          'preferences': <String, dynamic>{},
          'resolvedMode': 'system',
          'effectiveAccentColor': '#42B8C7',
        }),
        throwsFormatException,
      );
      expect(
        () => ZenoraAppearanceRepository.resolveServerAccentResponse({
          'ok': true,
          'preferences': <String, dynamic>{},
          'resolvedMode': 'dark',
          'effectiveAccentColor': '#12345G',
        }),
        throwsFormatException,
      );
    });
  });
}
