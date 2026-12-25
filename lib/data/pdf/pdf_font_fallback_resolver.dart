import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;
import 'package:pdfrx/pdfrx.dart';

enum _FallbackFamilyKind {
  sans,
  serif,
  fixed,
}

enum _FallbackFontStyle {
  regular,
  bold,
  italic,
  boldItalic,
}

class _FontCandidateSpec {
  const _FontCandidateSpec(this.relativePath, this.resolvedFace);

  final String relativePath;
  final String resolvedFace;

  bool get isCollection =>
      relativePath.toLowerCase().endsWith('.ttc') ||
      relativePath.toLowerCase().endsWith('.otc');
}

/// Cross-platform fallback [PdfFontResolver] supplementing `pdfrx`'s built-in
/// platform mapper with:
/// - Cyrillic-capable desktop system fonts when face names are custom/editorial
///   (e.g. `TimesNRCyrMT`, `Newton`, `Calibri`, `Georgia`, `Tahoma`, `PTSerif`),
/// - Android (`/system/fonts`) and iOS font lookup (where `pdfrx` has no default),
/// - deterministic per-`targetFace` resolution + negative (`null`) caching to
///   avoid repeated disk probes and `PdfFontManager` target-face conflicts,
/// - strict preference for single `.ttf`/`.otf` files before `.ttc` collections.
class FallbackSystemPdfFontResolver implements PdfFontResolver {
  FallbackSystemPdfFontResolver({
    bool Function(String filePath)? fileExists,
    String? operatingSystem,
    Map<String, String>? environment,
  })  : _fileExists = fileExists ?? _defaultFileExists,
        _operatingSystem = operatingSystem ?? Platform.operatingSystem,
        _environment = environment ?? Platform.environment;

  final bool Function(String filePath) _fileExists;
  final String _operatingSystem;
  final Map<String, String> _environment;

  final Map<String, PdfFontResolution?> _cacheByTargetFace = {};
  final Set<String> _unresolvedFaces = <String>{};
  final Map<String, String> _resolvedFaces = <String, String>{};

  Set<String> get unresolvedFaces => Set.unmodifiable(_unresolvedFaces);
  Map<String, String> get resolvedFaces => Map.unmodifiable(_resolvedFaces);

  static bool _defaultFileExists(String filePath) {
    try {
      return File(filePath).existsSync();
    } catch (_) {
      return false;
    }
  }

  @override
  PdfFontResolution? resolve(
    PdfFontQuery query,
    PdfFontResolveContext context,
  ) {
    final targetFace = query.face;
    if (_cacheByTargetFace.containsKey(targetFace)) {
      return _cacheByTargetFace[targetFace];
    }

    final normalized = _normalizeFaceName(targetFace);
    if (normalized == 'symbol' || normalized == 'zapfdingbats') {
      _cacheByTargetFace[targetFace] = null;
      return null;
    }

    final kind = _detectFamilyKind(query, normalized);
    final style = _detectFontStyle(query, normalized);
    final pathContext = _operatingSystem == 'windows' ? path.windows : path.posix;
    final searchRoots = _fontSearchRoots(pathContext);
    final orderedSpecs = _orderSingleFilesBeforeCollections(
      _candidatesFor(kind, style),
      preferCollections: context.preferFontCollections,
    );

    for (final spec in orderedSpecs) {
      for (final root in searchRoots) {
        final fullPath = pathContext.join(root, spec.relativePath);
        if (_fileExists(fullPath)) {
          final resolution = PdfFontResolution.localFontFile(
            fontFilePath: fullPath,
            targetFace: targetFace,
            resolvedFace: spec.resolvedFace,
          );
          _cacheByTargetFace[targetFace] = resolution;
          _resolvedFaces[targetFace] = spec.resolvedFace;
          _unresolvedFaces.remove(targetFace);
          return resolution;
        }
      }
    }

    _cacheByTargetFace[targetFace] = null;
    if (targetFace.trim().isNotEmpty) {
      _unresolvedFaces.add(targetFace);
    }
    return null;
  }

  static String _normalizeFaceName(String face) {
    final plusIdx = face.indexOf('+');
    final base = plusIdx >= 0 ? face.substring(plusIdx + 1) : face;
    return base.replaceAll(RegExp('[^A-Za-z0-9]+'), '').toLowerCase();
  }

