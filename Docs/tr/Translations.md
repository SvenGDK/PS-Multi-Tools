<!-- This guide comes from Translations/Guides/tr.po. Change its texts there, see Docs/Translations.md. -->

# Çeviriler

PS Multi Tools 18 dili destekler: Almanca, Arapça, Çince (basitleştirilmiş ve geleneksel), Farsça, Felemenkçe, Fransızca, İngilizce, İspanyolca (İspanya ve Latin Amerika), İtalyanca, Japonca, Korece, Lehçe, Portekizce (Brezilya ve Portekiz), Rusça ve Türkçe.

Program sisteminizin dilinde açılır. Sistemin dili bunlardan biri değilse program İngilizce açılır. Dili [Ayarlar](Settings.md) sayfasında seçersiniz. Rehberler ve [psmulti.tools](https://psmulti.tools) web sitesi aynı dillerde sunulur.

## Çeviri düzeltme

Metinler `Translations` klasöründedir. Her dil için bir dosya vardır, örneğin Almanca için `de.po`. Metinleri GitHub'da veya bu tür dosyalar için bir programla değiştirebilirsiniz, örneğin [Poedit](https://poedit.net) ile.

```
#. {0} = name
#: PSMultiTools/Features/Files/RenameTool.cs
msgid "{0} is saved."
msgstr "{0} ist gespeichert."
```

| Satır | Anlamı |
| --- | --- |
| `#.` | Metnin veya değerlerinin açıklaması |
| `#:` | Kaynak koddaki yeri. Metin birden fazla programda kullanılıyorsa masaüstü programındaki yeri |
| `msgctxt` | Bir sözcüğün hangi anlamının kastedildiğini belirtir |
| `msgid` | İngilizce metin. Bunu değiştirmeyin |
| `msgstr` | Çeviri |

- `{0}`, `{1}` ve benzerleri adların ve sayıların yerini tutar. Hepsi çeviride bulunmalıdır, sıraları önemli değildir.
- `\n` satır sonudur. Yerinde bırakın.
- Sayı içeren metinlerin birden fazla biçimi vardır: `msgstr[0]`, `msgstr[1]` vb. Hangi biçimin hangi sayıya ait olduğu dosyanın başında yazar.
- Programların, dosyaların ve biçimlerin adları olduğu gibi kalır.
- Latin Amerika (`es-419.po`) ve Portekiz (`pt-PT.po`) dosyalarında yalnızca İspanya ve Brezilya'dakilerden farklı olan metinler bulunur.

Boş bir `msgstr` İngilizce metni gösterir. Değişikliklerinizi pull request olarak gönderin veya hatayı bir [issue](https://github.com/SvenGDK/PS-Multi-Tools/issues) ile bildirin.

Web sitesinin metinleri `www/src/texts` klasöründedir.

### Rehberler

Rehberlerin metinleri `Translations/Guides` klasöründedir, örneğin Almanca için `Translations/Guides/de.po`. `Docs/de`, `Docs/es` ve benzeri klasörlerdeki çevrilmiş rehberler bu dosyalardan oluşturulur, bu yüzden o klasörlerde hiçbir şeyi değiştirmeyin.

- `[Settings](Settings.md)` gibi bağlantıların adresi olduğu gibi kalır. Yalnızca köşeli ayraç içindeki sözcükler değişir.
- `**Send packages**`, programın bir düğmesi veya sayfasıdır. Programın sizin dilinizde gösterdiği sözcükleri kullanın.
- Ters tırnaklar arasındaki her şey olduğu gibi kalır, örneğin `param.json`.

## Geliştiriciler için

Kaynak kodda İngilizce metinler bulunur. `T("Open folder")` bir metni, `T($"{name} is saved.")` değer içeren bir metni, `T(count, $"{count} file", $"{count} files")` ise sayı içeren bir metni çevirir. Görünümler `{lang:T 'Open folder'}` kullanır. Birden fazla anlamı olan sözcüklerde bir açıklama yardımcı olur: `T("Free", "space on a drive")`.

Android ve iOS uygulamaları aynı dosyaları kullanır. Metinler bu uygulamaların kaynak kodunda şöyle görünür: `t("Open folder")`, `t("{0} is saved.", name)` ve `t(count, "{0} file", "{0} files", count)`. Çevirmenler, tüm programlarda ortak olan bir metni yalnızca bir kez çevirir, bu yüzden aynı sözcükleri kullanın. iOS'in kendisinin gösterdiği metinler, örneğin bir izin istediğinde, `PSMultiTools.iOS/App/Shell/SystemTexts.swift` dosyasındadır.

Değişikliklerden sonra şunu çalıştırın:

```
dotnet run --project Build/Translations
```

Bu komut yeni metinleri tüm dosyalara yazar, eski metinleri kaldırır ve çevirileri korur. Çevrilmiş rehberleri, Linux uygulama menüsünün metinlerini ve macOS metinlerini de yazar. `-- check` ile yalnızca nelerin eksik olduğunu bildirir. Yayın betiği bu kontrolü çalıştırır ve bir çeviri eksikse durur.

### Dil ekleme

1. Dili, sayılarla ilgili kuralıyla birlikte `PSMultiTools.Core/Languages/Language.cs` dosyasındaki listeye ekleyin. Uygulamalarda aynı liste `Language.kt` ve `Language.swift` dosyalarındadır. Android için dil ayrıca `res/xml/languages.xml` dosyasında, iOS için `Info.plist` dosyasında bulunmalıdır.
2. Yukarıdaki komutu çalıştırın. Komut, yeni dosyaları `Translations` ve `Translations/Guides` klasörlerinde oluşturur.
3. Bu dosyaları çevirin.
4. Farklı harfler kullanan diller için `PSMultiTools/Languages/AppLanguage.cs` dosyasında bir yazı tipi gerekebilir.
5. `dotnet run --project Build/Website` komutunu çalıştırın ve web sitesinin metinlerini ekleyin, bkz. `www/README.md`.
6. Dili `README.md` dosyasındaki listeye ekleyin.
