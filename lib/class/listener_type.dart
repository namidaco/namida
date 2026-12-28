// by claude
import 'package:namida/class/history_stats.dart';

/// how someone listened in a period, the type its numbers go past the most.
enum ListenerType {
  explorer,
  loyal,
  nightOwl,
  earlyBird,
  allRounder,
  ;

  static const _kMinListens = 100;
  static const _kMinItems = 20;

  /// first and last hour of the day.
  static const nightHours = (0, 4);
  static const morningHours = (5, 8);

  /// the most listened part of the items.
  static const topItemsPercentage = 10;

  /// null when there are too few listens to tell. [percentage] is 0 for [allRounder].
  static ({ListenerType type, int percentage})? of(HistoryStatsSnapshot snapshot, {required HistoryStatsSnapshot? previous}) {
    if (snapshot.totalListens < _kMinListens || snapshot.uniqueItems < _kMinItems) return null;

    ListenerType type = allRounder;
    int percentage = 0;
    double highestScore = 1.0;

    void check(ListenerType checkedType, int part, int total, {required int minPercentage}) {
      if (total == 0) return;
      final checkedPercentage = part * 100 / total;
      final score = checkedPercentage / minPercentage;
      if (score < highestScore) return;
      highestScore = score;
      type = checkedType;
      percentage = checkedPercentage.round();
    }

    // -- everything is new when the history has just started
    final hasOlderHistory = previous != null && previous.totalListens * 10 >= snapshot.totalListens;
    final newArtists = snapshot.newArtists;
    if (hasOlderHistory && newArtists != null) check(explorer, newArtists, snapshot.uniqueArtists, minPercentage: 40);
    check(loyal, snapshot.computeMostPlayedListens(itemsPercentage: topItemsPercentage), snapshot.totalListens, minPercentage: 55);
    check(nightOwl, _listensAtHours(snapshot, nightHours), snapshot.totalListens, minPercentage: 25);
    check(earlyBird, _listensAtHours(snapshot, morningHours), snapshot.totalListens, minPercentage: 20);
    return (type: type, percentage: percentage);
  }

  static int _listensAtHours(HistoryStatsSnapshot snapshot, (int, int) hours) {
    int listens = 0;
    for (int hour = hours.$1; hour <= hours.$2; hour++) {
      listens += snapshot.hours[hour];
    }
    return listens;
  }
}
