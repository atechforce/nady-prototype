import 'dart:async';

import 'package:flutter/material.dart';
import '../data/education_data.dart';
import '../models/education_material.dart';
import '../services/education_progress_service.dart';
import 'chatbot_screen.dart';

class EducationScreen extends StatelessWidget {
  const EducationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Edukasi Anxiety')),
      body: StreamBuilder<Map<String, Map<String, dynamic>>>(
        stream: EducationProgressService().watchProgress(),
        builder: (context, snapshot) {
          final progress = snapshot.data ?? {};
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: educationMaterials.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, i) {
              final m = educationMaterials[i];
              final item = progress[m.title];
              final isFavorite = item?['isFavorite'] == true;
              final isRead = item?['isRead'] == true;
              return Card(
                elevation: 0,
                color: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
                child: ListTile(
                  leading: Icon(m.icon,
                      color: Theme.of(context).colorScheme.primary),
                  title: Row(
                    children: [
                      Expanded(
                        child: Text(m.title,
                            style: const TextStyle(fontWeight: FontWeight.w600)),
                      ),
                      if (isFavorite)
                        const Icon(Icons.star, size: 18, color: Colors.amber),
                      if (isRead)
                        const Padding(
                          padding: EdgeInsets.only(left: 5),
                          child: Icon(Icons.check_circle,
                              size: 18, color: Colors.green),
                        ),
                    ],
                  ),
                  subtitle: Text(m.summary),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => EducationDetailScreen(material: m)),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class EducationDetailScreen extends StatefulWidget {
  final EducationMaterial material;
  const EducationDetailScreen({super.key, required this.material});

  @override
  State<EducationDetailScreen> createState() => _EducationDetailScreenState();
}

class _EducationDetailScreenState extends State<EducationDetailScreen> {
  final _progressService = EducationProgressService();
  bool _isFavorite = false;
  bool _loadingFavorite = true;

  @override
  void initState() {
    super.initState();
    unawaited(_loadProgress());
    unawaited(_progressService.markRead(widget.material.title));
  }

  Future<void> _loadProgress() async {
    final data = await _progressService.get(widget.material.title);
    if (!mounted) return;
    setState(() {
      _isFavorite = data?['isFavorite'] == true;
      _loadingFavorite = false;
    });
  }

  Future<void> _toggleFavorite() async {
    final next = !_isFavorite;
    setState(() => _isFavorite = next);
    try {
      await _progressService.setFavorite(widget.material.title, next);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(next
            ? 'Materi ditambahkan ke favorit.'
            : 'Materi dihapus dari favorit.')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isFavorite = !next);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal menyimpan favorit: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.material.category),
        actions: [
          IconButton(
            tooltip: 'Favorit',
            onPressed: _loadingFavorite ? null : _toggleFavorite,
            icon: Icon(_isFavorite ? Icons.star : Icons.star_border),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.material.title,
                style: const TextStyle(
                    fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            Text(widget.material.content,
                style: const TextStyle(fontSize: 16, height: 1.5)),
            const SizedBox(height: 24),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.amber.shade50,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text(
                'Materi ini bersifat informatif dan bukan pengganti '
                'tenaga profesional.',
                style: TextStyle(fontSize: 13),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ChatbotScreen(
                        initialPrompt:
                            'Tolong jelaskan lebih sederhana tentang "${widget.material.title}": ${widget.material.summary}',
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.auto_awesome),
                label: const Text('Jelaskan lagi dengan NaDy'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
