import 'tv_app.dart';
import 'voice_intent.dart';

/// Turns recognised speech into exactly one allowlisted [VoiceIntent].
abstract interface class IntentInterpreter {
  Interpretation interpret(String utterance);
}

/// Deterministic, rule-based interpreter for English and Tagalog/Taglish.
///
/// Every rule is tried against the normalised utterance. Exactly one
/// distinct match is executed; zero matches is "not understood" and several
/// is "ambiguous", so compound or unclear requests never run.
class RuleBasedInterpreter implements IntentInterpreter {
  const RuleBasedInterpreter();

  @override
  Interpretation interpret(String utterance) {
    final text = normalizeUtterance(utterance);
    if (text.isEmpty) return const NotUnderstood();

    // "pause and turn it down": if more than one clause is a command, run
    // none of them. Search queries may legitimately contain "and".
    if (_matchSearch(text) == null) {
      final clauses = text.split(_conjunction).where((c) => c.isNotEmpty).toList();
      if (clauses.length > 1) {
        final intents = [
          for (final clause in clauses)
            if (_interpretClause(clause) case Recognized(:final intent)) intent,
        ];
        if (intents.length > 1) return Ambiguous(List.unmodifiable(intents));
      }
    }
    return _interpretClause(text);
  }

  Interpretation _interpretClause(String text) {
    final matches = <VoiceIntent>[];
    void add(VoiceIntent intent) {
      if (!matches.any((m) => _same(m, intent))) matches.add(intent);
    }

    for (final rule in _keyRules) {
      if (rule.pattern.hasMatch(text)) add(rule.build(text));
    }

    final search = _matchSearch(text);
    if (search != null) add(search);

    // "Open X": only a strong match when X is a known app. An unknown name
    // ("open the sound") must not hide a real command, so it is reported
    // only when nothing else matched.
    String? unknownApp;
    final open = _openApp.firstMatch(text);
    if (open != null && search == null) {
      final name = _stripArticles(open.group(2)!);
      final app = findTvApp(name);
      if (app != null) {
        add(OpenAppIntent(app));
      } else {
        unknownApp = name;
      }
    }

    if (matches.length == 1) return Recognized(matches.single);
    if (matches.length > 1) return Ambiguous(List.unmodifiable(matches));
    if (unknownApp != null && unknownApp.isNotEmpty) return UnknownApp(unknownApp);
    return const NotUnderstood();
  }

  static bool _same(VoiceIntent a, VoiceIntent b) => a.runtimeType == b.runtimeType;
}

// ---------------------------------------------------------------------------
// Normalisation

final RegExp _conjunction = RegExp(r' (and|then|and then|at|tapos|pagkatapos) ');
final RegExp _punctuation = RegExp(r"[^\p{L}\p{N}\s+'-]", unicode: true);
final RegExp _spaces = RegExp(r'\s+');

/// Politeness and filler words that never change the meaning of a command.
const List<String> _fillers = [
  'please',
  'pls',
  'can you',
  'could you',
  'would you',
  'will you',
  'hey',
  'okay',
  'ok',
  'now',
  'right now',
  'for me',
  'paki',
  'po',
  'naman',
  'nga',
  'na',
  'muna',
  'mo',
  'ba',
];

/// Lower-cases, removes punctuation and filler words, and expands Tagalog
/// affixes ("i-pause" → "pause", "pakihinaan" → "hinaan").
String normalizeUtterance(String input) {
  var text = input.toLowerCase().replaceAll(_punctuation, ' ');
  text = text.replaceAllMapped(RegExp(r'\bi-(\p{L}+)', unicode: true), (m) => m.group(1)!);
  text = text.replaceAllMapped(RegExp(r'\bpaki-?(\p{L}+)', unicode: true), (m) => m.group(1)!);
  text = text.replaceAll('-', ' ');
  text = ' ${text.replaceAll(_spaces, ' ').trim()} ';
  // Longest fillers first so "right now" is removed before "now".
  final fillers = [..._fillers]..sort((a, b) => b.length.compareTo(a.length));
  for (final filler in fillers) {
    text = text.replaceAll(' $filler ', ' ');
  }
  return text.replaceAll(_spaces, ' ').trim();
}

String _stripArticles(String name) => name
    .replaceFirst(RegExp(r'^(the|ang|sa|yung|ung|ng|app)\s+'), '')
    .replaceFirst(RegExp(r'\s+(app|application)$'), '')
    .trim();

// ---------------------------------------------------------------------------
// Numbers ("volume up five", "lakasan ng tatlo")

const Map<String, int> _numberWords = {
  'one': 1,
  'two': 2,
  'three': 3,
  'four': 4,
  'five': 5,
  'six': 6,
  'seven': 7,
  'eight': 8,
  'nine': 9,
  'ten': 10,
  'isa': 1,
  'dalawa': 2,
  'tatlo': 3,
  'apat': 4,
  'lima': 5,
  'anim': 6,
  'pito': 7,
  'walo': 8,
  'siyam': 9,
  'sampu': 10,
};

