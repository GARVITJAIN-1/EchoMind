import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:echomind/models/conversation_message.dart';
import 'package:flutter/foundation.dart';

class HistoryService {
  static const String _historyKey = 'conversation_history';

  Future<List<ConversationMessage>> loadHistory() async {
    debugPrint('📖 Loading conversation history...');
    try {
      final prefs = await SharedPreferences.getInstance();
      debugPrint('✅ SharedPreferences initialized');
      
      final historyJson = prefs.getStringList(_historyKey) ?? [];
      debugPrint('📦 Found ${historyJson.length} stored conversations');
      
      final messages = <ConversationMessage>[];
      final validMessages = <String>[];
      
      for (int i = 0; i < historyJson.length; i++) {
        try {
          final json = historyJson[i];
          final message = ConversationMessage.fromJsonString(json);
          messages.add(message);
          validMessages.add(json);
          debugPrint('✓ Loaded message ${i + 1}/${historyJson.length}');
        } catch (e) {
          debugPrint('⚠️ Skipping corrupted message ${i + 1}: $e');
        }
      }
      
      // Auto-sanitize: save back only valid messages if we skipped any
      if (validMessages.length < historyJson.length) {
        try {
          await prefs.setStringList(_historyKey, validMessages);
          debugPrint('🧹 Sanitized history: removed ${historyJson.length - validMessages.length} corrupted entries');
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
    debugPrint('💾 Saving new message...');
    try {
      final prefs = await SharedPreferences.getInstance();
      debugPrint('✅ SharedPreferences initialized for save');
      
      final history = await loadHistory();
      debugPrint('📖 Current history size: ${history.length}');
      
      history.insert(0, message);
      debugPrint('➕ Added new message at beginning');
      
      // Keep only last 100 messages
      if (history.length > 100) {
        history.removeRange(100, history.length);
        debugPrint('🔪 Trimmed history to 100 messages');
      }
      
      final historyJson = history.map((msg) => msg.toJsonString()).toList();
      await prefs.setStringList(_historyKey, historyJson);
      debugPrint('✅ Message saved successfully. Total messages: ${history.length}');
    } catch (e) {
      debugPrint('❌ Failed to save message: $e');
    }
  }

  Future<void> clearHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_historyKey);
      debugPrint('History cleared successfully');
    } catch (e) {
      debugPrint('Failed to clear history: $e');
    }
  }
}
