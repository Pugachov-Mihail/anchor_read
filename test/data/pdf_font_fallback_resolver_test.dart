import 'package:anchor_read/data/pdf/pdf_font_fallback_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';

void main() {
  group('FallbackSystemPdfFontResolver', () {
    test('prefers single ttf over ttc collections and matches serif/sans/fixed families on Windows & Android', () {
      const serifPathWin = r'C:\Windows\Fonts\times.ttf';
      final winResolver = FallbackSystemPdfFontResolver(
        operatingSystem: 'windows',
        environment: const {'SystemRoot': r'C:\Windows'},
        fileExists: (p) =>
            p == serifPathWin ||
            p == r'C:\Windows\Fonts\cambria.ttc' ||
            p == r'C:\Windows\Fonts\arial.ttf' ||
            p == r'C:\Windows\Fonts\cour.ttf',
      );

      final serifRes = winResolver.resolve(
        const PdfFontQuery(
          face: 'TimesNRCyrMT',
          weight: 400,
          isItalic: false,
          charset: PdfFontCharset.cyrillic,
          pitchFamily: 16,
        ),
        const PdfFontResolveContext(),
      );
      expect(serifRes, isNotNull);
      expect(serifRes!.fontFilePath, serifPathWin);
      expect(serifRes.targetFace, 'TimesNRCyrMT');

      final androidResolver = FallbackSystemPdfFontResolver(
        operatingSystem: 'android',
        environment: const {},
        fileExists: (p) => p == '/system/fonts/Roboto-Regular.ttf',
      );
      final androidRes = androidResolver.resolve(
        const PdfFontQuery(
          face: 'Helvetica',
          weight: 400,
          isItalic: false,
          charset: PdfFontCharset.ansi,
          pitchFamily: 0,
        ),
        const PdfFontResolveContext(),
      );
      expect(androidRes, isNotNull);
      expect(androidRes!.fontFilePath, '/system/fonts/Roboto-Regular.ttf');
    });

    test('returns deterministic cached resolution per targetFace even if weight changes', () {
      final resolver = FallbackSystemPdfFontResolver(
        operatingSystem: 'windows',
        environment: const {'SystemRoot': r'C:\Windows'},
        fileExists: (p) =>
            p == r'C:\Windows\Fonts\times.ttf' ||
            p == r'C:\Windows\Fonts\timesbd.ttf',
      );

      final q1 = const PdfFontQuery(
        face: 'CustomBookFont',
        weight: 400,
        isItalic: false,
        charset: PdfFontCharset.cyrillic,
        pitchFamily: 16,
      );
      final q2 = const PdfFontQuery(
        face: 'CustomBookFont',
        weight: 700,
        isItalic: false,
        charset: PdfFontCharset.cyrillic,
        pitchFamily: 16,
      );

      final r1 = resolver.resolve(q1, const PdfFontResolveContext());
      final r2 = resolver.resolve(q2, const PdfFontResolveContext());
      expect(r1!.fontFilePath, r2!.fontFilePath);
    });

    test('caches negative (null) lookup results without repeated disk checks', () {
      var diskProbes = 0;
      final resolver = FallbackSystemPdfFontResolver(
        operatingSystem: 'android',
        environment: const {},
        fileExists: (path) {
          diskProbes++;
          return false;
        },
      );

      const query = PdfFontQuery(
        face: 'MissingRareFont',
        weight: 400,
        isItalic: false,
        charset: PdfFontCharset.cyrillic,
        pitchFamily: 0,
      );

      final first = resolver.resolve(query, const PdfFontResolveContext());
      expect(first, isNull);
      final probesAfterFirst = diskProbes;
      expect(probesAfterFirst, greaterThan(0));
      expect(resolver.unresolvedFaces, contains('MissingRareFont'));

      final second = resolver.resolve(query, const PdfFontResolveContext());
      expect(second, isNull);
      expect(diskProbes, probesAfterFirst);
    });
  });
}
