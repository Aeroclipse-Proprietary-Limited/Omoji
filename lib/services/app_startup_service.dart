// Omoji file: lib/services/app_startup_service.dart - application service implementation
import 'dart:async';

import 'package:flutter/foundation.dart';

enum AppStartupPhase {
  preparing,
  loadingSettings,
  restoringTools,
  preparingWorkspace,
  ready,
  failed,
}

@immutable
class AppStartupState {
  const AppStartupState({
    required this.phase,
    required this.progress,
    required this.message,
    this.error,
  });

  const AppStartupState.preparing()
    : phase = AppStartupPhase.preparing,
      progress = 0.05,
      message = 'Starting Omoji…',
      error = null;

  final AppStartupPhase phase;
  final double progress;
  final String message;
  final String? error;

  bool get isReady => phase == AppStartupPhase.ready;
  bool get hasFailed => phase == AppStartupPhase.failed;
}

/// Coordinates first-run initialization and prevents the tray from revealing
/// the main window until the app's required services and workspace are ready.
class AppStartupService {
  AppStartupService()
    : state = ValueNotifier(const AppStartupState.preparing());

  final ValueNotifier<AppStartupState> state;
  final Completer<void> _workspaceReady = Completer<void>();
  final Completer<void> _startupSettled = Completer<void>();

  Future<void> get workspaceReady => _workspaceReady.future;
  Future<void> get startupSettled => _startupSettled.future;

  void update(AppStartupPhase phase, double progress, String message) {
    if (_startupSettled.isCompleted) return;
    state.value = AppStartupState(
      phase: phase,
      progress: progress.clamp(0.0, 1.0).toDouble(),
      message: message,
    );
  }

  void markWorkspaceReady() {
    if (!_workspaceReady.isCompleted) _workspaceReady.complete();
  }

  void markReady() {
    markWorkspaceReady();
    state.value = const AppStartupState(
      phase: AppStartupPhase.ready,
      progress: 1,
      message: 'Omoji is ready to summon.',
    );
    if (!_startupSettled.isCompleted) _startupSettled.complete();
  }

  void markFailed(Object error) {
    state.value = AppStartupState(
      phase: AppStartupPhase.failed,
      progress: state.value.progress,
      message: 'Omoji could not finish starting.',
      error: error.toString(),
    );
    markWorkspaceReady();
    if (!_startupSettled.isCompleted) _startupSettled.complete();
  }
}
