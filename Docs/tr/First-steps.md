<!-- This guide comes from Translations/Guides/tr.po. Change its texts there, see Docs/Translations.md. -->

# İlk adımlar

## Pencere

- **Kenar çubuğu**: Ana sayfa, İşlemler, her konsol için bir öğe, Ayarlar ve Hakkında.
- **Konsol sayfası**: Her konsolda aynı sekmeler bulunur.
  - **Kitaplık**, yedeklerinizi listeler. PSX'te bunun yerine **Projeler** vardır.
  - **Araçlar**, bu konsolun tüm araçlarını amaçlarına göre sıralanmış olarak listeler.
  - **İndirmeler**; homebrew uygulamalarını, payload'ları, firmware dosyalarını ve diğer indirmeleri listeler.
  - **Konsol** sekmesinde konsolun adresi ve onunla iletişim kuran araçlar bulunur.
  - **Rehberler** sekmesinde exploit'lere, web sunucularına ve DNS sunucularına bağlantılar bulunur.
- **Geri**: bir aracın sol üst köşesindeki düğme veya Alt+Sol Ok. Araç, siz programı kapatana kadar değerlerini korur.

Bu sayfa, bilgisayar programını anlatır. Uygulamaların kendi sayfaları var: [Android](Android.md), [iPhone ve iPad](iOS.md).

## Dosya açma

Bir dosyayı veya klasörü pencerede herhangi bir yere bırakın ya da ana sayfada seçin. Program onu içeriğinden tanır ve uygun aracı açar. Birden fazla uygun araç varsa birini siz seçersiniz.

| Dosya | Açtığı araç |
| --- | --- |
| PKG | Paket bilgileri, ayıklayıcı, birleştirici |
| ISO, BIN/CUE, CSO | Disk görüntüsü araçları |
| PARAM.SFO | PARAM.SFO düzenleyici |
| param.json, manifest.json | PS5 düzenleyicileri |
| PBP | PBP araçları |
| RCO | RCO ayıklayıcı |
| ELF, BIN, JAR, JS | Payload gönderici |
| PUP | Firmware ayıklayıcı |
| BPS | BPS yamalayıcı |
| Oyun klasörü | Bu konsolun araçları |

Bir dosyayı programın simgesine de bırakabilir veya programı, argüman olarak bir yol vererek başlatabilirsiniz.

## Arama

Ctrl+K, macOS'te Cmd+K, aramayı açar. Arama; araçları, indirmeleri ve konsolları adlarıyla bulur, örneğin “webman”, “iso” veya “kstuff”. Ok tuşlarıyla seçer, Enter ile açar, Esc ile kapatırsınız.

## Kitaplıklar

1. Bir konsolun sayfasını açın ve **Klasör ekle** düğmesine basın. Program tüm alt klasörleri tarar ve klasörü bir sonraki başlatma için hatırlar.
2. Ayrıntılarını görmek için bir öğe seçin. Büyük düğme en sık kullanılan işlem içindir. Geri kalanları **Diğer işlemler** menüsünde ve sağ tıklama menüsünde bulabilirsiniz.
3. Filtre düğmeleri oyunları, güncellemeleri ve diğer grupları gösterir. Sağ üstteki alan başlığa veya kimliğe göre filtreler.
4. “Klasör ekle” düğmesinin yanındaki düğme, kitaplığın klasörlerini listeler. Orada klasörleri yeniden okuyabilir, kaldırabilir, tüm kapakları resim olarak kaydedebilir veya listeyi tablo olarak kaydedebilirsiniz.

Bunu açıkça belirten bir işlem seçmediğiniz sürece klasörlerinizde hiçbir şey değişmez. Bir klasörü kitaplıktan kaldırmak dosyaları silmez.

Bir yedeğin yanında aynı adı taşıyan kapakları, örneğin `Game.iso` için `Game.jpg`, PS3'te webMAN MOD gösterir. Bu kapakları “Kapakları kaydet” ile oluşturabilirsiniz.

## İşlemler

Her aracın sayfasında ilerleme, günlük ve iptal düğmesi bulunur. **İşlemler** sayfası, bu oturumdaki tüm işlemleri ve indirmeleri listeler. İşlem devam ederken sayfadan çıkabilirsiniz. İşlem bitince bir mesaj size haber verir.

Bir dosya son adını ancak tamamlanınca alır. İptal edilen işlemler geride yarım dosya bırakmaz.

## Klavye

| Windows, Linux, FreeBSD | macOS | İşlem |
| --- | --- | --- |
| Ctrl+K | Cmd+K | Arama |
| Alt+Sol Ok | Cmd+[ | Geri |
| Ctrl+Enter | Cmd+Enter | Aracı başlat |
| Ctrl+S | Cmd+S | Düzenleyicilerde kaydet |
| Delete | Cmd+Backspace | Konsoldaki veya hafıza kartındaki seçili dosyaları sil |
| | Cmd+, | Ayarlar |
| Esc | Esc | Bir iletişim kutusunu veya aramayı kapat |
