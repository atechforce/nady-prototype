enum PartnerResponse {
  none('Belum direspons'),
  calling('Kontak sedang menghubungi'),
  onTheWay('Kontak menuju lokasi'),
  unavailable('Kontak tidak bisa sekarang');

  final String label;
  const PartnerResponse(this.label);
}

class AlertEvent {
  final String patientName;
  final DateTime time;
  final double score;
  final List<String> contactNames;
  PartnerResponse response;

  AlertEvent({
    required this.patientName,
    required this.time,
    required this.score,
    required this.contactNames,
    this.response = PartnerResponse.none,
  });
}

class AlertStore {
  // Disimpan di memori selama aplikasi berjalan (prototype).
  static final List<AlertEvent> events = [];
  static void add(AlertEvent e) => events.insert(0, e);
}

class SessionRecord {
  final DateTime start;
  final int durationSeconds;
  final double average;
  final double peak;
  final int alerts;
  final int falseAlarms;
  final int sent;
  final String endReason;

  SessionRecord({
    required this.start,
    required this.durationSeconds,
    required this.average,
    required this.peak,
    required this.alerts,
    required this.falseAlarms,
    required this.sent,
    required this.endReason,
  });
}

class SessionHistory {
  static final List<SessionRecord> records = [];
  static void add(SessionRecord r) => records.insert(0, r);
}

String formatClock(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';