  static _FallbackFamilyKind _detectFamilyKind(
    PdfFontQuery query,
    String normalized,
  ) {
    if (query.isFixed ||
        normalized.contains('courier') ||
        normalized.contains('consola') ||
        normalized.contains('mono') ||
        normalized.contains('typewriter') ||
        normalized.contains('menlo')) {
      return _FallbackFamilyKind.fixed;
    }
    if (query.isRoman ||
        normalized.contains('times') ||
        normalized.contains('serif') ||
        normalized.contains('georgia') ||
        normalized.contains('cambria') ||
        normalized.contains('garamond') ||
        normalized.contains('palatino') ||
        normalized.contains('century') ||
        normalized.contains('book') ||
        normalized.contains('newton') ||
        normalized.contains('petersburg') ||
        normalized.contains('school') ||
        normalized.contains('literat') ||
        normalized.contains('academ')) {
      return _FallbackFamilyKind.serif;
    }
    return _FallbackFamilyKind.sans;
  }

  static _FallbackFontStyle _detectFontStyle(
    PdfFontQuery query,
    String normalized,
  ) {
    final isBold = query.weight >= 600 ||
        normalized.contains('bold') ||
        normalized.contains('heavy') ||
        normalized.contains('black') ||
        normalized.contains('demi');
    final isItalic = query.isItalic ||
        normalized.contains('italic') ||
        normalized.contains('oblique') ||
        normalized.contains('slant');
    return switch ((isBold, isItalic)) {
      (true, true) => _FallbackFontStyle.boldItalic,
      (true, false) => _FallbackFontStyle.bold,
      (false, true) => _FallbackFontStyle.italic,
      (false, false) => _FallbackFontStyle.regular,
    };
  }

  static List<_FontCandidateSpec> _orderSingleFilesBeforeCollections(
    List<_FontCandidateSpec> candidates, {
    required bool preferCollections,
  }) {
    final singles = <_FontCandidateSpec>[];
    final collections = <_FontCandidateSpec>[];
    for (final c in candidates) {
      if (c.isCollection) {
        if (preferCollections || singles.isEmpty) {
          collections.add(c);
        }
      } else {
        singles.add(c);
      }
    }
    return [...singles, ...collections];
  }

  List<String> _fontSearchRoots(path.Context pathContext) {
    switch (_operatingSystem) {
      case 'windows':
        final systemRoot = _environment['SystemRoot'];
        final base = (systemRoot != null && systemRoot.isNotEmpty)
            ? systemRoot
            : r'C:\Windows';
        return [pathContext.join(base, 'Fonts')];
      case 'linux':
        final home = _environment['HOME'];
        return [
          '/usr/share/fonts',
          '/usr/local/share/fonts',
          if (home != null && home.isNotEmpty)
            pathContext.join(home, '.local', 'share', 'fonts'),
          if (home != null && home.isNotEmpty) pathContext.join(home, '.fonts'),
        ];
      case 'macos':
        final home = _environment['HOME'];
        return [
          '/Library/Fonts',
          '/System/Library/Fonts/Supplemental',
          '/System/Library/Fonts',
          if (home != null && home.isNotEmpty)
            pathContext.join(home, 'Library', 'Fonts'),
        ];
      case 'android':
        return const [
          '/system/fonts',
          '/product/fonts',
          '/system_ext/fonts',
        ];
      case 'ios':
        return const [
          '/System/Library/Fonts/Core',
          '/System/Library/Fonts/CoreUI',
          '/System/Library/Fonts/Cache',
          '/System/Library/Fonts/AppFonts',
        ];
      default:
        return const [];
    }
  }

  List<_FontCandidateSpec> _candidatesFor(
    _FallbackFamilyKind kind,
    _FallbackFontStyle style,
  ) {
    switch (_operatingSystem) {
      case 'windows':
        return _windowsCandidates(kind, style);
      case 'linux':
        return _linuxCandidates(kind, style);
      case 'macos':
        return _macosCandidates(kind, style);
      case 'android':
        return _androidCandidates(kind, style);
      case 'ios':
        return _iosCandidates(kind, style);
      default:
        return const [];
    }
  }

