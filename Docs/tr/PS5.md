<!-- This guide comes from Translations/Guides/tr.po. Change its texts there, see Docs/Translations.md. -->

# PS5

Birçok işlev için konsolda bir hizmet gerekir, örneğin bir FTP sunucusu veya bir ELF yükleyicisi. Hangi payload'un hangi hizmeti sağladığı [Konsola bağlanma](Connect-a-console.md) sayfasında açıklanır.

## Kitaplık

Yedeklerinizin bulunduğu bir klasör ekleyin. Kitaplık; ayıklanmış oyunları ve uygulamaları, paketleri (sahte imzalı, debug, retail, meta veri ve bölünmüş paketler) ve PS4 oyunlarını bulur. Filtreler oyunları, uygulamaları, güncellemeleri, eklentileri ve homebrew uygulamalarını ayırır.

**Konsoldan yükle**, PS5'teki oyunları ve uygulamaları FTP üzerinden okur: dahili sürücüden, M.2 sürücüsünden ve USB sürücülerinden.

| Yedek | İşlemler |
| --- | --- |
| Bu bilgisayardaki klasör | Konsola yükleme, `param.json` düzenleme, başlığı, sürümleri, simgeyi, arka planı ve müziği değiştirme, türü değiştirme, paket oluşturma, programları imzalama, backport |
| Paket | Konsola gönderme, ayıklama, ayrıntıları gösterme, parçaları birleştirme, güncellemeleri kontrol etme |
| Konsoldaki oyun veya uygulama | Başlatma, bu bilgisayara kopyalama, başka bir sürücüye taşıma, düzenleme, boyutu hesaplama, silme |

Yarıda kesilen bir yükleme veya kopyalama kaldığı yerden devam eder. Konsoldan bir şey silerken onay sorusunda klasörün adı yazar. Konsolun sürücüleri arasındaki taşıma bu bilgisayar üzerinden yapılır, çünkü FTP sürücüler arasında kopyalama yapamaz.

**Konsolda başlat** için `websrv` payload'u ve `dump_runner.elf` programı gerekir. Dosya konsolda yoksa PS Multi Tools bunu sizden ister.

## Düzenleyiciler

### param.json düzenleyici ve manifest.json düzenleyici

1. Bu bilgisayardan, konsoldan veya bir paketten bir dosya açın ya da yeni bir dosya oluşturun.
2. **Değerler**, bilinen tüm değerleri anlamlarıyla birlikte, gruplara ayrılmış olarak gösterir. **Ekle** eksik bir değeri dosyaya ekler, çarpı işareti bir değeri kaldırır.
3. **Metin**, dosyayı yazıldığı haliyle gösterir.
4. **Kaydet**, dosyayı kontrol eder ve geri yazar. Düzenleyicinin tanımadığı değerler değişmeden kalır.

Bir pakete ait dosyalar yalnızca okunabilir.

## Dosya gönderme

### Payload gönderici

PS4 veya PS5'e payload'lar (ELF, BIN, JAR, JS, LUA) gönderir. Listede birden fazla dosya varsa bunlar art arda gönderilir. İsterseniz aralarına bir bekleme süresi koyabilirsiniz. Liste bir sonraki sefer için saklanır. PS4'teki GoldHEN, BinLoader'ı her payload'dan sonra kapatır. Sayfa bu durumda, siz BinLoader'ı yeniden açana kadar bekler.

**PS2 oyunu** sekmesi, bir disk görüntüsünü mast1c0re ağ oyun yükleyicisine (network game loader) gönderir. Konsol önce yükleyiciyi, ardından görüntüyü ve varsa bir yapılandırma dosyasını alır.

### PKG gönderici

Paketleri ağ üzerinden bir PS4 veya PS5'e kurar. Konsol, paketleri PS Multi Tools içindeki küçük bir web sunucusundan veya doğrudan bir web adresinden indirir.

1. Konsolu seçin ve adresini kontrol edin.
2. Tablodaki kurulum hizmetlerinden birini konsolda başlatın.
3. Paketleri ekleyin: **Dosya ekle** düğmesiyle, dosya ve klasörleri sayfaya bırakarak veya internetteki bir dosya için **Adres ekle** düğmesiyle.
4. **Gönder** düğmesine basın.

