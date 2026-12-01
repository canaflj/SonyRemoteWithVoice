/// A TV app voice control can open.
///
/// The Android TV Remote protocol cannot list installed apps, so this is a
/// curated registry. Each app is opened with an app link; whether it really
/// opened is confirmed afterwards from the TV's current-app report, which is
/// why [packages] lists every package name the app is known to use.
class TvApp {
  const TvApp({
    required this.id,
    required this.displayName,
    required this.aliases,
    required this.launchLink,
    required this.packages,
    this.searchLinkPrefix,
  });

  final String id;
  final String displayName;

  /// Lower-case spoken names, including common recogniser spellings.
  final List<String> aliases;
  final String launchLink;
  final Set<String> packages;

  /// When set, a search opens `prefix + encoded query` in the app.
  final String? searchLinkPrefix;

  String? searchLink(String query) =>
      searchLinkPrefix == null ? null : '$searchLinkPrefix${Uri.encodeQueryComponent(query)}';
}

/// Apps without a dedicated web link use `market://launch?id=<package>`,
/// which asks the TV to start an installed package by name.
const List<TvApp> tvAppRegistry = [
  TvApp(
    id: 'youtube',
    displayName: 'YouTube',
    aliases: ['youtube', 'you tube', 'yt'],
    launchLink: 'https://www.youtube.com',
    packages: {'com.google.android.youtube.tv', 'com.google.android.youtube.tvunplugged'},
    searchLinkPrefix: 'https://www.youtube.com/results?search_query=',
  ),
  TvApp(
    id: 'netflix',
    displayName: 'Netflix',
    aliases: ['netflix', 'net flix'],
    launchLink: 'https://www.netflix.com/title',
    packages: {'com.netflix.ninja'},
  ),
  TvApp(
    id: 'prime_video',
    displayName: 'Prime Video',
    aliases: ['prime video', 'amazon prime', 'amazon prime video', 'prime'],
    launchLink: 'market://launch?id=com.amazon.amazonvideo.livingroom',
    packages: {'com.amazon.amazonvideo.livingroom'},
  ),
  TvApp(
    id: 'disney_plus',
    displayName: 'Disney+',
    aliases: ['disney plus', 'disney+', 'disney'],
    launchLink: 'market://launch?id=com.disney.disneyplus',
    packages: {'com.disney.disneyplus'},
  ),
  TvApp(
    id: 'spotify',
    displayName: 'Spotify',
    aliases: ['spotify'],
    launchLink: 'market://launch?id=com.spotify.tv.android',
    packages: {'com.spotify.tv.android'},
  ),
  TvApp(
    id: 'youtube_music',
    displayName: 'YouTube Music',
    aliases: ['youtube music', 'you tube music'],
    launchLink: 'market://launch?id=com.google.android.youtube.tvmusic',
    packages: {'com.google.android.youtube.tvmusic'},
  ),
  TvApp(
    id: 'viu',
    displayName: 'Viu',
    aliases: ['viu', 'view', 'vu'],
    launchLink: 'market://launch?id=com.vuclip.viu',
    packages: {'com.vuclip.viu'},
  ),
  TvApp(
    id: 'plex',
    displayName: 'Plex',
    aliases: ['plex', 'plecks'],
    launchLink: 'market://launch?id=com.plexapp.android',
    packages: {'com.plexapp.android'},
  ),
  TvApp(
    id: 'kodi',
    displayName: 'Kodi',
    aliases: ['kodi', 'kody', 'cody'],
    launchLink: 'market://launch?id=org.xbmc.kodi',
    packages: {'org.xbmc.kodi'},
  ),
  TvApp(
    id: 'play_store',
    displayName: 'Google Play Store',
    aliases: ['play store', 'google play', 'google play store'],
    launchLink: 'market://launch?id=com.android.vending',
    packages: {'com.android.vending'},
  ),
];

/// Finds an app by spoken name (already normalised to lower case).
TvApp? findTvApp(String spoken) {
  final name = spoken.trim();
  if (name.isEmpty) return null;
  // Longest alias first so "youtube music" beats "youtube".
  final candidates = [
    for (final app in tvAppRegistry)
      for (final alias in app.aliases) (alias, app),
  ]..sort((a, b) => b.$1.length.compareTo(a.$1.length));
  for (final (alias, app) in candidates) {
    if (name == alias) return app;
  }
  return null;
}