  List<_FontCandidateSpec> _windowsCandidates(
    _FallbackFamilyKind kind,
    _FallbackFontStyle style,
  ) {
    switch (kind) {
      case _FallbackFamilyKind.fixed:
        return _styleChain(
          style: style,
          resolvedFace: 'Courier New',
          regular: 'cour.ttf',
          bold: 'courbd.ttf',
          italic: 'couri.ttf',
          boldItalic: 'courbi.ttf',
          extra: const [
            _FontCandidateSpec('consola.ttf', 'Consolas'),
            _FontCandidateSpec('lucon.ttf', 'Lucida Console'),
          ],
        );
      case _FallbackFamilyKind.serif:
        return _styleChain(
          style: style,
          resolvedFace: 'Times New Roman',
          regular: 'times.ttf',
          bold: 'timesbd.ttf',
          italic: 'timesi.ttf',
          boldItalic: 'timesbi.ttf',
          extra: [
            ..._styleChain(
              style: style,
              resolvedFace: 'Georgia',
              regular: 'georgia.ttf',
              bold: 'georgiab.ttf',
              italic: 'georgiai.ttf',
              boldItalic: 'georgiaz.ttf',
            ),
            const _FontCandidateSpec('cambria.ttc', 'Cambria'),
          ],
        );
      case _FallbackFamilyKind.sans:
        return _styleChain(
          style: style,
          resolvedFace: 'Arial',
          regular: 'arial.ttf',
          bold: 'arialbd.ttf',
          italic: 'ariali.ttf',
          boldItalic: 'arialbi.ttf',
          extra: [
            ..._styleChain(
              style: style,
              resolvedFace: 'Tahoma',
              regular: 'tahoma.ttf',
              bold: 'tahomabd.ttf',
            ),
            ..._styleChain(
              style: style,
              resolvedFace: 'Segoe UI',
              regular: 'segoeui.ttf',
              bold: 'segoeuib.ttf',
              italic: 'segoeuii.ttf',
              boldItalic: 'segoeuiz.ttf',
            ),
            const _FontCandidateSpec('verdana.ttf', 'Verdana'),
          ],
        );
    }
  }

