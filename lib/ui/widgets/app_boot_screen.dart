// Omoji file: lib/ui/widgets/app_boot_screen.dart - Flutter user-interface implementation
import 'package:flutter/material.dart';
import 'package:omoji/services/app_startup_service.dart';

class AppBootScreen extends StatelessWidget {
  const AppBootScreen({super.key, required this.status});

  final AppStartupState status;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final background = isDark
        ? const Color(0xFF131417)
        : const Color(0xFFF3F0EA);
    final panel = isDark ? const Color(0xFF202126) : const Color(0xFFFFFEFA);
    final foreground = isDark ? Colors.white : const Color(0xFF252321);
    final muted = isDark ? Colors.white70 : const Color(0xFF6C6862);
    final accent = Theme.of(context).colorScheme.primary;

    return Material(
      color: background,
      child: Center(
        child: Container(
          width: 350,
          padding: const EdgeInsets.fromLTRB(30, 30, 30, 26),
          decoration: BoxDecoration(
            color: panel,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: isDark ? Colors.white12 : Colors.black12),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.08),
                blurRadius: 36,
                offset: const Offset(0, 16),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset(
                'lib/assets/imgs/App logo (dark).png',
                width: 66,
                height: 66,
              ),
              const SizedBox(height: 18),
              Text(
                status.hasFailed
                    ? 'Startup interrupted'
                    : 'Omoji is warming up',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: foreground,
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                status.hasFailed
                    ? status.error ?? status.message
                    : status.message,
                textAlign: TextAlign.center,
                style: TextStyle(color: muted, fontSize: 13, height: 1.45),
              ),
              const SizedBox(height: 24),
              TweenAnimationBuilder<double>(
                tween: Tween<double>(end: status.progress),
                duration: const Duration(milliseconds: 420),
                curve: Curves.easeOutCubic,
                builder: (context, value, _) => ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: status.hasFailed ? null : value,
                    minHeight: 7,
                    color: accent,
                    backgroundColor: isDark
                        ? Colors.white12
                        : const Color(0xFFE9E4DA),
                  ),
                ),
              ),
              const SizedBox(height: 15),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    status.isReady
                        ? Icons.check_circle_rounded
                        : status.hasFailed
                        ? Icons.error_rounded
                        : Icons.radio_button_checked_rounded,
                    size: 17,
                    color: status.hasFailed ? Colors.redAccent : accent,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      status.isReady ? 'Ready to summon' : status.message,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: status.hasFailed ? Colors.redAccent : muted,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
