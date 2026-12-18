// Omoji file: lib/ui/widgets/tab_switcher.dart - Flutter user-interface implementation
// lib/ui/widgets/tab_switcher.dart

import 'package:flutter/material.dart';
import 'package:omoji/configurations/build_config.dart';

class TabSwitcher extends StatelessWidget {
  static const _transitionDuration = Duration(milliseconds: 150);

  final String selectedTab;
  final bool animationsEnabled;
  final ValueChanged<String> onTabChanged;
  final FocusNode searchFocusNode;

  const TabSwitcher({
    super.key,
    required this.selectedTab,
    required this.animationsEnabled,
    required this.onTabChanged,
    required this.searchFocusNode,
  });

  Duration get _duration =>
      animationsEnabled ? _transitionDuration : Duration.zero;

  Widget _buildTabButton({
    required BuildContext context,
    required String label,
    required IconData icon,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? Colors.white : Colors.black87;
    final activeBg = Theme.of(context).colorScheme.primary;
    final inactiveBg = isDark
        ? Colors.white.withValues(alpha: 0.04)
        : Colors.black.withValues(alpha: 0.03);
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.08);

    return Expanded(
      child: Focus(
        canRequestFocus: false,
        child: InkWell(
          onTap: () {
            onTap();
            WidgetsBinding.instance.addPostFrameCallback((_) {
              searchFocusNode.requestFocus();
            });
          },
          borderRadius: BorderRadius.circular(10),
          child: AnimatedContainer(
            duration: _duration,
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              color: isActive ? activeBg : inactiveBg,
              border: Border.all(
                color: isActive
                    ? Theme.of(context).colorScheme.primary
                    : borderColor,
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedSwitcher(
                  duration: _duration,
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  child: Icon(
                    icon,
                    key: ValueKey(isActive),
                    size: 16,
                    color: isActive
                        ? Colors.white
                        : (isDark ? Colors.white70 : Colors.black54),
                  ),
                ),
                const SizedBox(width: 6),
                AnimatedDefaultTextStyle(
                  duration: _duration,
                  curve: Curves.easeOutCubic,
                  style: TextStyle(
                    color: isActive ? Colors.white : textColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                  child: Text(label),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _buildTabButton(
          context: context,
          label: 'Clipboard',
          icon: Icons.assignment_outlined,
          isActive: selectedTab == 'clipboard',
          onTap: () => onTabChanged('clipboard'),
        ),
        const SizedBox(width: 8),
        _buildTabButton(
          context: context,
          label: 'Emojis',
          icon: Icons.emoji_emotions_outlined,
          isActive: selectedTab == 'emojis',
          onTap: () => onTabChanged('emojis'),
        ),
        const SizedBox(width: 8),
        _buildTabButton(
          context: context,
          label: 'Clock',
          icon: isDeveloperBuild
              ? Icons.access_time_rounded
              : Icons.lock_outline,
          isActive: selectedTab == 'clock',
          onTap: () => onTabChanged('clock'),
        ),
      ],
    );
  }
}
