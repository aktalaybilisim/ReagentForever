<p align="center"><img src="media/ReagentForever_logo.png" width="320" alt="Reagent Forever"></p>

# Reagent Forever

Sürüm 0.1.0 - World of Warcraft: Forever (1.60.1); Retail (12.1.7) bir sonraki sürümle geliyor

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
  - Bekleme süresi olan bir tarifin malzemesi, tarifin ne zaman yeniden yapılabileceğini yazar: *Mooncloth (bekleme
    süresi): 2 gün 3 saat kaldı* ya da *hazır*. Tarifi siz bilmiyorsanız bunu diğer karakterleriniz için yazar.
- **Ganimet aldığınızda:** bir işe yarayan malzeme için sohbete tek satır. Aynı hüküm tekrar yazılmaz, savaş
  sırasında hiçbir şey yazılmaz.
- **Bir bekleme süresi dolunca:** oyuna girdiğinizde hazır olanlar birkaç saniyeliğine ekranın üstünde görünür: tarif ve
  malzemenizin yetip yetmediği. Oynarken dolan da aynı şekilde çıkar. Tıklayınca tarif meslek penceresinde açılır, sağ tık
  kapatır. Malzemesi olmayan hazır bir tarif, malzemesi bir kez elinize geçene kadar görünür. Oyuna girdiğinizde diğer
  karakterlerinizin hazır olanları da adlarıyla çıkar, daha önce yaptıkları tariflerse. Malzemeniz varsa sohbete de tek
  satır yazılır. İkisi de *Ayarlar*'dan ayrı ayrı kapatılabilir, savaşta ikisi de bekler.
