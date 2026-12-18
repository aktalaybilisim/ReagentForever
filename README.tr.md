<p align="center"><img src="media/ReagentForever_logo.png" width="320" alt="Reagent Forever"></p>

# Reagent Forever

Sürüm 0.1.0 - World of Warcraft: Forever (1.60.1)

**Bu malzeme neye yarar?** Reagent Forever, elinizdeki üretim malzemeleriyle *sizin* neler yapabileceğinizi, hâlâ beceri
puanı kazandırıp kazandırmadıklarını ve eksik tariflerin nereden geldiğini söyler.

> Durum: ilk oynanabilir sürüm. Mantık otomatik testlerden geçiyor; oyun içi denemeler yeni başladı.

## Ne yapar

- **Her malzemenin tooltip'inde:** tek bir hüküm, altında meslekleriniz ve arkasındaki tarifler, rotanızın kaç tane
  istediği ile sizde kaç tane olduğu ve satıcıların onu zaten satıp satmadığı.
  - *Tut - beceri puanı kazandırır*: bildiğiniz bir tarif hâlâ puan veriyor (rengi ve tahmini şansıyla).
  - *İşe yarar - elindekiyle 3 şey yapabilirsin*: bildiğiniz ama puan vermeyen tarifler, 300'de de. Her biri çantanız ve
    bankanızın kaç tanesine yettiğini yazar.
  - *Tut - önce sonraki kademeyi öğren*: tarifi biliyorsunuz ama beceriniz üst sınırda (örneğin 225/225).
  - *Tut - önce tarifi öğrenmelisin*: beceriniz yetiyor; tooltip tarifin nereden geldiğini söyler.
  - *Tut - 95 olunca işe yarar*: sizin mesleğiniz, biraz sonra.
  - *Yalnız bilmediğin tariflerde kullanılıyor*: o tarifler de puan vermez.
  - *Mesleklerinde kullanılmıyor*: hangi mesleklerin kullandığıyla birlikte.
  - Size puan kazandırmıyorsa, aynı taraftaki diğer karakterlerinizden kime ve kaç beceriden sonra kazandıracağını
    yazar.
  - Daha çok tarif için **Shift** tuşunu basılı tutun.
  - Çantanızdaki bir malzemeye (ya da sohbetteki bağlantısına) **Ctrl + tık**: en çok işe yaradığı mesleğin *Tarifler*
    sekmesi, o malzemeyi arayarak açılır. **Ctrl + sağ tık**: o mesleğin *Rota*sı. *Ayarlar*'dan kapatılabilir.
- **Ganimet aldığınızda:** bir işe yarayan malzeme için sohbete tek satır. Aynı hüküm tekrar yazılmaz, savaş
  sırasında hiçbir şey yazılmaz.
- **Pencere (`/rf` ya da oyunun addon menüsü):**
  - *Malzemeler*: çantanızdakiler ve bankanızdakiler, neye yaradıklarına göre. Birine tıklayınca ondan yapılan her şey
    listelenir: şimdi yapabilecekleriniz, malzemesi eksik olanlar ve öğrenebilecekleriniz.
  - *Rota*: her üretim mesleğiniz için, şimdiki becerinizden bir sonraki sınıra kadar üretilecek tarifler, kaç kez
    üretileceği ve her malzemeden elinizde kaç tane olduğu (çanta ve banka). Fiyat olmadığı için en az malzeme harcayan
    rotayı seçer ve her üretim mesleği 300'e ulaşır: daha öğrenmeniz gereken bir tarif, hangi eğitmenin öğrettiğini ya da
    hangi satıcının sattığını yazar. Beceri sınırında bir sonraki kademenin nereden geldiğini söyler; Aşçılık ve İlk
    Yardım'da bir kitap ya da görev. Üretim sayıları tahminidir. 300'de, elinizdekiyle yapabileceklerinizi gösterir.
    Madenciliğin rotası yoktur (puanları damarlardan gelir); eritme tarifleri Tarifler sekmesindedir.
  - *Tarifler*: mesleğin bütün tarifleri, şimdi yapabilecekleriniz üstte; becerileri renkli bir şeritte, sizin beceriniz işaretli. Eksik bir tarif nereden geldiğini yazar: eğitmen,
    satıcı, görev ya da düşen; yeri ve tahmini şansıyla. Yalnız bir uzmanlığın öğrenebildiği tarif (Armorsmith,
    Dragonscale Leatherworking, Goblin Engineer ...) bunu söyler. Tarif, malzeme, bölge, canavar ya da satıcı arayabilirsiniz. Tek
    tıkla yalnız bildikleriniz, bilmedikleriniz, tek bir kaynak türü, puan verenler, malzemesi sizde olanlar ya da
    bulunduğunuz bölgede alabilecekleriniz listelenir; her düğme kaç tane olduğunu yazar.
  - *Ayarlar*.
  - Bildiğiniz bir tarife tıklayınca oyunun meslek penceresinde açılır. Bilmediğinize tıklayınca nereden öğrenileceği ve
    neler istediği açılır, çünkü oyunun penceresi yalnız bildiğiniz tarifleri açar.
  - Orada bir canavara, satıcıya, eğitmene ya da göreve tıklayınca harita açılır ve oyunun işareti o yere konur: canavarda en
    çok bulunduğu yere, zindandakilerde zindanın girişine. Navigator Forever'ın oku da bu işareti izler.

