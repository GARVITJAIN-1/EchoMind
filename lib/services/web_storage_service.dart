import 'dart:convert';
import 'package:echomind/models/conversation_message.dart';
import 'package:flutter/foundation.dart';
import 'dart:js_interop';
import 'package:web/web.dart' as web;

class WebStorageService {
  static const String _historyKey = 'conversation_history';
  static const String _currentConversationKey = 'current_conversation_id';

  /// Get or create the current active conversation ID
  String getCurrentConversationId() {
    try {
      final id = web.window.localStorage.getItem(_currentConversationKey);
      if (id != null && id.isNotEmpty) {
        return id;
      }
      // Create new conversation ID
      final newId = DateTime.now().millisecondsSinceEpoch.toString();
      web.window.localStorage.setItem(_currentConversationKey, newId);
      return newId;
    } catch (e) {
      debugPrint('❌ Failed to get conversation ID: $e');
      return 'default';
    }
  }

  /// Start a new conversation
  String startNewConversation() {
    try {
      final newId = DateTime.now().millisecondsSinceEpoch.toString();
      web.window.localStorage.setItem(_currentConversationKey, newId);
      debugPrint('🆕 Started new conversation: $newId');
      return newId;
    } catch (e) {
      debugPrint('❌ Failed to start new conversation: $e');
      return 'default';
    }
  }

  /// Load messages for a specific conversation
  Future<List<ConversationMessage>> loadConversation(String conversationId) async {
    debugPrint('📖 Loading conversation: $conversationId');
    final allMessages = await loadHistory();
    final conversationMessages = allMessages
        .where((msg) => msg.conversationId == conversationId)
        .toList();
    conversationMessages.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    debugPrint('✅ Loaded ${conversationMessages.length} messages for conversation $conversationId');
    return conversationMessages;
  }

  /// Load all conversation history (all conversations)
  Future<List<ConversationMessage>> loadHistory() async {
    debugPrint('📖 Loading conversation history from localStorage...');
    try {
      final storage = web.window.localStorage;
      final historyJson = storage.getItem(_historyKey);
      
      if (historyJson == null || historyJson.isEmpty) {
        debugPrint('📦 No history found');
        return [];
      }

      final List<dynamic> decoded = jsonDecode(historyJson);
      debugPrint('📦 Found ${decoded.length} stored messages');
      
      final messages = <ConversationMessage>[];
      final validMessages = <Map<String, dynamic>>[];
      
      for (int i = 0; i < decoded.length; i++) {
        try {
          final json = decoded[i] as Map<String, dynamic>;
          final message = ConversationMessage.fromJson(json);
          messages.add(message);
          validMessages.add(json);
          debugPrint('✓ Loaded message ${i + 1}/${decoded.length}');
        } catch (e) {
          debugPrint('⚠️ Skipping corrupted message ${i + 1}: $e');
        }
      }
      
      // Auto-sanitize: save back only valid messages if we skipped any
      if (validMessages.length < decoded.length) {
        try {
          storage.setItem(_historyKey, jsonEncode(validMessages));
          debugPrint('🧹 Sanitized history: removed ${decoded.length - validMessages.length} corrupted entries');
        } catch (e) {
          debugPrint('❌ Failed to sanitize history: $e');
        }
      }
      
      debugPrint('✅ Successfully loaded ${messages.length} messages');
      return messages;
    } catch (e) {
      debugPrint('❌ Failed to load history: $e');
      return [];
    }
  }

  Future<void> saveMessage(ConversationMessage message) async {
    debugPrint('💾 Saving new message to conversation ${message.conversationId}...');
    try {
      final history = await loadHistory();
      debugPrint('📖 Current history size: ${history.length}');
      
      history.add(message);
      debugPrint('➕ Added new message');
      
      // Keep only last 500 messages total across all conversations
      if (history.length > 500) {
        history.sort((a, b) => b.timestamp.compareTo(a.timestamp));
        history.removeRange(500, history.length);
        debugPrint('🔪 Trimmed history to 500 messages');
      }
      
      final historyJson = history.map((msg) => msg.toJson()).toList();
      web.window.localStorage.setItem(_historyKey, jsonEncode(historyJson));
      debugPrint('✅ Message saved successfully. Total messages: ${history.length}');
    } catch (e) {
      debugPrint('❌ Failed to save message: $e');
    }
  }

  Future<void> clearHistory() async {
    try {
      web.window.localStorage.removeItem(_historyKey);
      debugPrint('🗑️ History cleared successfully');
    } catch (e) {
      debugPrint('❌ Failed to clear history: $e');
    }
  }

  /// Groups messages by conversation ID and returns a map
  Map<String, List<ConversationMessage>> groupByConversation(List<ConversationMessage> messages) {
    final Map<String, List<ConversationMessage>> grouped = {};
    for (final message in messages) {
      if (!grouped.containsKey(message.conversationId)) {
        grouped[message.conversationId] = [];
      }
      grouped[message.conversationId]!.add(message);
    }
    
    // Sort messages within each conversation by timestamp
    for (final conversationId in grouped.keys) {
      grouped[conversationId]!.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    }
    
    debugPrint('📊 Grouped ${messages.length} messages into ${grouped.length} conversations');
    return grouped;
  }
}
