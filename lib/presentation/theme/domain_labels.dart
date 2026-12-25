import '../../domain/entities/abstraction.dart';
import '../../domain/entities/capture.dart';
import '../../domain/entities/chapter.dart';
import '../../domain/entities/entity_link.dart';
import '../../domain/entities/review_card.dart';
import '../../domain/entities/source.dart';
import '../../domain/pdf/pdf_page_diagnostics.dart';

/// Russian UI display labels mapped from English domain enums.
class DomainLabels {
  const DomainLabels._();

  static String chapterStatus(ChapterStatus status) {
    return switch (status) {
      ChapterStatus.reading => 'Читаю',
      ChapterStatus.inbox => 'В инбоксе',
      ChapterStatus.distilled => 'Осмыслена',
    };
  }

  static String surpriseLevel(SurpriseLevel level) {
    return switch (level) {
      SurpriseLevel.confirmed => 'Подтвердилось',
      SurpriseLevel.surprised => 'Удивило',
      SurpriseLevel.revised => 'Пришлось пересмотреть',
    };
  }

  static String captureKind(CaptureKind kind) {
    return switch (kind) {
      CaptureKind.quote => 'Цитата',
      CaptureKind.definition => 'Определение',
    };
  }

  static String captureStatus(CaptureStatus status) {
    return switch (status) {
      CaptureStatus.inbox => 'Инбокс',
      CaptureStatus.distilled => 'Осмыслена',
      CaptureStatus.dropped => 'Отброшена',
    };
  }

  static String maturity(AbstractionMaturity maturity) {
    return switch (maturity) {
      AbstractionMaturity.seed => 'Зерно (seed)',
      AbstractionMaturity.draft => 'Черновик (draft)',
      AbstractionMaturity.solid => 'Устойчивая (solid)',
    };
  }

  static String relation(LinkRelation relation) {
    return switch (relation) {
      LinkRelation.example => 'Пример (example)',
      LinkRelation.supports => 'Подтверждает (supports)',
      LinkRelation.contradicts => 'Противоречит (contradicts)',
      LinkRelation.boundary => 'Граница (boundary)',
      LinkRelation.analogy => 'Аналогия (analogy)',
    };
  }

  static String reviewQuality(ReviewQuality quality) {
    return switch (quality) {
      ReviewQuality.again => 'Снова',
      ReviewQuality.hard => 'Сложно',
      ReviewQuality.good => 'Хорошо',
      ReviewQuality.easy => 'Легко',
    };
  }

  static String pdfStorage(PdfStorageMode mode) {
    return switch (mode) {
      PdfStorageMode.managed => 'Копия в хранилище',
      PdfStorageMode.external => 'Внешний файл',
    };
  }

  static String pdfLayerStatus(PdfLayerStatus status) {
    return switch (status) {
      PdfLayerStatus.good => 'Хороший текстовый слой',
      PdfLayerStatus.noisy => 'Шумный / нужны правки',
      PdfLayerStatus.garbled => 'Похоже на битую кодировку',
      PdfLayerStatus.likelyScan => 'Похоже на скан / пустой слой',
    };
  }
}
