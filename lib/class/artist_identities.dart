// by claude
import 'package:namida/class/faudiomodel.dart';
import 'package:namida/class/taglib_res.dart';
import 'package:namida/class/track.dart';
import 'package:namida/core/extensions.dart';

/// finds the artist behind each credited name, using the musicbrainz ids in the library.
class ArtistIdentities {
  final Map<String, ArtistIdentifier> _artistsById;

  /// names are lowercased, an artist is listed under its aliases too.
  final Map<String, List<ArtistIdentifier>> _artistsByName;

  /// names that mean the same artist in every track, so each is looked up once.
  final _artistsByExactName = <String, ArtistIdentifier>{};

  ArtistIdentities._(this._artistsById, this._artistsByName);

  factory ArtistIdentities.of(Iterable<TrackExtended> tracks) {
    final creditsById = <String, _IdCredits>{};
    void addCredit(String name, String id) {
      final credits = creditsById[id] ??= _IdCredits(name);
      credits.add(name);
    }

    final splitCredits = <(List<String> names, List<String> ids)>[];
    void addSplitCredit(List<String> names, List<String> ids) => splitCredits.add((names, ids));

    for (final track in tracks) {
      final extraTags = track.extraTags;
      if (extraTags == null) continue;
      _readArtists(track, extraTags, addCredit, addSplitCredit);
      _readAlbumArtists(track, extraTags, addCredit, addSplitCredit);
    }

    for (final (names, ids) in splitCredits) {
      final idsCredits = ids.map((id) => creditsById[id]).nonNulls.toFixedList();
      final unknownNames = names.where((name) => !idsCredits.any((credits) => credits.hasName(name))).toList();
      if (unknownNames.isEmpty) continue;
      for (final credits in idsCredits) {
        if (names.any(credits.hasName)) continue;
        final longerName = unknownNames.firstWhereEff(credits.isNameInside);
        if (longerName == null) continue;
        credits.addLongerName(longerName);
        unknownNames.remove(longerName);
      }
    }

    final sameNameCounts = <String, int>{};
    for (final credits in creditsById.values) {
      final mainNameLower = credits.mainNameLower;
      sameNameCounts[mainNameLower] = (sameNameCounts[mainNameLower] ?? 0) + 1;
    }

    final artistsById = <String, ArtistIdentifier>{};
    final artistsByName = <String, List<ArtistIdentifier>>{};
    for (final e in creditsById.entries) {
      final credits = e.value;
      final mainNameLower = credits.mainNameLower;
      final aliases = credits.getAliases();
      final artist = ArtistIdentifier(
        credits.mainName,
        mbId: e.key,
        aliases: aliases,
        isNameShared: sameNameCounts[mainNameLower]! > 1,
      );
      artistsById[e.key] = artist;
      (artistsByName[mainNameLower] ??= []).add(artist);
      for (final alias in aliases) {
        final aliasArtists = artistsByName[alias.toLowerCase()] ??= [];
        final isListed = identical(aliasArtists.lastOrNull, artist);
        if (!isListed) aliasArtists.add(artist);
      }
    }
    return ArtistIdentities._(artistsById, artistsByName);
  }

  bool get hasIds => _artistsById.isNotEmpty;

  /// an artist and album artist with the same name in one track are the same artist, so the id of either one is enough.
  static const _artistsFirst = [_readArtists, _readAlbumArtists];
  static const _albumArtistsFirst = [_readAlbumArtists, _readArtists];

  ArtistIdentifier artistOf(TrackExtended track, String name) => _artistNamed(track, name, _artistsFirst);
  ArtistIdentifier albumArtistOf(TrackExtended track, String name) => _artistNamed(track, name, _albumArtistsFirst);

  List<ArtistIdentifier> artistsOf(TrackExtended track) => _toArtists(track, track.artistsList, _artistsFirst);
  List<ArtistIdentifier> albumArtistsOf(TrackExtended track) => _toArtists(track, track.albumArtistsList, _albumArtistsFirst);

