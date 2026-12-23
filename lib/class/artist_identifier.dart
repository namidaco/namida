part of 'track.dart';

/// artists with the same [mbId] are one artist, without it the [name] decides.
class ArtistIdentifier {
  final String name;
  final String? mbId;

  /// other names credited with the same [mbId].
  final List<String> aliases;

  /// another artist with a different [mbId] has the same name.
  final bool isNameShared;

  /// the same for every casing of the name, unlike `==`.
  late final String libraryKey = mbId ?? name.toLowerCase();

  ArtistIdentifier(
    this.name, {
    this.mbId,
    this.aliases = const [],
    this.isNameShared = false,
  });

  bool hasSameNamesAs(ArtistIdentifier other) => other.name == name && other.isNameShared == isNameShared && other.aliases.isEqualTo(aliases);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! ArtistIdentifier || other.mbId != mbId) return false;
    return mbId != null || other.name == name;
  }

  @override
  int get hashCode => (mbId ?? name).hashCode;

  @override
  String toString() => mbId == null ? name : '$name ($mbId)';
}
