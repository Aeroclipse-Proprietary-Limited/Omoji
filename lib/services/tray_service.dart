// Omoji file: lib/services/tray_service.dart - application service implementation
import 'dart:async';
import 'dart:io';

import 'package:omoji/models/note_item.dart';
import 'package:tray_manager/tray_manager.dart';

class _PinnedNoteMenuEntry {
  const _PinnedNoteMenuEntry({
    required this.parentItem,
    required this.menu,
    required this.actionItems,
  });

  final MenuItem parentItem;
  final Menu menu;
  final List<(MenuItem, ListenerId)> actionItems;
}

/// Owns Omoji's persistent tray icon and its small set of global actions.
class TrayService {
  static TrayIcon? _trayIcon;
  static MenuItem? _privateModeItem;
  static MenuItem? _chatItem;
  static Menu? _contextMenu;
  static Menu? _pinnedNotesMenu;
  static MenuItem? _pinnedNotesMenuItem;
  static bool _pinnedNotesMenuVisible = false;
  static bool _pinnedNotesRefreshScheduled = false;
  static final List<_PinnedNoteMenuEntry> _pinnedNoteMenuEntries = [];
  static List<NoteItem> _pinnedNotes = [];
  static bool _privateModeEnabled = false;
  static bool _superAgentsEnabled = false;
  static Future<void> Function()? _onShow;
  static void Function()? _onPrivateMode;
  static void Function()? _onChat;
  static void Function(String noteId)? _onRevealPinnedNote;
  static void Function(String noteId, bool enabled)?
  _onTogglePinnedNoteAlwaysOnTop;
  static Future<void> Function()? _onExit;

  static bool initialize({
    required Future<void> Function() onShow,
    required void Function() onPrivateMode,
    required void Function() onChat,
    void Function(String noteId)? onRevealPinnedNote,
    void Function(String noteId, bool enabled)? onTogglePinnedNoteAlwaysOnTop,
    required Future<void> Function() onExit,
    required bool privateModeEnabled,
    required bool superAgentsEnabled,
  }) {
    if (_trayIcon != null) return true;
    _onShow = onShow;
    _onPrivateMode = onPrivateMode;
    _onChat = onChat;
    _onRevealPinnedNote = onRevealPinnedNote;
    _onTogglePinnedNoteAlwaysOnTop = onTogglePinnedNoteAlwaysOnTop;
    _onExit = onExit;
    _privateModeEnabled = privateModeEnabled;
    _superAgentsEnabled = superAgentsEnabled;

    final tray = TrayIcon.create();
    final menu = Menu.create();
    if (tray == null || menu == null) return false;

    _trayIcon = tray;
    _contextMenu = menu;
    final pinnedNotesMenu = Menu.create();
    if (pinnedNotesMenu == null) return false;
    _pinnedNotesMenu = pinnedNotesMenu;
    _pinnedNotesMenuItem = _item('Pinned Notes', MenuItemType.submenu)
      ..submenu = pinnedNotesMenu;
    // Flutter URL-encodes spaces in bundled asset filenames on disk.
    tray.icon = ImageAsset.fromAsset('lib/assets/imgs/App%20logo%20(dark).png');
    tray.setTooltip('Omoji');
    // StatusNotifierItem panels expose a menu on ordinary clicks only when
    // the item advertises itself as a menu.
    tray.setContextMenuTrigger(ContextMenuTrigger.clicked);

    final exitItem = _item('Exit', MenuItemType.normal);
    exitItem.addListener((event) {
      if (event is MenuItemClickedEvent) _onExit?.call();
    });
    menu.addItem(exitItem);
    menu.addSeparator();

    final privateItem = _item('Enable Private Mode', MenuItemType.checkbox);
    _privateModeItem = privateItem;
    privateItem.state = _privateModeEnabled
        ? MenuItemState.checked
        : MenuItemState.unchecked;
    privateItem.addListener((event) {
      if (event is MenuItemClickedEvent) {
        _onPrivateMode?.call();
      }
    });
    menu.addItem(privateItem);

    final updateItem = _item('Check for updates', MenuItemType.normal);
    updateItem.addListener((event) {
      if (event is MenuItemClickedEvent) _openGitHubReleases();
    });
    menu.addItem(updateItem);

    final chatItem = _item('Chat', MenuItemType.normal);
    _chatItem = chatItem;
    chatItem.isEnabled = _superAgentsEnabled;
    chatItem.addListener((event) {
      if (event is MenuItemClickedEvent && _superAgentsEnabled) {
        _onChat?.call();
        _onShow?.call();
      }
    });
    menu.addItem(chatItem);

    tray.setContextMenu(menu);
    tray.setVisible(true);
    _refreshPinnedNotesMenu();
    return true;
  }

  static MenuItem _item(String label, MenuItemType type) =>
      MenuItem.createWithLabelAndType(label, type)!;

  static void updatePrivateMode(bool enabled) {
    _privateModeEnabled = enabled;
    final item = _privateModeItem;
    if (item != null) {
      item.state = enabled ? MenuItemState.checked : MenuItemState.unchecked;
    }
  }

