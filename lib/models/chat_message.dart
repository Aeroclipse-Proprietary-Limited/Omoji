// Omoji file: lib/models/chat_message.dart - application data model definitions
enum ChatRole { user, assistant }

class ChatMessage {
  final ChatRole role;
  final String text;

  const ChatMessage({required this.role, required this.text});
}
