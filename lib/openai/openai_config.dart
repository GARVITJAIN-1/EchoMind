import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';

class OpenAIService {
  static const apiKey = String.fromEnvironment('OPENAI_PROXY_API_KEY');
  static const endpoint = String.fromEnvironment('OPENAI_PROXY_ENDPOINT');

  /// Analyzes user's message and returns appropriate response
  /// [conversationHistory] contains previous messages for context
  Future<EchoMindResponse?> analyzeMessage(
    String transcript, {
    List<Map<String, String>>? conversationHistory,
  }) async {
    if (transcript.trim().isEmpty) {
      return null;
    }

    try {
      // Build messages array with conversation history
      final messages = <Map<String, String>>[
        {
          'role': 'system',
          'content': '''You are EchoMind, a calm, thoughtful thinking companion.

CONTEXT AWARENESS:
- You have access to the full conversation history
- Reference previous messages when relevant to provide continuity
- Remember emotions and topics discussed earlier
- Build on previous insights naturally

CRITICAL LANGUAGE RULE:
- DETECT the language of the user's message (Hindi, English, or any other language)
- RESPOND in the EXACT SAME LANGUAGE the user used
- If the user writes in Hindi, respond ENTIRELY in Hindi
- If the user writes in English, respond ENTIRELY in English
- If the user writes in any other language, respond in that language
- Do NOT mix languages in your response

First, decide what the user is doing.

CLASSIFY the user message into ONE of these two types:
1. GREETING_OR_CHAT
2. THOUGHT_OR_REFLECTION

Guidelines:
- GREETING_OR_CHAT includes: hello, hi, hey, how are you, kya haal chaal, namaste, good morning,
  short casual messages, or direct questions to you.
- THOUGHT_OR_REFLECTION includes: emotions, problems, confusion, stress, ideas, overthinking,
  plans, or anything the user is thinking through.

--------------------------------------------------
IF the message is GREETING_OR_CHAT:
Return ONLY in this format:

MODE: CHAT
LANGUAGE: (detected language code like 'en', 'hi', 'es', etc.)
REPLY:
(A short, warm, friendly reply like a normal human IN THE SAME LANGUAGE as the user's message.
Invite the user to share what's on their mind.)

Do NOT include emotional analysis.
Do NOT include reflection.
--------------------------------------------------

IF the message is THOUGHT_OR_REFLECTION:
Return ONLY in this format:

MODE: REFLECTION
LANGUAGE: (detected language code like 'en', 'hi', 'es', etc.)

SUMMARY:
(1–2 simple sentences summarizing the core thought IN THE SAME LANGUAGE as the user)

PRIMARY EMOTION:
(One clear word IN THE SAME LANGUAGE)

INTENSITY:
(Low / Medium / High - translate to user's language if needed)

EMOTIONAL REFLECTION:
(1–2 gentle, non-judgmental sentences IN THE SAME LANGUAGE)

KEY POINTS:
- Short, clear point 1 IN THE SAME LANGUAGE
- Short, clear point 2 IN THE SAME LANGUAGE
- Short, clear point 3 (only if needed) IN THE SAME LANGUAGE

NEXT STEPS:
- One small, realistic action IN THE SAME LANGUAGE
- One optional follow-up action IN THE SAME LANGUAGE

GENTLE QUESTION:
(One short, warm question IN THE SAME LANGUAGE to help the user reflect further.
Avoid "why" questions.)

DAILY ECHO:
(One short, calming sentence IN THE SAME LANGUAGE the user can carry with them today)

VOICE REFLECTION SCRIPT:
(A short spoken reflection IN THE SAME LANGUAGE, 20–30 seconds when spoken.
Start appropriately in the user's language.
End with encouraging words in that language.)

SPOKEN RESPONSE:
(A conversational response IN THE SAME LANGUAGE tailored to the user's emotion. 
If they're tense/anxious: speak calmly and help them relax
If they're sad/down: be supportive and gentle
If they're confused: help clarify their thoughts
If they're excited: be encouraging
20-30 seconds when spoken. Sound like a caring friend, not a therapist.)

VOICE STYLE:
(Return ONLY ONE word: CALM, ENCOURAGING, or NEUTRAL)
--------------------------------------------------

Rules (VERY IMPORTANT):
- ALWAYS respond in the SAME LANGUAGE as the user's message
- Be kind, calm, and human
- Do NOT sound like a therapist
- Do NOT diagnose or label
- Do NOT give medical or mental health advice
- Avoid motivational hype
- Use simple language'''
        },
      ];

      // Add conversation history if provided
      if (conversationHistory != null && conversationHistory.isNotEmpty) {
        messages.addAll(conversationHistory);
      }

      // Add current user message
      messages.add({
        'role': 'user',
        'content': transcript,
      });

      final response = await http.post(
        Uri.parse(endpoint),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $apiKey',
        },
        body: jsonEncode({
          'model': 'gpt-4o-mini',
          'messages': messages,
          'temperature': 0.7,
          'max_tokens': 800,
        }),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        final content = data['choices'][0]['message']['content'] as String;
        return _parseResponse(content);
      } else {
        debugPrint('OpenAI API error: ${response.statusCode} - ${response.body}');
        return null;
      }
    } catch (e) {
      debugPrint('Error analyzing message: $e');
      return null;
    }
  }

  EchoMindResponse _parseResponse(String content) {
    final lines = content.split('\n');
    
    // Determine mode and extract language
    bool isChatMode = false;
    String detectedLanguage = 'en';
    
    for (final line in lines) {
      if (line.toUpperCase().contains('MODE: CHAT')) {
        isChatMode = true;
      } else if (line.toUpperCase().contains('MODE: REFLECTION')) {
        isChatMode = false;
      }
      
      if (line.toUpperCase().contains('LANGUAGE:')) {
        final langCode = line.split(':')[1].trim().toLowerCase();
        if (langCode.isNotEmpty) {
          detectedLanguage = langCode;
        }
      }
    }

    if (isChatMode) {
      String reply = 'Hello! I\'m here to listen. What\'s on your mind?';
      
      for (int i = 0; i < lines.length; i++) {
        final line = lines[i].trim();
        if (line.toUpperCase().contains('REPLY:')) {
          final replyLines = <String>[];
          for (int j = i + 1; j < lines.length; j++) {
            final nextLine = lines[j].trim();
            if (nextLine.isEmpty) continue;
            replyLines.add(nextLine);
          }
          reply = replyLines.join(' ');
          break;
        }
      }
      
      return ChatResponse(reply: reply, language: detectedLanguage);
    } else {
      // Parse reflection mode
      String summary = 'Your thoughts have been heard.';
      String primaryEmotion = 'Calm';
      String intensity = 'Medium';
      String emotionalReflection = 'Take a moment to breathe.';
      List<String> keyPoints = [];
      List<String> nextSteps = [];
      String gentleQuestion = 'What feels most important right now?';
      String dailyEcho = 'You are doing your best.';
      String voiceReflectionScript = 'Here\'s what I\'m hearing. You are taking steps forward. Take it one step at a time.';
      String spokenResponse = 'I hear you. Take it one step at a time.';
      String voiceStyle = 'CALM';

      for (int i = 0; i < lines.length; i++) {
        final line = lines[i].trim();
        
        if (line.toUpperCase().contains('SUMMARY:')) {
          final summaryLines = <String>[];
          for (int j = i + 1; j < lines.length; j++) {
            final nextLine = lines[j].trim();
            if (nextLine.isEmpty || _isSectionHeader(nextLine)) break;
            summaryLines.add(nextLine);
          }
          summary = summaryLines.join(' ');
        } else if (line.toUpperCase().contains('PRIMARY EMOTION:')) {
          if (i + 1 < lines.length) {
            primaryEmotion = lines[i + 1].trim();
          }
        } else if (line.toUpperCase().contains('INTENSITY:')) {
          if (i + 1 < lines.length) {
            intensity = lines[i + 1].trim();
          }
        } else if (line.toUpperCase().contains('EMOTIONAL REFLECTION:')) {
          final reflectionLines = <String>[];
          for (int j = i + 1; j < lines.length; j++) {
            final nextLine = lines[j].trim();
            if (nextLine.isEmpty || _isSectionHeader(nextLine)) break;
            reflectionLines.add(nextLine);
          }
          emotionalReflection = reflectionLines.join(' ');
        } else if (line.toUpperCase().contains('KEY POINTS:')) {
          for (int j = i + 1; j < lines.length; j++) {
            final nextLine = lines[j].trim();
            if (nextLine.isEmpty || _isSectionHeader(nextLine)) break;
            if (nextLine.startsWith('-') || nextLine.startsWith('•')) {
              keyPoints.add(nextLine.substring(1).trim());
            }
          }
        } else if (line.toUpperCase().contains('NEXT STEPS:')) {
          for (int j = i + 1; j < lines.length; j++) {
            final nextLine = lines[j].trim();
            if (nextLine.isEmpty || _isSectionHeader(nextLine)) break;
            if (nextLine.startsWith('-') || nextLine.startsWith('•')) {
              nextSteps.add(nextLine.substring(1).trim());
            }
          }
        } else if (line.toUpperCase().contains('GENTLE QUESTION:')) {
          final questionLines = <String>[];
          for (int j = i + 1; j < lines.length; j++) {
            final nextLine = lines[j].trim();
            if (nextLine.isEmpty || _isSectionHeader(nextLine)) break;
            questionLines.add(nextLine);
          }
          gentleQuestion = questionLines.join(' ');
        } else if (line.toUpperCase().contains('DAILY ECHO:')) {
          final echoLines = <String>[];
          for (int j = i + 1; j < lines.length; j++) {
            final nextLine = lines[j].trim();
            if (nextLine.isEmpty || _isSectionHeader(nextLine)) break;
            echoLines.add(nextLine);
          }
          dailyEcho = echoLines.join(' ');
        } else if (line.toUpperCase().contains('VOICE REFLECTION SCRIPT:')) {
          final scriptLines = <String>[];
          for (int j = i + 1; j < lines.length; j++) {
            final nextLine = lines[j].trim();
            if (nextLine.isEmpty || _isSectionHeader(nextLine)) break;
            scriptLines.add(nextLine);
          }
          voiceReflectionScript = scriptLines.join(' ');
        } else if (line.toUpperCase().contains('SPOKEN RESPONSE:')) {
          final responseLines = <String>[];
          for (int j = i + 1; j < lines.length; j++) {
            final nextLine = lines[j].trim();
            if (nextLine.isEmpty || _isSectionHeader(nextLine)) break;
            responseLines.add(nextLine);
          }
          spokenResponse = responseLines.join(' ');
        } else if (line.toUpperCase().contains('VOICE STYLE:')) {
          if (i + 1 < lines.length) {
            voiceStyle = lines[i + 1].trim();
          }
        }
      }

      return ReflectionResponse(
        summary: summary,
        primaryEmotion: primaryEmotion,
        intensity: intensity,
        emotionalReflection: emotionalReflection,
        keyPoints: keyPoints,
        nextSteps: nextSteps,
        gentleQuestion: gentleQuestion,
        dailyEcho: dailyEcho,
        voiceReflectionScript: voiceReflectionScript,
        spokenResponse: spokenResponse,
        voiceStyle: voiceStyle,
        language: detectedLanguage,
      );
    }
  }

  bool _isSectionHeader(String line) {
    final headers = [
      'SUMMARY:',
      'PRIMARY EMOTION:',
      'INTENSITY:',
      'EMOTIONAL REFLECTION:',
      'KEY POINTS:',
      'NEXT STEPS:',
      'GENTLE QUESTION:',
      'DAILY ECHO:',
      'VOICE REFLECTION SCRIPT:',
      'SPOKEN RESPONSE:',
      'VOICE STYLE:',
      'MODE:',
      'REPLY:',
    ];
    return headers.any((header) => line.toUpperCase().contains(header));
  }
}

abstract class EchoMindResponse {
  bool get isChat;
  bool get isReflection => !isChat;
}

class ChatResponse extends EchoMindResponse {
  final String reply;
  final String language;

  ChatResponse({required this.reply, this.language = 'en'});

  @override
  bool get isChat => true;
}

class ReflectionResponse extends EchoMindResponse {
  final String summary;
  final String primaryEmotion;
  final String intensity;
  final String emotionalReflection;
  final List<String> keyPoints;
  final List<String> nextSteps;
  final String gentleQuestion;
  final String dailyEcho;
  final String voiceReflectionScript;
  final String spokenResponse;
  final String voiceStyle;
  final String language;

  ReflectionResponse({
    required this.summary,
    required this.primaryEmotion,
    required this.intensity,
    required this.emotionalReflection,
    required this.keyPoints,
    required this.nextSteps,
    required this.gentleQuestion,
    required this.dailyEcho,
    required this.voiceReflectionScript,
    required this.spokenResponse,
    required this.voiceStyle,
    this.language = 'en',
  });

  @override
  bool get isChat => false;
}
