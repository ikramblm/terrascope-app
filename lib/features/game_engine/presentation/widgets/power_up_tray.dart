import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../ads/game_end_ads.dart';
import '../../../player/domain/power_up.dart';
import '../../../player/providers/player_providers.dart';

/// Three consumable lifelines shown above the answer grid — each tile
/// shows its remaining free count, and still lights up after that if
/// the player has enough coins to buy one more use on the spot. With
/// neither, the tile offers one use in exchange for watching a rewarded
/// ad (only while such an ad is loaded).
class PowerUpTray extends ConsumerWidget {
  const PowerUpTray({
    super.key,
    required this.onFiftyFifty,
    required this.onTimeFreeze,
    required this.onRadar,
    required this.onWatchAd,
    this.fiftyFiftyAvailable = true,
    this.radarAvailable = true,
  });

  final VoidCallback onFiftyFifty;
  final VoidCallback onTimeFreeze;
  final VoidCallback onRadar;
  final ValueChanged<PowerUpType> onWatchAd;

  /// 50/50 and Radar only make sense once per question (there's nothing
  /// left to eliminate or reveal a second time); Time Freeze has no such
  /// cap — stacking it just runs into [MultipleChoiceEngine.addTime]'s
  /// own ceiling at the question's full allotted time.
  final bool fiftyFiftyAvailable;
  final bool radarAvailable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(playerProfileProvider);
    final notifier = ref.read(playerProfileProvider.notifier);

    return ValueListenableBuilder<bool>(
      valueListenable: RewardedManager.instance.available,
      builder: (context, adReady, _) {
        Widget tile(
          PowerUpType type,
          int count,
          bool usableNow,
          VoidCallback apply,
        ) {
          final canPay = notifier.canUse(type);
          final offerAd = !canPay && adReady;
          return Expanded(
            child: _PowerUpButton(
              type: type,
              count: count,
              offerAd: offerAd,
              enabled: usableNow && (canPay || offerAd),
              onTap: () {
                if (offerAd) {
                  onWatchAd(type);
                } else if (notifier.usePowerUp(type)) {
                  apply();
                }
              },
            ),
          );
        }

        return Row(
          children: [
            tile(
              PowerUpType.fiftyFifty,
              profile.fiftyFiftyCount,
              fiftyFiftyAvailable,
              onFiftyFifty,
            ),
            const SizedBox(width: 10),
            tile(
              PowerUpType.timeFreeze,
              profile.timeFreezeCount,
              true,
              onTimeFreeze,
            ),
            const SizedBox(width: 10),
            tile(
              PowerUpType.radar,
              profile.radarCount,
              radarAvailable,
              onRadar,
            ),
          ],
        );
      },
    );
  }
}

class _PowerUpButton extends StatelessWidget {
  const _PowerUpButton({
    required this.type,
    required this.count,
    required this.enabled,
    required this.onTap,
    this.offerAd = false,
  });

  final PowerUpType type;
  final int count;
  final bool offerAd;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final foreground = enabled
        ? AppColors.ctaCyan
        : theme.colorScheme.onSurfaceVariant;

    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: enabled ? onTap : null,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest.withValues(
              alpha: enabled ? 0.65 : 0.3,
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: enabled
                  ? AppColors.ctaCyan.withValues(alpha: 0.4)
                  : theme.colorScheme.outline,
            ),
          ),
          child: Column(
            children: [
              Icon(type.icon, size: 20, color: foreground),
              const SizedBox(height: 4),
              Text(
                offerAd
                    ? '▶ Ad'
                    : count > 0
                    ? '$count'
                    : '${type.coinCost}c',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: foreground,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
