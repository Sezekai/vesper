import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'paths.dart';

/// Settings, kept in settings.json in the data folder (this device only).
class Settings extends ChangeNotifier {
  Settings._();
  static final Settings I = Settings._();

  // Lookup keys.
  String tmdbKey = '';
  String igdbId = '';
  String igdbSecret = '';
  String comicVineKey = '';

  /// 'english' (English first, then romaji) or 'romaji' or 'native'.
  String titleLanguage = 'english';

  /// Show adult titles in search results.
  bool adultResults = false;

  // Library look.
  /// 'grid', 'compact' or 'list'.
  String display = 'grid';
  double coverWidth = 150;

  /// Covers across on the phone.
  int phoneCols = 3;

  /// 'rounded' or 'square' covers.
  bool coverBadges = true;
  bool showProgressBar = true;

  /// When the last episode or chapter is reached, offer to mark it completed.
  bool offerComplete = true;

  /// The tab Vesper opens on.
  String lastTab = 'progress';

  /// Sort and filters per tab (when a category has none of its own), and for
  /// Upcoming and the trash.
  final Map<String, Map<String, Object?>> views = {};

  /// Collapsed categories, per device.
  final Set<String> collapsed = {};

  /// Empty sections start closed; these are the empty ones you opened.
  final Set<String> opened = {};

  // Backups.
  bool autoBackup = true;

  /// Look for a newer Vesper on GitHub at start-up.
  bool checkUpdates = true;

  /// The version that ran last, to say "Updated to …" after an update.
  String lastVersion = '';

  /// Days between automatic full backups.
  int backupEvery = 7;
  int backupKeep = 8;
  String backupFolder = '';
  int lastAutoBackup = 0;

  // Window and layout.
  bool railHidden = false;
  double detailWidth = 460;

  /// The title window's size (it's kept between runs).
  double popupW = 1000;
  double popupH = 760;
  Map<String, Object?> windowState = {};

  /// Upcoming: how many days ahead it looks.
  int upcomingDays = 90;
  String upcomingMode = 'list';

  /// When release dates were last refreshed.
  int lastRefresh = 0;

  /// The type last picked when adding a title.
  String? lastAddMedia;

  Map<String, Object?> view(String key) => views[key] ??= {};

  void load() {
    try {
      final f = File(AppPaths.I.settingsFile);
      if (!f.existsSync()) return;
      final m = jsonDecode(f.readAsStringSync()) as Map;
      tmdbKey = m['tmdbKey'] as String? ?? '';
      igdbId = m['igdbId'] as String? ?? '';
      igdbSecret = m['igdbSecret'] as String? ?? '';
      comicVineKey = m['comicVineKey'] as String? ?? '';
      titleLanguage = m['titleLanguage'] as String? ?? titleLanguage;
      adultResults = m['adultResults'] == true;
      display = m['display'] as String? ?? display;
      coverWidth = ((m['coverWidth'] as num?)?.toDouble() ?? coverWidth).clamp(90, 320);
      phoneCols = ((m['phoneCols'] as num?)?.toInt() ?? phoneCols).clamp(2, 5);
      coverBadges = m['coverBadges'] as bool? ?? coverBadges;
      showProgressBar = m['showProgressBar'] as bool? ?? showProgressBar;
      offerComplete = m['offerComplete'] as bool? ?? offerComplete;
      lastTab = m['lastTab'] as String? ?? lastTab;
      final v = m['views'];
      if (v is Map) {
        for (final e in v.entries) {
          if (e.value is Map) views[e.key as String] = (e.value as Map).cast<String, Object?>();
        }
      }
      collapsed
        ..clear()
        ..addAll([for (final x in (m['collapsed'] as List? ?? const [])) '$x']);
      opened
        ..clear()
        ..addAll([for (final x in (m['opened'] as List? ?? const [])) '$x']);
      autoBackup = m['autoBackup'] as bool? ?? autoBackup;
      backupEvery = (m['backupEvery'] as num?)?.toInt() ?? backupEvery;
      backupKeep = (m['backupKeep'] as num?)?.toInt() ?? backupKeep;
      backupFolder = m['backupFolder'] as String? ?? '';
      lastAutoBackup = (m['lastAutoBackup'] as num?)?.toInt() ?? 0;
      railHidden = m['railHidden'] as bool? ?? false;
      detailWidth = ((m['detailWidth'] as num?)?.toDouble() ?? detailWidth).clamp(380, 900);
      popupW = (m['popupW'] as num?)?.toDouble() ?? popupW;
      checkUpdates = m['checkUpdates'] as bool? ?? checkUpdates;
      lastVersion = m['lastVersion'] as String? ?? '';
      popupH = (m['popupH'] as num?)?.toDouble() ?? popupH;
      windowState = (m['window'] as Map?)?.cast<String, Object?>() ?? {};
      upcomingDays = (m['upcomingDays'] as num?)?.toInt() ?? upcomingDays;
      upcomingMode = m['upcomingMode'] as String? ?? upcomingMode;
      lastRefresh = (m['lastRefresh'] as num?)?.toInt() ?? 0;
      lastAddMedia = m['lastAddMedia'] as String?;
    } catch (_) {}
  }

  void save() {
    try {
      writeStringSafelySync(
        AppPaths.I.settingsFile,
        const JsonEncoder.withIndent('  ').convert({
          'tmdbKey': tmdbKey,
          'igdbId': igdbId,
          'igdbSecret': igdbSecret,
          'comicVineKey': comicVineKey,
          'titleLanguage': titleLanguage,
          'adultResults': adultResults,
          'display': display,
          'coverWidth': coverWidth,
          'phoneCols': phoneCols,
          'coverBadges': coverBadges,
          'showProgressBar': showProgressBar,
          'offerComplete': offerComplete,
          'lastTab': lastTab,
          'views': views,
          'collapsed': collapsed.toList(),
          'opened': opened.toList(),
          'autoBackup': autoBackup,
          'backupEvery': backupEvery,
          'backupKeep': backupKeep,
          'backupFolder': backupFolder,
          'lastAutoBackup': lastAutoBackup,
          'railHidden': railHidden,
          'detailWidth': detailWidth,
          'popupW': popupW,
          'checkUpdates': checkUpdates,
          'lastVersion': lastVersion,
          'popupH': popupH,
          'window': windowState,
          'upcomingDays': upcomingDays,
          'upcomingMode': upcomingMode,
          'lastRefresh': lastRefresh,
          'lastAddMedia': lastAddMedia,
        }),
      );
    } catch (_) {}
    notifyListeners();
  }

  /// Settings → Reset: back to defaults. The lookup keys, backup folder and the window stay.
  void resetToDefaults() {
    titleLanguage = 'english';
    adultResults = false;
    display = 'grid';
    coverWidth = 150;
    phoneCols = 3;
    coverBadges = true;
    showProgressBar = true;
    offerComplete = true;
    lastTab = 'progress';
    views.clear();
    collapsed.clear();
    opened.clear();
    autoBackup = true;
    backupEvery = 7;
    backupKeep = 8;
    railHidden = false;
    detailWidth = 460;
    upcomingDays = 90;
    upcomingMode = 'list';
    save();
  }

  void changed() => notifyListeners();
}
