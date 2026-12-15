# Review Requirement dan Use Case NaDy

**Mahasiswa:** Dylan Sukma Yudha  
**NIM:** 11241027  
**Sumber:** SRS NaDy, SDD NaDy, dan source folder `nady_prototype`  
**Tanggal review:** 15 Desember 2026

## Legenda

- ☑ Terpenuhi pada source saat ini.
- ◐ Terpenuhi sebagian atau masih berupa simulasi/prototype.
- ☐ Belum terpenuhi.

## Review Use Case

| Status | ID | Use case | Review implementasi |
|---|---|---|---|
| ◐ | UC-001 | Mengaktifkan pemantauan di latar belakang | Monitoring, sensor, izin, kontak aktif, dan foreground notification tersedia. Namun foreground service belum memiliki task handler yang menjalankan engine di background isolate. |
| ◐ | UC-002 | Menambahkan orang terdekat | Validasi, undangan Partner, batas Free/Pro, dan penerimaan undangan tersedia. Resend undangan dan seluruh skenario duplikasi belum lengkap. |
| ◐ | UC-003 | Mengelola daftar orang terdekat | Daftar real-time dan hapus tersedia. Edit data, nonaktifkan, serta pengaturan prioritas belum tersedia di UI. |
| ◐ | UC-004 | Melihat sosialisasi penanganan | Lima materi dan detail materi tersedia offline karena dibundel di aplikasi. Riwayat baca/favorit belum tersedia. |
| ☑ | UC-005 | Bertanya ke AI jika kurang paham | Chatbot terhubung ke Gemini, memiliki fallback lokal, konteks materi, dan respons krisis berbasis kata kunci. Riwayat percakapan belum persisten. |
| ◐ | UC-006 | Berlangganan paket 24/7 nonstop | Alur paket bulanan/tahunan dan Midtrans sandbox tersedia. Verifikasi pembayaran belum production-grade dan belum ada expiry/renewal. |
| ☑ | UC-007 | Memakai versi gratis berhenti setelah 1 jam | Timer 1 jam, pengingat 5 menit, dan penghentian sesi tersedia. Durasi tidak berjalan aman jika proses aplikasi dihentikan paksa. |
| ◐ | UC-008 | Membaca ekspresi wajah | Kamera depan dan ML Kit tersedia. Skor masih heuristik dan belum mencakup semua fitur ekspresi yang disebut SDD. |
| ◐ | UC-009 | Menganalisis nada bicara | Pitch, variasi pitch, intensitas, baseline, dan pengurangan bobot saat bising tersedia. Noise filtering khusus belum benar-benar diterapkan. |
| ◐ | UC-010 | Membaca kecepatan bicara | Estimasi suku kata/detik dan pembanding baseline tersedia. Pengukuran masih pendekatan envelope/peak, bukan pengenalan kata. |
| ◐ | UC-011 | Mendeteksi jeda napas | Heuristik jeda suara tersedia dan bobot dikurangi saat banyak bergerak. Pemisahan napas dari suara/noise belum tervalidasi. |
| ◐ | UC-012 | Mendeteksi kekambuhan | Weighted score, baseline, minimal dua sumber, ambang, dan sustain duration tersedia. Ini rule-based prototype, bukan model AI klinis tervalidasi. |
| ◐ | UC-013 | Mengirim notifikasi otomatis | Countdown 30 detik, backend FCM, lokasi, log, dan eskalasi tersedia. SMS masih membuka composer; belum menjadi SMS otomatis. |
| ◐ | UC-014 | Menerima notifikasi kekambuhan | Partner menerima FCM, melihat alert, merespons, dan status disimpan. Fallback SMS otomatis dan background notification handling belum lengkap. |
| ☑ | UC-015 | Menjelaskan materi penanganan | Tombol “Jelaskan lagi” mengirim konteks materi ke chatbot Gemini dan fallback lokal. |

