import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/widgets/app_background.dart';
import '../../../../core/widgets/color_back_button.dart';
import '../../../../core/widgets/max_width_box.dart';
import '../../../../core/widgets/surrender_button.dart';
import '../../../../data/countries/models/country.dart';
import '../../domain/game_result.dart';
import '../../engine/multiple_choice_engine.dart';
import '../../sound/sound_service.dart';
import '../widgets/answer_option_button.dart';
import '../widgets/combo_banner.dart';
import '../widgets/power_up_tray.dart';
import '../../../ads/game_end_ads.dart';
import '../../../player/domain/power_up.dart';
import '../widgets/radar_reveal.dart';
import '../widgets/score_header.dart';
import '../widgets/timer_bar.dart';
import 'game_results_view.dart';

/// Generic screen for any "clue → pick the country" mode. Guess by Flag
/// and Guess by Emoji are both just an [engineBuilder] (which questions)
/// and a [promptBuilder] (how the clue renders) — everything else (timer,
/// scoring, feedback, sound, results, power-ups) lives here once.
class MultipleChoiceGameScreen extends StatefulWidget {
  const MultipleChoiceGameScreen({
    super.key,
    required this.title,
    required this.engineBuilder,
    required this.promptBuilder,
    required this.onSessionComplete,
    this.centerLabelBuilder,
  });

  final String title;
  final MultipleChoiceEngine Function() engineBuilder;
  final Widget Function(BuildContext context, String promptText) promptBuilder;
  final void Function(GameResult result) onSessionComplete;

  /// Overrides the header's default "Question X / Y" readout — speed
  /// modes pass a live streak count or countdown instead, since their
  /// pre-generated question pool size isn't a meaningful target.
  final String Function(MultipleChoiceEngine engine)? centerLabelBuilder;

  @override
  State<MultipleChoiceGameScreen> createState() =>
      _MultipleChoiceGameScreenState();
}

class _MultipleChoiceGameScreenState extends State<MultipleChoiceGameScreen> {
  late MultipleChoiceEngine _engine;
  bool _resultRecorded = false;
  int _lastCelebratedIndex = -1;

  // Power-up state, scoped to the current question — reset the moment
  // the engine moves to a new one (see _onEngineTick).
  int _powerUpQuestionIndex = -1;
  Set<String> _eliminatedCca3s = {};
  bool _radarRevealed = false;
  bool _showCorrectPop = false;

  @override
  void initState() {
    super.initState();
    _engine = widget.engineBuilder()..addListener(_onEngineTick);
    _engine.start();
  }

  void _onEngineTick() {
    if (!_engine.isComplete && _engine.currentIndex != _powerUpQuestionIndex) {
      _powerUpQuestionIndex = _engine.currentIndex;
      _eliminatedCca3s = {};
      _radarRevealed = false;
    }
    if (_engine.answered && _engine.currentIndex != _lastCelebratedIndex) {
      _lastCelebratedIndex = _engine.currentIndex;
      if (_engine.lastAnswerCorrect == true) {
        _showCorrectPop = true;
        Future.delayed(const Duration(milliseconds: 550), () {
          if (mounted) setState(() => _showCorrectPop = false);
        });
        HapticFeedback.lightImpact();
        // combo was already incremented for this answer, so it's the
        // right "how many in a row so far" figure for the pitch ramp.
        SoundService.instance.playCorrect(comboLevel: _engine.combo);
      } else {
        HapticFeedback.mediumImpact();
        SoundService.instance.playWrong();
      }
    }
    if (_engine.isComplete && !_resultRecorded) {
      _resultRecorded = true;
      HapticFeedback.heavyImpact();
      SoundService.instance.playComplete();
      widget.onSessionComplete(_engine.buildResult());
    }
    setState(() {});
  }

  void _useFiftyFifty() {
    final correct = _engine.currentQuestion.correctAnswer.cca3;
    final wrongCca3s = _engine.currentQuestion.options
        .map((c) => c.cca3)
        .where((cca3) => cca3 != correct)
        .toList();
    setState(() => _eliminatedCca3s = wrongCca3s.take(2).toSet());
  }

  void _useTimeFreeze() => _engine.addTime(const Duration(seconds: 5));

  void _useRadar() => setState(() => _radarRevealed = true);

