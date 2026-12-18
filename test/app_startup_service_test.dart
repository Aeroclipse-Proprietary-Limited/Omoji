// Omoji file: test/app_startup_service_test.dart - automated test coverage
import 'package:flutter_test/flutter_test.dart';
import 'package:omoji/services/app_startup_service.dart';

void main() {
  group('AppStartupService', () {
    test('settles as ready only after the workspace is ready', () async {
      final startup = AppStartupService();
      startup.update(
        AppStartupPhase.loadingSettings,
        0.2,
        'Loading your settings',
      );

      expect(startup.state.value.phase, AppStartupPhase.loadingSettings);
      expect(startup.state.value.progress, 0.2);
      expect(startup.state.value.isReady, isFalse);

      startup.markWorkspaceReady();
      await startup.workspaceReady;
      startup.markReady();
      await startup.startupSettled;

      expect(startup.state.value.phase, AppStartupPhase.ready);
      expect(startup.state.value.progress, 1);
      expect(startup.state.value.isReady, isTrue);
    });

    test('releases startup waiters with a visible failure state', () async {
      final startup = AppStartupService();
      startup.markFailed(StateError('settings unavailable'));

      await startup.workspaceReady;
      await startup.startupSettled;

      expect(startup.state.value.phase, AppStartupPhase.failed);
      expect(startup.state.value.hasFailed, isTrue);
      expect(startup.state.value.error, contains('settings unavailable'));
    });
  });
}
