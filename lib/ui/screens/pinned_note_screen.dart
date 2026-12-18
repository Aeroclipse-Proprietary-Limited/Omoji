// Omoji file: lib/ui/screens/pinned_note_screen.dart - Flutter user-interface implementation
import 'dart:async';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:omoji/models/note_item.dart';
import 'package:omoji/services/logger_service.dart';
import 'package:omoji/services/pinned_note_window_service.dart';
import 'package:window_manager/window_manager.dart';

class PinnedNoteApp extends StatelessWidget {
  const PinnedNoteApp({
    super.key,
    required this.note,
    required this.controller,
    required this.parentWindowId,
    required this.alwaysOnTop,
  });

  final NoteItem note;
  final WindowController controller;
  final String parentWindowId;
  final bool alwaysOnTop;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFE2B93B),
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: const Color(0xFFFFF3BE),
      ),
      home: PinnedNoteScreen(
        note: note,
        controller: controller,
        parentWindowId: parentWindowId,
        alwaysOnTop: alwaysOnTop,
      ),
    );
  }
}

class PinnedNoteScreen extends StatefulWidget {
  const PinnedNoteScreen({
    super.key,
    required this.note,
    required this.controller,
    required this.parentWindowId,
    required this.alwaysOnTop,
  });

  final NoteItem note;
  final WindowController controller;
  final String parentWindowId;
  final bool alwaysOnTop;

  @override
  State<PinnedNoteScreen> createState() => _PinnedNoteScreenState();
}

class _PinnedNoteScreenState extends State<PinnedNoteScreen> {
  late NoteItem _note = widget.note;
  String? _windowError;

  @override
  void initState() {
    super.initState();
    unawaited(_configureWindow());
  }

  Future<void> _configureWindow() async {
    try {
      await PinnedNoteWindowService.initializeNoteWindow(
        controller: widget.controller,
        noteId: _note.id,
        onNoteUpdated: (note) {
          if (!mounted) return;
          setState(() => _note = note);
          unawaited(windowManager.setTitle(_windowTitle(note)));
        },
      );
      await windowManager.waitUntilReadyToShow(
        WindowOptions(
          title: _windowTitle(_note),
          size: const Size(340, 300),
          minimumSize: const Size(280, 220),
          center: true,
          alwaysOnTop: widget.alwaysOnTop,
          skipTaskbar: true,
          titleBarStyle: TitleBarStyle.hidden,
          backgroundColor: const Color(0xFFFFF3BE),
        ),
        () async {
          await windowManager.setPreventClose(true);
          await windowManager.hide();
          await PinnedNoteWindowService.notifyWindowReady(
            parentWindowId: widget.parentWindowId,
            noteId: _note.id,
          );
          // Ensure always-on-top is applied after the window is fully realized.
          // Some Linux window managers ignore the hint if set before the window
          // is mapped, so we re-apply it here as a reinforcement.
          if (widget.alwaysOnTop) {
            await windowManager.setAlwaysOnTop(true);
          }
        },
      );
    } catch (error, stackTrace) {
      await LoggerService.error(
        'Could not configure pinned note window',
        error,
        stackTrace,
      );
      if (!mounted) return;
      setState(() => _windowError = error.toString());
      try {
        await PinnedNoteWindowService.notifyWindowReady(
          parentWindowId: widget.parentWindowId,
          noteId: _note.id,
        );
      } catch (showError, showStackTrace) {
        await LoggerService.error(
          'Could not show pinned note window after setup failed',
          showError,
          showStackTrace,
        );
      }
    }
  }

  String _windowTitle(NoteItem note) =>
      note.title.trim().isEmpty ? 'Omoji Sticky Note' : note.title.trim();

  Future<void> _sendAction(String action) async {
    try {
      await PinnedNoteWindowService.sendAction(
        parentWindowId: widget.parentWindowId,
        noteId: _note.id,
        action: action,
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not update pinned note: $error')),
      );
    }
  }

  Future<void> _confirmDelete() async {
    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete note?'),
        content: const Text('This note and its sticky window will be deleted.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (shouldDelete == true) await _sendAction('delete');
  }

  @override
  Widget build(BuildContext context) {
    if (_windowError != null) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Text(
              'Could not open this sticky note window.\n$_windowError',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xFFFFF8D8),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE7D98E)),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x22000000),
                  blurRadius: 12,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DragToMoveArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.push_pin_rounded,
                          size: 17,
                          color: Color(0xFF9A7410),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _windowTitle(_note),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFF493A10),
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Unpin note',
                          onPressed: () => _sendAction('unpin'),
                          icon: const Icon(Icons.push_pin_outlined, size: 18),
                        ),
                        IconButton(
                          tooltip: 'Delete note',
                          onPressed: _confirmDelete,
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            size: 18,
                            color: Colors.redAccent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const Divider(height: 1, color: Color(0xFFE7D98E)),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: SelectableText(
                      _note.content.isEmpty ? _note.title : _note.content,
                      style: const TextStyle(
                        color: Color(0xFF493A10),
                        fontSize: 14,
                        height: 1.5,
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