  List<_FontCandidateSpec> _linuxCandidates(
    _FallbackFamilyKind kind,
    _FallbackFontStyle style,
  ) {
    switch (kind) {
      case _FallbackFamilyKind.fixed:
        return [
          ..._styleChain(
            style: style,
            resolvedFace: 'Liberation Mono',
            regular: 'truetype/liberation2/LiberationMono-Regular.ttf',
            bold: 'truetype/liberation2/LiberationMono-Bold.ttf',
            italic: 'truetype/liberation2/LiberationMono-Italic.ttf',
            boldItalic: 'truetype/liberation2/LiberationMono-BoldItalic.ttf',
          ),
          ..._styleChain(
            style: style,
            resolvedFace: 'DejaVu Sans Mono',
            regular: 'truetype/dejavu/DejaVuSansMono.ttf',
            bold: 'truetype/dejavu/DejaVuSansMono-Bold.ttf',
            italic: 'truetype/dejavu/DejaVuSansMono-Oblique.ttf',
            boldItalic: 'truetype/dejavu/DejaVuSansMono-BoldOblique.ttf',
          ),
          const _FontCandidateSpec(
            'truetype/liberation/LiberationMono-Regular.ttf',
            'Liberation Mono',
          ),
          const _FontCandidateSpec(
            'truetype/noto/NotoSansMono-Regular.ttf',
            'Noto Sans Mono',
          ),
          const _FontCandidateSpec('truetype/freefont/FreeMono.ttf', 'FreeMono'),
        ];
      case _FallbackFamilyKind.serif:
        return [
          ..._styleChain(
            style: style,
            resolvedFace: 'Liberation Serif',
            regular: 'truetype/liberation2/LiberationSerif-Regular.ttf',
            bold: 'truetype/liberation2/LiberationSerif-Bold.ttf',
            italic: 'truetype/liberation2/LiberationSerif-Italic.ttf',
            boldItalic: 'truetype/liberation2/LiberationSerif-BoldItalic.ttf',
          ),
          ..._styleChain(
            style: style,
            resolvedFace: 'DejaVu Serif',
            regular: 'truetype/dejavu/DejaVuSerif.ttf',
            bold: 'truetype/dejavu/DejaVuSerif-Bold.ttf',
            italic: 'truetype/dejavu/DejaVuSerif-Italic.ttf',
            boldItalic: 'truetype/dejavu/DejaVuSerif-BoldItalic.ttf',
          ),
          const _FontCandidateSpec(
            'truetype/liberation/LiberationSerif-Regular.ttf',
            'Liberation Serif',
          ),
          const _FontCandidateSpec(
            'truetype/noto/NotoSerif-Regular.ttf',
            'Noto Serif',
          ),
          const _FontCandidateSpec('truetype/freefont/FreeSerif.ttf', 'FreeSerif'),
        ];
      case _FallbackFamilyKind.sans:
        return [
          ..._styleChain(
            style: style,
            resolvedFace: 'Liberation Sans',
            regular: 'truetype/liberation2/LiberationSans-Regular.ttf',
            bold: 'truetype/liberation2/LiberationSans-Bold.ttf',
            italic: 'truetype/liberation2/LiberationSans-Italic.ttf',
            boldItalic: 'truetype/liberation2/LiberationSans-BoldItalic.ttf',
          ),
          ..._styleChain(
            style: style,
            resolvedFace: 'DejaVu Sans',
            regular: 'truetype/dejavu/DejaVuSans.ttf',
            bold: 'truetype/dejavu/DejaVuSans-Bold.ttf',
            italic: 'truetype/dejavu/DejaVuSans-Oblique.ttf',
            boldItalic: 'truetype/dejavu/DejaVuSans-BoldOblique.ttf',
          ),
          const _FontCandidateSpec(
            'truetype/liberation/LiberationSans-Regular.ttf',
            'Liberation Sans',
          ),
          const _FontCandidateSpec(
            'truetype/noto/NotoSans-Regular.ttf',
            'Noto Sans',
          ),
          const _FontCandidateSpec('truetype/ubuntu/Ubuntu-R.ttf', 'Ubuntu'),
          const _FontCandidateSpec('truetype/freefont/FreeSans.ttf', 'FreeSans'),
        ];
    }
  }

  List<_FontCandidateSpec> _macosCandidates(
    _FallbackFamilyKind kind,
    _FallbackFontStyle style,
  ) {
    switch (kind) {
      case _FallbackFamilyKind.fixed:
        return _styleChain(
          style: style,
          resolvedFace: 'Courier New',
          regular: 'Courier New.ttf',
          bold: 'Courier New Bold.ttf',
          italic: 'Courier New Italic.ttf',
          boldItalic: 'Courier New Bold Italic.ttf',
          extra: const [
            _FontCandidateSpec('Courier.ttc', 'Courier'),
            _FontCandidateSpec('Menlo.ttc', 'Menlo'),
          ],
        );
      case _FallbackFamilyKind.serif:
        return _styleChain(
          style: style,
          resolvedFace: 'Times New Roman',
          regular: 'Times New Roman.ttf',
          bold: 'Times New Roman Bold.ttf',
          italic: 'Times New Roman Italic.ttf',
          boldItalic: 'Times New Roman Bold Italic.ttf',
          extra: const [
            _FontCandidateSpec('Georgia.ttf', 'Georgia'),
            _FontCandidateSpec('Times.ttc', 'Times'),
          ],
        );
      case _FallbackFamilyKind.sans:
        return _styleChain(
          style: style,
          resolvedFace: 'Arial',
          regular: 'Arial.ttf',
          bold: 'Arial Bold.ttf',
          italic: 'Arial Italic.ttf',
          boldItalic: 'Arial Bold Italic.ttf',
          extra: const [
            _FontCandidateSpec('Tahoma.ttf', 'Tahoma'),
            _FontCandidateSpec('Helvetica.ttc', 'Helvetica'),
          ],
        );
    }
  }

