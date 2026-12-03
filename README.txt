SONGNMFY — PAKET APLIKASI WEB

ISI PAKET
- START-SONGNMFY.bat dan START-SONGNMFY.ps1: launcher lokal Windows.
- songnmfy/: aplikasi web dan asetnya.
- .github/workflows/deploy.yml: deployment otomatis ke GitHub Pages.
- index.html: pengarah ke aplikasi di folder songnmfy/.

MENJALANKAN DI WINDOWS (TANPA PYTHON)
1. Ekstrak ZIP ke folder biasa.
2. Buka folder SONGNMFY hasil ekstrak.
3. Klik dua kali START-SONGNMFY.bat.
4. Browser membuka http://127.0.0.1:8000/songnmfy/.
5. Biarkan jendela PowerShell tetap terbuka selama aplikasi dipakai.
6. Untuk berhenti, tekan Ctrl+C pada jendela PowerShell.
7. Launcher Windows menyediakan proxy lokal untuk unggah audio Cover ke Kie.ai. Pesan “Proxy unggah audio Kie.ai lokal: AKTIF” harus tampil di jendela PowerShell.

MENGUNGGAH KE GITHUB PAGES
1. Buat repository GitHub baru dan gunakan branch bernama main.
2. Unggah ISI folder SONGNMFY ini ke root repository (jangan unggah folder SONGNMFY sebagai folder bertingkat).
3. Buka Settings > Pages, lalu pada Build and deployment pilih Source: GitHub Actions.
4. Pastikan file .github/workflows/deploy.yml ikut terunggah ke repository.
5. Buka tab Actions dan tunggu workflow “Deploy SONGNMFY to GitHub Pages” selesai dengan status berhasil.
6. Buka alamat Pages yang ditampilkan GitHub. Halaman root akan mengarahkan browser ke aplikasi di /songnmfy/.

FITUR EDIT AUDIO COVER
- Pada menu Cover, pilih file audio sumber terlebih dahulu. Menu Pengaturan Audio Cover dapat dibuka/ditutup dan secara default tersembunyi.
- Atur Speed pada rentang -5x sampai +5x. Setiap langkah mengubah kecepatan sebesar 15 poin persentase: -5x = 25%, 0x = 100%, dan +5x = 175%.
- Pitch tersedia pada rentang -7 sampai +7 semitone. Tempo Asal dan Tempo Target tersedia pada rentang 60–200 BPM; nilai awal keduanya 120 BPM.
- Setiap perubahan Speed, Pitch, BPM Asal, atau BPM Target otomatis memproses pratinjau baru setelah kontrol berhenti diubah. Putar audio pada kotak di atas pengaturan untuk mendengarkan hasil terbaru.
- Hasil edit terbaru otomatis disimpan ke Library dan digunakan untuk bahan Cover. Tidak ada tombol Terapkan pada alur ini.
- Speed mengubah kecepatan sekaligus nada. Pitch mengubah tinggi nada secara terpisah. Tempo mengubah durasi/ketukan berdasarkan BPM asal dan BPM target.
- Pemrosesan dilakukan di browser sebelum file dikirim ke API Cover. Audio yang tidak diubah tetap menggunakan file asli. Setiap pratinjau baru mengganti sumber pemutar di atas pengaturan. Aplikasi memeriksa durasi hasil untuk memastikan Speed dan Tempo benar-benar diterapkan.
- Hasil pemrosesan yang diubah dikonversi menjadi MP3 stereo 44,1 kHz / 192 kbps untuk mengurangi kehilangan detail tambahan saat pemrosesan. Pengolahan file yang diubah memerlukan koneksi internet untuk memuat encoder MP3 LAMEJS 1.2.1 dari CDN. Jika CDN pertama gagal, aplikasi mencoba CDN cadangan; pengaturan netral memakai file asli tanpa konversi.
- Saat Buat Cover, aplikasi mengirim pengaturan prioritas sumber: audio_weight 1.00, weirdness_constraint 0.00, variety 0, dan style_weight 0.35. Ini mengarahkan layanan agar lebih mengutamakan fitur audio sumber dan mengurangi variasi kreatif. Hasil nada/vokal tetap bergantung pada kemampuan model Cover dan kualitas rekaman sumber.
- Pada aplikasi Windows, unggahan file Cover dikirim ke proxy lokal PowerShell pada 127.0.0.1, lalu diteruskan ke endpoint unggah Kie.ai. Pastikan jendela PowerShell tetap terbuka dan internet aktif.

CATATAN KONEKSI INTERNET DAN API
- GitHub Pages meng-host file frontend statis; GitHub Pages bukan backend/API server.
- Aplikasi dapat memanggil layanan API melalui internet, tetapi API Base URL, API key, dan endpoint yang dibutuhkan harus diisi pada Pengaturan aplikasi.
- Pada GitHub Pages, launcher PowerShell lokal tidak ikut berjalan. Jika endpoint unggah Kie.ai menolak CORS dari domain Pages, diperlukan backend/proxy HTTPS milik Anda sendiri. Jangan menaruh API Key di file JavaScript/HTML atau repository publik.
- Jangan menulis API key rahasia ke file JavaScript/HTML atau melakukan commit nilai rahasia ke repository publik. Masukkan kredensial melalui Pengaturan aplikasi di browser.
- Font dari Google Fonts memerlukan koneksi internet; aplikasi tetap memuat font fallback ketika layanan font tidak tersedia.

BATASAN PAKET
Paket ini berisi hasil build frontend yang diekstrak dari browser, bukan source project asli dan bukan backend. Karena itu perubahan hanya dilakukan pada antarmuka, aset, path publikasi, dan konfigurasi deployment yang tersedia dalam paket.

Gunakan hanya kode, aset, API, dan konten yang Anda miliki atau berhak gunakan.
