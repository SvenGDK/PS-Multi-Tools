<!-- This guide comes from Translations/Guides/tr.po. Change its texts there, see Docs/Translations.md. -->

# PS Vita

## Kitaplık

Uygulama klasörleri (örneğin `PCSB00360`) veya paketler içeren bir klasör ekleyin. Kapaklar kapak deposundan, arka plan ve müzik yedekten gelir.

Büyük düğme, oyunu Vita3K emülatörüyle başlatır. Programı **Emülatörler** sayfasında değiştirebilirsiniz.

## Araçlar

### PS Vita paket ayıklayıcı

Bir paketi pkg2zip programıyla ayıklar. Bir Vita oyununun kullanılabilmesi için zRIF anahtarı gerekir. Anahtarı kendiniz girersiniz, PS Multi Tools anahtar aramaz. PSP oyunları, PS1 oyunları ve temalar içeren paketler için anahtar gerekmez.

### PFS içeriğinin şifresini çöz

Bir oyun klasöründeki korumalı dosyaların şifresini psvpfsparser programıyla çözer. Klasörde `sce_pfs` bulunmalıdır. Oyunun zRIF anahtarını girin. Bu, NoNpDrm ile alınan dökümler için de gerekir. Yalnızca kendi anahtar dosyası (`sealedkey`) olan klasörler bu anahtar olmadan çalışır.

psvpfsparser, dosyalara bağlı bir anahtarı `cma.henkaku.xyz` hizmetinden ister. Hizmet başka kişilere aittir ve çevrimdışı olabilir. Program Windows ve Linux'ta çalışır.

### Kaynak dosyaları (RCO)

RCO dosyalarının resimlerini, seslerini ve metinlerini gösterir ve kaydeder, bkz. [PS5](PS5.md#kaynak-dosyaları-rco).
