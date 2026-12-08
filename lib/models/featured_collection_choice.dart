import 'package:flutter/foundation.dart';

/// The collection the phone Home's "Fila destacada" shows: which server holds
/// it, its id and the title kept for display (the Settings tile and the
/// row's heading) so neither has to ask the server first.
@immutable
class FeaturedCollectionChoice {
  const FeaturedCollectionChoice({
    required this.serverId,
    required this.collectionId,
    required this.title,
    this.libraryId,
    this.libraryTitle,
  });

  final String serverId;
  final String collectionId;
  final String title;

  /// Plex lists a collection's children through its library; kept when known.
  final String? libraryId;
  final String? libraryTitle;

  /// Stable key for caches.
  String get key => '$serverId:$collectionId';

  Map<String, Object?> toJson() => {
    'serverId': serverId,
    'collectionId': collectionId,
    'title': title,
    if (libraryId != null) 'libraryId': libraryId,
    if (libraryTitle != null) 'libraryTitle': libraryTitle,
  };

  /// Null for anything that is not a complete choice (the row then stays off).
  static FeaturedCollectionChoice? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final serverId = raw['serverId'];
    final collectionId = raw['collectionId'];
    final title = raw['title'];
    if (serverId is! String || collectionId is! String || serverId.isEmpty || collectionId.isEmpty) return null;
    return FeaturedCollectionChoice(
      serverId: serverId,
      collectionId: collectionId,
      title: title is String ? title : '',
      libraryId: raw['libraryId'] is String ? raw['libraryId'] as String : null,
      libraryTitle: raw['libraryTitle'] is String ? raw['libraryTitle'] as String : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is FeaturedCollectionChoice &&
      other.serverId == serverId &&
      other.collectionId == collectionId &&
      other.title == title &&
      other.libraryId == libraryId &&
      other.libraryTitle == libraryTitle;

  @override
  int get hashCode => Object.hash(serverId, collectionId, title, libraryId, libraryTitle);
}
