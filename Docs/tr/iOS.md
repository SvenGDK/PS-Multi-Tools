<!-- This guide comes from Translations/Guides/tr.po. Change its texts there, see Docs/Translations.md. -->

# iPhone ve iPad

PS Multi Tools; iOS 17, iPadOS 17 veya sonrası yüklü iPhone, iPhone Duo ve iPad'de çalışır. Masaüstü programındaki araçların çoğunu, tüm indirmeleri ve rehberleri ve aynı 18 dili sunar. Uygulama App Store'da yok. Bilgisayarınızdaki PS Multi Tools, uygulamayı kendi Apple Hesabınızla kurar. Tüm adımları [Kurulum](Installation.md#iphone-ve-ipad) sayfasında bulabilirsiniz.

![iPhone'da ana sayfa, araçlar ve indirmeler](../images/ios-phone.png)

## İlk adımlar

- **Ana sayfa**; en sık kullanılan işlemleri, dosya düğmesini, kitaplığınızı ve konsolları içerir.
- **Araçlar** her şeyi amacına göre listeler. **İndirmeler** sayfasında homebrew uygulamaları, payload'lar ve firmware dosyaları bulunur. **İşlemler** devam eden ve tamamlanan işlemleri gösterir.
- Bir konsolun sayfasında konsolun adresi, araçları, indirmeleri ve rehberleri bulunur.
- Arama; araçları, indirmeleri ve konsolları bulur, örneğin “webman”, “iso” veya “kstuff”.
- **Paket gönderme**, **Payload gönderme**, **Konsol dosyaları** veya **Oyun paylaşma** sayfasını doğrudan açmak için ana ekrandaki uygulama simgesine uzun basın.

Temel sayfalar ekranın altında, iPhone Duo'da ise yan tarafındadır. iPadOS 18'den itibaren iPad bunları üstte veya bir kenar çubuğunda gösterir. iPad veya iPhone Duo'nun iç ekranı gibi geniş ekranlarda iki sütun kullanılır: solda girdiğiniz bilgiler, sağda ilerleme ve sonuçlar. Cihazı katladığınızda, çevirdiğinizde veya başka bir sayfa açtığınızda yazdığınız her şey korunur.

![iPhone Duo'nun iç ekranında ana sayfa ve indirmeler](../images/ios-duo.png)

## Yerel ağa izin verme

Bir konsola ilk kez bağlandığınızda iOS, uygulamanın yerel ağınızdaki cihazları bulup bulamayacağını sorar. İzin verin. Bu izin olmadan uygulama hiçbir konsola ulaşamaz.

Yanıtınızı sonradan iOS ayarlarında değiştirebilirsiniz: **Ayarlar > Gizlilik ve Güvenlik > Yerel Ağ > PS Multi Tools**.

## Paket gönderme

[PKG gönderici](PS5.md#pkg-gönderici), bir PS4 veya PS5'e oyun, güncelleme ve eklenti kurar. Cihaz ve konsol aynı ağda olmalıdır.

1. Konsolda bir kurulum hizmeti başlatın, örneğin PS4'te Remote Package Installer'ı veya PS5'te etaHEN'i. Tüm kurulum hizmetleri [tabloda](PS5.md#pkg-gönderici) listelenir.
2. **Paket gönderme** sayfasını açın ve konsolun adresini bir kez girin. Çanak anten simgeli düğme bu adresi sizin için bulur.
3. **Dosya ekle** düğmesine basın ve cihazdan, bir USB sürücüsünden veya buluttan paket seçin. Paketleri Dosyalar uygulamasından da PS Multi Tools ile paylaşabilirsiniz.
4. **Gönder** düğmesine basın.

Konsol, paketleri cihazdan indirir. Sayfada **Gönderildi** görünene kadar ağda kalın ve uygulamayı açık tutun, çünkü iOS arka plandaki aktarımı duraklatabilir.

## Dosya açma

| Nereden | Nasıl |
| --- | --- |
| PS Multi Tools | Ana sayfada **Dosya aç** veya **Klasörü aç** |
| Dosyalar uygulaması veya başka bir uygulama | **Paylaş** veya **Birlikte Aç**, ardından **PS Multi Tools** |
| Ekrandaki ikinci bir pencere | Dosyaları PS Multi Tools penceresine sürükleyin |

Uygulama dosyanın içeriğine bakar ve uygun aracı açar. Birden fazla araç uygunsa birini siz seçersiniz.

iOS, uygulamaya yalnızca seçtiğiniz dosyaları verir, bunların yanındaki dosyaları vermez. Bir araç birden fazla dosya gerektiriyorsa veya dosyaların adlarını değiştiriyorsa klasörün tamamını seçin. Örneğin bir CUE dosyası için BIN dosyaları da gerekir: Hepsini birlikte seçin veya klasörlerini açın.

## Dosyaların kaydedildiği yer

- Yeni dosyalar, Dosyalar uygulamasına kaydedilir: **iPhone'umda > PS Multi Tools**, iPad'de **iPad'imde > PS Multi Tools**. Klasörü **Ayarlar > Dosyalar** altında değiştirebilirsiniz, örneğin bir USB sürücüsü, bir ağ paylaşımı veya iCloud Drive seçebilirsiniz.
- Her sonuçta klasörü açma, dosyayı paylaşma ve dosyayı başka bir araçla açma düğmeleri bulunur.
- Uygulama yalnızca seçtiğiniz dosya ve klasörleri görür. Kitaplığın ve ağ sunucusunun klasörlerini, siz kaldırana kadar hatırlar.
- Bir araç, bir dosyanın üzerine yazmadan önce size sorar.
- iOS, **PS Multi Tools** klasörünü uygulamayla birlikte siler. Uygulamayı silmeden önce saklamak istediğiniz dosyaları taşıyın. Yeni bir sürüm için bu gerekmez: [Eskisinin üzerine kurun](Installation.md#uygulamayı-yenileme-veya-güncelleme).

## Kitaplık

Kitaplık, tüm konsolların oyunlarını, paketlerini ve disk görüntülerini kapakları, kimlikleri, sürümleri ve boyutlarıyla tek bir yerde gösterir. **Klasör ekle** düğmesine basın ve cihazda, bir USB sürücüsünde veya bir ağ paylaşımında bir klasör seçin. Uygulama alt klasörleri de okur.

- Üstteki düğmeler konsola ve gruba göre, metin alanı ise başlığa veya kimliğe göre filtreler.
- Ayrıntıları ve uygun araçları, örneğin PKG göndericiyi görmek için bir kapağa dokunun.
- Ayrıntılardaki **Birlikte aç** düğmesi, bir PS1, PS2 veya PSP oyununu başka bir uygulamada açar, örneğin bir emülatörde.
- PS1 ve PS2 oyunlarının başlıkları `ps1ids.txt` ve `ps2ids.txt` dosyalarından gelir. **Ayarlar > Başlık listeleri** altında bunlar için bir oyun sayısı görünmüyorsa oraya kendi dosyalarınızı ekleyin. Masaüstü programının tam sürümünde bu dosyalar `Tools` klasöründedir.

## İşlemler

Aktarımlar, indirmeler ve dönüştürmeler, sayfadan çıksanız da devam eder. Başka bir uygulama açtığınızda ne olacağı iOS sürümüne bağlıdır:

| Sürüm | Ne olur |
| --- | --- |
| iOS 26 ve sonrası | İşlem devam eder. iOS ilerlemeyi gösterir ve işlemi durdurmanıza izin verir |
| iOS 17 ve 18 | iOS, uygulamayı yaklaşık yarım dakika sonra duraklatır. Uygulamayı yeniden açtığınızda işlem devam eder |

Bir işlem sürerken uygulama ekranı açık tutar, çünkü iOS, ekran kapandıktan kısa süre sonra uygulamayı duraklatır. iOS, güç tasarrufu için de bir işlemi duraklatabilir. Bir mesaj bunu size bildirir ve uygulamayı açtığınızda işlem devam eder. O zamana kadar bir konsol veya sunucu bağlantıyı kapattıysa **Yeniden dene** düğmesine basın: İndirmeler kaldığı yerden devam eder.

Uygulama her hatayı bir günlük dosyasına yazar. [Sorun bildirmek](Troubleshooting.md#sorun-bildir) için dosyayı **Ayarlar > PS Multi Tools hakkında > Günlük dosyaları** altında paylaşabilirsiniz.

## Araçlar

Bağlantılar sizi her aracın açıklamasına götürür. Adımlar bilgisayardakiyle aynıdır. WebM videoları için, örneğin PS5'in kaydettikleri, iOS 17.4 veya sonrası gerekir.

### Konsol bağlantısı

| Araç | Konsollar | İşlev |
| --- | --- | --- |
| [Konsolları bul](Tools-for-all-consoles.md#konsolları-bul) | PS3, PS4, PS5 | Ağda arama yapar ve adresleri tüm araçlar için kaydeder |
| [PKG gönderici](PS5.md#pkg-gönderici) | PS4, PS5 | Paketleri ağ üzerinden kurar |
| [Payload gönderici](PS5.md#payload-gönderici) | PS4, PS5 | Payload'ları, mast1c0re yükleyicisine de PS2 oyunlarını gönderir |
| [FTP gezgini](Tools-for-all-consoles.md#ftp-gezgini) | PS3, PS4, PS5 | Konsoldaki dosyaları kopyalar, yeniden adlandırır ve siler |
| [Ekran görüntüleri ve videolar](Tools-for-all-consoles.md#ekran-görüntüleri-ve-videolar) | PS4, PS5 | Bunları cihaza veya fotoğraf arşivinize kopyalar ve HDR resimleri JPG olarak kaydeder |
| [PS3 ile paylaş](PS3.md#ps3-ile-paylaş) | PS3 | Uygulama açıkken PS3'ün cihazdaki yedekleri çalıştırmasını sağlar |
| [webMAN MOD](PS3.md#webman-mod) | PS3 | Oyunları başlatır ve çıkarır, paketleri kurar, web arayüzünü açar |
| [Konsol bilgileri ve hızlı işlemler](PS5.md#konsol-için-araçlar) | PS5 | Sürümleri ve sıcaklıkları okur, kstuff'ı kapatıp açar |
| [Port kontrolü](PS5.md#konsol-için-araçlar) | PS5 | Hangi hizmetlerin yanıt verdiğini gösterir |
| [Çekirdek günlüğü](PS5.md#konsol-için-araçlar) | PS5 | Günlüğü filtrelerle canlı olarak gösterir |
| [FTP dökümü](PS5.md#konsol-için-araçlar) | PS5 | Çalışan oyunu, bir diski, herhangi bir klasörü veya sistem kütüphanelerini kopyalar |
| [Homebrew yöneticisi](PS5.md#homebrew-yöneticisi) | PS5 | websrv payload'unun homebrew uygulamalarını kurar ve düzenler |
| [Bildirim yöneticisi](PS5.md#veritabanlarını-değiştiren-işlevler) | PS5 | Bildirimlere kısayollar ekler |
| [etaHEN ayarları](PS5.md#konsol-için-araçlar) | PS5 | etaHEN'in ayarlarını değiştirir |
| [Uygulama güncellemelerini engelle](PS5.md#veritabanlarını-değiştiren-işlevler) | PS5 | PS5'in bir uygulama için güncelleme istemesini engeller |
| [YouTube araç kutusu](PS5.md#konsol-için-araçlar) | PS5 | Y2JB için veri dosyası, USB güncellemesi, kurulum ve payload'lar |
| [Web tarayıcısı kurulumu](PS5.md#veritabanlarını-değiştiren-işlevler) | PS5 | Web tarayıcısını ana ekrana ekler |
| [SELF şifre çözücü](PS5.md#self-şifre-çözücü) | PS5 | Bir şifre çözücü payload'u gönderir ve mesajlarını gösterir |
| [Payload derleyici](PS5.md#payload-derleyici) | PS5 | İki payload'u sizin ayarlarınızla GitHub'da derler |

### Paketler

| Araç | Konsollar | İşlev |
| --- | --- | --- |
| [Paket bilgileri](Tools-for-all-consoles.md#paket-bilgileri) | Tümü | Başlığı, sürümleri, resimleri, dosyaları ve kupaları gösterir |
| [Bölünmüş paketleri birleştir](PS5.md#bölünmüş-paketleri-birleştir) | PS4, PS5 | Bir oyunun veya güncellemenin parçalarını birleştirir |
| [PS5 paketi oluştur](PS5.md#ps5-paketi-oluştur) | PS5 | Bir uygulama klasöründen sahte imzalı bir paket oluşturur |
| [Ana ekran kısayolu](PS5.md#ana-ekran-kısayolu) | PS5 | Bir web sayfasını veya uygulamayı açan bir paket oluşturur |
| [PS5 paket görüntüleyici](PS5.md#ps5-paket-görüntüleyici) | PS5 | Bir paketin içeriğini gösterir ve bölümlerini kaydeder |
| [PS5 paketini ayıkla](PS5.md#ps5-paketini-ayıkla) | PS5 | Sahte imzalı paketleri, geçiş koduyla da diğer paketleri ayıklar |
| [PS5 paketini kontrol et](PS5.md#ps5-paketini-kontrol-et) | PS5 | kstuff'ın bir paketi kabul edip etmediğini gösterir |
| [PS5 uygulamasını kontrol et](PS5.md#ps5-uygulamasını-kontrol-et) | PS5 | Bir uygulamanın başlamasını neyin engellediğini gösterir |
| [PS5 disk yedeği](PS5.md#ps5-disk-yedeği) | PS5 | Bir diskin parçalarını tek pakette birleştirir |
| [Oyun güncellemeleri](PS5.md#oyun-güncellemeleri) | PS5 | Resmî güncellemeleri bulur, indirir ve birleştirir |
| [PS4 paket ayıklayıcı](PS4.md#ps4-paket-ayıklayıcı) | PS4 | Sahte imzalı paketleri, geçiş koduyla da diğer paketleri ayıklar |
| [Store bilgileri](PS4.md#store-bilgileri) | PS4 | Bir paketin mağaza sayfasını gösterir |
| [PS3 ve PSP paket ayıklayıcı](PS3.md#ps3-ve-psp-paket-ayıklayıcı) | PS3, PSP | Tüm dosyaları ayıklar |
| [PS Vita paket ayıklayıcı](PS-Vita.md#ps-vita-paket-ayıklayıcı) | PS Vita | Oyunları, güncellemeleri, eklentileri ve temaları ayıklar |
| [PBP paketleyici](PSP.md#pbp-paketleyici) | PSP | Bir PBP dosyasını parçalarına ayırır ve yeni bir PBP dosyası oluşturur |
| [PAK arşivleri ve STAR paketleri](PS2.md#pak-arşivleri-ve-star-paketleri) | PS2, PSX | Bunları gösterir, ayıklar ve oluşturur |

### Disk görüntüleri ve düzenleyiciler

| Araç | Konsollar | İşlev |
| --- | --- | --- |
| [BIN/CUE dönüştürücü](PS1.md#bincue-dönüştürücü) | PS1, PS2 | ISO ve WAV'a dönüştürür, izleri birleştirir ve böler |
| [POPS dönüştürücü](PS1.md#pops-dönüştürücü) | PS1, PS2 | PS1 görüntülerini VCD dosyalarına, VCD dosyalarını da PS1 görüntülerine dönüştürür |
| [CSO dönüştürücü](PSP.md#cso-dönüştürücü) | PSP | Görüntüleri CSO veya ZSO olarak sıkıştırır ve geri dönüştürür |
| [ESR yamalayıcı](PS2.md#esr-yamalayıcı) | PS2 | DVD görüntülerini ESR için hazırlar |
| [PS3 ISO araçları](PS3.md#ps3-iso-araçları) | PS3 | Görüntüleri oluşturur, ayıklar, yamalar, böler, birleştirir ve şifrelerini çözer |
| [PARAM.SFO düzenleyici](Tools-for-all-consoles.md#paramsfo-düzenleyici) | PS3, PS4, PSP, PS Vita | PARAM.SFO dosyaları oluşturur ve düzenler |
| [param.json düzenleyici ve manifest.json düzenleyici](PS5.md#paramjson-düzenleyici-ve-manifestjson-düzenleyici) | PS5 | Her iki dosyayı da oluşturur ve düzenler |
| [Hile dönüştürücü](PS2.md#hile-dönüştürücü) | PS2 | PNACH hilelerini RAW kodlarına, RAW kodlarını da PNACH hilelerine dönüştürür |

### Dosyalar ve sistem dosyaları

| Araç | Konsollar | İşlev |
| --- | --- | --- |
| [Yedekleri yeniden adlandır](Tools-for-all-consoles.md#yedekleri-yeniden-adlandır) | Tümü | Klasörleri, paketleri ve görüntüleri bir kalıba göre yeniden adlandırır |
| [Oyun medyası](PS5.md#oyun-medyası) | PS5 | Bir oyunun videolarını, seslerini, resimlerini ve yazı tiplerini gösterir ve oynatır |
| [AT9 sesleri](PS5.md#at9-dönüştürücü) | PS4, PS5 | AT9 dosyalarını çalar ve WAV olarak kaydeder |
| [Kaynak dosyaları (RCO)](PS5.md#kaynak-dosyaları-rco) | PS4, PS5, PS Vita | Resimleri, sesleri ve metinleri gösterir ve kaydeder |
| [Hafıza kartları](PS2.md#hafıza-kartları) | PS2 | Hafıza kartı görüntülerini açar, oluşturur ve değiştirir |
| [Backport](PS5.md#backport) | PS5 | SDK sürümünü düşürür, böylece bir oyun daha eski firmware sürümlerinde başlar |
| [Programları sahte imzala](PS5.md#programları-sahte-imzala) | PS5 | Şifresi çözülmüş programları homebrew etkinleştiriciler için imzalar |
| [Kütüphane yamalayıcı](PS5.md#kütüphane-yamalayıcı) | PS5 | BPS yamalarını uygular ve oluşturur |
| [PUP ayıklayıcı](PS4.md#pup-ayıklayıcı) | PS4, PS5 | Şifresi çözülmüş bir güncellemeyi parçalarına ayırır |
| [PS3 firmware ayıklayıcı, TAR düzeltici ve SELF okuyucu](PS3.md#diğer-araçlar) | PS3 | Güncellemeleri ayıklar, TAR arşivlerini düzeltir, programların üst bilgisini gösterir |

## Yalnızca masaüstü programının yapabildikleri

| İşlev | Nedeni |
| --- | --- |
| USB sürücüsüne yazma | Sürücünün kendisine yazar. iOS, uygulamaların yalnızca bir USB sürücüsündeki dosyalarla çalışmasına izin verir. Bu araç [Android uygulamasında](Android.md) vardır |
| Disk yazma | iOS'te disk sürücüleri için işlev yok |
| PSX'in sabit diski ve menüsü | Sabit diske doğrudan erişim gerekir. iOS bu erişimi uygulamalara vermez |
| PPPwn | Ethernet çerçeveleri gönderir. iOS, uygulamaların bunu yapmasına izin vermez |
| Emülatörler | PS Multi Tools, bilgisayar emülatörlerini başlatır. Uygulamanın kitaplığındaki **Birlikte aç** düğmesi, bir PS1, PS2 veya PSP oyununu bir emülatör uygulamasında açar |
| Paket projesi düzenleyici | Bir GP5 projesi, bilgisayardaki klasörleri tanımlar |
| PS Classics paketleri | Yalnızca masaüstü programının tam sürümünde bulunan emülatör dosyaları gerekir |
| KELF paketleyici, CoreOS araçları, PS3'ün kaynak dosyaları, PS Vita'nın PFS içeriği, PBP ve ISO dönüştürücü | Bu araçlar başka programlar başlatır. iOS, uygulamaların bunu yapmasına izin vermez |
| AT9 sesleri oluşturma | Kodlayıcı bir Windows programıdır. Uygulama AT9 dosyalarını çalar ve WAV'a dönüştürür |
| PS3 hafıza kartı adaptörü | iOS, uygulamanın USB aygıtlarıyla iletişim kurmasına izin vermez. Uygulama, hafıza kartı görüntüleriyle çalışır |
| RAR arşivlerini ayıklama | RAR kodunun lisansı, uygulamanın lisansıyla uyumlu değil |
| Kitaplıkta müzik, arka planlar ve listeyi dışa aktarma, konsoldaki yedekler | Uygulamanın kitaplığı cihazınızdaki dosyaları gösterir ve küçük ekranlar için sade tutulur |
