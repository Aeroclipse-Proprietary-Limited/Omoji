// Omoji file: lib/services/auto_paste_service.dart - application service implementation
import 'package:omoji/services/logger_service.dart';
import 'package:omoji/services/paste_service.dart';
import 'package:window_manager/window_manager.dart';

/// Orchestrates the dismiss-window → set-clipboard → auto-paste → restore
/// workflow used by both emoji selection and clipboard history selection.
///
/// This service owns the sequencing and timing. The caller supplies callbacks
/// for UI-level side effects (clearing the search bar, showing errors).
class AutoPasteService {
  AutoPasteService._();

  static bool _isPasting = false;

  /// Whether an auto-paste operation is currently in progress.
  /// While true, the window should not be hidden by blur handlers.
  static bool get isPasting => _isPasting;

  /// Perform the full select-and-paste workflow:
  ///
  /// 1. Dismiss the Omoji window so the target app regains focus.
  /// 2. Copy [text] to the system clipboard.
  /// 3. If [autoPasteEnabled] is true, simulate Ctrl+V in the target app.
  ///
  /// [onDismiss] is called to hide the Omoji window and clear transient UI
  /// state (e.g. the search bar). It must return after the window is hidden.
  ///
  /// [onClipboardFailure] is called when the clipboard could not be updated,
  /// so the caller can restore the window and show an error message.
  ///
  /// [onPasteFailure] is called when clipboard update succeeded but the
  /// automatic paste shortcut could not be sent.
  ///
  /// Returns `true` if the clipboard was updated (and, when auto-paste is
  /// enabled, the paste shortcut was sent) successfully.
  static Future<bool> selectAndPaste({
    required String text,
    required bool autoPasteEnabled,
    required Future<void> Function() onDismiss,
    required Future<void> Function() onClipboardFailure,
    required Future<void> Function() onPasteFailure,
    Future<void> Function()? onClipboardReady,
  }) async {
    _isPasting = true;
    try {
      await _dismissWindow(onDismiss);

      final clipboardOk = await PasteService.setClipboard(text);
      if (!clipboardOk) {
        await LoggerService.warn(
          'AutoPasteService: clipboard update failed; aborting paste.',
        );
        await onClipboardFailure();
        return false;
      }

      await onClipboardReady?.call();
      final pasteSucceeded = await PasteService.pasteText(
        text,
        enabled: autoPasteEnabled,
      );
      if (!pasteSucceeded && autoPasteEnabled) {
        await onPasteFailure();
      }
      return pasteSucceeded;
    } catch (error, stackTrace) {
      await LoggerService.error(
        'AutoPasteService: selectAndPaste failed',
        error,
        stackTrace,
      );
      return false;
    } finally {
      _isPasting = false;
    }
  }

  /// Hide the Omoji window and wait for the target application to reclaim
  /// focus before proceeding with clipboard and paste operations.
  static Future<void> _dismissWindow(Future<void> Function() onDismiss) async {
    try {
      await onDismiss();
      // Auto-paste depends on the previously focused app regaining focus
      // before Ctrl+V is sent. Keep this delay when changing the dismissal
      // or focus-handoff logic.
      await Future.delayed(const Duration(milliseconds: 250));
    } catch (error) {
      await LoggerService.warn(
        'AutoPasteService: could not hand focus back before paste: $error',
      );
      await Future.delayed(const Duration(milliseconds: 250));
    }
  }

  /// Restore the Omoji window after a clipboard failure so the user can
  /// see the error feedback.
  static Future<void> restoreWindowAfterFailure() async {
    try {
      await windowManager.show();
      await windowManager.focus();
    } catch (error) {
      await LoggerService.warn(
        'AutoPasteService: could not restore window after failure: $error',
      );
    }
  }
}
