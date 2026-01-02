import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;
import 'dart:js_interop';

class WebTtsService {
  bool _isInitialized = false;
  bool _isSpeaking = false;
  
  bool get isAvailable => _isInitialized;
  bool get isSpeaking => _isSpeaking;

  Future<void> initialize() async {
    try {
      // Check if browser supports speech synthesis
      if (web.window.speechSynthesis != null) {
        _isInitialized = true;
        debugPrint('✅ Web TTS initialized successfully');
      } else {
        debugPrint('❌ Browser does not support Speech Synthesis');
      }
    } catch (e) {
      debugPrint('❌ Failed to initialize Web TTS: $e');
      _isInitialized = false;
    }
  }

  Future<void> speak(String text, {String language = 'en'}) async {
    if (!_isInitialized) {
      debugPrint('⚠️ TTS not initialized');
      return;
    }

    try {
      final synth = web.window.speechSynthesis;
      if (synth == null) return;

      // Cancel any ongoing speech
      synth.cancel();

      final utterance = web.SpeechSynthesisUtterance(text);
      utterance.rate = 0.9;
      utterance.pitch = 1.0;
      utterance.volume = 1.0;
      
      // Set language based on detected language code
      // Map common language codes to full locale codes
      final languageMap = {
        'en': 'en-US',
        'hi': 'hi-IN',
        'es': 'es-ES',
        'fr': 'fr-FR',
        'de': 'de-DE',
        'it': 'it-IT',
        'pt': 'pt-PT',
        'ru': 'ru-RU',
        'ja': 'ja-JP',
        'zh': 'zh-CN',
        'ar': 'ar-SA',
        'ko': 'ko-KR',
      };
      
      utterance.lang = languageMap[language] ?? 'en-US';
      debugPrint('🌐 Speaking in language: ${utterance.lang}');

      _isSpeaking = true;
      synth.speak(utterance);
      debugPrint('🎙️ Speaking: ${text.substring(0, text.length > 50 ? 50 : text.length)}...');
    } catch (e) {
      debugPrint('❌ Failed to speak: $e');
      _isSpeaking = false;
    }
  }

  Future<void> stop() async {
    try {
      web.window.speechSynthesis?.cancel();
      _isSpeaking = false;
      debugPrint('⏹️ Stopped speaking');
    } catch (e) {
      debugPrint('❌ Failed to stop: $e');
    }
  }

  void dispose() {
    stop();
  }
}
