# Code ajanına verilecek ilk mesaj

Aşağıdaki metni Code'da, `D:\AI Projelerim\ReagentForever` klasörü açıkken yapıştırın.

```
Bu depo (D:\AI Projelerim\ReagentForever) WoW Forever için yazdığımız yeni bir addon: ReagentForever.
İlk sürüm (0.1.0) başka bir oturumda yazıldı ve otomatik testlerden geçti, ama oyunda hiç çalıştırılmadı.
Projeyi sen devralıyorsun.

Başlamadan önce sırayla oku:
1. docs/HANDOFF.md (durum, mimari, verilen kararlar, riskler, iş listesi)
2. AGENTS.md
3. wow-addon skill'i (SKILL.md ve modern-clients.md)
4. .release/COMMIT_HANDOFF.md

Sonra şunları yap:
1. tools\test içinde npm install, npm test ve npm run globals:strict çalıştır; sonucu bana söyle.
2. Junction yoksa kur: D:\World of Warcraft\_forever_\Interface\AddOns\ReagentForever ->
   D:\AI Projelerim\ReagentForever\ReagentForever
3. Bana oyunda yapacağım denemeleri HANDOFF.md bölüm 6'daki sırayla, kısa bir liste olarak ver.
   Ben /rf debug ve /rf log çıktısını ve ekran görüntülerini göndereceğim.
4. Gönderdiklerime göre hataları düzelt, npm test çalıştır, /reload yapmamı söyle. Bölüm 6'daki 10 madde
   geçene kadar bunu tekrarla.
5. Oyun içi doğrulama bitince HANDOFF.md bölüm 9'daki P1 işlerine geç; her işten önce ne yapacağını bir
   iki cümleyle söyle.

Kurallar:
- Benimle Türkçe konuş. Kod, yorumlar, commit mesajları ve CHANGELOG İngilizce.
- Commit, tag, push ve yayın yapma. İş bitince .release/COMMIT_HANDOFF.md dosyasını güncelle.
- Data/Forever.lua elle düzenlenmez; tools/gen_data.py ile üretilir.
- Veri yalnızca lisansı açık kaynaklardan gelir. Kurulu başka addonlardan veri ya da kod alma.
  Wowhead'den toplu veri çekme.
- Lisans (GPL-3.0), ad (ReagentForever) ve hedef istemci (yalnızca Forever, 16001) kararlarını bana
  sormadan değiştirme.
- Emin olmadığın oyun API davranışını tahmin etme; /rf debug'a bir satır ekleyip bana denet.
```
