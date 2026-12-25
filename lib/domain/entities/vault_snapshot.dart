import 'abstraction.dart';
import 'capture.dart';
import 'chapter.dart';
import 'entity_link.dart';
import 'reflection.dart';
import 'review_card.dart';
import 'source.dart';

/// Complete parsed representation of the Markdown vault used for index rebuilds.
class VaultSnapshot {
  const VaultSnapshot({
    this.sources = const [],
    this.chapters = const [],
    this.captures = const [],
    this.abstractions = const [],
    this.links = const [],
    this.reflections = const [],
    this.reviewCards = const [],
    this.warnings = const [],
  });

  final List<Source> sources;
  final List<Chapter> chapters;
  final List<Capture> captures;
  final List<Abstraction> abstractions;
  final List<EntityLink> links;
  final List<Reflection> reflections;
  final List<ReviewCard> reviewCards;
  final List<String> warnings;
}
