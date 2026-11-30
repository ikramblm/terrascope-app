import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:terrascope_app/data/countries/models/country.dart';
import 'package:terrascope_app/features/ads/game_end_ads.dart';
import 'package:terrascope_app/features/game_engine/domain/game_difficulty.dart';
import 'package:terrascope_app/features/game_engine/domain/multiple_choice_question.dart';
import 'package:terrascope_app/features/game_engine/engine/multiple_choice_engine.dart';
import 'package:terrascope_app/features/game_engine/presentation/widgets/power_up_tray.dart';
import 'package:terrascope_app/features/player/domain/player_profile.dart';
import 'package:terrascope_app/features/player/domain/power_up.dart';
import 'package:terrascope_app/features/player/providers/player_providers.dart';

Country _country(String cca3, String name) => Country(
  cca2: cca3.substring(0, 2),
  cca3: cca3,
  nameCommon: name,
  nameOfficial: name,
  capital: null,
  region: '',
  subregion: '',
  continent: '',
  latitude: null,
  longitude: null,
  area: null,
  population: null,
  flagEmoji: '',
  currencies: const [],
  languages: const [],
  borders: const [],
  landlocked: false,
  independent: true,
  unMember: true,
  altSpellings: const [],
  landmarks: const [],
  emojiClues: const [],
);

class _FixedProfile extends PlayerProfileNotifier {
  _FixedProfile(this.profile);
  final PlayerProfile profile;
  @override
  PlayerProfile build() => profile;
}

void main() {
  final alpha = _country('AAA', 'Alpha');
  final beta = _country('BBB', 'Beta');

  MultipleChoiceEngine engine() => MultipleChoiceEngine(
    questions: List.generate(
      3,
      (i) => MultipleChoiceQuestion(
        promptText: 'q$i',
        correctAnswer: alpha,
        options: [alpha, beta],
      ),
    ),
    difficulty: GameDifficulty.medium,
    secondsPerQuestion: 10,
    globalTimeLimit: const Duration(seconds: 60),
  );

  group('pausing for an ad', () {
    test('freezes both clocks, blocks answers, resumes where it stopped', () {
      fakeAsync((async) {
        final game = engine()..start();
        async.elapse(const Duration(seconds: 4));
        game.pause();
        async.elapse(const Duration(minutes: 5)); // a very long ad

        expect(game.timeRemaining, const Duration(seconds: 6));
        expect(game.elapsed, const Duration(seconds: 4));
        expect(game.isComplete, isFalse);
        game.submitAnswer(alpha);
        expect(game.answered, isFalse);

        game.resume();
        async.elapse(const Duration(seconds: 2));
        expect(game.timeRemaining, const Duration(seconds: 4));
        expect(game.elapsed, const Duration(seconds: 6));
        game.dispose();
      });
    });

    test('the overall time limit still ends the game after resuming', () {
      fakeAsync((async) {
        final game = MultipleChoiceEngine(
          questions: engine().questions,
          difficulty: GameDifficulty.medium,
          secondsPerQuestion: 100,
          globalTimeLimit: const Duration(seconds: 10),
        )..start();
        async.elapse(const Duration(seconds: 6));
        game.pause();
        async.elapse(const Duration(minutes: 1));
        game.resume();
        async.elapse(const Duration(seconds: 3));
        expect(game.isComplete, isFalse);
        async.elapse(const Duration(seconds: 2));
        expect(game.isComplete, isTrue);
        game.dispose();
      });
    });
  });

  group('power-up tray', () {
    tearDown(() => RewardedManager.instance.available.value = false);

    Future<List<PowerUpType>> pumpTray(
      WidgetTester tester, {
      required int stock,
      required bool adReady,
    }) async {
      RewardedManager.instance.available.value = adReady;
      final requested = <PowerUpType>[];
      final profile = PlayerProfile.newPlayer().copyWith(
        coins: 0,
        fiftyFiftyCount: stock,
        timeFreezeCount: stock,
        radarCount: stock,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerProfileProvider.overrideWith(() => _FixedProfile(profile)),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: PowerUpTray(
                onFiftyFifty: () {},
                onTimeFreeze: () {},
                onRadar: () {},
                onWatchAd: requested.add,
              ),
            ),
          ),
        ),
      );
      return requested;
    }

    testWidgets('offers an ad when out of stock and coins', (tester) async {
      final requested = await pumpTray(tester, stock: 0, adReady: true);
      expect(find.text('▶ Ad'), findsNWidgets(3));
      await tester.tap(find.byIcon(PowerUpType.radar.icon));
      expect(requested, [PowerUpType.radar]);
    });

    testWidgets('no offer without a loaded ad', (tester) async {
      final requested = await pumpTray(tester, stock: 0, adReady: false);
      expect(find.text('▶ Ad'), findsNothing);
      await tester.tap(find.byIcon(PowerUpType.radar.icon));
      expect(requested, isEmpty);
    });

    testWidgets('no offer while free uses remain', (tester) async {
      await pumpTray(tester, stock: 1, adReady: true);
      expect(find.text('▶ Ad'), findsNothing);
    });
  });
}