  /// One free use of [type] in exchange for a rewarded ad. The player is
  /// asked first, and the clocks stay frozen until they're back.
  Future<void> _watchAdFor(PowerUpType type) async {
    final engine = _engine;
    engine.pause();
    if (!engine.isPaused) return;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Free ${type.label}'),
        content: Text('Watch a short ad to use it once. ${type.description}.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('No thanks'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Watch ad'),
          ),
        ],
      ),
    );
    if (!mounted || engine != _engine) return;

    var earned = false;
    final shown =
        accepted == true &&
        RewardedManager.instance.show(
          () => earned = true,
          onClosed: () {
            if (earned) InterstitialManager.instance.noteOtherFullScreenAd();
            if (!mounted || engine != _engine) return;
            engine.resume();
            if (!earned) return;
            switch (type) {
              case PowerUpType.fiftyFifty:
                _useFiftyFifty();
              case PowerUpType.timeFreeze:
                _useTimeFreeze();
              case PowerUpType.radar:
                _useRadar();
            }
          },
        );
    if (!shown) engine.resume();
  }

  void _playAgain() {
    _engine.removeListener(_onEngineTick);
    _engine.dispose();
    setState(() {
      _resultRecorded = false;
      _lastCelebratedIndex = -1;
      _powerUpQuestionIndex = -1;
      _eliminatedCca3s = {};
      _radarRevealed = false;
      _engine = widget.engineBuilder()..addListener(_onEngineTick);
      _engine.start();
    });
  }

  @override
  void dispose() {
    _engine.removeListener(_onEngineTick);
    _engine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        leading: const ColorBackButton(),
        actions: [
          if (!_engine.isComplete)
            SurrenderButton(onSurrender: _engine.surrender),
        ],
      ),
      body: AppBackground(
        child: SafeArea(
          child: MaxWidthBox(
            child: Stack(
              children: [
                _engine.isComplete
                    ? GameResultsView(
                        result: _engine.buildResult(),
                        onPlayAgain: _playAgain,
                      )
                    : _QuestionView(
                        engine: _engine,
                        promptBuilder: widget.promptBuilder,
                        centerLabelBuilder: widget.centerLabelBuilder,
                        eliminatedCca3s: _eliminatedCca3s,
                        radarRevealed: _radarRevealed,
                        onFiftyFifty: _useFiftyFifty,
                        onTimeFreeze: _useTimeFreeze,
                        onRadar: _useRadar,
                        onWatchAd: _watchAdFor,
                      ),
                IgnorePointer(
                  child: Align(
                    alignment: Alignment.center,
                    child: AnimatedOpacity(
                      opacity: _showCorrectPop ? 1 : 0,
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOut,
                      child: AnimatedScale(
                        scale: _showCorrectPop ? 1.0 : 0.4,
                        duration: const Duration(milliseconds: 350),
                        curve: Curves.elasticOut,
                        child: Icon(
                          Icons.check_circle_rounded,
                          size: 96,
                          color: theme.colorScheme.secondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _QuestionView extends StatelessWidget {
  const _QuestionView({
    required this.engine,
    required this.promptBuilder,
    required this.eliminatedCca3s,
    required this.radarRevealed,
    required this.onFiftyFifty,
    required this.onTimeFreeze,
    required this.onRadar,
    required this.onWatchAd,
    this.centerLabelBuilder,
  });

  final MultipleChoiceEngine engine;
  final Widget Function(BuildContext context, String promptText) promptBuilder;
  final String Function(MultipleChoiceEngine engine)? centerLabelBuilder;
  final Set<String> eliminatedCca3s;
  final bool radarRevealed;
  final VoidCallback onFiftyFifty;
  final VoidCallback onTimeFreeze;
  final VoidCallback onRadar;
  final ValueChanged<PowerUpType> onWatchAd;

  @override
  Widget build(BuildContext context) {
    final question = engine.currentQuestion;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ScoreHeader(
            score: engine.score,
            questionNumber: engine.currentIndex + 1,
            totalQuestions: engine.totalQuestions,
            centerLabel: centerLabelBuilder?.call(engine),
          ),
          const SizedBox(height: 12),
          RepaintBoundary(
            child: TimerBar(
              remaining: engine.timeRemaining,
              total: engine.timeAllotted,
            ),
          ),
          const SizedBox(height: 12),
          ComboBanner(combo: engine.combo),
          const SizedBox(height: 8),
          if (!engine.answered)
            PowerUpTray(
              onFiftyFifty: onFiftyFifty,
              onTimeFreeze: onTimeFreeze,
              onRadar: onRadar,
              onWatchAd: onWatchAd,
              fiftyFiftyAvailable: eliminatedCca3s.isEmpty,
              radarAvailable: !radarRevealed,
            ),
          const SizedBox(height: 12),
          Expanded(
            child: Center(child: promptBuilder(context, question.promptText)),
          ),
          if (!engine.answered && radarRevealed) ...[
            const SizedBox(height: 8),
            Center(
              child: RadarReveal(continent: question.correctAnswer.continent),
            ),
          ],
          const SizedBox(height: 12),
          for (final (i, option) in question.options.indexed) ...[
            AnswerOptionButton(
              country: option,
              state: _stateFor(option),
              slotIndex: i,
              onTap: engine.answered || eliminatedCca3s.contains(option.cca3)
                  ? null
                  : () => engine.submitAnswer(option),
            ),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }

  AnswerOptionState _stateFor(Country option) {
    if (!engine.answered) {
      return eliminatedCca3s.contains(option.cca3)
          ? AnswerOptionState.incorrectOther
          : AnswerOptionState.idle;
    }
    final isCorrectOption =
        option.cca3 == engine.currentQuestion.correctAnswer.cca3;
    if (isCorrectOption) return AnswerOptionState.correct;
    final isSelected = option.cca3 == engine.selectedAnswer?.cca3;
    return isSelected
        ? AnswerOptionState.incorrectSelected
        : AnswerOptionState.incorrectOther;
  }
}