  List<_FontCandidateSpec> _androidCandidates(
    _FallbackFamilyKind kind,
    _FallbackFontStyle style,
  ) {
    switch (kind) {
      case _FallbackFamilyKind.fixed:
        return const [
          _FontCandidateSpec('DroidSansMono.ttf', 'Droid Sans Mono'),
          _FontCandidateSpec('RobotoMono-Regular.ttf', 'Roboto Mono'),
          _FontCandidateSpec('CutiveMono.ttf', 'Cutive Mono'),
        ];
      case _FallbackFamilyKind.serif:
        return _styleChain(
          style: style,
          resolvedFace: 'Noto Serif',
          regular: 'NotoSerif-Regular.ttf',
          bold: 'NotoSerif-Bold.ttf',
          italic: 'NotoSerif-Italic.ttf',
          boldItalic: 'NotoSerif-BoldItalic.ttf',
          extra: const [
            _FontCandidateSpec('DroidSerif-Regular.ttf', 'Droid Serif'),
            _FontCandidateSpec('Roboto-Regular.ttf', 'Roboto'),
          ],
        );
      case _FallbackFamilyKind.sans:
        return _styleChain(
          style: style,
          resolvedFace: 'Roboto',
          regular: 'Roboto-Regular.ttf',
          bold: 'Roboto-Bold.ttf',
          italic: 'Roboto-Italic.ttf',
          boldItalic: 'Roboto-BoldItalic.ttf',
          extra: const [
            _FontCandidateSpec('RobotoStatic-Regular.ttf', 'Roboto'),
            _FontCandidateSpec('NotoSans-Regular.ttf', 'Noto Sans'),
            _FontCandidateSpec('DroidSans.ttf', 'Droid Sans'),
            _FontCandidateSpec('Roboto-Variable.ttf', 'Roboto'),
          ],
        );
    }
  }

  List<_FontCandidateSpec> _iosCandidates(
    _FallbackFamilyKind kind,
    _FallbackFontStyle style,
  ) {
    switch (kind) {
      case _FallbackFamilyKind.fixed:
        return const [
          _FontCandidateSpec('CourierNew.ttf', 'Courier New'),
          _FontCandidateSpec('Courier.ttc', 'Courier'),
        ];
      case _FallbackFamilyKind.serif:
        return const [
          _FontCandidateSpec('TimesNewRoman.ttf', 'Times New Roman'),
          _FontCandidateSpec('Georgia.ttf', 'Georgia'),
          _FontCandidateSpec('TimesNewRoman.ttc', 'Times New Roman'),
        ];
      case _FallbackFamilyKind.sans:
        return const [
          _FontCandidateSpec('Arial.ttf', 'Arial'),
          _FontCandidateSpec('SFUI.ttf', 'SF UI'),
          _FontCandidateSpec('Helvetica.ttc', 'Helvetica'),
        ];
    }
  }

  static List<_FontCandidateSpec> _styleChain({
    required _FallbackFontStyle style,
    required String resolvedFace,
    required String regular,
    String? bold,
    String? italic,
    String? boldItalic,
    List<_FontCandidateSpec> extra = const [],
  }) {
    final preferred = switch (style) {
      _FallbackFontStyle.boldItalic =>
        boldItalic ?? bold ?? italic ?? regular,
      _FallbackFontStyle.bold => bold ?? regular,
      _FallbackFontStyle.italic => italic ?? regular,
      _FallbackFontStyle.regular => regular,
    };
    return [
      _FontCandidateSpec(preferred, resolvedFace),
      if (preferred != regular) _FontCandidateSpec(regular, resolvedFace),
      ...extra,
    ];
  }
}

/// Shared lazy singleton holding the platform + fallback [PdfFontManager] so
/// both headless [PdfrxDocumentService] extraction and interactive [PdfViewer]
/// share registered system fonts without duplicating work or disposing the manager.
class AppPdfFontManager {
  AppPdfFontManager._withResolver(FallbackSystemPdfFontResolver resolver)
      : fallbackResolver = resolver,
        fontManager = PdfFontManager.platform(resolvers: [resolver]);

  static AppPdfFontManager? _instance;

  static AppPdfFontManager get instance {
    if (_instance != null) return _instance!;
    final resolver = FallbackSystemPdfFontResolver();
    return _instance = AppPdfFontManager._withResolver(resolver);
  }

  final FallbackSystemPdfFontResolver fallbackResolver;
  final PdfFontManager fontManager;

