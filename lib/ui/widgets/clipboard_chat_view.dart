// Omoji file: lib/ui/widgets/clipboard_chat_view.dart - Flutter user-interface implementation
import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:omoji/cloud/chat/chat_api_service.dart';
import 'package:omoji/cloud/api/cloud_chat_endpoint.dart';
import 'package:omoji/ai/local/omoji_native_chat_endpoint.dart';
import 'package:omoji/configurations/build_config.dart';
import 'package:omoji/models/chat_message.dart';
import 'package:omoji/configurations/app_settings.dart';
import 'package:omoji/ui/widgets/full_version_prompt.dart';

class ClipboardChatView extends StatefulWidget {
  final String initialPrompt;
  final List<ChatMessage> messages;
  final VoidCallback onBack;
  final VoidCallback onExport;
  final Future<void> Function()? onOpenSettings;
  final ChatApiService? initialChatApi;
  final ValueChanged<String>? onDraftChanged;
  final Rect? inputTransitionStartRect;
  final Duration inputTransitionDuration;
  final GlobalKey? composerKey;
  final bool animationsEnabled;
  final ValueChanged<bool> onAttachmentPickerChanged;
  final VoidCallback onPurchaseLicense;

  const ClipboardChatView({
    super.key,
    required this.initialPrompt,
    required this.messages,
    required this.onBack,
    required this.onExport,
    this.onOpenSettings,
    this.initialChatApi,
    this.onDraftChanged,
    this.inputTransitionStartRect,
    this.inputTransitionDuration = const Duration(milliseconds: 620),
    this.composerKey,
    this.animationsEnabled = true,
    required this.onAttachmentPickerChanged,
    required this.onPurchaseLicense,
  });

  @override
  State<ClipboardChatView> createState() => _ClipboardChatViewState();
}

