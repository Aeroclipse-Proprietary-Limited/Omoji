// Omoji file: lib/services/pinned_note_window_service.dart - application service implementation
import 'dart:async';
import 'dart:convert';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/services.dart';
import 'package:omoji/models/note_item.dart';
import 'package:window_manager/window_manager.dart';

class PinnedNoteWindowAction {
  const PinnedNoteWindowAction({required this.noteId, required this.action});

  final String noteId;
  final String action;
}

class PinnedNoteWindowService {
  PinnedNoteWindowService._();

  static const _windowType = 'pinned_note';
  static final _actions = StreamController<PinnedNoteWindowAction>.broadcast();
  static final Map<String, WindowController> _windows = {};
  static final Set<String> _readyWindowIds = {};
  static final Set<String> _pendingCloseWindowIds = {};
  static final Map<String, bool> _pendingRevealWindowIds = {};
  static final Map<String, NoteItem> _latestPinnedNotes = {};
  static WindowController? _primaryWindow;
  static Future<void> _synchronizeQueue = Future<void>.value();

  static Stream<PinnedNoteWindowAction> get actions => _actions.stream;

  static Map<String, dynamic>? decodeWindowArguments(String arguments) {
    if (arguments.isEmpty) return null;
    final decoded = jsonDecode(arguments);
    if (decoded is! Map) return null;
    final values = Map<String, dynamic>.from(decoded);
    return values['type'] == _windowType ? values : null;
  }

  static Future<void> initializePrimary(WindowController controller) async {
    _primaryWindow = controller;
    await controller.setWindowMethodHandler((call) async {
      final arguments = Map<String, dynamic>.from(call.arguments as Map);
      if (call.method == 'noteAction') {
        _actions.add(
          PinnedNoteWindowAction(
            noteId: arguments['noteId'] as String,
            action: arguments['action'] as String,
          ),
        );
        return true;
      }
      if (call.method == 'noteWindowReady') {
        final noteId = arguments['noteId'] as String;
        _readyWindowIds.add(noteId);
        final note = _latestPinnedNotes[noteId];
        final window = _windows[noteId];
        if (note != null && window != null) {
          await window.invokeMethod<void>('updateNote', note.toJson());
          if (_pendingRevealWindowIds.containsKey(noteId)) {
            final forceAlwaysOnTop = _pendingRevealWindowIds.remove(noteId)!;
            await window.invokeMethod<void>(
              'revealWindow',
              forceAlwaysOnTop,
            );
          }
        } else if (window != null && _pendingCloseWindowIds.remove(noteId)) {
          _readyWindowIds.remove(noteId);
          _windows.remove(noteId);
          _pendingRevealWindowIds.remove(noteId);
          await window.invokeMethod<void>('closeWindow');
        } else if (window != null &&
            _pendingRevealWindowIds.containsKey(noteId)) {
          final forceAlwaysOnTop = _pendingRevealWindowIds.remove(noteId)!;
          await window.invokeMethod<void>('revealWindow', forceAlwaysOnTop);
        }
        return true;
      }
      throw MissingPluginException('Unsupported pinned-note message');
    });
  }

  static Future<void> initializeNoteWindow({
    required WindowController controller,
    required String noteId,
    required ValueChanged<NoteItem> onNoteUpdated,
  }) async {
    await controller.setWindowMethodHandler((call) async {
      if (call.method == 'updateNote') {
        final note = NoteItem.fromJson(
          Map<String, dynamic>.from(call.arguments as Map),
        );
        onNoteUpdated(note);
        await windowManager.setAlwaysOnTop(note.isAlwaysOnTop);
        if (note.isAlwaysOnTop) {
          // Reinforce: some WMs need the hint re-applied after property changes.
          await windowManager.show();
          await windowManager.setAlwaysOnTop(true);
        }
        return true;
      }
      if (call.method == 'closeWindow') {
        await windowManagerClose();
        return true;
      }
      if (call.method == 'revealWindow') {
        final forceAlwaysOnTop = call.arguments as bool? ?? false;
        if (await windowManager.isMinimized()) {
          await windowManager.restore();
        }
        await windowManager.show();
        await windowManager.focus();
        // Re-apply always-on-top AFTER show/focus to ensure the window manager
        // honours the hint. Some Linux WMs reset keep-above when a window is
        // hidden and then re-shown.
        if (forceAlwaysOnTop) {
          await windowManager.setAlwaysOnTop(true);
        }
        return true;
      }
      throw MissingPluginException('Unsupported pinned-note message');
    });
  }

  static Future<void> notifyWindowReady({
    required String parentWindowId,
    required String noteId,
  }) async {
    await WindowController.fromWindowId(parentWindowId)
        .invokeMethod<void>('noteWindowReady', {'noteId': noteId});
  }

  static Future<void> reveal(
    String noteId, {
    bool forceAlwaysOnTop = false,
  }) async {
    final window = _windows[noteId];
    if (window == null) return;
    if (!_readyWindowIds.contains(noteId)) {
      _pendingRevealWindowIds[noteId] = forceAlwaysOnTop;
      return;
    }
    await window.invokeMethod<void>('revealWindow', forceAlwaysOnTop);
  }

  static Future<void> windowManagerClose() async {
    await windowManager.setPreventClose(false);
    await windowManager.close();
  }

  static Future<void> sendAction({
    required String parentWindowId,
    required String noteId,
    required String action,
  }) async {
    await WindowController.fromWindowId(parentWindowId)
        .invokeMethod<void>('noteAction', {'noteId': noteId, 'action': action});
  }

  static Future<void> synchronize(List<NoteItem> notes) {
    final snapshot = notes
        .map((note) => NoteItem.fromJson(note.toJson()))
        .toList();
    final synchronization = _synchronizeQueue.then(
      (_) => _synchronize(snapshot),
    );
    _synchronizeQueue = synchronization.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {},
    );
    return synchronization;
  }

  static Future<void> _synchronize(List<NoteItem> notes) async {
    final primary = _primaryWindow;
    if (primary == null) {
      throw StateError('Pinned-note windows have not been initialized.');
    }

    final pinnedNotes = {
      for (final note in notes.where((note) => note.isPinned)) note.id: note,
    };
    _latestPinnedNotes
      ..clear()
      ..addAll(pinnedNotes);

    for (final noteId in _windows.keys.toList()) {
      if (pinnedNotes.containsKey(noteId)) continue;
      if (!_readyWindowIds.contains(noteId)) {
        _pendingCloseWindowIds.add(noteId);
        _pendingRevealWindowIds.remove(noteId);
        continue;
      }
      _pendingCloseWindowIds.remove(noteId);
      _pendingRevealWindowIds.remove(noteId);
      _readyWindowIds.remove(noteId);
      final window = _windows.remove(noteId)!;
      await window.invokeMethod<void>('closeWindow');
    }

    for (final note in pinnedNotes.values) {
      final existingWindow = _windows[note.id];
      if (existingWindow == null) {
        final window = await WindowController.create(
          WindowConfiguration(
            arguments: jsonEncode({
              'type': _windowType,
              'parentWindowId': primary.windowId,
              'note': note.toJson(),
              'alwaysOnTop': note.isAlwaysOnTop,
            }),
          ),
        );
        _windows[note.id] = window;
        if (_readyWindowIds.contains(note.id)) {
          await window.invokeMethod<void>('updateNote', note.toJson());
        }
      } else if (_readyWindowIds.contains(note.id)) {
        await existingWindow.invokeMethod<void>('updateNote', note.toJson());
      }
    }
  }
}
