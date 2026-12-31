<!-- This guide comes from Translations/Guides/tr.po. Change its texts there, see Docs/Translations.md. -->

# Derleme

## Gereksinimler

- [.NET 10 SDK](https://dotnet.microsoft.com/download) veya sonrası
- Yayın betiği için PowerShell 7.4 veya sonrası
- “C++ ile masaüstü geliştirme” iş yükünü içeren Visual Studio, yalnızca `PSMT-Update.exe` için
- Android SDK, yalnızca Android uygulaması için. Bunu [Android Studio](https://developer.android.com/studio) kurar. Derleme, gereken platformu ve derleme araçlarını indirir. Doğru Java sürümünü de bulur veya indirir
- Xcode 26 veya sonrası yüklü bir Mac, yalnızca iPhone ve iPad uygulaması için

## Projeler

| Klasör | İçerik |
| --- | --- |
| `PSMultiTools` | Program: pencere, temalar, sayfalar |
| `PSMultiTools.Core` | Dosya biçimleri, konsol bağlantıları, kitaplık tarayıcıları, indirmeler, ayarlar. Kullanıcı arayüzünü kullanmaz |
| `PSMultiTools.Updater` | Windows'ta 17'den önceki sürümleri güncelleyen `PSMT-Update.exe` |
| `PSMultiTools.Android` | Android uygulaması, bkz. [Android uygulaması](#android-uygulaması) |
| `PSMultiTools.iOS` | iPhone ve iPad uygulaması, bkz. [iOS uygulaması](#ios-uygulaması) |
| `Libraries/Managed` | Herkese açık kaynak kodlarından derlenmiş LibOrbisPkg ve LibProsperoPkg |
| `Tools`, `Libraries`, `Drivers` | Kütüphaneleri ve aygıt sürücüleriyle birlikte harici programlar, her sistem için ayrı bir klasör. `Tools/Common` tüm sistemler içindir |
| `Translations` | Programın ve rehberlerin tüm dillerdeki metinleri, bkz. [Çeviriler](Translations.md) |
| `www` | [psmulti.tools](https://psmulti.tools) web sitesi, bkz. `www/README.md` |
| `Build` | Yayın betikleri ve macOS ile Linux için dosyalar |
| `Build/MacSignature` | macOS sürümünü imzalar. Bunun için Mac gerekmez |
| `Build/Translations` | Programın, uygulamaların ve rehberlerin metinlerini çevirmenlerin dosyalarına yazar, bu dosyaları kontrol eder ve çevrilmiş rehberleri oluşturur |
| `Build/Website` | Araçların adlarını ve açıklamalarını web sitesine yazar |
| `Build/Emulators.ps1`, `Build/Emulators.sh` | Emülatörleri sürüm için paketler |
| `Build/macOS/Tools` | `fwpkg`, `pkg2zip` ve `rcomage` programlarının macOS sürümleri için betik ve değişiklikler |
| `Installers` | Linux ve FreeBSD'de gereken paketleri kuran betikler |
| `.github/workflows` | Web sitesini yayınlar ve yeni bir sürümü kurulu programlara sunar, bkz. [Sürüm yayınlama](#sürüm-yayınlama) |

Her konsolun `PSMultiTools/Features` içinde kendi klasörü vardır. Oradaki bir modül sınıfı; kitaplığı, araçları ve sayfalarını kaydeder.
Tüm renkler `PSMultiTools/Theme/Palettes.axaml` dosyasından gelir.

## Derleme ve başlatma

```
dotnet build
dotnet run --project PSMultiTools
```

Derleme, sisteminizin harici programlarını çıktı klasörüne kopyalar. `-p:CopyTools=false` bu adımı atlar.

## Android uygulaması

Uygulama Kotlin ve Jetpack Compose kullanır. `PSMultiTools.Android` klasörünü Android Studio'da açın veya uygulamayı komut satırında derleyip bağlı bir cihazda başlatın:

```
cd PSMultiTools.Android
./gradlew :app:installDebug
```

| Klasör | İçerik |
| --- | --- |
| `core` | Dosya biçimleri, konsol bağlantıları, indirmeler ve araçların ayarları. Android'i kullanmaz, bu yüzden testleri bilgisayarda çalışır |
| `app` | Sayfalar, depolama, bildirimler ve Android gerektiren diğer her şey |
| `buildSrc` | Metinleri, simgeleri, renkleri, resimleri, lisansları ve indirme kataloğunu masaüstü programının dosyalarından alır |

Uygulama ve masaüstü programı bu dosyaları ortak kullanır. Yeni bir çeviriyi, simgeyi veya indirmeyi yalnızca bir kez eklersiniz. Uygulama, sürüm numarasını da `Directory.Build.props` dosyasından alır.

| Komut | Etkisi |
| --- | --- |
| `./gradlew :core:test` | Dosya biçimlerinin ve bağlantıların testlerini çalıştırır |
| `./gradlew :app:connectedDebugAndroidTest` | Depolama, veritabanı, resim ve sayfa testlerini bağlı bir cihazda çalıştırır. Gradle ardından debug sürümünü cihazdan kaldırır |
| `./gradlew :app:lintRelease` | Uygulamada hata olup olmadığını kontrol eder |
| `./gradlew :app:assembleRelease -PtestSigning` | Yayın sürümünü, kendi cihazlarınız için bir test anahtarıyla derler |

Debug sürümünün adı `com.psmultitools.debug` olduğu için cihazda `com.psmultitools` adlı yayın sürümüyle yan yana durabilir.

### İmzalama anahtarı

Android, bir güncellemeyi yalnızca kurulu sürümle aynı imzayı taşıyorsa kurar. Tüm sürümler için tek bir anahtar oluşturun ve bir kopyasını güvenli bir yerde saklayın. Bu anahtar olmadan uygulamayı bir daha güncelleyemezsiniz.

```
keytool -genkeypair -v -keystore psmultitools.jks -alias psmultitools -keyalg RSA -keysize 4096 -validity 10000
```

Dosyayı `PSMultiTools.Android` klasörüne koyun ve yanında `keystore.properties` dosyasını oluşturun. git her iki dosyayı da yok sayar:

```
storeFile=psmultitools.jks
storePassword=...
keyAlias=psmultitools
keyPassword=...
```

## iOS uygulaması

iPhone ve iPad uygulaması Swift ve SwiftUI kullanır, başka geliştiricilerin paketlerini kullanmaz. `PSMultiTools.iOS/PSMultiTools.xcodeproj` dosyasını Xcode'da açın, `PSMultiTools` şemasının yanında bir simülatör seçin ve **Run** düğmesine basın.

Kendi cihazınızda uygulama için sizin imzanız gerekir. Ücretsiz bir Apple Hesabı yeterlidir:

1. Xcode ayarlarında Apple Hesabınızla giriş yapın.
2. Projeyi, ardından `PSMultiTools` hedefini ve **Signing & Capabilities** sekmesini seçin. Ekibinizi seçin ve kendinize ait bir paket tanımlayıcısı (bundle identifier) girin, örneğin `com.example.psmultitools`.
3. Cihazı bağlayın, şemanın yanında cihazı seçin ve **Run** düğmesine basın.
4. Cihazda hesabınıza güvenin ve Geliştirici Modu'nu açın, bkz. [İlk başlatma](Installation.md#i̇lk-başlatma).

| Klasör | İçerik |
| --- | --- |
| `Core` | Dosya biçimleri, konsol bağlantıları, kitaplık ve indirmeler. Kullanıcı arayüzünü kullanmaz, bu yüzden `CoreTests` içindeki testleri Mac'te çalışır |
| `App` | Sayfalar, ayarlar, depolama, arka plan işlemleri ve iOS gerektiren diğer her şey |
| `UITests` | Uygulamayı bir insan gibi kullanan testler |
| `Scripts` | `prepare.sh`; metinleri, simgeleri, renkleri, resimleri, lisansları ve verileri masaüstü programının dosyalarından alır. Xcode bu betiği her derlemeden önce çalıştırır |

Uygulama bu dosyaları masaüstü programı ve Android uygulamasıyla ortak kullanır. Sürüm numarasını da `Directory.Build.props` dosyasından alır.

| Komut | Etkisi |
| --- | --- |
| `PSMultiTools.iOS` içinde `swift test` | Dosya biçimlerinin ve bağlantıların testlerini Mac'te çalıştırır. `Package.swift` yalnızca bu komut için gerekir |
| Xcode'da **Product > Test** | Arayüz testlerini seçilen simülatörde veya cihazda çalıştırır. Şemanın adı `PSMultiTools` |
| `./Build/iOS.sh` | `Core` testlerini çalıştırır ve `artifacts/release/PS-Multi-Tools-<version>-ios.ipa` yayın dosyasını oluşturur |

Yayın dosyası imzalı değildir. Kullanıcılar [uygulamayı kurarken](Installation.md#iphone-ve-ipad) dosyayı kendi Apple Hesaplarıyla imzalar.

| `Build/iOS.sh` seçeneği | Etkisi |
| --- | --- |
| `--lists <folder>` | Bu klasördeki `ps1ids.txt`, `ps2ids.txt` ve `dkeydb.html` dosyalarını uygulamaya ekler |
| `--output <folder>` | Yayın dosyasını başka bir klasöre yazar |
| `--no-tests` | Testleri çalıştırmaz |

## Sürüm oluşturma

```
./Build/Publish.ps1
```

Betik, `artifacts` klasöründe şunları oluşturur:

- her sistem için, başlatılmaya hazır programı içeren bir klasör
- güncelleme paketlerini, `AndroidUpdate.apk` ve `iOSUpdate.ipa` uygulamalarını, bunların `LatestBuild.json` içindeki SHA-256 değerlerini ve `PSMT-Update.exe` dosyasını içeren `packages` klasörü

Betik önce çevirileri kontrol eder ve biri eksikse durur. Android uygulaması için [imzalama anahtarı](#i̇mzalama-anahtarı) gerekir. iOS uygulamasını yalnızca bir Mac derleyebilir: Orada `./Build/iOS.sh` betiğini çalıştırın ve oluşan dosyayı `-IosPackage` ile belirtin.

macOS sürümü, sertifikasız bir imza alır. Bu imza tüm dosyaları kapsar. Böylece macOS, programın zarar gördüğünü bildirmek yerine kullanıcıya sorar. Bunun için `Contents/MacOS` içinde yalnızca programlar bulunabilir. Diğer her şey `Contents/Resources` içindedir ve bağlantılar sayesinde alışılmış yerinde de görünür. Bir Apple geliştirici sertifikanız varsa `PSMultiTools.app` dosyasını yeniden imzalayabilir ve Apple'a kontrol ettirebilirsiniz. O zaman bu soru hiç görünmez.

| Seçenek | Etkisi |
| --- | --- |
| `-Targets win-x64` | Yalnızca belirtilen sistemleri derler. `android` ve `ios`, uygulamaları belirtir |
| `-IosPackage <file>` | `Build/iOS.sh` betiğinin bir Mac'te oluşturduğu `.ipa` dosyası. Betiği bir Mac'te çalıştırırsanız uygulamayı kendisi derler |
| `-DataFolder <folder>` | Depoda bulunmayan dosyaları ekler ve `artifacts/release` içinde tam sürümler oluşturur, macOS için `PSMultiTools.app` olarak. Uygulamalar aynı klasördeki `PS-Multi-Tools-<version>-android.apk` ve `PS-Multi-Tools-<version>-ios.ipa` dosyalarıdır |
| `-PackageAddress <address>` | İnternette, kurulu programların paketleri indirdiği klasör. Belirtilmezse paketler depodan gelir. Bkz. [Sürüm yayınlama](#sürüm-yayınlama) |
| `-UpdateRepository` | Paketleri deponun kök klasörüne kopyalar. Bir GitHub sürümünde bulunmayan sürümler içindir |
| `-Notes "..."` | Sürüm hakkında kısa bir metin |

Sürüm numarası `Directory.Build.props` dosyasındadır.

### Sürüm yayınlama

17.1.0 ve sonraki sürümlerin paketleri depoda değil, GitHub sürümündedir. Yoksa her sürüm için 400 MB'tan fazla veri deponun geçmişinde kalırdı.

1. Sürüm numarasını `Directory.Build.props` dosyasında ayarlayın ve `dotnet run --project Build/Website` komutunu çalıştırın.
2. Bir Mac'te `./Build/iOS.sh --lists <folder>` komutunu çalıştırın.
3. Yayın betiğini yeni sürümün adresiyle çalıştırın:

   ```
   ./Build/Publish.ps1 -DataFolder <folder> -IosPackage <file> -PackageAddress https://github.com/SvenGDK/PS-Multi-Tools/releases/download/v17.1.0
   ```

4. GitHub'da `v17.1.0` etiketiyle, **taslak** olarak bir sürüm oluşturun. `artifacts/release` ve `artifacts/packages` klasörlerindeki dosyaları yükleyin. `FreeBSDUpdate.zip`, `LatestBuild.txt` ve `PSMT-Update.exe` yalnızca 17'den önceki sürümler içindir ve bu sürüme ait değildir.
5. Tüm dosyalar yerindeyse sürümü yayınlayın.

Güncelleme, sürümü yayınladığınızda kullanıma açılır. Kurulu programlar `main` dalındaki `LatestBuild.json` dosyasına bakar. **Update** iş akışı bu dosyayı yayınlanan sürümden alır, tüm paketlerin doğru boyutta bulunduğunu kontrol eder ve dosyayı `main` dalına yazar. O andan itibaren sürüm 17'nin her kurulumu yeni sürümü sunar. Bir taslak veya ön sürüm hiçbir şeyi değiştirmez. **Website** iş akışı da başlar, böylece indirme sayfası yeni dosyaları gösterir.

17'den önceki sürümler depodan `PSMT-Update.exe` veya `PSMTUpdate.sh` dosyasını indirir. İkisi de `LatestBuild.json` dosyasında yazan sürümü yükler. Bu iki dosyanın daha eski bir kopyası bunun yerine depodaki paketleri kullanır. Bu paketler 17.0.0 sürümünde kalır, bu sürüm de ardından en yeni sürümü bulur.

### Tam sürümler için dosyalar

Bazı işlevler, depoda bulunmayan dosyalar gerektirir, çünkü bu dosyalar başka geliştiricilere aittir veya çok büyüktür. Bunları bir veri klasörüne koyun ve betiği `-DataFolder` ile başlatın. `Common` alt klasörü tüm sistemler içindir. `Windows`, `Linux` ve `macOS` alt klasörleri yalnızca kendi sistemleri içindir. Dosyalar bunların içinde, `Tools` klasöründekiyle aynı yerde bulunur:

| Dosya veya klasör | İşlev |
| --- | --- |
| `ps1ids.txt`, `ps2ids.txt` | PS1 ve PS2 oyunlarının başlıkları |
| `libcrypt.txt` | Avrupa PS1 oyunları için PS Classics paketleri |
| `dkeydb.html` | PS3 görüntülerinin disk anahtarları, Redump veritabanındaki adlar |
| `KRYPTO.KHN`, `KRYPTO(CEX).KHN`, `KRYPTO(All).KHN` | KELF paketleyici, PSX projeleri |
| `EXECUTE.KELF`, `OPL-Launcher.elf`, `POPSTARTER.KELF` | PSX projeleri |
| `PS2/FMCB` | FreeMcBoot'u hafıza kartına kurma |
| `PS4/emus`, `PS4/ps2-configs`, `PS4/lua_include` | PS Classics paketleri |
| `PS4/stage1`, `PS4/stage2`, `PS4/goldhen.bin` | PPPwn |
| `PS5/spoof.elf` | Konsol bilgileri ve hızlı işlemler |
| `NPXS40169`, `NPXS20102` | Web tarayıcısı kurulumu |

Eksik bir dosya yalnızca kendi işlevini etkiler. Sayfada dosyanın ve klasörün adı yazar.

Uygulamalar `ps1ids.txt`, `ps2ids.txt` ve `dkeydb.html` dosyalarını `Common` alt klasöründen alır. iOS uygulaması için bu alt klasörü `Build/iOS.sh` betiğinin `--lists` seçeneğiyle belirtin. Bu dosyaları içermeyen bir uygulamada kullanıcılar kendi dosyalarını ayarlarda ekler.

### Emülatörler

Emülatörler programla birlikte gelmez. Şu betikler en yeni emülatörleri projelerinin sayfalarından indirir, kontrol eder ve `artifacts/release` içinde her sistem için bir arşiv oluşturur:

```
./Build/Emulators.ps1
./Build/Emulators.sh
```

İlki Windows ve Linux arşivlerini oluşturur. İkincisi macOS arşivlerini oluşturur ve bir Mac gerektirir. Arşivleri sürümle birlikte yükleyin. Web sitesi, adları `Emulators` içeren ve programın dosyaları gibi biten arşivleri sunar, örneğin `Emulators-win-x64.zip`.

## İndirme sunucusunun adresi

Bazı eski dosyaların resmî sayfası yoktur. Program bunları geliştiricisinin sunucusundan indirir. Sunucunun adresi kaynak kodda yer almaz. Programın ve uygulamaların yayın derlemesi, adresi `PSMultiTools.Core/Data/mirror.txt` dosyasından okur. Tek satırlık bu dosyayı git yok sayar. Bu dosya olmadan da hepsi çalışır ve ayarlarda bir adres girebilirsiniz.
