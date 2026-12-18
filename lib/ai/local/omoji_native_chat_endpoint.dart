// Omoji file: lib/ai/local/omoji_native_chat_endpoint.dart - AI integration and model support
enum QuantumAttachmentType { file, image, audio }

class QuantumAttachment {
  final String path;
  final String name;
  final QuantumAttachmentType type;

  const QuantumAttachment({
    required this.path,
    required this.name,
    required this.type,
  });
}

class OmojiNativeChatEndpoint {
  const OmojiNativeChatEndpoint();

  bool get isAvailable => false;

  Future<String> generateReply({
    required String prompt,
    List<QuantumAttachment> attachments = const [],
  }) {
    throw StateError(
      'Quantum Network model integration has not been implemented yet.',
    );
  }
}
