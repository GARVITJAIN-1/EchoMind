import 'dart:convert';

class ConversationMessage {
  final String userMessage;
  final String responseText;
  final DateTime timestamp;
  final String? primaryEmotion;
  final String? intensity;
  final Map<String, dynamic>? fullAnalysis;
  final String conversationId;

  ConversationMessage({
    required this.userMessage,
    required this.responseText,
    required this.timestamp,
    this.primaryEmotion,
    this.intensity,
    this.fullAnalysis,
    required this.conversationId,
  });

  Map<String, dynamic> toJson() => {
    'userMessage': userMessage,
    'responseText': responseText,
    'timestamp': timestamp.toIso8601String(),
    'primaryEmotion': primaryEmotion,
    'intensity': intensity,
    'fullAnalysis': fullAnalysis,
    'conversationId': conversationId,
  };

  factory ConversationMessage.fromJson(Map<String, dynamic> json) {
    return ConversationMessage(
      userMessage: json['userMessage'] ?? '',
      responseText: json['responseText'] ?? '',
      timestamp: DateTime.parse(json['timestamp']),
      primaryEmotion: json['primaryEmotion'],
      intensity: json['intensity'],
      fullAnalysis: json['fullAnalysis'] != null ? Map<String, dynamic>.from(json['fullAnalysis']) : null,
      conversationId: json['conversationId'] ?? 'default',
    );
  }

  String toJsonString() => jsonEncode(toJson());

  factory ConversationMessage.fromJsonString(String jsonString) {
    return ConversationMessage.fromJson(jsonDecode(jsonString));
  }
}
