import 'package:flutter_test/flutter_test.dart';
import 'package:nady_prototype/data/education_data.dart';
import 'package:nady_prototype/services/anxiety_engine.dart';

void main() {
  group('AnxietyEngine configuration & thresholds', () {
    test('uses expected calibration, sustain, and threshold constants', () {
      expect(AnxietyEngine.calibrationSeconds, 30);
      expect(AnxietyEngine.sustainSeconds, 20);
      expect(AnxietyEngine.detectThreshold, 60);
      expect(AnxietyEngine.watchThreshold, 45);
      expect(AnxietyEngine.sampleRate, 16000);
    });

    test('EngineSnapshot holds status and source readings accurately', () {
      const snapshot = EngineSnapshot(
        status: EngineStatus.watchful,
        composite: 52.5,
        sources: [
          SourceReading(
            id: SourceId.voiceTone,
            title: 'Nada suara',
            detail: 'Normal',
            score: 50.0,
            weight: 0.25,
          ),
          SourceReading(
            id: SourceId.face,
            title: 'Ekspresi wajah',
            detail: 'Wajah terdeteksi',
            score: 55.0,
            weight: 0.20,
          ),
        ],
        lowAccuracy: false,
        calibrationLeft: 0,
        noisy: false,
        moving: false,
        availableSources: 2,
      );

      expect(snapshot.status, EngineStatus.watchful);
      expect(snapshot.composite, 52.5);
      expect(snapshot.availableSources, 2);
      expect(snapshot.sources.length, 2);
    });
  });

  group('Education local data', () {
    test('education materials are non-empty', () {
      expect(educationMaterials, isNotEmpty);
      for (final item in educationMaterials) {
        expect(item.title, isNotEmpty);
        expect(item.summary, isNotEmpty);
      }
    });
  });
}
