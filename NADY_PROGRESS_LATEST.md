# NaDy — Laporan Progress, Kendala, dan Situasi Terbaru

**Tanggal Update:** 5 Desember 2026  
**Repository:** `https://github.com/atechforce/nady-prototype.git`  
**Branch Aktif:** `feature-monitoring` (Commit terbaru: `693da65`)  
**Workspace:** `D:\itk\semester 5\ippl\project\nady_prototype`

---

## 1. Posisi Tahap Saat Ini (Berdasarkan NaDy Planning)

Secara keseluruhan, **Tahap 1 sampai Tahap 8 sudah selesai diimplementasikan dan berhasil dijalankan (`flutter run`)**.

| Tahap | Deskripsi | Status | Catatan |
|-------|-----------|--------|---------|
| **Tahap 1** | Fondasi Firebase (`firebase_admin.js`, `fcm_service.js`) | ✅ Selesai | Terhubung ke `.env` & Firestore |
| **Tahap 2** | Registrasi & Unregister FCM Token Partner | ✅ Selesai | Token tersimpan di `users/{partnerUid}/fcmTokens` |
| **Tahap 3** | Uji FCM Langsung (`POST /api/notifications/send`) | ✅ Selesai | Terverifikasi diterima di emulator |
| **Tahap 4 & 5** | Integrasi Patient + Countdown 30s + Kontak Aktif | ✅ Selesai | `POST /api/alerts/trigger`, logcat `FLTFireMsgReceiver` terverifikasi |
| **Tahap 6** | Respons Partner Persisten (`emergency_alerts` & `alert_logs`) | ✅ Selesai | `PartnerHomeScreen` & `MonitoringScreen` sinkron tiap 5 detik |
| **Tahap 7** | Deteksi Ekspresi Wajah (Kamera + ML Kit) | ✅ Selesai | `FaceMonitor` + `AnxietyEngine` (bobot wajah 20%), sudah di-commit (`693da65`) & berhasil `flutter run` |
| **Tahap 8** | Riwayat Persisten, Aturan Sesi Free/Pro, & `AppConfig` Terpusat | ✅ Selesai | Free: 1 jam + pengingat 5 menit; Pro: tanpa batas; `AppConfig.backendBaseUrl` terpusat |

### Yang Tersisa (Opsional / Finalisasi):
1. **Merge `feature-monitoring` ke `main`** dan push ke `origin/main` jika siap rilis/demo.
2. **Uji di HP fisik** (opsional) dengan `--dart-define=BACKEND_URL=http://<IP_LAPTOP>:3000`.
3. **Update `README.md` / Dokumentasi SRS-SDD** jika diperlukan untuk pengumpulan tugas.

---

## 2. Kendala yang Ditemui & Solusi yang Sudah Diterapkan

| Kendala | Akar Masalah | Solusi / Status |
|---------|--------------|-----------------|
| **Gradle build gagal setelah tambah `camera`** (`Unexpected lock protocol`, `Unable to delete directory`) | Gradle daemon zombie mengunci cache di `D:\GradleCache\caches\9.3.1` setelah pemindahan `GRADLE_USER_HOME` dari Drive C ke Drive D | Matikan semua proses `java.exe`, hapus folder cache `9.3.1`, lalu build ulang ✅ |
| **Inkompatibilitas JDK 25 dengan Gradle** | Sistem menggunakan JDK 25 (`25.0.3`) yang tidak kompatibel saat mencoba Gradle 8.x | Mengarahkan Flutter ke **JDK 23** (`flutter config --jdk-dir="C:\Program Files\Java\jdk-23"`) ✅ |
| **Konflik versi AGP / Gradle / Kotlin** | Flutter mensyaratkan AGP ≥ `8.11.1` & Gradle ≥ `8.14`, sedangkan `firebase-auth` membutuhkan metadata Kotlin `2.4.0` | Mempertahankan konfigurasi **AGP `9.1.0` + Gradle `9.3.1` + Kotlin `2.4.0`** bersama **JDK 23** ✅ |
| **Ruang Drive C hampir penuh** | Cache Gradle & Pub memakan banyak ruang di `C:` | Dialihkan ke Drive D: `GRADLE_USER_HOME=D:\GradleCache`, `PUB_CACHE=D:\PubCache`, AVD di `D:\Android\avd\` ✅ |

---

## 3. Situasi Terbaru Saat Ini

- **Status Kode & Git:** Working tree bersih (`git status` kosong) di branch `feature-monitoring` pada commit `693da65`.
- **Status Build & Run:** `flutter build apk --debug` dan `flutter run` sudah berhasil berjalan tanpa error Gradle.
- **Lingkungan Aktif:**
  - `GRADLE_USER_HOME` = `D:\GradleCache`
  - `PUB_CACHE` = `D:\PubCache`
  - Flutter JDK = `C:\Program Files\Java\jdk-23`
  - Backend URL default (emulator) = `http://10.0.2.2:3000` (via `AppConfig.backendBaseUrl`).

---

## 4. Rekomendasi Langkah Berikutnya

1. **Verifikasi fungsi kamera di emulator/HP** (jika belum sempat dicek detail): pastikan izin kamera diberikan saat sesi monitoring dimulai dan skor wajah (`face`) muncul di daftar sumber sensor.
2. **Merge ke `main`** jika semua sudah dirasa aman untuk demo:
   ```powershell
   git checkout main
   git merge feature-monitoring
   git push origin main
   ```