  List<ArtistIdentifier> _toArtists(TrackExtended track, List<String> names, List<_CreditsReader> creditsReaders) {
    if (names.length == 1) return [_artistNamed(track, names[0], creditsReaders)];
    final artists = <ArtistIdentifier>[];
    for (final name in names) {
      final artist = _artistNamed(track, name, creditsReaders);
      if (!artists.contains(artist)) artists.add(artist);
    }
    return artists;
  }

  ArtistIdentifier _artistNamed(TrackExtended track, String name, List<_CreditsReader> creditsReaders) => _artistsByExactName[name] ?? _findArtist(track, name, creditsReaders);

  /// a track without the id joins an artist only by its main name, one badly tagged track can't merge two artists.
  ArtistIdentifier _findArtist(TrackExtended track, String name, List<_CreditsReader> creditsReaders) {
    final nameLower = name.toLowerCase();
    final creditedArtists = _artistsByName[nameLower];
    if (creditedArtists == null) return _artistsByExactName[name] = ArtistIdentifier(name);

    final sameNameArtist = creditedArtists.firstWhereEff((artist) => artist.name.toLowerCase() == nameLower);
    final onlySameNameArtist = sameNameArtist?.isNameShared == true ? null : sameNameArtist;
    if (onlySameNameArtist != null && creditedArtists.length == 1) return _artistsByExactName[name] = onlySameNameArtist;

    ArtistIdentifier? ownArtist;
    final extraTags = track.extraTags;
    if (extraTags != null) {
      for (final readCredits in creditsReaders) {
        readCredits(
          track,
          extraTags,
          (creditedName, id) {
            if (creditedName.toLowerCase() == nameLower) ownArtist ??= _artistsById[id];
          },
          (names, ids) {
            for (final id in ids) {
              final artist = _artistsById[id];
              if (artist == null || !creditedArtists.contains(artist)) continue;
              final mainNameLower = artist.name.toLowerCase();
              final isAlias = nameLower != mainNameLower;
              if (isAlias && names.any((name) => name.toLowerCase() == mainNameLower)) continue;
              ownArtist ??= artist;
            }
          },
        );
      }
    }
    return ownArtist ?? onlySameNameArtist ?? ArtistIdentifier(name);
  }

  /// artists [old] doesn't have, or has with other names.
  Iterable<ArtistIdentifier> changedSince(ArtistIdentities old) {
    return _artistsById.values.where((artist) {
      final oldArtist = old._artistsById[artist.mbId];
      return oldArtist == null || !oldArtist.hasSameNamesAs(artist);
    });
  }

  bool isSameAs(ArtistIdentities other) => _artistsById.length == other._artistsById.length && changedSince(other).isEmpty;

  static bool hasArtistIds(TrackExtended track) {
    final extraTags = track.extraTags;
    if (extraTags == null) return false;
    return extraTags.containsKey(TagLibField.MUSICBRAINZ_ARTISTID) || extraTags.containsKey(TagLibField.MUSICBRAINZ_ALBUMARTISTID);
  }

  static bool didCreditsChange(TrackExtended oldTrack, TrackExtended newTrack) {
    if (!hasArtistIds(oldTrack) && !hasArtistIds(newTrack)) return false;
    if (oldTrack.originalArtist != newTrack.originalArtist || oldTrack.albumArtist != newTrack.albumArtist) return true;
    if (!oldTrack.artistsList.isEqualTo(newTrack.artistsList)) return true;
    const creditsFields = [TagLibField.artists, TagLibField.albumArtists, TagLibField.MUSICBRAINZ_ARTISTID, TagLibField.MUSICBRAINZ_ALBUMARTISTID];
    return creditsFields.any((field) => oldTrack.extraTags?[field] != newTrack.extraTags?[field]);
  }

