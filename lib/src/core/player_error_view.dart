import 'package:material_ui/material_ui.dart';

import 'player_l10n.dart';
import 'player_theme.dart';

/// Error card used by the standalone player when an episode/source fails.
///
/// Host apps can replace it, but the default keeps the same copy, retry action
/// and compact inline variant without depending on app widgets.
class PlayerErrorView extends StatelessWidget {
  const PlayerErrorView({
    super.key,
    required this.error,
    this.onRetry,
    this.compact = false,
  });

  final Object error;
  final VoidCallback? onRetry;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = context.playerTheme;
    final strings = context.playerL10n;
    final raw = error.toString();
    final message = raw.isEmpty ? strings.stateErrorGeneric : raw;
    final code = error is PlayerErrorLike ? (error as PlayerErrorLike).code : '';
    final retryable = error is PlayerErrorLike
        ? (error as PlayerErrorLike).retryable
        : true;
    final icon = switch (code) {
      'network' || 'timeout' => Icons.wifi_off_rounded,
      'rate_limited' => Icons.hourglass_bottom_rounded,
      'not_found' => Icons.search_off_rounded,
      'no_stream' => Icons.videocam_off_rounded,
      'parse' => Icons.report_problem_outlined,
      _ => Icons.cloud_off_rounded,
    };

    if (compact) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: theme.surface,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Icon(icon, size: 20, color: theme.errorAmber),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(fontSize: 12.5, color: Colors.white70),
              ),
            ),
            if (retryable && onRetry != null)
              TextButton(
                onPressed: onRetry,
                child: Text(strings.actionRetry),
              ),
          ],
        ),
      );
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  color: theme.errorAccent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Icon(icon, size: 30, color: theme.errorAccent),
              ),
              const SizedBox(height: 20),
              Text(
                retryable ? strings.stateErrorTitle : message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
              if (retryable) ...[
                const SizedBox(height: 8),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: theme.textMuted,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(strings.actionRetry),
                ),
              ] else if (onRetry != null) ...[
                const SizedBox(height: 20),
                OutlinedButton(
                  onPressed: onRetry,
                  child: Text(strings.actionBack),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Optional interface host errors can implement to expose a stable code.
abstract interface class PlayerErrorLike {
  String get code;
  bool get retryable;
}