| Kurulum hizmeti | Konsol | Konsolda yapmanız gereken |
| --- | --- | --- |
| Remote Package Installer | PS4 | Uygulamayı açın ve açık tutun. İlerlemesini bildiren ve duraklatılabilen tek kurulum hizmeti budur |
| GoldHEN (BinLoader Server) | PS4 | GoldHEN ayarlarında “BinLoader Server” seçeneğini açın. PS Multi Tools oraya küçük bir kurulum programı gönderir |
| etaHEN | PS5 | etaHEN araç kutusunda **Services** altında Direct Package Installer (V1 veya V2) seçeneğini açın |
| pkg-sender alıcısı | PS5 | Bir ELF yükleyicisi çalışıyorsa hiçbir şey yapmanız gerekmez. PS Multi Tools, size sorduktan sonra alıcıyı orada başlatır. Alıcı, siz PS5'i yeniden başlatana kadar çalışır |
| ezRemote | PS5 | ezRemote'un paket kurulum hizmetini başlatın |

**Kurulum hizmetini kontrol et**, konsola bunlardan hangilerinin yanıt verdiğini sorar ve hiçbir şey göndermez.

- PS Multi Tools, bir oyunun paketlerini sıraya koyar: önce oyun, sonra güncelleme, en son eklentiler.
- Bölünmüş bir paketin tüm parçalarını (`name_0.pkg`, `name_1.pkg`, `name_sc.pkg`) tek seferde ekleyin. Konsol bunları tek bir dosya olarak alır, parçaları önceden birleştirmeniz gerekmez.
- Başarısız olan bir paket diğerlerini durdurmaz. **Yeniden dene** düğmesi bu paketi bir kez daha gönderir.
- Bir pakette **Gönderildi** görünene kadar ağda kalın. Kurulumun bittiğini konsolun bildirimlerinde görürsünüz.
- Güvenlik duvarı konsolu engelliyorsa **Güvenlik duvarı** menüsü, size sorduktan sonra bir kural ekler. Aynı menüyle kuralı yeniden kaldırabilirsiniz.
- **Seçenekler** altında bu bilgisayarın adresi, web sunucusunun portu ve internet erişimi olmayan konsollar için bir seçenek bulunur: Bu seçenek açıkken PS Multi Tools, web adreslerindeki paketleri kendisi indirir ve konsola aktarır.

### Homebrew yöneticisi

`websrv` payload'u için homebrew uygulamaları kurar, bunların `homebrew.js` dosyalarını düzenler ve uygulamaları başlatır.

## Konsol için araçlar

