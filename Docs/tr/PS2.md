<!-- This guide comes from Translations/Guides/tr.po. Change its texts there, see Docs/Translations.md. -->

# PS2

## Kitaplık

Disk görüntüleri içeren bir klasör ekleyin: ISO, CSO, ZSO veya CUE dosyasıyla birlikte BIN. Başlıklar diskteki başlık kimliğinden, kapaklar ve oyun verileri psxdatacenter.com sitesinden gelir.

- Büyük düğme, oyunu PCSX2 ile başlatır.
- **PS4 veya PS5'e gönder**, payload göndericiyi bu oyunla açar. Konsol, oyunu mast1c0re ve onun ağ oyun yükleyicisi (network game loader) ile başlatır, bkz. [PS5](PS5.md#payload-gönderici).
- **PSX projesi oluştur**, oyunu PSX DVR'ın sabit diski için hazırlar.
- **Diğer işlemler** oyunu sıkıştırır, dönüştürür ve kopyalar.

## Araçlar

### ESR yamalayıcı

ESR, diske yazılmış oyunları mod çipi olmayan bir PS2'de başlatır. Yama, konsolun diski video DVD'si olarak okumasını sağlar.

1. Bir DVD oyununun ISO dosyasını seçin. CD oyunları ESR ile çalışmaz.
2. **Yama ekle** düğmesine basın. Dosyanın kendisi olduğu gibi kalacaksa **Özgün dosyayı koru ve bir kopyasını değiştir** seçeneğini açın.
3. Görüntüyü bir DVD-R'ye yazın ve PS2'de ESR ile başlatın.

**Yamayı kaldır**, görüntüyü tam olarak eski haline getirir.

### KELF paketleyici

Bir PS2 programını (`.elf`), PS2 sabit diskinin ve PSX menüsünün başlattığı kapsayıcıya yerleştirir. Dosyanın hangi konsol için olduğunu seçin. PSX ve PS2 `EXECUTE.KELF` adını arar.

### PAK arşivleri ve STAR paketleri

Her iki sayfa da aynı şekilde çalışır. **Arşiv aç** dosyaları listeler ve birini, birkaçını veya tümünü ayıklar. **Arşiv oluştur** yeni bir arşiv oluşturur:

- PAK arşivi için bir manifest gerekir. Bu, her dosya için bir satır içeren bir metin dosyasıdır. **Manifesti kaydet**, var olan bir arşiv için bu dosyayı yazar.
- STAR paketi için seçilen klasörde `metadata.xml` ve `install.txt` bulunmalıdır.

### Hile dönüştürücü

PCSX2'nin PNACH hilelerini Open PS2 Loader'ın RAW kodlarına, RAW kodlarını da PNACH hilelerine dönüştürür. Metni yapıştırın veya bir dosya açın, sonuç hemen görünür.

**Adı oyundan al**, kimliği ve sağlama toplamını bir disk görüntüsünden okur. PCSX2 ve Open PS2 Loader bir hile dosyasını bu adla bulur.

### Hafıza kartları

PS2 hafıza kartlarını okur ve yazar. İki tür kullanabilirsiniz:

| Kart | Nasıl çalışır |
| --- | --- |
| PCSX2 (`.ps2`), PS3 (`.vm2`) ve Open PS2 Loader (`.bin`) görüntü dosyaları | Bu dosyaları açın veya **Yeni görüntü** ile boş bir kart oluşturun |
| Gerçek kartlar | PS3 hafıza kartı adaptörü (CECHZM1) ve 8 MB'lık orijinal bir PS2 kartı gerekir |

Açık bir kartta dosya ve klasör ekleyebilir, bunları ayıklayabilir veya silebilir, klasör oluşturabilir ve kartı biçimlendirebilirsiniz. **Kart > Kartı görüntü olarak kaydet**, gerçek bir kartın güvenlik kopyasını oluşturur. Bir kartı değiştirmeden önce bunu yapın.

**FreeMcBoot 1.94 kur**, FreeMcBoot'u karta kopyalar. İşlem 4 ila 5 dakika sürer. Bu süre içinde adaptörün bağlantısını kesmeyin.

Adaptör, Windows'ta bir aygıt sürücüsü gerektirir. Eksikse sayfa bunu kurmayı önerir. Linux'ta adaptörün kullanılmasına izin veren bir kural gerekir, sayfa kopyalayacağınız satırı gösterir.

Adaptördeki bir PS1 kartı görüntü olarak kaydedilebilir. PS1 kartlarına yazılamaz.

### Diğer araçlar

- **BIN/CUE dönüştürücü** ve **POPS dönüştürücü**: bkz. [PS1](PS1.md#araçlar).
- **CSO dönüştürücü**: bkz. [PSP](PSP.md#cso-dönüştürücü). Open PS2 Loader ZSO dosyalarını okur, CSO dosyalarını okumaz.
- **Disk yazma**: bkz. [Tüm konsollar için araçlar](Tools-for-all-consoles.md#disk-yazma).