  static void updateSuperAgents(bool enabled) {
    _superAgentsEnabled = enabled;
    _chatItem?.isEnabled = enabled;
  }

  static void updatePinnedNotes(List<NoteItem> notes) {
    _pinnedNotes = notes.where((note) => note.isPinned).toList();
    if (_pinnedNotesRefreshScheduled) return;
    _pinnedNotesRefreshScheduled = true;
    scheduleMicrotask(() {
      _pinnedNotesRefreshScheduled = false;
      _refreshPinnedNotesMenu();
    });
  }

  static void _refreshPinnedNotesMenu() {
    final contextMenu = _contextMenu;
    final notesMenu = _pinnedNotesMenu;
    final notesMenuItem = _pinnedNotesMenuItem;
    if (contextMenu == null || notesMenu == null || notesMenuItem == null) {
      return;
    }

    for (final entry in _pinnedNoteMenuEntries) {
      for (final (item, listener) in entry.actionItems) {
        item.removeListener(listener);
        entry.menu.removeItem(item);
        item.dispose();
      }
      notesMenu.removeItem(entry.parentItem);
      entry.parentItem.dispose();
      entry.menu.dispose();
    }
    _pinnedNoteMenuEntries.clear();

    for (final note in _pinnedNotes) {
      final label = note.title.trim().isEmpty ? 'Untitled note' : note.title;
      final noteMenu = Menu.create();
      if (noteMenu == null) {
        throw StateError('Could not create pinned-note tray menu.');
      }
      final noteMenuItem = _item(label, MenuItemType.submenu)
        ..submenu = noteMenu;
      final revealItem = _item('Reveal note', MenuItemType.normal);
      final revealListener = revealItem.addListener((event) {
        if (event is MenuItemClickedEvent) {
          _onRevealPinnedNote?.call(note.id);
        }
      });
      final alwaysOnTopItem = _item(
        '📌 Always on top',
        MenuItemType.checkbox,
      )..state = note.isAlwaysOnTop
          ? MenuItemState.checked
          : MenuItemState.unchecked;
      final alwaysOnTopListener = alwaysOnTopItem.addListener((event) {
        if (event is MenuItemClickedEvent) {
          _onTogglePinnedNoteAlwaysOnTop?.call(
            note.id,
            !note.isAlwaysOnTop,
          );
        }
      });
      noteMenu
        ..addItem(revealItem)
        ..addItem(alwaysOnTopItem);
      notesMenu.addItem(noteMenuItem);
      _pinnedNoteMenuEntries.add(
        _PinnedNoteMenuEntry(
          parentItem: noteMenuItem,
          menu: noteMenu,
          actionItems: [
            (revealItem, revealListener),
            (alwaysOnTopItem, alwaysOnTopListener),
          ],
        ),
      );
    }

    if (_pinnedNotes.isNotEmpty && !_pinnedNotesMenuVisible) {
      contextMenu.insertItem(2, notesMenuItem);
      _pinnedNotesMenuVisible = true;
    } else if (_pinnedNotes.isEmpty && _pinnedNotesMenuVisible) {
      contextMenu.removeItem(notesMenuItem);
      _pinnedNotesMenuVisible = false;
      _pinnedNotesRefreshScheduled = false;
    }
    _trayIcon?.setContextMenu(contextMenu);
  }

  static Future<void> _openGitHubReleases() async {
    const releasesUrl =
        'https://github.com/Aeroclipse-Proprietary-Limited/Omoji/releases';
    await _openUrl(releasesUrl);
  }

  static Future<void> _openUrl(String url) async {
    final command = Platform.isMacOS
        ? ('open', [url])
        : Platform.isWindows
        ? ('rundll32', ['url.dll,FileProtocolHandler', url])
        : ('xdg-open', [url]);
    try {
      await Process.run(command.$1, command.$2);
    } on ProcessException {
      // Keep the tray usable when a desktop browser opener is unavailable.
    }
  }

  static Future<void> dispose() async {
    final submenu = _pinnedNotesMenu;
    for (final entry in _pinnedNoteMenuEntries) {
      for (final (item, listener) in entry.actionItems) {
        item.removeListener(listener);
        entry.menu.removeItem(item);
        item.dispose();
      }
      submenu?.removeItem(entry.parentItem);
      entry.parentItem.dispose();
      entry.menu.dispose();
    }
    _pinnedNoteMenuEntries.clear();
    _trayIcon?.dispose();
    _trayIcon = null;
    _contextMenu?.dispose();
    _contextMenu = null;
    _pinnedNotesMenuItem?.dispose();
    _pinnedNotesMenuItem = null;
    _pinnedNotesMenu?.dispose();
    _pinnedNotesMenu = null;
    _privateModeItem = null;
    _chatItem = null;
    _pinnedNotesMenuVisible = false;
    _pinnedNotes = [];
    _onRevealPinnedNote = null;
    _onTogglePinnedNoteAlwaysOnTop = null;
  }
}
