import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:echomind/openai/openai_config.dart';
import 'package:echomind/theme.dart';
import 'package:echomind/services/web_storage_service.dart';
import 'package:echomind/services/web_tts_service.dart';
import 'package:echomind/models/conversation_message.dart';

class EchoMindHome extends StatefulWidget {
  const EchoMindHome({super.key});

  @override
  State<EchoMindHome> createState() => _EchoMindHomeState();
}

class _EchoMindHomeState extends State<EchoMindHome> with SingleTickerProviderStateMixin {
  final _textController = TextEditingController();
  final _openAI = OpenAIService();
  final _storageService = WebStorageService();
  final _ttsService = WebTtsService();
  late stt.SpeechToText _speech;
  
  bool _isListening = false;
  bool _isLoading = false;
  bool _isSpeaking = false;
  bool _showHistory = false;
  bool _isLoadingHistory = true;
  bool _ttsAvailable = false;
  EchoMindResponse? _response;
  List<ConversationMessage> _history = [];
  String _currentUserMessage = '';
  String _currentConversationId = '';
  List<ConversationMessage> _currentConversation = [];
  
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    _speech = stt.SpeechToText();
    _initializeTts();
    _loadHistory();
    _startNewConversation();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);
    _pulseAnimation = Tween<double>(begin: 1.0, end: 1.1).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
  }

  void _startNewConversation() {
    _currentConversationId = DateTime.now().millisecondsSinceEpoch.toString();
    _currentConversation = [];
    debugPrint('🆕 Started new conversation: $_currentConversationId');
  }

  Future<void> _loadHistory() async {
    try {
      final history = await _storageService.loadHistory();
      if (mounted) {
        setState(() {
          _history = history;
          _isLoadingHistory = false;
        });
      }
      debugPrint('Loaded ${history.length} conversation(s)');
    } catch (e) {
      debugPrint('Error loading history: $e');
      if (mounted) {
        setState(() {
          _history = [];
          _isLoadingHistory = false;
        });
      }
    }
  }

  Future<void> _initializeTts() async {
    debugPrint('🔊 Initializing Web TTS...');
    try {
      await _ttsService.initialize();
      _ttsAvailable = _ttsService.isAvailable;
      debugPrint('✅ Web TTS available: $_ttsAvailable');
    } catch (e) {
      debugPrint('❌ Web TTS initialization failed: $e');
      _ttsAvailable = false;
    }
  }

  @override
  void dispose() {
    _textController.dispose();
    _pulseController.dispose();
    _ttsService.dispose();
    super.dispose();
  }

  Future<void> _speak(String text, {String language = 'en'}) async {
    if (!_ttsAvailable) {
      debugPrint('TTS not available on this platform');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Voice output is not supported in your browser. Try Chrome or Edge.'),
            duration: const Duration(seconds: 3),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
      return;
    }
    
    try {
      if (mounted) setState(() => _isSpeaking = true);
      await _ttsService.speak(text, language: language);
      // Add a delay to update UI after speech completes
      await Future.delayed(const Duration(seconds: 2));
      if (mounted) setState(() => _isSpeaking = false);
    } catch (e) {
      debugPrint('Error speaking: $e');
      if (mounted) setState(() => _isSpeaking = false);
    }
  }

  Future<void> _stopSpeaking() async {
    try {
      await _ttsService.stop();
      if (mounted) setState(() => _isSpeaking = false);
    } catch (e) {
      debugPrint('Error stopping speech: $e');
    }
    if (mounted) setState(() => _isSpeaking = false);
  }

  Future<void> _toggleListening() async {
    if (_isListening) {
      await _speech.stop();
      setState(() => _isListening = false);
    } else {
      bool available = await _speech.initialize();
      if (available) {
        setState(() => _isListening = true);
        _speech.listen(
          onResult: (result) {
            setState(() {
              _textController.text = result.recognizedWords;
            });
          },
        );
      }
    }
  }

  Future<void> _analyzeThought() async {
    if (_textController.text.trim().isEmpty) {
      debugPrint('⚠️ Cannot analyze empty message');
      return;
    }
    
    final userMessage = _textController.text;
    _currentUserMessage = userMessage;
    debugPrint('🧠 Analyzing message: "${userMessage.substring(0, userMessage.length > 50 ? 50 : userMessage.length)}..."');
    debugPrint('💬 Current conversation has ${_currentConversation.length} messages');
    
    setState(() {
      _isLoading = true;
      _response = null;
    });

    // Build conversation history for context
    final conversationHistory = _currentConversation.map((msg) {
      return [
        {'role': 'user', 'content': msg.userMessage},
        {'role': 'assistant', 'content': msg.responseText},
      ];
    }).expand((msgs) => msgs).toList();

    final response = await _openAI.analyzeMessage(
      userMessage,
      conversationHistory: conversationHistory,
    );
    debugPrint('📥 Received response: ${response != null ? (response is ChatResponse ? "Chat" : "Reflection") : "null"}');
    
    setState(() {
      _isLoading = false;
      _response = response;
    });

    // Save to history
    if (response != null) {
      debugPrint('💾 Preparing to save message to history...');
      String responseText = '';
      String? emotion;
      String? intensity;
      Map<String, dynamic>? fullAnalysis;
      
      if (response is ChatResponse) {
        responseText = response.reply;
        debugPrint('💬 Chat response: "${responseText.substring(0, responseText.length > 50 ? 50 : responseText.length)}..."');
      } else if (response is ReflectionResponse) {
        responseText = response.spokenResponse;
        emotion = response.primaryEmotion;
        intensity = response.intensity;
        fullAnalysis = {
          'summary': response.summary,
          'primaryEmotion': response.primaryEmotion,
          'intensity': response.intensity,
          'emotionalReflection': response.emotionalReflection,
          'keyPoints': response.keyPoints,
          'nextSteps': response.nextSteps,
          'gentleQuestion': response.gentleQuestion,
          'dailyEcho': response.dailyEcho,
          'voiceReflectionScript': response.voiceReflectionScript,
          'voiceStyle': response.voiceStyle,
        };
        debugPrint('🧘 Reflection response - Emotion: $emotion, Intensity: $intensity');
      }
      
      final message = ConversationMessage(
        userMessage: userMessage,
        responseText: responseText,
        timestamp: DateTime.now(),
        primaryEmotion: emotion,
        intensity: intensity,
        fullAnalysis: fullAnalysis,
        conversationId: _currentConversationId,
      );
      
      // Add to current conversation for context
      _currentConversation.add(message);
      debugPrint('➕ Added message to current conversation (total: ${_currentConversation.length})');
      
      await _storageService.saveMessage(message);
      debugPrint('📖 Reloading history...');
      await _loadHistory();
      debugPrint('✅ History reloaded');
      
      // Clear text field but keep response visible for context
      _textController.clear();
    } else {
      debugPrint('⚠️ No response to save');
    }

    // Automatically speak the response if TTS is available
    if (response != null && _ttsAvailable) {
      debugPrint('🗣️ Automatically speaking response...');
      if (response is ChatResponse) {
        await _speak(response.reply, language: response.language);
      } else if (response is ReflectionResponse) {
        await _speak(response.spokenResponse, language: response.language);
      }
    } else if (response != null && !_ttsAvailable) {
      debugPrint('🔇 TTS not available, skipping auto-speak');
    }
  }

  void _clearAll() {
    _stopSpeaking();
    _startNewConversation();
    setState(() {
      _textController.clear();
      _response = null;
      _isListening = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: _showHistory ? _buildHistoryView() : _buildMainView(),
      ),
    );
  }

  Widget _buildMainView() {
    return SingleChildScrollView(
      padding: AppSpacing.paddingLg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          _buildHeader(),
          const SizedBox(height: 32),
          if (_currentConversation.isNotEmpty) ...[
            _buildConversationHistory(),
            const SizedBox(height: 24),
          ],
          _buildInputSection(),
          const SizedBox(height: 24),
          _buildActionButtons(),
          if (_isLoading) ...[
            const SizedBox(height: 32),
            _buildLoadingIndicator(),
          ],
          if (_isSpeaking && _response != null) ...[
            const SizedBox(height: 24),
            _buildSpeakingIndicator(),
          ],
          if (_response != null) ...[
            const SizedBox(height: 32),
            _buildResponse(),
          ],
        ],
      ),
    );
  }

  Widget _buildConversationHistory() {
    return Card(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: AppSpacing.paddingMd,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.history,
                  size: 18,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  'Conversation Context',
                  style: context.textStyles.labelLarge?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ..._currentConversation.take(3).map((msg) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.person, size: 14, color: Theme.of(context).colorScheme.onSurfaceVariant),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          msg.userMessage,
                          style: context.textStyles.bodySmall?.copyWith(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.psychology, size: 14, color: Theme.of(context).colorScheme.primary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          msg.responseText,
                          style: context.textStyles.bodySmall?.copyWith(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  if (_currentConversation.indexOf(msg) < _currentConversation.take(3).length - 1)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Divider(height: 1, color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.2)),
                    ),
                ],
              ),
            )),
            if (_currentConversation.length > 3)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '+${_currentConversation.length - 3} more messages...',
                  style: context.textStyles.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildHistoryView() {
    // Group conversations
    final grouped = _storageService.groupByConversation(_history);
    final conversationIds = grouped.keys.toList()
      ..sort((a, b) {
        // Sort by latest message timestamp descending
        final aLatest = grouped[a]!.last.timestamp;
        final bLatest = grouped[b]!.last.timestamp;
        return bLatest.compareTo(aLatest);
      });

    return Column(
      children: [
        Padding(
          padding: AppSpacing.paddingMd,
          child: Row(
            children: [
              IconButton(
                icon: Icon(Icons.arrow_back, color: Theme.of(context).colorScheme.primary),
                onPressed: () => setState(() => _showHistory = false),
              ),
              Expanded(
                child: Text(
                  'Conversations',
                  style: context.textStyles.headlineMedium?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
              if (_history.isNotEmpty)
                IconButton(
                  icon: Icon(Icons.delete_outline, color: Theme.of(context).colorScheme.error),
                  onPressed: () async {
                    final confirm = await showDialog<bool>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: const Text('Clear History'),
                        content: const Text('Are you sure you want to clear all conversation history?'),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context, false),
                            child: const Text('Cancel'),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(context, true),
                            child: Text('Clear', style: TextStyle(color: Theme.of(context).colorScheme.error)),
                          ),
                        ],
                      ),
                    );
                    if (confirm == true) {
                      await _storageService.clearHistory();
                      await _loadHistory();
                    }
                  },
                ),
            ],
          ),
        ),
        Expanded(
          child: _isLoadingHistory
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      CircularProgressIndicator(
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Loading conversations...',
                        style: context.textStyles.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                )
              : _history.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.history,
                            size: 64,
                            color: Theme.of(context).colorScheme.outline,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'No conversations yet',
                            style: context.textStyles.bodyLarge?.copyWith(
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Share your thoughts to start building your history',
                            style: context.textStyles.bodySmall?.copyWith(
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      padding: AppSpacing.paddingMd,
                      itemCount: conversationIds.length,
                      itemBuilder: (context, index) {
                        final conversationId = conversationIds[index];
                        final messages = grouped[conversationId]!;
                        return _buildConversationCard(conversationId, messages);
                      },
                    ),
        ),
      ],
    );
  }

  Widget _buildConversationCard(String conversationId, List<ConversationMessage> messages) {
    final isCurrentConversation = conversationId == _currentConversationId;
    final firstMessage = messages.first;
    final lastMessage = messages.last;
    final messageCount = messages.length;
    
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      color: isCurrentConversation 
        ? Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.3)
        : null,
      child: InkWell(
        onTap: () => _showConversationDetails(conversationId, messages),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: AppSpacing.paddingMd,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (isCurrentConversation)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      margin: const EdgeInsets.only(right: 8),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primary,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        'CURRENT',
                        style: context.textStyles.labelSmall?.copyWith(
                          color: Theme.of(context).colorScheme.onPrimary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  Icon(
                    Icons.chat_bubble_outline,
                    size: 16,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '$messageCount ${messageCount == 1 ? "message" : "messages"}',
                    style: context.textStyles.labelMedium?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    _formatTimestamp(lastMessage.timestamp),
                    style: context.textStyles.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                firstMessage.userMessage,
                style: context.textStyles.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurface,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  if (!isCurrentConversation)
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _continueConversation(conversationId, messages),
                        icon: Icon(Icons.play_arrow, size: 16),
                        label: const Text('Continue'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                        ),
                      ),
                    ),
                  if (!isCurrentConversation) const SizedBox(width: 8),
                  Expanded(
                    child: TextButton.icon(
                      onPressed: () => _showConversationDetails(conversationId, messages),
                      icon: Icon(Icons.visibility_outlined, size: 16),
                      label: const Text('View'),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _continueConversation(String conversationId, List<ConversationMessage> messages) {
    setState(() {
      _currentConversationId = conversationId;
      _currentConversation = List.from(messages);
      _showHistory = false;
      _textController.clear();
      _response = messages.isNotEmpty ? null : null; // Clear response to show fresh UI
    });
    debugPrint('▶️ Continuing conversation: $conversationId with ${messages.length} messages');
    
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Continuing conversation with ${messages.length} ${messages.length == 1 ? "message" : "messages"}'),
        duration: const Duration(seconds: 2),
        backgroundColor: Theme.of(context).colorScheme.primary,
      ),
    );
  }

  void _showConversationDetails(String conversationId, List<ConversationMessage> messages) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.9,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        expand: false,
        builder: (context, scrollController) => Container(
          padding: AppSpacing.paddingMd,
          child: Column(
            children: [
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.outline,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Conversation Details',
                      style: context.textStyles.headlineSmall?.copyWith(
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
                  if (conversationId != _currentConversationId)
                    FilledButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        _continueConversation(conversationId, messages);
                      },
                      icon: Icon(Icons.play_arrow, size: 18),
                      label: const Text('Continue'),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Expanded(
                child: ListView.builder(
                  controller: scrollController,
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final message = messages[index];
                    return _buildHistoryItem(message);
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHistoryItem(ConversationMessage message) {
    final hasFullAnalysis = message.fullAnalysis != null;
    
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: AppSpacing.paddingMd,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.access_time,
                  size: 16,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Text(
                  _formatTimestamp(message.timestamp),
                  style: context.textStyles.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                if (message.primaryEmotion != null) ...[
                  const SizedBox(width: 16),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${message.primaryEmotion} • ${message.intensity}',
                      style: context.textStyles.labelSmall?.copyWith(
                        color: Theme.of(context).colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.person,
                    size: 16,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      message.userMessage,
                      style: context.textStyles.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.psychology,
                    size: 16,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      message.responseText,
                      style: context.textStyles.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (hasFullAnalysis)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: TextButton.icon(
                  onPressed: () => _showFullAnalysis(message),
                  icon: Icon(Icons.analytics_outlined, size: 16),
                  label: const Text('View Full Analysis'),
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _formatTimestamp(DateTime timestamp) {
    final now = DateTime.now();
    final difference = now.difference(timestamp);
    
    if (difference.inMinutes < 1) {
      return 'Just now';
    } else if (difference.inHours < 1) {
      return '${difference.inMinutes}m ago';
    } else if (difference.inDays < 1) {
      return '${difference.inHours}h ago';
    } else if (difference.inDays < 7) {
      return '${difference.inDays}d ago';
    } else {
      return '${timestamp.day}/${timestamp.month}/${timestamp.year}';
    }
  }

  void _showFullAnalysis(ConversationMessage message) {
    if (message.fullAnalysis == null) return;
    
    final analysis = message.fullAnalysis!;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.9,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        expand: false,
        builder: (context, scrollController) => Container(
          padding: AppSpacing.paddingMd,
          child: Column(
            children: [
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.outline,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Text(
                'Full Analysis',
                style: context.textStyles.headlineSmall?.copyWith(
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: ListView(
                  controller: scrollController,
                  children: [
                    _buildAnalysisSection('Summary', analysis['summary']),
                    _buildAnalysisSection('Primary Emotion', analysis['primaryEmotion']),
                    _buildAnalysisSection('Intensity', analysis['intensity']),
                    _buildAnalysisSection('Emotional Reflection', analysis['emotionalReflection']),
                    if (analysis['keyPoints'] != null && (analysis['keyPoints'] as List).isNotEmpty)
                      _buildAnalysisListSection('Key Points', List<String>.from(analysis['keyPoints'])),
                    if (analysis['nextSteps'] != null && (analysis['nextSteps'] as List).isNotEmpty)
                      _buildAnalysisListSection('Next Steps', List<String>.from(analysis['nextSteps'])),
                    _buildAnalysisSection('Gentle Question', analysis['gentleQuestion']),
                    _buildAnalysisSection('Daily Echo', analysis['dailyEcho']),
                    _buildAnalysisSection('Voice Reflection', analysis['voiceReflectionScript']),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAnalysisSection(String title, String? content) {
    if (content == null || content.isEmpty) return const SizedBox.shrink();
    
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title.toUpperCase(),
            style: context.textStyles.labelMedium?.copyWith(
              color: Theme.of(context).colorScheme.primary,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            content,
            style: context.textStyles.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurface,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAnalysisListSection(String title, List<String> items) {
    if (items.isEmpty) return const SizedBox.shrink();
    
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title.toUpperCase(),
            style: context.textStyles.labelMedium?.copyWith(
              color: Theme.of(context).colorScheme.primary,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 8),
          ...items.map((item) => Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  margin: const EdgeInsets.only(top: 6),
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    item,
                    style: context.textStyles.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurface,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          )),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const SizedBox(width: 48),
            Expanded(
              child: Column(
                children: [
                  Text(
                    '🌙 EchoMind',
                    style: context.textStyles.headlineLarge?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Your calm thinking companion',
                    style: context.textStyles.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
            IconButton(
              icon: Icon(Icons.history, color: Theme.of(context).colorScheme.primary),
              onPressed: () => setState(() => _showHistory = true),
              tooltip: 'View history',
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildInputSection() {
    return Card(
      child: Padding(
        padding: AppSpacing.paddingMd,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.psychology_outlined,
                  size: 20,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  'Share your thoughts',
                  style: context.textStyles.titleMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _textController,
              maxLines: 8,
              decoration: InputDecoration(
                hintText: 'Type or speak what\'s on your mind...',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(
                    color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.3),
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(
                    color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.3),
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(
                    color: Theme.of(context).colorScheme.primary,
                    width: 2,
                  ),
                ),
                filled: true,
                fillColor: Theme.of(context).colorScheme.surface,
              ),
              style: context.textStyles.bodyLarge,
            ),
            const SizedBox(height: 16),
            Center(
              child: InkWell(
                onTap: _toggleListening,
                borderRadius: BorderRadius.circular(40),
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: _isListening 
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.primaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    _isListening ? Icons.mic : Icons.mic_none,
                    size: 32,
                    color: _isListening
                      ? Theme.of(context).colorScheme.onPrimary
                      : Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
            ),
            if (_isListening)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Center(
                  child: Text(
                    'Listening...',
                    style: context.textStyles.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionButtons() {
    return Column(
      children: [
        if (_currentConversation.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.chat_bubble,
                    size: 16,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Continuing conversation • ${_currentConversation.length} ${_currentConversation.length == 1 ? "message" : "messages"}',
                    style: context.textStyles.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _clearAll,
                icon: Icon(Icons.add_circle_outline, color: Theme.of(context).colorScheme.primary),
                label: Text(
                  'New Chat',
                  style: TextStyle(color: Theme.of(context).colorScheme.primary),
                ),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  side: BorderSide(color: Theme.of(context).colorScheme.primary),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              flex: 2,
              child: ElevatedButton.icon(
                onPressed: _isLoading ? null : _analyzeThought,
                icon: const Icon(Icons.auto_awesome),
                label: Text(_currentConversation.isEmpty ? 'Reflect' : 'Continue'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildLoadingIndicator() {
    return Center(
      child: Column(
        children: [
          CircularProgressIndicator(
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(height: 16),
          Text(
            'Processing your thoughts...',
            style: context.textStyles.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSpeakingIndicator() {
    return Card(
      color: Theme.of(context).colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.volume_up,
              color: Theme.of(context).colorScheme.primary,
              size: 24,
            ),
            const SizedBox(width: 12),
            Text(
              'EchoMind is speaking...',
              style: context.textStyles.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onPrimaryContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 12),
            IconButton(
              icon: Icon(Icons.stop_circle, color: Theme.of(context).colorScheme.primary),
              onPressed: _stopSpeaking,
              tooltip: 'Stop speaking',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildResponse() {
    if (_response == null) return const SizedBox.shrink();

    if (_response is ChatResponse) {
      return _buildChatResponse(_response as ChatResponse);
    } else if (_response is ReflectionResponse) {
      return _buildReflectionAnalysis(_response as ReflectionResponse);
    }
    
    return const SizedBox.shrink();
  }

  Widget _buildChatResponse(ChatResponse chat) {
    return Card(
      child: Padding(
        padding: AppSpacing.paddingLg,
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Icon(
                  Icons.chat_bubble_outline,
                  size: 32,
                  color: Theme.of(context).colorScheme.primary,
                ),
                IconButton(
                  icon: Icon(
                    _isSpeaking ? Icons.stop_circle : Icons.volume_up,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  onPressed: () => _isSpeaking ? _stopSpeaking() : _speak(chat.reply),
                  tooltip: _isSpeaking ? 'Stop' : 'Play response',
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              chat.reply,
              style: context.textStyles.bodyLarge?.copyWith(
                color: Theme.of(context).colorScheme.onSurface,
                height: 1.6,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReflectionAnalysis(ReflectionResponse analysis) {
    return Column(
      children: [
        _buildSpokenResponseCard(analysis),
        const SizedBox(height: 16),
        _buildDailyEchoCard(analysis),
        const SizedBox(height: 16),
        _buildEmotionalAnalysisCard(analysis),
        const SizedBox(height: 16),
        _buildSummaryCard(analysis),
        const SizedBox(height: 16),
        _buildKeyPointsCard(analysis),
        const SizedBox(height: 16),
        _buildNextStepsCard(analysis),
        const SizedBox(height: 16),
        _buildGentleQuestionCard(analysis),
      ],
    );
  }

  Widget _buildDailyEchoCard(ReflectionResponse analysis) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(
            Icons.auto_awesome,
            size: 28,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              analysis.dailyEcho,
              style: context.textStyles.titleMedium?.copyWith(
                color: Theme.of(context).colorScheme.onPrimaryContainer,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryCard(ReflectionResponse analysis) {
    return Card(
      child: Padding(
        padding: AppSpacing.paddingMd,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.lightbulb_outline,
                  size: 20,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  'SUMMARY',
                  style: context.textStyles.labelMedium?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                    letterSpacing: 1.2,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              analysis.summary,
              style: context.textStyles.bodyLarge?.copyWith(
                color: Theme.of(context).colorScheme.onSurface,
                height: 1.6,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmotionalAnalysisCard(ReflectionResponse analysis) {
    final intensity = analysis.intensity.toLowerCase();
    Color intensityColor;
    IconData intensityIcon;
    
    if (intensity.contains('high')) {
      intensityColor = Colors.red;
      intensityIcon = Icons.emergency;
    } else if (intensity.contains('medium')) {
      intensityColor = Colors.orange;
      intensityIcon = Icons.warning_amber;
    } else {
      intensityColor = Colors.green;
      intensityIcon = Icons.check_circle;
    }

    return Card(
      child: Padding(
        padding: AppSpacing.paddingMd,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.psychology,
                  size: 20,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  'EMOTIONAL STATE',
                  style: context.textStyles.labelMedium?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                    letterSpacing: 1.2,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'EMOTION',
                          style: context.textStyles.labelSmall?.copyWith(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          analysis.primaryEmotion,
                          style: context.textStyles.titleMedium?.semiBold.copyWith(
                            color: Theme.of(context).colorScheme.onPrimaryContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      color: intensityColor.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'INTENSITY',
                          style: context.textStyles.labelSmall?.copyWith(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(intensityIcon, color: intensityColor, size: 16),
                            const SizedBox(width: 6),
                            Text(
                              analysis.intensity,
                              style: context.textStyles.titleMedium?.semiBold.copyWith(
                                color: intensityColor,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              analysis.emotionalReflection,
              style: context.textStyles.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurface,
                height: 1.6,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildKeyPointsCard(ReflectionResponse analysis) {
    if (analysis.keyPoints.isEmpty) return const SizedBox.shrink();

    return Card(
      child: Padding(
        padding: AppSpacing.paddingMd,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.checklist,
                  size: 20,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  'KEY POINTS',
                  style: context.textStyles.labelMedium?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                    letterSpacing: 1.2,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ...analysis.keyPoints.map((point) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    margin: const EdgeInsets.only(top: 6),
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primary,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      point,
                      style: context.textStyles.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurface,
                        height: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
            )),
          ],
        ),
      ),
    );
  }

  Widget _buildNextStepsCard(ReflectionResponse analysis) {
    if (analysis.nextSteps.isEmpty) return const SizedBox.shrink();

    return Card(
      child: Padding(
        padding: AppSpacing.paddingMd,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.arrow_forward,
                  size: 20,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  'NEXT STEPS',
                  style: context.textStyles.labelMedium?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                    letterSpacing: 1.2,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ...analysis.nextSteps.asMap().entries.map((entry) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    margin: const EdgeInsets.only(top: 2),
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primaryContainer,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '${entry.key + 1}',
                      style: context.textStyles.labelSmall?.semiBold.copyWith(
                        color: Theme.of(context).colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      entry.value,
                      style: context.textStyles.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurface,
                        height: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
            )),
          ],
        ),
      ),
    );
  }

  Widget _buildGentleQuestionCard(ReflectionResponse analysis) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: Theme.of(context).colorScheme.tertiary.withValues(alpha: 0.3),
          width: 2,
        ),
      ),
      child: Column(
        children: [
          Icon(
            Icons.question_mark_rounded,
            size: 32,
            color: Theme.of(context).colorScheme.tertiary,
          ),
          const SizedBox(height: 12),
          Text(
            analysis.gentleQuestion,
            style: context.textStyles.titleMedium?.copyWith(
              color: Theme.of(context).colorScheme.onTertiaryContainer,
              height: 1.5,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildSpokenResponseCard(ReflectionResponse analysis) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.record_voice_over,
                    size: 28,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'EchoMind says:',
                    style: context.textStyles.titleMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onPrimaryContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              IconButton(
                icon: Icon(
                  _isSpeaking ? Icons.stop_circle : Icons.volume_up,
                  color: Theme.of(context).colorScheme.primary,
                ),
                onPressed: () => _isSpeaking ? _stopSpeaking() : _speak(analysis.spokenResponse),
                tooltip: _isSpeaking ? 'Stop' : 'Play response',
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            analysis.spokenResponse,
            style: context.textStyles.bodyLarge?.copyWith(
              color: Theme.of(context).colorScheme.onPrimaryContainer,
              height: 1.6,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildVoiceReflectionCard(ReflectionResponse analysis) {
    IconData styleIcon;
    String styleLabel;
    
    switch (analysis.voiceStyle.toUpperCase()) {
      case 'CALM':
        styleIcon = Icons.spa;
        styleLabel = 'Calm';
        break;
      case 'ENCOURAGING':
        styleIcon = Icons.favorite;
        styleLabel = 'Encouraging';
        break;
      default:
        styleIcon = Icons.person;
        styleLabel = 'Neutral';
    }

    return Card(
      child: Padding(
        padding: AppSpacing.paddingMd,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.record_voice_over,
                  size: 20,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  'VOICE REFLECTION',
                  style: context.textStyles.labelMedium?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                    letterSpacing: 1.2,
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(styleIcon, size: 14, color: Theme.of(context).colorScheme.onSecondaryContainer),
                      const SizedBox(width: 4),
                      Text(
                        styleLabel,
                        style: context.textStyles.labelSmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSecondaryContainer,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                analysis.voiceReflectionScript,
                style: context.textStyles.bodyLarge?.copyWith(
                  color: Theme.of(context).colorScheme.onSurface,
                  height: 1.6,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
