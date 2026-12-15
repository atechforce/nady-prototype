import 'package:flutter/material.dart';
import '../widgets/feature_card.dart';
import 'chatbot_screen.dart';
import 'contacts_screen.dart';
import 'education_screen.dart';
import 'fcm_test_screen.dart';
import 'monitoring_screen.dart';
import 'profile_screen.dart';
import 'role_selection_screen.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  void _go(BuildContext context, Widget page) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    const primaryBlue = Color(0xFF1677FF);

    final items = <(IconData, String, String, Color, Widget)>[
      (
        Icons.person_rounded,
        'Profil & Paket',
        'Data pengguna & langganan',
        primaryBlue,
        const ProfileScreen(),
      ),
      (
        Icons.menu_book_rounded,
        'Edukasi',
        'Materi & teknik tenang',
        const Color(0xFF0EA5E9),
        const EducationScreen(),
      ),
      (
        Icons.chat_bubble_rounded,
        'Chatbot NaDy',
        'Teman bicara AI',
        const Color(0xFF2563EB),
        const ChatbotScreen(),
      ),
      (
        Icons.contacts_rounded,
        'Kontak Darurat',
        'Orang terdekat',
        const Color(0xFFF59E0B),
        const ContactsScreen(),
      ),
      (
        Icons.monitor_heart_rounded,
        'Sesi Monitoring',
        'Pantau kondisi real-time',
        const Color(0xFF10B981),
        const MonitoringScreen(),
      ),
    ];

    return Scaffold(
      backgroundColor: primaryBlue,
      appBar: AppBar(
        title: const Text('NaDy'),
        actions: [
          IconButton(
            tooltip: 'Uji notifikasi',
            icon: const Icon(Icons.notifications_none_rounded),
            onPressed: () => _go(context, const FcmTestScreen()),
          ),
          IconButton(
            tooltip: 'Keluar',
            icon: const Icon(Icons.logout_rounded),
            onPressed: () => logoutToRoleSelection(context),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Halo, Selamat Datang!',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'Bagaimana kabarmu hari ini? NaDy siap menemani.',
                  style: TextStyle(
                    fontSize: 13.5,
                    color: Color(0xFFE0ECFF),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: const BoxDecoration(
                color: Color(0xFFF2F6FC),
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(28),
                  topRight: Radius.circular(28),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(left: 4, bottom: 12),
                      child: Text(
                        'Menu Utama',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF1E293B),
                        ),
                      ),
                    ),
                    Expanded(
                      child: GridView.count(
                        crossAxisCount: 2,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        childAspectRatio: 1.08,
                        children: [
                          for (final item in items)
                            FeatureCard(
                              icon: item.$1,
                              title: item.$2,
                              subtitle: item.$3,
                              accentColor: item.$4,
                              onTap: () => _go(context, item.$5),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Center(
                      child: Text(
                        'Pendamping kesehatan mental • Bukan alat diagnosis medis',
                        style:
                            TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