## Review Functional Requirement

| Status | ID | Requirement | Kesimpulan |
|---|---|---|---|
| ◐ | FR-01 | Pemantauan background | Core monitoring berjalan saat sesi aktif, tetapi background isolate belum lengkap. |
| ◐ | FR-02 | Menambahkan orang terdekat | Undangan Patient-Partner berjalan dengan Firebase/backend. |
| ◐ | FR-03 | Mengelola kontak darurat | Hapus dan daftar tersedia; edit, prioritas, dan nonaktifkan belum lengkap. |
| ☑ | FR-04 | Materi edukasi anxiety | Lima materi tersedia dan dapat dibuka tanpa internet. |
| ◐ | FR-05 | Konsultasi chatbot | Gemini dan fallback tersedia; history belum persisten dan endpoint chat belum wajib login. |
| ◐ | FR-06 | Paket 24/7/pembayaran | Sandbox tersedia; pembayaran nyata, validasi webhook, dan masa aktif belum tersedia. |
| ☑ | FR-07 | Sesi monitoring | Start/stop, summary, log, dan riwayat tersedia. |
| ◐ | FR-08 | Analisis ekspresi wajah | Kamera + ML Kit tersedia dengan fitur heuristik terbatas. |
| ◐ | FR-09 | Analisis nada bicara | Pitch/intensity tersedia, tetapi filtering/validasi akurasi terbatas. |
| ◐ | FR-10 | Kecepatan bicara | Estimasi rate tersedia dengan pendekatan envelope. |
| ◐ | FR-11 | Jeda napas | Heuristik audio tersedia, belum tervalidasi klinis. |
| ◐ | FR-12 | Anxiety score/fusion | Fusion berbobot dan baseline tersedia, belum merupakan AI tervalidasi. |
| ◐ | FR-13 | Notifikasi darurat | FCM tersedia; SMS otomatis dan retry offline belum terpenuhi penuh. |
| ☑ | FR-14 | Respons kontak | Partner dapat merespons dan response disimpan di Firestore. |
| ◐ | FR-15 | Penjelasan materi/chatbot | Gemini, fallback, dan crisis keyword tersedia; pengamanan endpoint perlu diperkuat. |

## Review Non-Functional Requirement

| Status | Kategori | Review |
|---|---|---|
| ◐ | Performance | Analisis dilakukan berkala dan frame kamera dibatasi, tetapi belum ada benchmark latency/baterai. |
| ◐ | Reliability | FCM dan fallback SMS composer tersedia, tetapi belum ada SMS otomatis/retry offline yang lengkap. |
| ◐ | Usability | Alur UI cukup jelas, tetapi belum ada hasil uji pengguna formal. |
| ◐ | Safety | Audio mentah tidak disimpan, tetapi pembayaran/client credential dan endpoint publik masih berisiko. |
| ☐ | Accuracy | Belum ada dataset, metrik, atau validasi klinis untuk menyatakan akurasi tinggi. |
| ◐ | Availability | Foreground notification ada, tetapi monitoring background mandiri belum selesai. |
| ☑ | Maintainability | Struktur `models`, `services`, `screens`, dan backend service sudah modular. |
| ◐ | Scalability/Compatibility | Modular, tetapi Web/Desktop tidak sepenuhnya kompatibel dengan `dart:io`, kamera, dan ML Kit. |

## Kesimpulan presentasi

NaDy layak dipresentasikan sebagai **prototype fungsional** dengan fitur utama edukasi,
chatbot, autentikasi, kontak Partner, monitoring sensor, dan notifikasi FCM. Jangan menyebut
deteksi sebagai diagnosis medis, jangan menyebut pembayaran sebagai transaksi produksi, dan
jangan menyebut SMS sebagai pengiriman otomatis. Tiga gap terbesar adalah background service,
SMS fallback otomatis, dan validasi pembayaran/akurasi AI.
