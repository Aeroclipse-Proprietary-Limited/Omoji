// Omoji file: lib/models/note_item.dart - application data model definitions
class NoteItem {
  final String id;
  String title;
  String content;
  bool isPinned;
  bool isAlwaysOnTop;
  final DateTime createdAt;
  DateTime updatedAt;

  NoteItem({
    required this.id,
    required this.title,
    required this.content,
    this.isPinned = false,
    this.isAlwaysOnTop = false,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : createdAt = createdAt ?? DateTime.now(),
       updatedAt = updatedAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'content': content,
    'isPinned': isPinned,
    'isAlwaysOnTop': isAlwaysOnTop,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory NoteItem.fromJson(Map<String, dynamic> json) {
    final createdAt = json['createdAt'] != null
        ? DateTime.parse(json['createdAt'] as String)
        : DateTime.now();
    return NoteItem(
      id:
          (json['id'] as String?) ??
          DateTime.now().microsecondsSinceEpoch.toString(),
      title: (json['title'] as String?) ?? '',
      content: (json['content'] as String?) ?? '',
      isPinned: (json['isPinned'] as bool?) ?? false,
      isAlwaysOnTop: (json['isAlwaysOnTop'] as bool?) ?? false,
      createdAt: createdAt,
      updatedAt: json['updatedAt'] != null
          ? DateTime.parse(json['updatedAt'] as String)
          : createdAt,
    );
  }
}
