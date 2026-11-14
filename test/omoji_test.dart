import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:omoji/cloud/chat/chat_api_service.dart';
import 'package:omoji/cloud/api/cloud_chat_endpoint.dart';
import 'package:omoji/models/chat_message.dart';
import 'package:omoji/models/clipboard_item.dart';
import 'package:omoji/models/todo_item.dart';
import 'package:omoji/configurations/build_config.dart';
import 'package:omoji/services/update_check_service.dart';
import 'package:omoji/ui/widgets/clipboard_chat_view.dart';
import 'package:omoji/ui/widgets/clipboard_view.dart';
import 'package:omoji/ui/widgets/full_version_prompt.dart';
import 'package:omoji/ui/widgets/tab_switcher.dart';
import 'package:omoji/ui/widgets/top_bar.dart';

void main() {
  group('Cloud model endpoints', () {
    test('routes Xiaomi to ZenMux with the selected MiMo model', () {
      final service = ChatApiService.fromSettings({
        'superAgentsEnabled': true,
        'superAgentModelType': 'cloud',
        'superAgentCloudProvider': 'Xiaomi',
        'superAgentApiKey': 'test-key',
      });
      final endpoint = CloudChatEndpointRegistry.create(
        'Xiaomi',
      ) as OpenAiCompatibleChatEndpoint;

      expect(service.providerDisplayName, 'Xiaomi MiMo via ZenMux');
      expect(service.validateRequest(hasAttachments: false), isNull);
      expect(
        endpoint.endpoint,
        Uri.https('zenmux.ai', '/api/v1/chat/completions'),
      );
      expect(endpoint.model, 'xiaomi/mimo-v2.6-flash');
    });

    test('uses the API key saved for the selected provider only', () {
      final service = ChatApiService.fromSettings({
        'superAgentsEnabled': true,
        'superAgentModelType': 'cloud',
        'superAgentCloudProvider': 'Xiaomi',
        'superAgentApiKeys': {'Xiaomi': 'xiaomi-key', 'Gemini': 'gemini-key'},
      });

      expect(service.validateRequest(hasAttachments: false), isNull);
      expect(service.selectedModelName, 'Xiaomi MiMo via ZenMux');

      final missingRequestyKey = ChatApiService.fromSettings({
        'superAgentsEnabled': true,
        'superAgentModelType': 'cloud',
        'superAgentCloudProvider': 'Requesty',
        'superAgentApiKeys': {'Xiaomi': 'xiaomi-key'},
      });
      expect(
        missingRequestyKey.validateRequest(hasAttachments: false),
        ChatApiValidationIssue.missingApiKey,
      );
    });

    test('keeps a legacy API key with its previously selected provider', () {
      final service = ChatApiService.fromSettings({
        'superAgentsEnabled': true,
        'superAgentModelType': 'cloud',
        'superAgentCloudProvider': 'Xiaomi',
        'superAgentApiKey': 'legacy-xiaomi-key',
        'superAgentApiKeyProvider': 'Xiaomi',
      });

      expect(service.validateRequest(hasAttachments: false), isNull);

      final switchedProvider = ChatApiService.fromSettings({
        'superAgentsEnabled': true,
        'superAgentModelType': 'cloud',
        'superAgentCloudProvider': 'Requesty',
        'superAgentApiKey': 'legacy-xiaomi-key',
        'superAgentApiKeyProvider': 'Xiaomi',
      });
      expect(
        switchedProvider.validateRequest(hasAttachments: false),
        ChatApiValidationIssue.missingApiKey,
      );
    });

    test(
      'OpenAI-compatible endpoint sends chat history and parses the reply',
      () async {
        late Uri requestedEndpoint;
        late String requestedApiKey;
        late Map<String, Object?> requestedBody;
        final endpoint = OpenAiCompatibleChatEndpoint(
          endpoint: Uri.https('zenmux.ai', '/api/v1/chat/completions'),
          model: 'xiaomi/mimo-v2.6-flash',
          displayName: 'Xiaomi MiMo via ZenMux',
          jsonPoster:
              ({
                required endpoint,
                required apiKey,
                required providerName,
                required body,
                apiKeyHeader,
              }) async {
                requestedEndpoint = endpoint;
                requestedApiKey = apiKey;
                requestedBody = body;
                return {
                  'choices': [
                    {
                      'message': {'content': 'Hi there'},
                    },
                  ],
                };
              },
        );

        final reply = await endpoint.send(
          apiKey: 'test-key',
          messages: const [ChatMessage(role: ChatRole.user, text: 'Hello')],
        );

        expect(
          requestedEndpoint,
          Uri.https('zenmux.ai', '/api/v1/chat/completions'),
        );
        expect(requestedApiKey, 'test-key');
        expect(requestedBody['model'], 'xiaomi/mimo-v2.6-flash');
        expect(requestedBody['messages'], [
          {'role': 'user', 'content': 'Hello'},
        ]);
        expect(requestedBody['stream'], isFalse);
        expect(reply, 'Hi there');
      },
    );

    test(
      'formats Google model-name errors without exposing raw API details',
      () {
        final service = ChatApiService.fromSettings({
          'superAgentsEnabled': true,
          'superAgentModelType': 'cloud',
          'superAgentCloudProvider': 'Gemini',
          'superAgentApiKeys': {'Gemini': 'test-key'},
        });

        final message = service.friendlyError(
          HttpException(
            'Google AI Studio: * GenerateContentRequest.model: '
            'unexpected model name format',
          ),
        );

        expect(
          message,
          'Google AI Studio couldn’t use the configured model. '
          'Please try a different provider in Settings.',
        );
        expect(message, isNot(contains('GenerateContentRequest.model')));
      },
    );
  });

  group('Chat screen and clipboard entry', () {
    testWidgets('Enter sends the current prompt', (tester) async {
      final messages = <ChatMessage>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 700,
              child: ClipboardChatView(
                initialPrompt: '',
                messages: messages,
                onBack: () {},
                onExport: () {},
                onAttachmentPickerChanged: (_) {},
                onPurchaseLicense: () {},
                initialChatApi: ChatApiService.fromSettings({
                  'superAgentsEnabled': true,
                  'superAgentModelType': 'cloud',
                  'superAgentCloudProvider': 'Gemini',
                }),
              ),
            ),
          ),
        ),
      );

      await tester.enterText(find.byType(TextField), 'Hello Omoji');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(messages, hasLength(2));
      expect(messages.first.text, 'Hello Omoji');
      expect(messages.last.text, contains('no API key saved'));
    });

    testWidgets('Shift+Enter inserts a newline instead of sending', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 700,
              child: ClipboardChatView(
                initialPrompt: '',
                messages: <ChatMessage>[],
                onBack: () {},
                onExport: () {},
                onAttachmentPickerChanged: (_) {},
                onPurchaseLicense: () {},
                initialChatApi: ChatApiService.fromSettings({
                  'superAgentsEnabled': true,
                  'superAgentModelType': 'cloud',
                  'superAgentCloudProvider': 'Gemini',
                }),
              ),
            ),
          ),
        ),
      );

      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();

      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Hello\n',
      );
    });

    testWidgets('offers local and configured cloud models in chat', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 700,
              child: ClipboardChatView(
                initialPrompt: '',
                messages: const [],
                onBack: () {},
                onExport: () {},
                onAttachmentPickerChanged: (_) {},
                onPurchaseLicense: () {},
              ),
            ),
          ),
        ),
      );

      expect(find.byTooltip('Manage AI APIs in Settings'), findsNothing);
      await tester.tap(find.byTooltip('Select AI model'));
      await tester.pumpAndSettle();

      expect(find.text('Local Omoji'), findsOneWidget);
      expect(find.text('Local Omoji (not available yet)'), findsOneWidget);
      expect(find.text('Google AI Studio'), findsOneWidget);
      expect(find.text('DeepSeek Chat'), findsOneWidget);
      expect(find.text('Requesty (google studio)'), findsOneWidget);
      expect(find.text('Xiaomi MiMo via ZenMux'), findsOneWidget);
    });

    testWidgets('single-click copies a received message', (tester) async {
      final platformCalls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          platformCalls.add(call);
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 700,
              child: ClipboardChatView(
                initialPrompt: '',
                messages: const [
                  ChatMessage(role: ChatRole.assistant, text: 'Received reply'),
                ],
                onBack: () {},
                onExport: () {},
                onAttachmentPickerChanged: (_) {},
                onPurchaseLicense: () {},
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Received reply'));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();

      final clipboardCall = platformCalls.singleWhere(
        (call) => call.method == 'Clipboard.setData',
      );
      expect((clipboardCall.arguments as Map)['text'], 'Received reply');
      expect(find.text('Message copied.'), findsOneWidget);
    });

    testWidgets('long-press menu offers actions appropriate to each message', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 700,
              child: ClipboardChatView(
                initialPrompt: '',
                messages: const [
                  ChatMessage(role: ChatRole.user, text: 'Sent prompt'),
                  ChatMessage(role: ChatRole.assistant, text: 'Received reply'),
                ],
                onBack: () {},
                onExport: () {},
                onAttachmentPickerChanged: (_) {},
                onPurchaseLicense: () {},
              ),
            ),
          ),
        ),
      );

      await tester.longPress(find.text('Received reply'));
      await tester.pumpAndSettle();
      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Edit'), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Sent prompt'));
      await tester.pumpAndSettle();
      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Edit'), findsOneWidget);
    });

    testWidgets(
      'double-click edit reroutes and toggles the previous conversation',
      (tester) async {
        final messages = <ChatMessage>[
          const ChatMessage(role: ChatRole.user, text: 'Original request'),
          const ChatMessage(role: ChatRole.assistant, text: 'Original answer'),
          const ChatMessage(role: ChatRole.user, text: 'Later request'),
          const ChatMessage(role: ChatRole.assistant, text: 'Later answer'),
        ];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                height: 700,
                child: ClipboardChatView(
                  initialPrompt: '',
                  messages: messages,
                  onBack: () {},
                  onExport: () {},
                  onAttachmentPickerChanged: (_) {},
                  onPurchaseLicense: () {},
                  initialChatApi: ChatApiService.fromSettings({
                    'superAgentsEnabled': true,
                    'superAgentModelType': 'cloud',
                    'superAgentCloudProvider': 'Gemini',
                  }),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Original request'));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(find.text('Original request'));
        await tester.pump();

        expect(
          find.text('Editing sent message; sending reroutes the conversation.'),
          findsOneWidget,
        );
        expect(
          tester.widget<TextField>(find.byType(TextField)).controller!.text,
          'Original request',
        );

        await tester.enterText(find.byType(TextField), 'Edited request');
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pumpAndSettle();

        expect(messages, hasLength(2));
        expect(messages.first.text, 'Edited request');
        expect(messages.last.text, contains('no API key saved'));
        expect(find.byTooltip('Switch conversation version'), findsOneWidget);

        await tester.tap(find.byTooltip('Switch conversation version'));
        await tester.pumpAndSettle();
        expect(messages, hasLength(4));
        expect(messages.first.text, 'Original request');
        expect(messages.last.text, 'Later answer');

        await tester.tap(find.byTooltip('Switch conversation version'));
        await tester.pumpAndSettle();
        expect(messages, hasLength(2));
        expect(messages.first.text, 'Edited request');
      },
    );

    testWidgets('keeps chat temporary and disables unavailable model sending', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 700,
              child: ClipboardChatView(
                initialPrompt: 'Where is my clipboard match?',
                messages: const [],
                onBack: () {},
                onExport: () {},
                onAttachmentPickerChanged: (_) {},
                onPurchaseLicense: () {},
              ),
            ),
          ),
        ),
      );

      expect(find.text('Your chat is temporary'), findsOneWidget);
      expect(
        find.textContaining('Quantum Network model integration'),
        findsOneWidget,
      );
      expect(find.text('Where is my clipboard match?'), findsOneWidget);
      expect(
        tester
            .widget<IconButton>(
              find.ancestor(
                of: find.byIcon(Icons.send_rounded),
                matching: find.byType(IconButton),
              ),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<IconButton>(
              find.ancestor(
                of: find.byIcon(Icons.save_alt_rounded),
                matching: find.byType(IconButton),
              ),
            )
            .onPressed,
        isNull,
      );
    });

    testWidgets(
      'reveals camera and recording options while hovering paperclip',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                height: 700,
                child: ClipboardChatView(
                  initialPrompt: '',
                  messages: const [],
                  onBack: () {},
                  onExport: () {},
                  onAttachmentPickerChanged: (_) {},
                  onPurchaseLicense: () {},
                ),
              ),
            ),
          ),
        );

        if (!isDeveloperBuild) {
          expect(
            find.byTooltip('Purchase a license to attach files'),
            findsOneWidget,
          );
          expect(
            find.byTooltip('Attach photo (not available yet)'),
            findsNothing,
          );
          expect(
            find.byTooltip('Record audio (not available yet)'),
            findsNothing,
          );
          return;
        }

        expect(find.byTooltip('Attach file'), findsOneWidget);
        expect(
          find.byTooltip('Attach photo (not available yet)'),
          findsNothing,
        );
        expect(
          find.byTooltip('Record audio (not available yet)'),
          findsNothing,
        );

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(
          location: tester.getCenter(find.byTooltip('Attach file')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(
          find.byTooltip('Attach photo (not available yet)'),
          findsOneWidget,
        );
        expect(
          find.byTooltip('Record audio (not available yet)'),
          findsOneWidget,
        );
        await mouse.removePointer();
      },
    );

    testWidgets('shows message transcript and enables explicit export', (
      tester,
    ) async {
      var exportRequested = false;
      const messages = [
        ChatMessage(role: ChatRole.user, text: 'Hello'),
        ChatMessage(role: ChatRole.assistant, text: 'Hi there'),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 700,
              child: ClipboardChatView(
                initialPrompt: '',
                messages: messages,
                onBack: () {},
                onExport: () => exportRequested = true,
                onAttachmentPickerChanged: (_) {},
                onPurchaseLicense: () {},
              ),
            ),
          ),
        ),
      );

      expect(find.text('Hello'), findsOneWidget);
      expect(find.text('Hi there'), findsOneWidget);
      await tester.tap(find.byTooltip('Export chat as text'));
      expect(exportRequested, isTrue);
    });

    testWidgets('offers chat when clipboard search has no matches', (
      tester,
    ) async {
      final editController = TextEditingController();
      final searchFocusNode = FocusNode();
      var chatRequested = false;
      addTearDown(editController.dispose);
      addTearDown(searchFocusNode.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 700,
              child: ClipboardView(
                items: const <ClipboardItem>[],
                searchQuery: 'unmatched query',
                privateMode: false,
                editingIndex: null,
                editController: editController,
                searchFocusNode: searchFocusNode,
                onSelectText: (_) {},
                onSaveEdit: (_, _) {},
                onStartEdit: (_) {},
                onTogglePin: (_) {},
                onDeleteItem: (_) {},
                onTogglePrivateMode: (_) {},
                onClearHistory: () {},
                onStartChat: () => chatRequested = true,
              ),
            ),
          ),
        ),
      );

      expect(find.text('No matching items found'), findsOneWidget);
      await tester.tap(find.text('Chat with Omoji instead'));
      expect(chatRequested, isTrue);
    });
  });

  group('Premium prompt', () {
    testWidgets(
      'prompt distinguishes accidental taps from full-version intent',
      (tester) async {
        bool? result;
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await showFullVersionPrompt(
                    context,
                    feature: 'Clock tools',
                  );
                },
                child: const Text('Open feature'),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open feature'));
        await tester.pumpAndSettle();

        expect(find.text('Not now'), findsOneWidget);
        expect(find.text('Purchase a license'), findsNWidgets(2));
        expect(find.textContaining('Omoji Premium'), findsOneWidget);

        await tester.tap(find.text('Not now'));
        await tester.pumpAndSettle();
        expect(result, isFalse);

        await tester.tap(find.text('Open feature'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(FilledButton, 'Purchase a license'),
        );
        await tester.pumpAndSettle();
        expect(result, isTrue);
      },
    );
  });

  group('Tab switching', () {
    testWidgets('tab selection animates when animations are enabled', (
      tester,
    ) async {
      final focusNode = FocusNode();
      addTearDown(focusNode.dispose);
      String selectedTab = 'clipboard';

      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) => Scaffold(
              body: TabSwitcher(
                selectedTab: selectedTab,
                animationsEnabled: true,
                onTabChanged: (tab) => setState(() => selectedTab = tab),
                searchFocusNode: focusNode,
              ),
            ),
          ),
        ),
      );

      Color emojiTabColor() {
        final finder = find.ancestor(
          of: find.text('Emojis'),
          matching: find.byType(DecoratedBox),
        );
        return (tester.widget<DecoratedBox>(finder.first).decoration
                as BoxDecoration)
            .color!;
      }

      final initialColor = emojiTabColor();
      final activeColor = Theme.of(tester.element(find.byType(TabSwitcher)))
          .colorScheme
          .primary;

      await tester.tap(find.text('Emojis'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 75));

      final transitionColor = emojiTabColor();
      expect(transitionColor, isNot(initialColor));
      expect(transitionColor, isNot(activeColor));

      await tester.pumpAndSettle();
      expect(emojiTabColor(), activeColor);
    });

    testWidgets(
      'tab selection changes immediately when animations are disabled',
      (tester) async {
        final focusNode = FocusNode();
        addTearDown(focusNode.dispose);
        String selectedTab = 'clipboard';

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) => Scaffold(
                body: TabSwitcher(
                  selectedTab: selectedTab,
                  animationsEnabled: false,
                  onTabChanged: (tab) => setState(() => selectedTab = tab),
                  searchFocusNode: focusNode,
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Emojis'));
        await tester.pump();

        final finder = find.ancestor(
          of: find.text('Emojis'),
          matching: find.byType(DecoratedBox),
        );
        final emojiTabColor =
            (tester.widget<DecoratedBox>(finder.first).decoration
                    as BoxDecoration)
                .color;
        final activeColor = Theme.of(tester.element(find.byType(TabSwitcher)))
            .colorScheme
            .primary;

        expect(emojiTabColor, activeColor);
      },
    );
  });

  group('Todo completion status', () {
    group('TodoItem delayed status', () {
      final dueAt = DateTime(2026, 6, 1, 12);

      TodoItem makeTodo({DateTime? completedAt}) => TodoItem(
        id: 'event-1',
        title: 'Review',
        targetDateTime: dueAt,
        isCompleted: true,
        completedAt: completedAt,
      );

      test('is delayed only when completed after its due time', () {
        expect(
          makeTodo(completedAt: dueAt.add(const Duration(seconds: 1)))
              .isDelayed,
          isTrue,
        );
        expect(makeTodo(completedAt: dueAt).isOnTimeCompleted, isTrue);
        expect(
          makeTodo(completedAt: dueAt.subtract(const Duration(seconds: 1)))
              .isOnTimeCompleted,
          isTrue,
        );
        expect(
          makeTodo(completedAt: dueAt.add(const Duration(seconds: 1)))
              .isOnTimeCompleted,
          isFalse,
        );
      });

      test(
        'older completed events without a completion time are not delayed',
        () {
          expect(makeTodo().isDelayed, isFalse);
        },
      );

      test('round-trips the completion time', () {
        final completedAt = dueAt.add(const Duration(days: 2));
        final restored = TodoItem.fromJson(
          makeTodo(completedAt: completedAt).toJson(),
        );

        expect(restored.completedAt, completedAt);
        expect(restored.isDelayed, isTrue);
      });
    });
  });

  group('Update indicator', () {
    testWidgets('title toggles the installed version when there is no update', (
      tester,
    ) async {
      UpdateCheckService.latestVersion.value = null;
      UpdateCheckService.updateAvailable.value = false;
      final focusNode = FocusNode();
      addTearDown(focusNode.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              child: TopBar(searchFocusNode: focusNode),
            ),
          ),
        ),
      );

      expect(find.text('Omoji'), findsOneWidget);
      await tester.tap(find.text('Omoji'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('v$omojiVersion'), findsOneWidget);
      expect(
        tester.widget<Text>(find.text('v$omojiVersion')).style?.shadows,
        isNull,
      );

      await tester.tap(find.text('v$omojiVersion'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Omoji'), findsOneWidget);
    });

    testWidgets(
      'update title toggles the installed version and keeps glowing',
      (tester) async {
        UpdateCheckService.latestVersion.value = '1.2.7';
        UpdateCheckService.updateAvailable.value = true;
        final focusNode = FocusNode();
        addTearDown(focusNode.dispose);
        addTearDown(() {
          UpdateCheckService.updateAvailable.value = false;
          UpdateCheckService.latestVersion.value = null;
        });

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                child: TopBar(searchFocusNode: focusNode),
              ),
            ),
          ),
        );

        expect(find.text('Omoji'), findsOneWidget);
        await tester.tap(find.text('Omoji'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('v$omojiVersion'), findsOneWidget);
        expect(
          tester
              .widget<RotationTransition>(
                find.descendant(
                  of: find.byType(TopBar),
                  matching: find.byType(RotationTransition),
                ),
              )
              .turns
              .status,
          AnimationStatus.forward,
        );

        await tester.pump(const Duration(milliseconds: 1200));
        expect(find.text('v$omojiVersion'), findsOneWidget);
        expect(
          tester
              .widget<RotationTransition>(
                find.descendant(
                  of: find.byType(TopBar),
                  matching: find.byType(RotationTransition),
                ),
              )
              .turns
              .value,
          closeTo(1, 0.001),
        );
        expect(UpdateCheckService.updateAvailable.value, isTrue);

        await tester.tap(find.text('v$omojiVersion'));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Omoji'), findsOneWidget);
        expect(UpdateCheckService.updateAvailable.value, isTrue);
      },
    );
  });

  group('Version comparison', () {
    group('UpdateCheckService.isVersionNewer', () {
      test('compares numeric release components', () {
        expect(UpdateCheckService.isVersionNewer('1.2.6', '1.2.5'), isTrue);
        expect(UpdateCheckService.isVersionNewer('1.10.0', '1.9.9'), isTrue);
        expect(UpdateCheckService.isVersionNewer('1.2.5', '1.2.6'), isFalse);
      });

      test('normalizes tags and ignores build metadata', () {
        expect(UpdateCheckService.isVersionNewer('v1.2.6', '1.2.5+18'), isTrue);
        expect(UpdateCheckService.isVersionNewer('v1.2.7', '1.2.6'), isTrue);
        expect(
          UpdateCheckService.isVersionNewer('1.2.6+1', '1.2.6+2'),
          isFalse,
        );
      });

      test('does not compare malformed versions as newer', () {
        expect(UpdateCheckService.isVersionNewer('latest', '1.2.5'), isFalse);
        expect(UpdateCheckService.isVersionNewer('1.x.0', '1.2.5'), isFalse);
      });
    });
  });

  group('Omoji widget smoke test', () {
    testWidgets('Omoji chat shell renders its controls', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 700,
              child: ClipboardChatView(
                initialPrompt: '',
                messages: const [],
                onBack: () {},
                onExport: () {},
                onAttachmentPickerChanged: (_) {},
                onPurchaseLicense: () {},
              ),
            ),
          ),
        ),
      );

      expect(find.text('Chat with Omoji'), findsOneWidget);
      expect(find.byTooltip('Select AI model'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
    });
  });
}