  static void _readArtists(TrackExtended track, Map<String, String> extraTags, _OnCredit onCredit, _OnSplitCredit onSplitCredit) {
    final idsText = extraTags[TagLibField.MUSICBRAINZ_ARTISTID];
    if (idsText == null || track.hasUnknownArtist) return;
    final namesText = extraTags[TagLibField.artists];
    _pairNamesWithIds(namesText, track.originalArtist, track.artistsList, idsText, onCredit, onSplitCredit);
  }

  static void _readAlbumArtists(TrackExtended track, Map<String, String> extraTags, _OnCredit onCredit, _OnSplitCredit onSplitCredit) {
    final idsText = extraTags[TagLibField.MUSICBRAINZ_ALBUMARTISTID];
    if (idsText == null || track.hasUnknownAlbumArtist) return;
    final namesText = extraTags[TagLibField.albumArtists];
    _pairNamesWithIds(namesText, track.albumArtist, track.albumArtistsList, idsText, onCredit, onSplitCredit);
  }

  /// only [namesText] is written in the order of the ids, without it a single id belongs to the whole [creditText] if it wasn't split.
  static void _pairNamesWithIds(String? namesText, String creditText, List<String> names, String idsText, _OnCredit onCredit, _OnSplitCredit onSplitCredit) {
    const separator = FTagsMultiValues.kSeparator;
    final ids = idsText.split(separator).map((id) => id.trim()).toFixedList();
    if (namesText != null) {
      final orderedNames = namesText.split(separator);
      if (orderedNames.length == ids.length) {
        for (int i = 0; i < ids.length; i++) {
          onCredit(orderedNames[i].trim(), ids[i]);
        }
      }
    } else if (ids.length == 1) {
      final creditedName = creditText.trim();
      if (names.contains(creditedName)) onCredit(creditedName, ids[0]);
    }
    if (names.length > 1) onSplitCredit(names, ids);
  }
}

/// names credited with one id, nearly always a single one.
class _IdCredits {
  final String _firstName;
  int _firstNameCount = 0;

  /// all the names, null while there is only one.
  Map<String, int>? _namesCounts;

  /// names from split credits with one of its names inside, ex: `The Name Trio`.
  Set<String>? _longerNames;

  _IdCredits(this._firstName);

  late final String mainName = _findMainName();
  late final String mainNameLower = mainName.toLowerCase();
  late final Set<String> _namesLower = {_firstName.toLowerCase(), ...?_namesCounts?.keys.map((name) => name.toLowerCase())};

  void add(String name) {
    final namesCounts = _namesCounts;
    if (namesCounts != null) {
      namesCounts[name] = (namesCounts[name] ?? 0) + 1;
    } else if (name == _firstName) {
      _firstNameCount++;
    } else {
      _namesCounts = {_firstName: _firstNameCount, name: 1};
    }
  }

  void addLongerName(String name) => (_longerNames ??= {}).add(name);

  bool hasName(String name) => _namesLower.contains(name.toLowerCase());
  bool isNameInside(String longerName) => _namesLower.any(longerName.toLowerCase().contains);

  /// the most credited one, ties are alphabetical.
  String _findMainName() {
    final namesCounts = _namesCounts;
    if (namesCounts == null) return _firstName;
    String mainName = _firstName;
    int mainNameCount = 0;
    for (final e in namesCounts.entries) {
      final name = e.key;
      final count = e.value;
      if (count < mainNameCount) continue;
      if (count == mainNameCount && name.compareTo(mainName) > 0) continue;
      mainName = name;
      mainNameCount = count;
    }
    return mainName;
  }

  List<String> getAliases() {
    final longerNames = _longerNames;
    final otherNames = _namesCounts?.keys.where((name) => name.toLowerCase() != mainNameLower);
    if (otherNames == null && longerNames == null) return const [];
    return [...?otherNames, ...?longerNames]..sort();
  }
}

typedef _OnCredit = void Function(String name, String id);
typedef _OnSplitCredit = void Function(List<String> names, List<String> ids);
typedef _CreditsReader = void Function(TrackExtended track, Map<String, String> extraTags, _OnCredit onCredit, _OnSplitCredit onSplitCredit);
