import 'package:flutter/material.dart';
import '../data/chatbot_demo_data.dart';
import '../services/chat_service.dart';

class _Message {
  final String text;
  final bool fromUser;
  final bool offline; // jawaban cadangan (kata kunci), bukan dari AI
  final bool crisis; // respons penanganan krisis dari aplikasi
  final bool greeting;

  _Message(
    this.text,
    this.fromUser, {
    this.offline = false,
    this.crisis = false,
    this.greeting = false,
  });
}

enum _Mode { unknown, ai, offline }

class ChatbotScreen extends StatefulWidget {
  final String? initialPrompt;

  const ChatbotScreen({super.key, this.initialPrompt});

  @override
  State<ChatbotScreen> createState() => _ChatbotScreenState();
}

class _ChatbotScreenState extends State<ChatbotScreen> {
  static const int _maxChars = 500;

  final _controller = TextEditingController();
  final _scroll = ScrollController();
  final List<_Message> _messages = [];

  bool _sending = false;
  _Mode _mode = _Mode.unknown;
  String? _lastError;

  @override
  void initState() {
    super.initState();
    _resetConversation(notify: false);
    if (widget.initialPrompt != null &&
        widget.initialPrompt!.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _controller.text = widget.initialPrompt!.trim();
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _resetConversation({bool notify = true}) {
    void reset() {
      _messages
        ..clear()
        ..add(_Message(
          'Halo, aku NaDy. Ceritakan apa yang kamu rasakan, atau tanyakan '
          'seputar kecemasan, napas, panik, dan grounding. Aku pendamping '
          'edukasi, bukan pengganti tenaga profesional.',
          false,
          greeting: true,
        ));
      _mode = _Mode.unknown;
      _lastError = null;
    }

    if (notify) {
      setState(reset);
    } else {
      reset();
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  /// Riwayat untuk server: maksimal 10 giliran, dimulai dari giliran 'user'
  /// (backend menolak riwayat lebih dari 10).
  List<ChatTurn> _buildHistory() {
    // Pesan terakhir adalah pesan pengguna yang baru, dikirim terpisah.
    final past = _messages
        .sublist(0, _messages.length - 1)
        .where((m) => !m.greeting)
        .toList();
    final recent = past.length > 10 ? past.sublist(past.length - 10) : past;
    return recent
        .skipWhile((m) => !m.fromUser)
        .map((m) => ChatTurn(m.fromUser ? 'user' : 'model', m.text))
        .toList();
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
    if (text.length > _maxChars) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pesan maksimal 500 karakter.')),
      );
      return;
    }

    _controller.clear();
    setState(() => _messages.add(_Message(text, true)));
    _scrollToEnd();

    // Penanganan krisis dilakukan di aplikasi, sebelum pesan dikirim ke AI
    // (UC-005 alternatif 3b di SRS).
    final lower = text.toLowerCase();
    if (crisisKeywords.any((k) => lower.contains(k))) {
      setState(() => _messages.add(_Message(crisisReply, false, crisis: true)));
      _scrollToEnd();
      return;
    }

    setState(() => _sending = true);
    final history = _buildHistory();
    try {
      final reply = await ChatService.send(text, history);
      if (!mounted) return;
      setState(() {
        _messages.add(_Message(reply, false));
        _mode = _Mode.ai;
        _lastError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _messages.add(_Message(getDemoReply(text), false, offline: true));
        _mode = _Mode.offline;
        _lastError = e.toString();
      });
    } finally {
      if (mounted) setState(() => _sending = false);
      _scrollToEnd();
    }
  }

  Future<void> _editServer() async {
    final c = TextEditingController(text: ChatService.baseUrl);
    String? result;
    bool testing = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Alamat server chatbot'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: c,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'URL server',
                    hintText: 'http://10.0.2.2:3000',
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Emulator: http://10.0.2.2:3000\n'
                  'HP via USB (adb reverse): http://127.0.0.1:3000\n'
                  'HP via Wi-Fi: http://IP-LAPTOP:3000',
                  style: TextStyle(fontSize: 11, color: Colors.black54),
                ),
                if (result != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(result ?? '',
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: testing
                  ? null
                  : () async {
                      setD(() {
                        testing = true;
                        result = null;
                      });
                      ChatService.setBaseUrl(c.text);
                      final ok = await ChatService.ping();
                      setD(() {
                        testing = false;
                        result = ok
                            ? 'Server terjangkau.'
                            : 'Server tidak terjangkau. Cek alamat, server '
                                'menyala, dan jaringan.';
                      });
                    },
              child: Text(testing ? 'Menguji...' : 'Tes koneksi'),
            ),
            FilledButton(
              onPressed: () {
                ChatService.setBaseUrl(c.text);
                Navigator.pop(ctx);
              },
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _statusBanner() {
    late final String text;
    late final Color color;
    switch (_mode) {
      case _Mode.unknown:
        text = 'Chatbot AI (Gemini lewat server NaDy). Pesanmu dikirim ke '
            'server dan layanan Gemini. Bukan pengganti tenaga profesional.';
        color = Colors.amber.shade50;
      case _Mode.ai:
        text = 'Terhubung ke AI (Gemini lewat server NaDy). Bukan pengganti '
            'tenaga profesional.';
        color = Colors.green.shade50;
      case _Mode.offline:
        text = 'Server AI tidak terjangkau, memakai jawaban kata kunci '
            '(mode offline).'
            '${_lastError == null ? '' : '\n$_lastError'}';
        color = Colors.orange.shade50;
    }
    return Container(
      width: double.infinity,
      color: color,
      padding: const EdgeInsets.all(8),
      child: Text(
        text,
        style: const TextStyle(fontSize: 12),
        textAlign: TextAlign.center,
      ),
    );
  }

  Widget _bubble(_Message m) {
    final color = Theme.of(context).colorScheme;
    Color background;
    Color foreground;
    if (m.fromUser) {
      background = color.primary;
      foreground = Colors.white;
    } else if (m.crisis) {
      background = Colors.red.shade50;
      foreground = Colors.black87;
    } else {
      background = Colors.white;
      foreground = Colors.black87;
    }
    return Align(
      alignment: m.fromUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.all(12),
        constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.78),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectableText(m.text, style: TextStyle(color: foreground)),
            if (m.offline)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text('(jawaban offline berbasis kata kunci)',
                    style: TextStyle(fontSize: 10, color: Colors.black45)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _typingBubble() => Align(
        alignment: Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 10),
              Text('NaDy sedang mengetik...',
                  style: TextStyle(fontSize: 12, color: Colors.black54)),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final count = _messages.length + (_sending ? 1 : 0);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Chatbot NaDy'),
        actions: [
          IconButton(
            tooltip: 'Mulai percakapan baru',
            icon: const Icon(Icons.refresh),
            onPressed: _sending ? null : _resetConversation,
          ),
          IconButton(
            tooltip: 'Alamat server',
            icon: const Icon(Icons.dns_outlined),
            onPressed: _editServer,
          ),
        ],
      ),
      body: Column(
        children: [
          _statusBanner(),
          Expanded(
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.all(16),
              itemCount: count,
              itemBuilder: (context, i) {
                if (i >= _messages.length) return _typingBubble();
                return _bubble(_messages[i]);
              },
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      maxLength: _maxChars,
                      buildCounter: (context,
                              {required currentLength,
                              required isFocused,
                              required maxLength}) =>
                          null,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: const InputDecoration(
                        hintText: 'Ceritakan atau tanyakan sesuatu...',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _sending ? null : _send,
                    icon: const Icon(Icons.send),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}