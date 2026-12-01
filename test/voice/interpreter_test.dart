import 'package:bravia_remote/domain/voice/rule_interpreter.dart';
import 'package:bravia_remote/domain/voice/voice_intent.dart';
import 'package:flutter_test/flutter_test.dart';

const interpreter = RuleBasedInterpreter();

/// Phrase → expected intent type (and optional detail check).
final Map<String, Matcher> recognised = {
  // Volume up
  'Increase the volume.': isA<VolumeUpIntent>(),
  'Make it louder': isA<VolumeUpIntent>(),
  'turn it up': isA<VolumeUpIntent>(),
  'turn the volume up please': isA<VolumeUpIntent>(),
  'volume up': isA<VolumeUpIntent>().having((i) => i.steps, 'steps', defaultVolumeSteps),
  'volume up 5': isA<VolumeUpIntent>().having((i) => i.steps, 'steps', 5),
  'turn it up by two': isA<VolumeUpIntent>().having((i) => i.steps, 'steps', 2),
  'volume up 50': isA<VolumeUpIntent>().having((i) => i.steps, 'steps', maxVolumeSteps),
  'louder': isA<VolumeUpIntent>(),
  'lakasan': isA<VolumeUpIntent>(),
  'pakilakasan po': isA<VolumeUpIntent>(),
  'lakasan mo nga ng tatlo': isA<VolumeUpIntent>().having((i) => i.steps, 'steps', 3),
  'palakasin ang volume': isA<VolumeUpIntent>(),
  // Volume down
  'Decrease the volume': isA<VolumeDownIntent>(),
  'make it quieter': isA<VolumeDownIntent>(),
  'turn it down': isA<VolumeDownIntent>(),
  'turn down the tv': isA<VolumeDownIntent>(),
  'lower the sound': isA<VolumeDownIntent>(),
  'volume down three': isA<VolumeDownIntent>().having((i) => i.steps, 'steps', 3),
  'hinaan': isA<VolumeDownIntent>(),
  'pakihinaan naman': isA<VolumeDownIntent>(),
  'hinaan mo ang volume': isA<VolumeDownIntent>(),
  // Mute / unmute
  'mute': isA<MuteIntent>(),
  'Mute the TV': isA<MuteIntent>(),
  'turn off the sound': isA<MuteIntent>(),
  'i-mute': isA<MuteIntent>(),
  'patayin ang tunog': isA<MuteIntent>(),
  'unmute': isA<UnmuteIntent>(),
  'turn the sound back on': isA<UnmuteIntent>(),
  'ibalik ang tunog': isA<UnmuteIntent>(),
  'buksan ang tunog': isA<UnmuteIntent>(),
  // Navigation
  'Go to the home screen.': isA<HomeIntent>(),
  'home': isA<HomeIntent>(),
  'go home': isA<HomeIntent>(),
  'main menu': isA<HomeIntent>(),
  'back': isA<BackIntent>(),
  'go back': isA<BackIntent>(),
  'bumalik': isA<BackIntent>(),
  // Media
  'play': isA<PlayIntent>(),
  'resume the video': isA<PlayIntent>(),
  'i-play': isA<PlayIntent>(),
  'ituloy': isA<PlayIntent>(),
  'Pause the movie.': isA<PauseIntent>(),
  'pause': isA<PauseIntent>(),
  'i-pause mo': isA<PauseIntent>(),
  'stop': isA<StopIntent>(),
  'stop the music': isA<StopIntent>(),
  'itigil': isA<StopIntent>(),
  // Apps
  'Open YouTube.': isA<OpenAppIntent>().having((i) => i.app.id, 'app', 'youtube'),
  'launch netflix': isA<OpenAppIntent>().having((i) => i.app.id, 'app', 'netflix'),
  'open the youtube app': isA<OpenAppIntent>().having((i) => i.app.id, 'app', 'youtube'),
  'open youtube music': isA<OpenAppIntent>().having((i) => i.app.id, 'app', 'youtube_music'),
  'go to disney plus': isA<OpenAppIntent>().having((i) => i.app.id, 'app', 'disney_plus'),
  'buksan ang netflix': isA<OpenAppIntent>().having((i) => i.app.id, 'app', 'netflix'),
  'pakibuksan ang spotify': isA<OpenAppIntent>().having((i) => i.app.id, 'app', 'spotify'),
  'start prime video': isA<OpenAppIntent>().having((i) => i.app.id, 'app', 'prime_video'),
  // Search
  'search for cats': isA<SearchIntent>()
      .having((i) => i.query, 'query', 'cats')
      .having((i) => i.app, 'app', isNull),
  'search for adobo recipe on youtube': isA<SearchIntent>()
      .having((i) => i.query, 'query', 'adobo recipe')
      .having((i) => i.app?.id, 'app', 'youtube'),
  'hanapin ang sinigang sa youtube': isA<SearchIntent>()
      .having((i) => i.query, 'query', 'sinigang')
      .having((i) => i.app?.id, 'app', 'youtube'),
  'play lofi music on youtube': isA<SearchIntent>()
      .having((i) => i.query, 'query', 'lofi music')
      .having((i) => i.app?.id, 'app', 'youtube'),
  'search for tom and jerry': isA<SearchIntent>().having((i) => i.query, 'query', 'tom and jerry'),
  'look up weather in manila': isA<SearchIntent>().having(
    (i) => i.query,
    'query',
    'weather in manila',
  ),
  // Power
  'turn off the tv': isA<PowerOffIntent>(),
  'switch off the television': isA<PowerOffIntent>(),
  'power off': isA<PowerOffIntent>(),
  'turn it off': isA<PowerOffIntent>(),
  'patayin ang tv': isA<PowerOffIntent>(),
};

void main() {
  test('phrase table covers at least 60 phrases', () {
    expect(recognised.length, greaterThanOrEqualTo(60));
  });

  group('recognises', () {
    recognised.forEach((phrase, matcher) {
      test(phrase, () {
        final result = interpreter.interpret(phrase);
        expect(result, isA<Recognized>(), reason: '"$phrase" → $result');
        expect((result as Recognized).intent, matcher);
      });
    });
  });

  group('rejects', () {
    for (final phrase in [
      '',
      '   ',
      'what is the weather',
      'hello',
      'the tv is too loud', // complaint, not a command
      'ang lakas', // "it's loud": opposite of lakasan
      'masyadong mahina', // "too quiet"
      'make me a sandwich',
      'delete everything',
      'rm -rf /',
    ]) {
      test('"$phrase" is not understood', () {
        expect(interpreter.interpret(phrase), isA<NotUnderstood>());
      });
    }

    test('compound commands are ambiguous and never executed', () {
      final result = interpreter.interpret('pause and turn it down');
      expect(result, isA<Ambiguous>());
      expect((result as Ambiguous).candidates.length, 2);
    });

    test('unknown apps are reported by name', () {
      final result = interpreter.interpret('open tiktok');
      expect(result, isA<UnknownApp>().having((r) => r.spokenName, 'name', 'tiktok'));
    });

    test('only power-off needs confirmation', () {
      for (final phrase in recognised.keys) {
        final intent = (interpreter.interpret(phrase) as Recognized).intent;
        expect(intent.needsConfirmation, intent is PowerOffIntent, reason: phrase);
      }
    });
  });

  test('normalisation strips punctuation, fillers and Tagalog affixes', () {
    expect(normalizeUtterance('Hey, could you PLEASE i-pause it?'), 'pause it');
    expect(normalizeUtterance('Pakihinaan po!'), 'hinaan');
  });
}