int _steps(String text) {
  for (final token in text.split(' ')) {
    final value = int.tryParse(token) ?? _numberWords[token];
    if (value != null && value > 0) return value.clamp(1, maxVolumeSteps);
  }
  return defaultVolumeSteps;
}

// ---------------------------------------------------------------------------
// Rules

class _Rule {
  _Rule(String pattern, this.build) : pattern = RegExp(pattern);

  final RegExp pattern;
  final VoiceIntent Function(String text) build;
}

const String _media =
    r'(the )?(video|movie|show|film|music|song|playback|it|this|ang video|ang pelikula|ang palabas)';

final List<_Rule> _keyRules = [
  _Rule(
    r'\b(volume up|turn (it |the volume |the sound |the tv )?up|louder|increase (the )?(volume|sound)|'
    r'raise (the )?(volume|sound)|(volume|sound) higher|more volume|lakasan|palakasin|'
    r'itaas (ang )?(volume|tunog))\b',
    (t) => VolumeUpIntent(_steps(t)),
  ),
  _Rule(
    r'\b(volume down|turn (it |the volume |the sound |the tv )?down|quieter|softer|'
    r'(lower|decrease|reduce) (the )?(volume|sound)|(volume|sound) lower|less volume|hinaan|'
    r'pahinain|ibaba (ang )?(volume|tunog)|babaan (ang )?(volume|tunog))\b',
    (t) => VolumeDownIntent(_steps(t)),
  ),
  _Rule(
    r'(^|\s)(mute( (it|the (tv|sound|volume|audio)))?|silence|no sound|'
    r'turn off the (sound|volume|audio)|patayin (ang )?(tunog|volume|sound))($|\s)',
    (_) => const MuteIntent(),
  ),
  _Rule(
    r'\b(unmute|turn (the )?(sound|volume|audio) (back )?on|sound on|restore (the )?(sound|audio)|'
    r'ibalik (ang )?(tunog|volume|sound)|buksan (ang )?(tunog|volume|sound))\b',
    (_) => const UnmuteIntent(),
  ),
  _Rule(r'\b(home( screen| page| menu)?|main (screen|menu))\b', (_) => const HomeIntent()),
  _Rule(
    r'^((go|press) )?back( button)?$|\b(previous (screen|page|menu)|go back)$|^(bumalik|balik|atras)$',
    (_) => const BackIntent(),
  ),
  _Rule('^(play|resume|continue|unpause|ituloy|tuloy)( $_media)?\$', (_) => const PlayIntent()),
  _Rule('^(pause|hold|wait|sandali|hinto muna)( $_media)?\$', (_) => const PauseIntent()),
  _Rule('^(stop|itigil|ihinto|tigil|hinto)( $_media)?\$', (_) => const StopIntent()),
  _Rule(
    // "turn down the tv" means volume, so only "off" / "shut down" power off.
    r'\b((turn|switch) off (the )?(tv|television)|shut down (the )?(tv|television)|'
    r'turn (the )?(tv|television) off|power off( the (tv|television))?|'
    r'patayin (ang )?(tv|telebisyon)|off (ang )?tv)\b|^(turn|switch) (it )?off$|^shut (it )?down$',
    (_) => const PowerOffIntent(),
  ),
];

final RegExp _openApp = RegExp(
  r'^(open|launch|start|run|go to|switch to|buksan|pumunta sa|punta sa) (.+)$',
);

final RegExp _searchPattern = RegExp(
  r'^(search|search for|look for|look up|find|hanapin|maghanap ng|maghanap|i search) (.+)$',
);
final RegExp _playOnPattern = RegExp(r'^play (.+) (on|in|sa) (.+)$');
final RegExp _inApp = RegExp(r'^(.+) (on|in|sa) (.+)$');

/// "search cats on youtube", "hanapin ang adobo recipe sa youtube",
/// "play lofi music on youtube". The query is kept verbatim (minus articles).
SearchIntent? _matchSearch(String text) {
  final play = _playOnPattern.firstMatch(text);
  if (play != null) {
    final app = findTvApp(_stripArticles(play.group(3)!));
    final query = _stripArticles(play.group(1)!);
    if (app != null && query.isNotEmpty) return SearchIntent(query, app: app);
  }
  final search = _searchPattern.firstMatch(text);
  if (search == null) return null;
  var query = _stripArticles(search.group(2)!.replaceFirst(RegExp(r'^for '), ''));
  TvApp? app;
  final inApp = _inApp.firstMatch(query);
  if (inApp != null) {
    final candidate = findTvApp(_stripArticles(inApp.group(3)!));
    if (candidate != null) {
      app = candidate;
      query = _stripArticles(inApp.group(1)!);
    }
  }
  return query.isEmpty ? null : SearchIntent(query, app: app);
}