- **Pencere (`/rf`, minimap düğmesi ya da oyunun addon menüsü):**
  - *Malzemeler*: çantanızdakiler ve bankanızdakiler, neye yaradıklarına göre. Birine tıklayınca ondan yapılan her şey
    listelenir: şimdi yapabilecekleriniz, malzemesi eksik olanlar ve öğrenebilecekleriniz.
  - *Rota*: her üretim mesleğiniz için şimdiki becerinizden 300'e kadar, kademe kademe (75, 150, 225, 300) bir rehber:
    hangi tarif kaç kez üretilecek, her kademe kaça geliyor ve her malzemeden elinizde kaç tane var (çanta ve banka). En ucuz
    tarifleri seçer; tek tıkla, fiyat ne olursa olsun en az malzeme harcayanlara geçer (kumaş topu içindeki kumaş kadar sayılır, satıcıda hep bulunanlar neredeyse hiç).
    Üretim sayıları ve tutarlar tahminidir: fiyatlar değişir, beceri puanı da şansa bağlıdır. 300'de, elinizdekiyle yapabileceklerinizi gösterir.
    Madenciliğin rotası yoktur (puanları damarlardan gelir); eritme tarifleri Tarifler sekmesindedir.
  - Dört düğme, her kademeye bir tane: Çırak, Kalfa, Uzman, Usta. Kademenin sayfası bir yapılacaklar listesidir:
    - *Şimdi yap*: bulunduğunuz adım, eksik malzemeler ve tarifi açan ya da kimde olduğunu haritada gösteren düğme. Beceri
      sınırındaysanız burada sonraki kademe durur: istediği seviye, beceri ve ücret; eğitmenler, en yakını önce. Aşçılık ve
      İlk Yardım'da kitap ve satıcısı ya da görev, vereni ve istedikleri.
    - *Sonra*: sonraki her adım tek satır: kaç kez, hangi beceriler, tutarı ve tarifin nereden geldiği. Tıklayınca
      malzemeleri, kimin öğrettiği ya da sattığı ve başka tarifler açılır. Sıradaki kademe de kime gidileceğiyle orada yazar.
    - En altta o kademenin görevle gelen tarifleri ve görevi verenler. Kişiye tıklayınca haritada işaretlenir.
  - *Satma, sonra lazım*: elinizde olan ya da bu kademede üreteceğiniz, sonraki kademelerin isteyeceği malzemeler; kaç tane ve
    hangi beceriden sonra. Eşyanın tooltip'i ve ganimet satırı da söyler, böylece satmazsınız.
  - Açık bir adımın altındaki *Başka tarifler*, o puanları veren diğer her şeyin tablosudur, ucuzdan pahalıya: becerisi, bir puanın
    tutarı, tarifin fiyatı ve nereden geldiği. Tıklayınca rota onunla kurulur, *Geri al* eskisine döndürür. Ürettiğiniz
    malzemeler (bileme taşları gibi) kendi açık artırmanızdaki değeriyle sayılır.
  - Bir tarif sarı bölümünün sonuna kadar kullanılır; turuncu ya da sarı başka tarif varken yeşilde önerilmez. Düşük beceride
    malzeme üreten tarifler (bileme taşı, kumaş topu) önce gelir.
  - Adımın altındaki *Sakla, satma* orada ürettiklerinizden kaç tanesinin sonraki hangi adımda lazım olduğunu yazar.
  - Düşmesi gereken ama daha ucuza gelecek bir plan, kazancıyla birlikte yazılır; çantanıza girince rota onu kullanır.
  - En az malzemeli rota en ucuzundan belirgin biçimde pahalıysa sayfa farkı yazar, yanındaki düğme en ucuza geçirir.
  - Tarifi ya da malzemesi sizde olmayan da o tablodadır. Bir puanın tutarı: malzeme, eksi ürünün getirdiği, artı tarifin
    kendi fiyatı.
  - Elinizdekiler hesaba katılır: rota, malzemesi sizde olan tarifleri, malzeme yettiği adet kadar öne alır. Malzemesi sizde
    olan ama planı düşen tarif de yazılır.
  - Bilmediğiniz tarifin sayfasında planı da vardır: Shift + tık bağlantısını koyar, açık artırmada tıklamak onu aratır.
  - Rota birkaç puan için tarif değiştirmez; düşen bir tarifi yalnız kendi açık artırmanızda varsa önerir; ulaşması
    zor satıcıyı belirtir. Enchanting için gereken asaları listeler.
  - *Meslekleri karşılaştır*: sekiz üretim mesleğinin her biri 300'e kaça gelir, en ucuzu önce; sizde olmayanlar da.
  - *Alışveriş listesi*, her kademe için ya da yolun tamamı için: elinizdekiler düşüldükten sonra gereken her şey. Satıcıdan
    ve açık artırmadan alınacaklar, yolda kendiniz yapacaklarınız (kumaş topları, külçeler) ve öğrenilecek tarifler,
    fiyatlarıyla. Auctionator kuruluysa tek tıkla orada bir alışveriş listesi olur.
  - *Açık artırmada* penceredeki bir malzemeye tıklayınca o malzeme aranır. Auctionator varsa *Alışveriş yap* eksiklerin
    hepsini sayılarıyla tek seferde arar; satın alırken her birine kendiniz basarsınız. Bir malzemeye **Shift + tık** her
    zaman bağlantısını sohbete ya da arama kutusuna koyar.
  - *Takip et*: rotanın malzemeleri ekranda kalır, oyunun takip edilen tarif listesi gibi. Aşağıda anlatılıyor.
  - *Tarifler*: mesleğin bütün tarifleri, şimdi yapabilecekleriniz üstte; becerileri renkli bir şeritte, sizin beceriniz işaretli. Eksik bir tarif nereden geldiğini yazar: eğitmen,
    satıcı, görev ya da düşen; yeri ve tahmini şansıyla. Yalnız bir uzmanlığın öğrenebildiği tarif (Armorsmith,
    Dragonscale Leatherworking, Goblin Engineer ...) bunu söyler. Tarif, malzeme, bölge, canavar ya da satıcı arayabilirsiniz. Tek
    tıkla yalnız bildikleriniz, bilmedikleriniz, tek bir kaynak türü, puan verenler, malzemesi sizde olanlar ya da
    bulunduğunuz bölgede alabilecekleriniz listelenir; her düğme kaç tane olduğunu yazar.
  - *Süreler*: Mooncloth, transmute'lar ve Salt Shaker. Hazır olanlar üstte; her birinin yanında kalan süre ve malzemenizin
    yetip yetmediği, altında diğer karakterlerinizinkiler. Aynı süreyi paylaşan transmute'lar tek satırdır, hepsinin adı
    satırın tooltip'inde yazar. Her karakterde mesleğin penceresini bir kez açın: oyun süreyi yalnız orada söylüyor
    olabilir, Reagent Forever onu hatırlar. O zamana kadar hiçbir şeye hazır demez.
  - *Ayarlar*.
  - Bildiğiniz bir tarife tıklayınca oyunun meslek penceresinde açılır; orada ne aranmış ya da süzülmüş olursa olsun. Bilmediğiniz
    bir tarife tıklayınca sayfası açılır. Orada ona bir daha tıklayınca bir kutu kimde olduğunu söyler: eğitmeni, yoksa satıcısı,
    görevini veren ya da onu en sık düşüren canavar; *Haritada göster* işareti oraya koyar. Şehirdeyseniz o şehrin eğitmeni,
    değilseniz kıtanızda sizin tarafınızın en yakın eğitmeni seçilir. Herhangi bir tarife **sağ tıklayınca** tarifin sayfası açılır: istediği beceri, bir üretimin tutarı, beceri puanı ihtimali, bir puanın
    kaça geldiği, en iyi kâr, renkleri geniş bir şeritte ve beceriniz işaretli, nereden öğrenildiği ve fiyatlarıyla
    malzemeleri.
  - Orada bir canavara, satıcıya, eğitmene ya da göreve tıklayınca harita açılır ve oyunun işareti o yere konur: canavarda en
    çok bulunduğu yere, zindandakilerde zindanın girişine. Navigator Forever'ın oku da bu işareti izler.