## Bankanız

Banka da sayılır. **[Bag Forever](https://github.com/aktalaybilisim/BagForever)** kuruluysa (önerilen) oradan, yoksa
kullanıyorsanız Bagnon ya da Baganator'dan okunur. Bunlar bankayı son ziyaretinizden hatırlar, o yüzden bankaya bir kez
uğrayın. Oyun kendi sayısını veriyorsa o kullanılır.

## Komutlar

| Komut | Ne yapar |
| --- | --- |
| `/rf` | Pencereyi açar ya da kapatır |
| `/rf check <eşya bağlantısı ya da kimliği>` | Bir eşyanın hükmünü yazar |
| `/rf loot` | Ganimet bildirimi açık / kapalı |
| `/rf all` | İşinize yaramayan malzemeleri de bildirir |
| `/rf tip` | Tooltip satırları açık / kapalı |
| `/rf trainer` | Rotalarda eğitmenden ya da satıcıdan öğrenebileceğiniz tarifler kullanılsın mı (başta açık) |
| `/rf lang tr` / `/rf lang en` | Dil; siz seçene kadar oyun istemcisinin dilini izler (ardından `/reload`) |
| `/rf harf` | Gerçek Türkçe harfler (ş, ğ, ı) açık / kapalı |
| `/rf debug` | Addon'un gördükleri: istemci, veri, meslekler, bilinen tarifler |

## Kurulum

`ReagentForever` klasörünü `World of Warcraft\_forever_\Interface\AddOns\` içine koyun ve oyunu yeniden başlatın.

## Veri

Tarifler, beceri renkleri, malzemeler ve tariflerin nereden geldiği (eğitmen, satıcı, görev, düşen)
[forever-db](https://github.com/foreverfraddons/forever-db) deposunun bir dilimidir; `tools/gen_data.py` ile
üretilir. Addon oyun sırasında internetten hiçbir şey okumaz. Tariflerin geldiği yerlerin bir bölümü Classic
veritabanlarından gelir ve WoW Forever'da farklı olabilir; düşme şansları tahmindir. Eğitmenin
istediği beceri Classic'teki sayıdan hesaplanır; oradaki eşikler
[Skillet-Classic](https://github.com/b-morgan/Skillet-Classic) projesindendir (GPL-3.0).

## Geliştirme

```
cd tools\test
npm install
npm test
npm run globals:strict
```

Veriyi yeniden üretmek için: `python tools/gen_data.py <forever-db klasörü>`.

## Lisans

GPL-3.0-or-later; çünkü paketlenen veri forever-db'den (GPL-3.0) geliyor. `LICENSE` ve
`ReagentForever/Data/LICENSE-DATA.txt` dosyalarına bakın. World of Warcraft, Blizzard Entertainment'ın ticari
markasıdır; bu addon Blizzard Entertainment ile bağlantılı değildir.