class _ClipboardChatViewState extends State<ClipboardChatView>
    with SingleTickerProviderStateMixin {
  static const _messageDoubleTapTimeout = Duration(milliseconds: 300);

  late final TextEditingController _promptController;
  late final FocusNode _promptFocusNode;
  late final AnimationController _inputTransitionController;
  late final GlobalKey _composerKey;
  Offset _inputTransitionStartOffset = Offset.zero;
  double _inputTransitionStartScaleX = 1;
  double _inputTransitionStartScaleY = 1;
  final List<QuantumAttachment> _attachments = [];
  bool _isAttachmentMenuHovered = false;
  Timer? _messageTapTimer;
  int? _pendingMessageTapIndex;
  int? _editingMessageIndex;
  String? _draftBeforeEditingMessage;
  List<ChatMessage>? _alternateConversation;

  late ChatApiService _chatApi;
  bool _isSending = false;
  int _sessionGeneration = 0;

  @override
  void initState() {
    super.initState();
    _promptController = TextEditingController(text: widget.initialPrompt);
    _promptFocusNode = FocusNode(onKeyEvent: _handlePromptKeyEvent);
    _composerKey = widget.composerKey ?? GlobalKey();
    _inputTransitionController = AnimationController(
      vsync: this,
      duration: widget.inputTransitionDuration,
    );
    if (widget.inputTransitionStartRect != null && widget.animationsEnabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _animateComposerFromSearchField();
      });
    } else {
      _inputTransitionController.value = 1;
    }
    _chatApi = widget.initialChatApi ?? ChatApiService.unconfigured();
    if (widget.initialChatApi == null) _loadChatApi();
  }

  @override
  void didUpdateWidget(covariant ClipboardChatView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.inputTransitionDuration != widget.inputTransitionDuration) {
      _inputTransitionController.duration = widget.inputTransitionDuration;
    }
    if (oldWidget.animationsEnabled && !widget.animationsEnabled) {
      _inputTransitionController
        ..stop()
        ..value = 1;
      _inputTransitionStartOffset = Offset.zero;
      _inputTransitionStartScaleX = 1;
      _inputTransitionStartScaleY = 1;
    }
  }

  Future<void> _loadChatApi() async {
    final chatApi = await ChatApiService.load();
    if (!mounted) return;
    setState(() {
      _chatApi = chatApi;
    });
  }

  Future<void> _selectModel(String selection) async {
    if (selection != 'local' && !_chatApi.superAgentsEnabled) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Enable Super Agents and add an API key in Settings to use cloud models.',
          ),
          action: widget.onOpenSettings == null
              ? null
              : SnackBarAction(
                  label: 'Settings',
                  onPressed: () => _openSettings(),
                ),
        ),
      );
      return;
    }

    Map<String, String>? apiKeys;
    String? legacyKeyProvider;
    if (selection != 'local') {
      final settings = await AppSettings.loadSettings();
      final storedKeys = settings['superAgentApiKeys'];
      apiKeys = {};
      if (storedKeys is Map) {
        for (final entry in storedKeys.entries) {
          if (entry.key is String && entry.value is String) {
            apiKeys[entry.key as String] = entry.value as String;
          }
        }
      }
      legacyKeyProvider =
          settings['superAgentApiKeyProvider'] as String? ??
          settings['superAgentCloudProvider'] as String? ??
          'OpenAI';
      final legacyKey = settings['superAgentApiKey'] as String? ?? '';
      if (legacyKey.isNotEmpty && !apiKeys.containsKey(legacyKeyProvider)) {
        apiKeys[legacyKeyProvider] = legacyKey;
      }
    }

    await AppSettings.saveSettings(
      superAgentModelType: selection == 'local' ? 'local' : 'cloud',
      superAgentCloudProvider: selection == 'local' ? null : selection,
      superAgentApiKeys: apiKeys,
      superAgentApiKeyProvider: legacyKeyProvider,
    );
    await _loadChatApi();
  }

  Future<void> _openSettings() async {
    final openSettings = widget.onOpenSettings;
    if (openSettings == null) return;
    await openSettings();
    await _loadChatApi();
  }

  KeyEventResult _handlePromptKeyEvent(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent ||
        (event.logicalKey != LogicalKeyboardKey.enter &&
            event.logicalKey != LogicalKeyboardKey.numpadEnter)) {
      return KeyEventResult.ignored;
    }

    if (HardwareKeyboard.instance.isShiftPressed) {
      _insertPromptNewline();
    } else {
      unawaited(_sendMessage());
    }
    return KeyEventResult.handled;
  }

  void _insertPromptNewline() {
    final value = _promptController.value;
    final selection = value.selection.isValid
        ? value.selection
        : TextSelection.collapsed(offset: value.text.length);
    final start = selection.start;
    final text = value.text.replaceRange(start, selection.end, '\n');
    _promptController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: start + 1),
    );
  }

  @override
  void dispose() {
    _messageTapTimer?.cancel();
    _inputTransitionController.dispose();
    _promptController.dispose();
    _promptFocusNode.dispose();
    super.dispose();
  }

  void _animateComposerFromSearchField() {
    if (!mounted) return;
    final renderObject = _composerKey.currentContext?.findRenderObject();
    final sourceRect = widget.inputTransitionStartRect;
    if (renderObject is! RenderBox ||
        !renderObject.hasSize ||
        sourceRect == null) {
      _inputTransitionController.value = 1;
      return;
    }

    final targetOrigin = renderObject.localToGlobal(Offset.zero);
    _inputTransitionStartOffset = sourceRect.topLeft - targetOrigin;
    _inputTransitionStartScaleX = sourceRect.width / renderObject.size.width;
    _inputTransitionStartScaleY = sourceRect.height / renderObject.size.height;
    setState(() {});
    _inputTransitionController.forward();
  }

  Widget _buildInputTransition(Widget child) {
    if (widget.inputTransitionStartRect == null || !widget.animationsEnabled) {
      return child;
    }

    return AnimatedBuilder(
      animation: _inputTransitionController,
      child: child,
      builder: (context, child) {
        final progress = Curves.easeInOutCubic.transform(
          _inputTransitionController.value,
        );
        final offset = Offset.lerp(
          _inputTransitionStartOffset,
          Offset.zero,
          progress,
        )!;
        final scaleX =
            _inputTransitionStartScaleX +
            (1 - _inputTransitionStartScaleX) * progress;
        final scaleY =
            _inputTransitionStartScaleY +
            (1 - _inputTransitionStartScaleY) * progress;
        return Transform.translate(
          offset: offset,
          child: Transform.scale(
            scaleX: scaleX,
            scaleY: scaleY,
            alignment: Alignment.topLeft,
            child: child,
          ),
        );
      },
    );
  }

  Future<void> _pickFile() async {
    if (!isDeveloperBuild) {
      final wantsLicense = await showFullVersionPrompt(
        context,
        feature: 'File attachments',
      );
      if (wantsLicense && mounted) widget.onPurchaseLicense();
      return;
    }
    widget.onAttachmentPickerChanged(true);
    try {
      final file = await openFile();
      if (file == null || !mounted) return;
      setState(() {
        _attachments.add(
          QuantumAttachment(
            path: file.path,
            name: file.name,
            type: QuantumAttachmentType.file,
          ),
        );
      });
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not attach file: $error')),
        );
      }
    } finally {
      widget.onAttachmentPickerChanged(false);
    }
  }

  void _showUnavailableAttachment(String kind) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$kind attachments are not integrated yet.')),
    );
  }

  Future<void> _sendMessage() async {
    if (_isSending) return;
    final prompt = _promptController.text.trim();
    if (prompt.isEmpty) return;

    final editingIndex = _editingMessageIndex;
    if (editingIndex != null &&
        (editingIndex >= widget.messages.length ||
            widget.messages[editingIndex].role != ChatRole.user)) {
      _cancelMessageEdit();
      _showMessageActionFeedback(
        'That message is no longer available to edit.',
      );
      return;
    }

    final issue = _chatApi.validateRequest(
      hasAttachments: _attachments.isNotEmpty,
    );
    if (issue == ChatApiValidationIssue.missingApiKey ||
        issue == ChatApiValidationIssue.geminiCooldown) {
      _appendOmojiReply(prompt, _chatApi.validationMessage(issue!));
      return;
    }
    if (issue == ChatApiValidationIssue.cloudAttachmentsUnsupported ||
        issue == ChatApiValidationIssue.unsupportedCloudProvider) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_chatApi.validationMessage(issue!))),
      );
      return;
    }
    if (issue == ChatApiValidationIssue.nativeEndpointUnavailable) return;

    final attachments = List<QuantumAttachment>.unmodifiable(_attachments);
    final requestSession = _sessionGeneration;
    setState(() {
      if (editingIndex == null) {
        widget.messages.add(ChatMessage(role: ChatRole.user, text: prompt));
      } else {
        _applyEditedMessage(editingIndex, prompt);
      }
      _promptController.clear();
      _attachments.clear();
      _editingMessageIndex = null;
      _draftBeforeEditingMessage = null;
      _isSending = true;
    });
    widget.onDraftChanged?.call('');

    try {
      final reply = await _chatApi.sendMessage(
        prompt: prompt,
        messages: widget.messages,
        attachments: attachments,
      );
      if (!mounted || requestSession != _sessionGeneration) return;
      setState(() {
        widget.messages.add(ChatMessage(role: ChatRole.assistant, text: reply));
        _isSending = false;
      });
    } catch (error) {
      if (!mounted || requestSession != _sessionGeneration) return;
      if (_chatApi.shouldStartGeminiCooldown(error)) {
        await _chatApi.startGeminiCooldown();
        if (!mounted) return;
      }
      setState(() {
        widget.messages.add(
          ChatMessage(
            role: ChatRole.assistant,
            text: _chatApi.friendlyError(error),
          ),
        );
        _isSending = false;
      });
    }
  }

  void _appendOmojiReply(String prompt, String text) {
    final editingIndex = _editingMessageIndex;
    setState(() {
      if (editingIndex == null) {
        widget.messages.add(ChatMessage(role: ChatRole.user, text: prompt));
      } else {
        _applyEditedMessage(editingIndex, prompt);
      }
      widget.messages.add(ChatMessage(role: ChatRole.assistant, text: text));
      _promptController.clear();
      _editingMessageIndex = null;
      _draftBeforeEditingMessage = null;
    });
    widget.onDraftChanged?.call('');
  }

  void _handleMessageTap(int index) {
    if (index >= widget.messages.length) return;

    if (_pendingMessageTapIndex == index) {
      _messageTapTimer?.cancel();
      _messageTapTimer = null;
      _pendingMessageTapIndex = null;
      final message = widget.messages[index];
      if (message.role == ChatRole.user && !_isSending) {
        _editMessage(index);
      } else {
        unawaited(_copyMessage(message));
      }
      return;
    }

    final previousIndex = _pendingMessageTapIndex;
    _messageTapTimer?.cancel();
    if (previousIndex != null && previousIndex < widget.messages.length) {
      unawaited(_copyMessage(widget.messages[previousIndex]));
    }

    _pendingMessageTapIndex = index;
    _messageTapTimer = Timer(_messageDoubleTapTimeout, () {
      final pendingIndex = _pendingMessageTapIndex;
      _pendingMessageTapIndex = null;
      _messageTapTimer = null;
      if (mounted &&
          pendingIndex != null &&
          pendingIndex < widget.messages.length) {
        unawaited(_copyMessage(widget.messages[pendingIndex]));
      }
    });
  }

  Future<void> _copyMessage(ChatMessage message) async {
    try {
      await Clipboard.setData(ClipboardData(text: message.text));
      if (!mounted) return;
      _showMessageActionFeedback('Message copied.');
    } on PlatformException catch (error) {
      _showMessageActionFeedback('Could not copy message: $error');
    } on MissingPluginException catch (error) {
      _showMessageActionFeedback('Could not copy message: $error');
    }
  }

  void _showMessageActionFeedback(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 1)),
      );
  }

  Future<void> _showMessageMenu(int index, Offset globalPosition) async {
    if (index >= widget.messages.length) return;
    _messageTapTimer?.cancel();
    _messageTapTimer = null;
    _pendingMessageTapIndex = null;

    final isUserMessage = widget.messages[index].role == ChatRole.user;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final menuPosition = RelativeRect.fromLTRB(
      globalPosition.dx,
      globalPosition.dy,
      overlay.size.width - globalPosition.dx,
      overlay.size.height - globalPosition.dy,
    );
    final action = await showMenu<String>(
      context: context,
      position: menuPosition,
      items: [
        const PopupMenuItem(value: 'copy', child: Text('Copy')),
        if (isUserMessage && !_isSending && _editingMessageIndex == null)
          const PopupMenuItem(value: 'edit', child: Text('Edit')),
      ],
    );
    if (!mounted || action == null || index >= widget.messages.length) return;
    if (action == 'copy') {
      await _copyMessage(widget.messages[index]);
    } else if (action == 'edit') {
      _editMessage(index);
    }
  }

  void _editMessage(int index) {
    if (_isSending ||
        _editingMessageIndex != null ||
        index >= widget.messages.length ||
        widget.messages[index].role != ChatRole.user) {
      return;
    }
    final text = widget.messages[index].text;
    _draftBeforeEditingMessage = _promptController.text;
    setState(() {
      _editingMessageIndex = index;
      _promptController.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    });
    widget.onDraftChanged?.call(text);
    _promptFocusNode.requestFocus();
  }

  void _cancelMessageEdit() {
    final draft = _draftBeforeEditingMessage ?? '';
    setState(() {
      _editingMessageIndex = null;
      _draftBeforeEditingMessage = null;
      _promptController.value = TextEditingValue(
        text: draft,
        selection: TextSelection.collapsed(offset: draft.length),
      );
    });
    widget.onDraftChanged?.call(draft);
  }

  void _applyEditedMessage(int index, String text) {
    _alternateConversation = List<ChatMessage>.of(widget.messages);
    widget.messages[index] = ChatMessage(role: ChatRole.user, text: text);
    widget.messages.removeRange(index + 1, widget.messages.length);
    _editingMessageIndex = null;
    _draftBeforeEditingMessage = null;
  }

  void _toggleConversationVersion() {
    final alternateConversation = _alternateConversation;
    if (alternateConversation == null ||
        _isSending ||
        _editingMessageIndex != null) {
      return;
    }

    _messageTapTimer?.cancel();
    _messageTapTimer = null;
    _pendingMessageTapIndex = null;
    final currentConversation = List<ChatMessage>.of(widget.messages);
    setState(() {
      widget.messages
        ..clear()
        ..addAll(alternateConversation);
      _alternateConversation = currentConversation;
    });
    _showMessageActionFeedback('Switched conversation version.');
  }

  void _startNewSession() {
    _sessionGeneration++;
    _messageTapTimer?.cancel();
    _messageTapTimer = null;
    _pendingMessageTapIndex = null;
    setState(() {
      widget.messages.clear();
      _attachments.clear();
      _promptController.clear();
      _editingMessageIndex = null;
      _draftBeforeEditingMessage = null;
      _alternateConversation = null;
      _isSending = false;
    });
    widget.onDraftChanged?.call('');
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? Colors.white : Colors.black87;
    final accentColor = Theme.of(context).colorScheme.primary;

    return Column(
      children: [
        Row(
          children: [
            IconButton(
              onPressed: widget.onBack,
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Chat with Omoji',
                    style: TextStyle(
                      color: textColor,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Select AI model',
                    enabled: !_isSending,
                    padding: EdgeInsets.zero,
                    onSelected: _selectModel,
                    itemBuilder: (context) => [
                      CheckedPopupMenuItem(
                        value: 'local',
                        checked: _chatApi.modelType != 'cloud',
                        enabled: _chatApi.nativeEndpointAvailable,
                        child: Text(
                          _chatApi.nativeEndpointAvailable
                              ? 'Local Omoji'
                              : 'Local Omoji (not available yet)',
                        ),
                      ),
                      for (final provider
                          in CloudChatEndpointRegistry.supportedProviders)
                        CheckedPopupMenuItem(
                          value: provider,
                          checked:
                              _chatApi.modelType == 'cloud' &&
                              _chatApi.cloudProvider == provider,
                          child: Text(_chatApi.modelLabelForProvider(provider)),
                        ),
                    ],
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 210),
                          child: Text(
                            _chatApi.selectedModelName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: accentColor, fontSize: 11),
                          ),
                        ),
                        Icon(
                          Icons.arrow_drop_down_rounded,
                          color: accentColor,
                          size: 18,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (_alternateConversation != null)
              IconButton(
                tooltip: 'Switch conversation version',
                onPressed: _isSending || _editingMessageIndex != null
                    ? null
                    : _toggleConversationVersion,
                icon: const Icon(Icons.swap_horiz_rounded),
              ),
            IconButton(
              onPressed: _startNewSession,
              icon: const Icon(Icons.add_comment_outlined),
            ),
            IconButton(
              tooltip: 'Export chat as text',
              onPressed: widget.messages.isEmpty ? null : widget.onExport,
              icon: const Icon(Icons.save_alt_rounded),
            ),
          ],
        ),
        Expanded(
          child: widget.messages.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.chat_bubble_outline_rounded,
                          size: 34,
                          color: accentColor.withValues(alpha: 0.8),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Your chat is temporary',
                          style: TextStyle(
                            color: textColor,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Chats are not saved automatically. Export a chat '
                          'as a text file if you want to keep it.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: textColor.withValues(alpha: 0.65),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: widget.messages.length + (_isSending ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (_isSending && index == widget.messages.length) {
                      return Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.06)
                                : Colors.black.withValues(alpha: 0.05),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 13,
                                height: 13,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: textColor.withValues(alpha: 0.7),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Omoji is thinking…',
                                style: TextStyle(
                                  color: textColor,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    final message = widget.messages[index];
                    final isUser = message.role == ChatRole.user;
                    return Align(
                      alignment: isUser
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _handleMessageTap(index),
                          onLongPressStart: (details) => unawaited(
                            _showMessageMenu(index, details.globalPosition),
                          ),
                          onSecondaryTapDown: (details) => unawaited(
                            _showMessageMenu(index, details.globalPosition),
                          ),
                          child: Container(
                            constraints: const BoxConstraints(maxWidth: 300),
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: isUser
                                  ? accentColor.withValues(alpha: 0.18)
                                  : (isDark
                                        ? Colors.white.withValues(alpha: 0.06)
                                        : Colors.black.withValues(alpha: 0.05)),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              message.text,
                              style: TextStyle(color: textColor, fontSize: 13),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
        Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Colors.amber.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.info_outline_rounded,
                size: 16,
                color: Colors.amber,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _chatApi.superAgentsEnabled
                      ? (_chatApi.modelType == 'cloud'
                            ? 'Cloud chat uses ${_chatApi.providerDisplayName}. Messages are sent to that provider.'
                            : 'Local Omoji chat is selected.')
                      : (_chatApi.nativeEndpointAvailable
                            ? 'Chat is processed locally and is not saved automatically.'
                            : 'Quantum Network model integration is pending. Prompts and attachments are not sent or stored.'),
                  style: TextStyle(
                    color: textColor.withValues(alpha: 0.8),
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (_editingMessageIndex != null)
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.only(left: 10),
            decoration: BoxDecoration(
              color: accentColor.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                const Icon(Icons.edit_outlined, size: 15),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Editing sent message; sending reroutes the conversation.',
                    style: TextStyle(fontSize: 11),
                  ),
                ),
                IconButton(
                  tooltip: 'Cancel edit',
                  visualDensity: VisualDensity.compact,
                  onPressed: _cancelMessageEdit,
                  icon: const Icon(Icons.close_rounded, size: 16),
                ),
              ],
            ),
          ),
        if (_attachments.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (var index = 0; index < _attachments.length; index++)
                    InputChip(
                      avatar: Icon(
                        _attachments[index].type == QuantumAttachmentType.image
                            ? Icons.image_outlined
                            : Icons.attach_file_rounded,
                        size: 15,
                      ),
                      label: Text(
                        _attachments[index].name,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onDeleted: () {
                        setState(() => _attachments.removeAt(index));
                      },
                    ),
                ],
              ),
            ),
          ),
        _buildInputTransition(
          Row(
            key: _composerKey,
            children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.05)
                        : Colors.black.withValues(alpha: 0.04),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      MouseRegion(
                        onEnter: (_) =>
                            setState(() => _isAttachmentMenuHovered = true),
                        onExit: (_) =>
                            setState(() => _isAttachmentMenuHovered = false),
                        child: AnimatedSize(
                          duration: const Duration(milliseconds: 180),
                          curve: Curves.easeOut,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: isDeveloperBuild
                                    ? 'Attach file'
                                    : 'Purchase a license to attach files',
                                icon: const Icon(Icons.attach_file_rounded),
                                onPressed: _pickFile,
                              ),
                              if (_isAttachmentMenuHovered) ...[
                                IconButton(
                                  tooltip: 'Attach photo (not available yet)',
                                  onPressed: () =>
                                      _showUnavailableAttachment('Camera'),
                                  icon: const Icon(Icons.camera_alt_outlined),
                                ),
                                IconButton(
                                  tooltip: 'Record audio (not available yet)',
                                  onPressed: () =>
                                      _showUnavailableAttachment('Audio'),
                                  icon: const Icon(Icons.mic_none_rounded),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      Expanded(
                        child: TextField(
                          controller: _promptController,
                          focusNode: _promptFocusNode,
                          autofocus: true,
                          minLines: 1,
                          maxLines: 3,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => unawaited(_sendMessage()),
                          onChanged: (value) {
                            setState(() {});
                            widget.onDraftChanged?.call(value);
                          },
                          style: TextStyle(color: textColor, fontSize: 13),
                          decoration: const InputDecoration(
                            hintText: 'Ask Omoji...',
                            isDense: true,
                            border: InputBorder.none,
                            contentPadding: EdgeInsets.symmetric(vertical: 14),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed:
                    !_isSending &&
                        _promptController.text.trim().isNotEmpty &&
                        (_chatApi.isCloud || _chatApi.nativeEndpointAvailable)
                    ? _sendMessage
                    : null,
                icon: const Icon(Icons.send_rounded, size: 18),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
