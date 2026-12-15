import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

/// Mengelola layanan latar belakang (Android Foreground Service) agar
/// pemantauan tetap aktif dan menampilkan notifikasi permanen.
class BackgroundMonitoringService {
  static bool _initialized = false;

  static void init() {
    if (_initialized || kIsWeb) return;
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'nady_monitoring_channel',
        channelName: 'NaDy Pemantauan Aktif',
        channelDescription:
            'Notifikasi menandakan pemantauan kecemasan NaDy sedang berjalan.',
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: true,
        playSound: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.repeat(5000),
        autoRunOnBoot: false,
        allowWakeLock: true,
        allowWifiLock: true,
      ),
    );
    _initialized = true;
  }

  static Future<void> start() async {
    if (kIsWeb) return;
    init();
    try {
      final perm =
          await FlutterForegroundTask.checkNotificationPermission();
      if (perm != NotificationPermission.granted) {
        await FlutterForegroundTask.requestNotificationPermission();
      }
      final isRunning = await FlutterForegroundTask.isRunningService;
      if (isRunning) return;

      await FlutterForegroundTask.startService(
        serviceId: 256,
        notificationTitle: 'Pemantauan aktif',
        notificationText: 'NaDy sedang memantau kondisi Anda di latar belakang.',
      );
    } catch (e) {
      debugPrint('Gagal memulai foreground service: $e');
    }
  }

  static Future<void> stop() async {
    if (kIsWeb) return;
    try {
      final isRunning = await FlutterForegroundTask.isRunningService;
      if (!isRunning) return;
      await FlutterForegroundTask.stopService();
    } catch (e) {
      debugPrint('Gagal menghentikan foreground service: $e');
    }
  }
}