## Ekranda

Rota sekmesindeki *Takip et* ya da `/rf track`, bir mesleğin listesini ekrana koyar: şimdi ne üretileceği ve kaç kez, altında
bir sonraki beceri sınırınıza kadar gereken malzemeler (*12/40 Rough Stone*), eksikler önce. Siz topladıkça, satın aldıkça
ve ürettikçe sayar; her karakterin listesi ayrıdır.

- İlk satıra tıklayınca tarif meslek penceresinde açılır. Bir malzemeye tıklayınca açık artırma penceresi açıksa orada
  aranır, değilse malzemenin sayfası açılır.
- *Alışveriş yap* düğmesi, Auctionator kuruluysa ve açık artırma penceresi açıkken görünür.
- Başlığa tıklayınca rota açılır, sağ tık takibi bırakır.
- Yeri ve ayarları oyunun **Düzen Modu**'ndadır (Esc > Düzen Modu): her düzen için ayrı yer, oyunun ızgarası ve
  yapışmasıyla; boyutu ve ne zaman görüneceği (her zaman, savaş dışında, zindan ve baskın dışında).

Rotalar gibi yalnız WoW Forever'dadır.

## Fiyatlar

Satıcı fiyatları addon'un içindedir. Açık artırma fiyatları,
[Auctionator](https://www.curseforge.com/wow/addons/auctionator) ya da TradeSkillMaster kuruluysa kendi sunucunuzun son
taramasından gelir. Onların bilmediği malzemeler için, ve ikisi de yoksa, verinin üretildiği günkü WoW Forever pazarlarının
ortalaması kullanılır; hangisi olduğu Rota sekmesinde yazar. Kendiniz daha ucuza yapabildiğiniz bir malzeme yapılmış
sayılır. Hepsi tahmindir ve "~" ile gösterilir. Bilinmeyen bir fiyat için bilinmiyor yazar, hiçbir zaman bedava saymaz.
Eğitmenin tarif ücreti tahminidir; kademe eğitimi ve Enchanting asaları dahil
değildir.

Retail'de beceri ve ihtimal her zaman, tutarlar yalnız bu iki addon'dan biri varsa görünür.

## Minimap düğmesi

Tıklayınca pencere açılır ya da kapanır, sürükleyince düğme minimap'in çevresinde yer değiştirir, **Shift + sol tık** onu
gizler; hepsi düğmenin üzerine gelince yazar. `/rf minimap` ya da *Ayarlar*'daki kutu geri getirir.

## Retail'de

Bir sonraki sürüm Retail'de de (12.1.7) çalışır. Orada da aynı işi yapar; Retail mesleklerinde farklı olanlar şunlar:

- Her meslek genişlemelere bölünmüştür ve bu dalların her birinin ayrı becerisi vardır. Hüküm, malzemenin ait olduğu dala
  göre verilir: o dal sizde yoksa *Tut - önce şunu öğren: Outland Tailoring*. *Tarifler* sekmesinde dalı bir menü seçer.
- Bir malzemenin kaliteleri tek malzeme sayılır: tek hüküm, elinizdeki sayıda hepsi birlikte.
- Kademeli tariflerde sizdeki kademe ve bir sonraki görünür; artık öğrenilemeyen tarifler listelenmez.
- Eksik bir tarifin nereden geldiğini oyunun kendi metni söyler, haritaya işaret konmaz.
- Bankanızı ve birlik bankanızı (warband bank) oyun kendisi sayar; iki tarafın karakterleri de anılır.
- *Rota* sekmesi yoktur, *Süreler* sekmesi de henüz yoktur.
- Oyun, girişten sonra dallardaki becerinizi söylemez. Karakterde her mesleğin penceresini bir kez açın: Reagent Forever
  orada görüneni hatırlar. O zamana kadar hangi becerinin beklendiğini yazar.

## Bankanız

Banka da sayılır. **[Bag Forever](https://github.com/aktalaybilisim/BagForever)** kuruluysa (önerilen) oradan, yoksa
kullanıyorsanız Bagnon ya da Baganator'dan okunur. Bunlar bankayı son ziyaretinizden hatırlar, o yüzden bankaya bir kez
uğrayın. Oyun kendi sayısını veriyorsa o kullanılır.

## Komutlar

| Komut | Ne yapar |
| --- | --- |
| `/rf` | Pencereyi açar ya da kapatır |
| `/rf check <eşya bağlantısı ya da kimliği>` | Bir eşyanın hükmünü yazar |
| `/rf cd` | Süreler sekmesini açar |
| `/rf track` | Rotanın malzemelerini ekranda tutar ya da bırakır |
| `/rf loot` | Ganimet bildirimi açık / kapalı |
| `/rf all` | İşinize yaramayan malzemeleri de bildirir |
| `/rf tip` | Tooltip satırları açık / kapalı |
| `/rf trainer` | Rotalarda eğitmenden ya da satıcıdan öğrenebileceğiniz tarifler kullanılsın mı (başta açık) |
| `/rf minimap` | Minimap düğmesini gizler ya da gösterir |
| `/rf lang tr` / `/rf lang en` | Dil; siz seçene kadar oyun istemcisinin dilini izler (ardından `/reload`) |
| `/rf harf` | Gerçek Türkçe harfler (ş, ğ, ı) açık / kapalı |
| `/rf debug` | Addon'un gördükleri: istemci, veri, meslekler, bilinen tarifler, bekleme süreleri |

## Kurulum

`ReagentForever` klasörünü `World of Warcraft\_forever_\Interface\AddOns\` (Retail: `_retail_`) içine koyun ve oyunu
yeniden başlatın.

## Veri

Tarifler, beceri renkleri, malzemeler, bekleme süreleri, fiyatlar ve tariflerin nereden geldiği (eğitmen, satıcı, görev, düşen)
[forever-db](https://github.com/foreverfraddons/forever-db) deposunun bir dilimidir; `tools/gen_data.py` ile
üretilir. Addon oyun sırasında internetten hiçbir şey okumaz. Tariflerin geldiği yerlerin bir bölümü Classic
veritabanlarından gelir ve WoW Forever'da farklı olabilir; düşme şansları tahmindir. Eğitmenin
istediği beceri Classic'teki sayıdan hesaplanır; oradaki eşikler
[Skillet-Classic](https://github.com/b-morgan/Skillet-Classic) projesindendir (GPL-3.0). forever-db'nin kaynağını bilmediği
tariflerin nasıl öğrenildiği, örneğin meslekle birlikte gelen ilk kamp eşyaları,
[AllTheThings](https://github.com/ATTWoWAddon/AllTheThings) deposundandır (MIT). 19 tarifin kaynağını henüz hiçbir açık kaynak
bilmiyor.

Retail'in tarifleri, beceri renkleri, malzemeleri ve kaliteleri de AllTheThings'tendir (MIT); `tools/gen_retail.py` ile üretilir: 9.344
tarif, 1.978 malzeme. Her istemci yalnız kendi verisini yükler.

## Geliştirme

```
cd tools\test
npm install
npm test
npm run globals:strict
```

Veriyi yeniden üretmek için: `python tools/gen_data.py <forever-db klasörü> <AllTheThings klasörü>`, Retail için
`python tools/gen_retail.py <AllTheThings klasörü>` (hangi klasörlerin gerektiği betiklerin başında yazar).

## Lisans

GPL-3.0-or-later; çünkü paketlenen veri forever-db'den (GPL-3.0) geliyor. Retail verisi AllTheThings'tendir (MIT).
`LICENSE`, `ReagentForever/Data/LICENSE-DATA.txt` ve yanındaki `LICENSE-AllTheThings.txt` dosyalarına bakın. Düzen Modu bölümü
[LibEditMode](https://github.com/p3lim-wow/LibEditMode) kullanır, kendi lisansıyla
(`ReagentForever/libs/LibEditMode/LICENSE.txt`). World of Warcraft, Blizzard Entertainment'ın ticari
markasıdır; bu addon Blizzard Entertainment ile bağlantılı değildir.