  /// Incremented when headless extraction registers newly resolved fonts so an
  /// already-open `PdfViewer` reloads its document handle cleanly instead of
  /// skipping reload when `loadMissingFonts` returns `loaded: []`.
  final ValueNotifier<int> externalFontRevision = ValueNotifier<int>(0);

  Future<void>? _standardWarmupFuture;
  bool _standardFontsWarmed = false;

  bool get isStandardFontsWarmed => _standardFontsWarmed;

  void notifyExternalFontsLoaded() {
    externalFontRevision.value++;
  }

  static const List<PdfFontQuery> _coreStandardPdfQueries = [
    PdfFontQuery(
      face: 'Times-Roman',
      weight: 400,
      isItalic: false,
      charset: PdfFontCharset.ansi,
      pitchFamily: 16,
    ),
    PdfFontQuery(
      face: 'Times-Bold',
      weight: 700,
      isItalic: false,
      charset: PdfFontCharset.ansi,
      pitchFamily: 16,
    ),
    PdfFontQuery(
      face: 'Times-Italic',
      weight: 400,
      isItalic: true,
      charset: PdfFontCharset.ansi,
      pitchFamily: 16,
    ),
    PdfFontQuery(
      face: 'Times-BoldItalic',
      weight: 700,
      isItalic: true,
      charset: PdfFontCharset.ansi,
      pitchFamily: 16,
    ),
    PdfFontQuery(
      face: 'Helvetica',
      weight: 400,
      isItalic: false,
      charset: PdfFontCharset.ansi,
      pitchFamily: 0,
    ),
    PdfFontQuery(
      face: 'Helvetica-Bold',
      weight: 700,
      isItalic: false,
      charset: PdfFontCharset.ansi,
      pitchFamily: 0,
    ),
    PdfFontQuery(
      face: 'Helvetica-Oblique',
      weight: 400,
      isItalic: true,
      charset: PdfFontCharset.ansi,
      pitchFamily: 0,
    ),
    PdfFontQuery(
      face: 'Helvetica-BoldOblique',
      weight: 700,
      isItalic: true,
      charset: PdfFontCharset.ansi,
      pitchFamily: 0,
    ),
    PdfFontQuery(
      face: 'Courier',
      weight: 400,
      isItalic: false,
      charset: PdfFontCharset.ansi,
      pitchFamily: 1,
    ),
    PdfFontQuery(
      face: 'Courier-Bold',
      weight: 700,
      isItalic: false,
      charset: PdfFontCharset.ansi,
      pitchFamily: 1,
    ),
    PdfFontQuery(
      face: 'Courier-Oblique',
      weight: 400,
      isItalic: true,
      charset: PdfFontCharset.ansi,
      pitchFamily: 1,
    ),
    PdfFontQuery(
      face: 'Courier-BoldOblique',
      weight: 700,
      isItalic: true,
      charset: PdfFontCharset.ansi,
      pitchFamily: 1,
    ),
    PdfFontQuery(
      face: 'Arial',
      weight: 400,
      isItalic: false,
      charset: PdfFontCharset.ansi,
      pitchFamily: 0,
    ),
    PdfFontQuery(
      face: 'ArialMT',
      weight: 400,
      isItalic: false,
      charset: PdfFontCharset.ansi,
      pitchFamily: 0,
    ),
    PdfFontQuery(
      face: 'TimesNewRomanPSMT',
      weight: 400,
      isItalic: false,
      charset: PdfFontCharset.ansi,
      pitchFamily: 16,
    ),
  ];

  /// Idempotently pre-registers core PDF Standard-14 substitute fonts into
  /// PDFium before opening a [PdfViewer], preventing white-glyph renders and
  /// mid-read font race reloads.
  Future<void> ensureStandardFontsWarmed() {
    if (_standardFontsWarmed) return Future<void>.value();
    final existing = _standardWarmupFuture;
    if (existing != null) return existing;

    final future = () async {
      try {
        await fontManager.prepare();
        await fontManager.loadMissingFonts(_coreStandardPdfQueries);
      } finally {
        _standardFontsWarmed = true;
      }
    }();
    return _standardWarmupFuture = future;
  }
}