| Araç | Ne yapar |
| --- | --- |
| Konsol bilgileri ve hızlı işlemler | Modeli, sürümleri, sıcaklıkları ve disk verilerini okur, kstuff'ı açıp kapatır, hata geçmişini temizler |
| Port kontrolü | Hangi hizmetlerin yanıt verdiğini gösterir |
| Çekirdek günlüğü | Günlüğü filtreler ve renkli sözcüklerle canlı olarak gösterir |
| FTP dökümü | Çalışan oyunu meta verileriyle birlikte, bir diski, herhangi bir klasörü, şifresi çözülmüş programları veya sistem kütüphanelerini kopyalar |
| FTP gezgini | Bkz. [Tüm konsollar için araçlar](Tools-for-all-consoles.md#ftp-gezgini) |
| Bildirim yöneticisi | Bildirimlere, örneğin debug ayarlarını açan kısayollar ekler |
| etaHEN ayarları | etaHEN'in ayarlarını değiştirir |
| Uygulama güncellemelerini engelle | Konsolun bir uygulama için güncelleme istemesini engeller |
| YouTube araç kutusu | Y2JB için veri dosyası, USB güncellemesi ve kurulum |
| Web tarayıcısı kurulumu | Gizli web tarayıcısını ana ekrana ekler |
| Ana ekran kısayolu | Bir web sayfasını veya uygulamayı açan bir paket oluşturur |

### Veritabanlarını değiştiren işlevler

**Bildirim yöneticisi**, **Uygulama güncellemelerini engelle** ve **Web tarayıcısı kurulumu**, PS5 sisteminin veritabanlarını değiştirir. Konsol çalışırken bu dosyalar kullanımdadır. Bozuk bir veritabanı, konsolun kurulu paketleri ve oyun kayıtlarını silmesine yol açabilir.

PS Multi Tools bu tehlikeyi azaltır: Önce özgün dosyayı bu bilgisayara kaydeder, yeni dosyayı kontrol eder, yükledikten sonra dosyayı geri okur ve arada fark varsa özgün dosyayı geri yükler. Yine de şu kurallara uyun:

1. İlk değişiklikten önce oyun kayıtlarınızı yedekleyin.
2. Tüm oyunları kapatın ve devam eden kurulumların bitmesini bekleyin.
3. PS5'in ayarlarını açın ve işlev tamamlanana kadar orada kalın.
4. Sayfa istediğinde konsolu yeniden başlatın.

**Güvenlik kopyasını geri yükle**, kaydedilen tüm özgün dosyaları geri getirir. Güvenlik kopyaları, program ayarlarının yanındaki `Backups` klasöründedir. Bu klasörü **Ayarlar > Ayarlar klasörünü aç** ile görebilirsiniz.

## Oyun güncellemeleri

**Oyun güncellemeleri**, bir oyunun resmî güncellemelerini başlık kimliğiyle prosperopatches.com sitesinde bulur. Numaralı tüm parçalar ve `SC` dosyası tek bir güncellemeye aittir. Parçalar **İndirmeler** listesinde toplanır. Hepsi hazır olunca **Birleştir** bunları tek pakette birleştirir.

## Paketler

### PS5 paketi oluştur

Ayıklanmış bir uygulamadan veya GP5 projesinden sahte imzalı bir paket (`fPKG`) oluşturur. Paketi kurmak ve başlatmak için konsolda `kstuff` içeren bir homebrew etkinleştirici gerekir.

1. Uygulamanın klasörünü seçin. Klasörde `eboot.bin` ve `sce_sys/param.json` bulunmalıdır.
2. Paketin kaydedileceği yeri seçin.
3. **Paket oluştur** düğmesine basın.

Tüm programlar pakete eklenirken imzalanır. Klasördeki dosyalar olduğu gibi kalır. Şifreli programlar başlatılamaz. Dökümlerde bunların okunabilir kopyaları çoğu zaman `decrypted` klasöründe bulunur. Bu durumda pakete şifreli dosyalar yerine bu kopyalar eklenir. Günlükte bunların adları yazar.

| Seçenek | Anlamı |
| --- | --- |
| Geçiş kodu | Paketteki ağ dosyalarını ve lisansı şifreler. Genellikle 32 sıfır kullanılır |
| Paketi oluşturan araç | **PS Multi Tools** başka bir program gerektirmez. **Yayınlama araçları**, sizdeki `prospero-pub-cmd.exe` dosyasını kullanır. Bu araçların paketleri şifrelidir ve yalnızca geliştirici konsolları içindir, `kstuff` bunları reddeder |
| Dosyaları sıkıştır | Yayınlama araçlarıyla aynı yöntemi kullanarak paketi küçültür. Paketin oluşturulması daha uzun sürer |

PS Multi Tools tüm dosyaları tek bir chunk'a koyar. Birden çok chunk içeren projeler için yayınlama araçları gerekir.

Sayfa, başlatılamayacak programları siz paketi oluşturmaya başlamadan önce adlarıyla gösterir.

### PS5 paketini kontrol et

Bir paketin `kstuff` tarafından kabul edilip edilmediğini, içindeki uygulamanın başlatılıp başlatılamayacağını ve dosyanın bozuk olup olmadığını gösterir. Yanıt en üstte, tek tek sonuçlar ise onun altında görünür. Tüm ayrıntılar günlüktedir.

| Yanıt | Yapılması gereken |
| --- | --- |
| kstuff bu paketi kabul eder | Paketi kurun |
| kstuff bu paketi kabul eder ancak içindeki uygulama başlatılamaz | Alttaki satırlarda programların adları yazar. Paketi okunabilir programlarla yeniden oluşturun |
| kstuff bu paketi reddeder | Paketi PS Multi Tools ile yeniden oluşturun. Yayınlama araçlarının paketleri yalnızca geliştirici konsollarında çalışır |
| Paket mağazadan geliyor | Bu paketi yalnızca lisansına sahip bir konsol kullanabilir |
| Paket bozuk | Paketi yeniden indirin veya kopyalayın |
| Bu, bölünmüş bir paketin parçası | Önce parçaları birleştirin |

**Hasar kontrolü yap**, dosyanın tamamını okur ve sağlama toplamlarıyla karşılaştırır. Mağaza paketlerinin oyun dosyaları şifrelidir, bu yüzden bunları yalnızca bir konsol kontrol edebilir.

**Beklenen içerik kimliği** güncellemeler içindir. Bir güncelleme, kurulu oyunun içerik kimliğini taşımalıdır.

### PS5 uygulamasını kontrol et

Siz bir paket oluşturmadan veya klasörü konsola kopyalamadan önce, klasördeki uygulamanın veya oyunun başlamasını neyin engellediğini gösterir. Dosyalar yalnızca okunur.

| Satır | Anlamı |
| --- | --- |
| Şifreli | Bu programlar bir diskten veya mağazadan gelir. Bunların okunabilir kopyaları gerekir, bkz. [Programlar ve kütüphaneler](#programlar-ve-kütüphaneler). Bir dökümün `decrypted` klasöründe bu kopyalar varsa pakete onlar eklenir |
| İmzasız | Bu programlar pakete imzalı olarak eklenir. Klasörden başlatmak için [Programları sahte imzala](#programları-sahte-imzala) aracını kullanın |
| eboot.bin | Uygulamanın programı eksik veya dosya başka bir şey |
| param.json, param.sfo | Konsol için `param.json` gerekir. Konsol, `param.sfo` içeren uygulamaları başlatmaz |

Kontrol, sizin konsolunuzu bilemez. Konsolunuzun sistem yazılımını, sayfanın uygulama için gösterdiği firmware sürümüyle karşılaştırın. Sistem yazılımı daha eski olan bir konsol için [backport](#backport) gerekir.

### PS5 disk yedeği

Bir PS5 diskindeki oyun, birkaç parçadan oluşan bir pakettir. `app/PPSA00000` klasöründe `app_0.pkg` ve `app_sc.pkg`, `app.json` listesi ve `app.crc` sağlama toplamları bulunur. Bu sayfa parçaları tek pakette birleştirir ve bu sırada her şeyi sağlama toplamlarıyla karşılaştırır.

1. Diskin takılı olduğu sürücüyü veya diskin bir kopyasını seçin. **FTP dökümü**, bir diski konsoldan kopyalayabilir.
2. Paketin kaydedileceği yeri seçin.
3. **Birleştir** düğmesine basın.

**Yalnızca kontrol et** paket yazmaz, bozuk dosyaların adlarını gösterir. Böyle bir dosyayı diskten yeniden kopyalayın.

Bilgisayarlardaki birçok Blu-ray sürücüsü PS5 disklerini okuyamaz. Diskteki oyunlar, mağazadaki oyunlar gibi şifrelidir: Resimler ve ayrıntılar ayıklanabilir, paketi ise yalnızca lisansı olan bir konsol kullanabilir.

### PS5 paketini ayıkla

Sahte imzalı paketleri ayıklar. Bu paketlerde geçiş kodu yalnızca ağ dosyaları ve lisanslar için gerekir. Yayınlama araçlarının paketlerinde ise tüm dosyalar için gerekir. Mağaza paketlerinden yalnızca resimler ve ayrıntılar kaydedilebilir, çünkü oyun dosyaları yalnızca konsolda bulunan bir anahtarla şifrelenmiştir.

### PS5 paket görüntüleyici

Bir paketin başlığını, resimlerini, `param.json` dosyasını, tablolarını ve dosyalarını gösterir ve tek tek bölümlerini kaydeder.

### Paket projesi düzenleyici

GP5 projeleri oluşturur ve değiştirir. Dosya ve klasör ekleyin veya bir uygulama klasörünün tamamını projeye alın, geçiş kodunu ve her dosyanın chunk'ını ayarlayın, ardından paketi oluşturun. Bir eklentinin, oyununun istediği bir anahtarı olabilir. Diğer tüm eklentiler için sıfırlar doğrudur.

### Ana ekran kısayolu

Ana ekran için küçük bir uygulama oluşturur. Bu uygulama bir web sayfasını, bir `websrv` homebrew uygulamasını, debug ayarları gibi bir sistem sayfasını veya herhangi bir adresi açar. Başlığı, simgeyi, arka planı ve müziği seçin. Soldaki resim sonucu gösterir. Konsoldaki her kısayolun kendi içerik kimliği olmalıdır.

### Bölünmüş paketleri birleştir

Mağazadaki oyunlar ve güncellemeler parçalar halinde gelir: `name_0.pkg`, `name_1.pkg` ve `name_sc.pkg`. Bazı güncellemelerde yalnızca iki dosya vardır: `name.pkg` ve `name_sc.pkg`. Tüm parçaların bulunduğu klasörü seçin ve **Birleştir** düğmesine basın.

## Programlar ve kütüphaneler

Bu işlevler, şifresi çözülmüş programlarla çalışır. Şifre çözme payload'ları **İndirmeler** sekmesindedir.

### SELF şifre çözücü

Konsola bir şifre çözücü payload'u gönderir ve mesajlarını gösterir. Payload, şifresi çözülmüş dosyaları konsola veya bir USB sürücüsüne kaydeder.

### Backport

Şifresi çözülmüş programlardaki SDK sürümünü düşürür. Böylece bir oyun daha eski bir firmware sürümünde başlar. Oyunun klasörünü ve konsolunuzun firmware sürümünü seçin. **Sistem kütüphanelerini yamala ve sahte imzalı olarak fakelib klasörüne kaydet** seçeneği, böyle oyunların ihtiyaç duyduğu kütüphaneleri de alır, bunları `Tools/PS5/patches` içindeki yamalarla değiştirir ve `fakelib` klasörüne koyar.

### Programları sahte imzala

Bir klasördeki şifresi çözülmüş tüm programları, homebrew etkinleştiricisi olan konsollar için imzalar. Bu, klasörden başlayan oyunlar içindir. Paketler için gerekmez, çünkü onların programları her zaman imzalıdır. Özgün dosyalar `.esbak` uzantısıyla kalır. **Özgün dosyaları geri yükle** bunları geri getirir.

### Kütüphane yamalayıcı

BPS yamalarını uygular ve oluşturur. Sayfa, kütüphanenin sağlama toplamlarını ve yamanın hangi konsol ve sürüm için yapıldığını gösterir.

### Payload derleyici

SELF şifre çözücüyü ve **Uygulama adları** payload'unu kendi ayarlarınızla derler. Derleme, GitHub'da kendi deponuzda çalışır. Depoda bu payload'ların kaynak kodu ve iş akışı bulunmalıdır. Sayfa için, bu depoda “contents” ve “actions” izinleri olan bir erişim belirteci (token) gerekir. Belirteç yalnızca GitHub'a gönderilir ve program kapanınca unutulur.

## Sesler, resimler ve kaynaklar

### Oyun medyası

Ayıklanmış bir oyunun videolarını, seslerini, resimlerini ve yazı tiplerini gösterir, oynatır ve yaygın biçimlerde kaydeder.

### AT9 dönüştürücü

AT9 seslerini çalar ve WAV olarak kaydeder. AT9 dosyası oluşturmak için, örneğin bir kısayolun müziği için, kendi `at9tool.exe` dosyanız gerekir.

### Kaynak dosyaları (RCO)

PS Vita, PS4 ve PS5 sistem uygulamalarının kaynak dosyalarını açar. Dosyaları doğrudan bir PS5'ten de açabilirsiniz. Resimleri, sesleri ve metinleri görüntüleyebilir ve kaydedebilirsiniz.
