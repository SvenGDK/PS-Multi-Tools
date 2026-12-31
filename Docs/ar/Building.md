<!-- This guide comes from Translations/Guides/ar.po. Change its texts there, see Docs/Translations.md. -->

<div dir="rtl">

# بناء البرنامج

## المتطلبات

- ‏[Microsoft ‎.NET 10 SDK](https://dotnet.microsoft.com/download) أو أحدث
- ‏PowerShell 7.4 أو أحدث، للنص البرمجي الذي ينشئ الإصدارات
- ‏Visual Studio مع حمل العمل Desktop development with C++ (workload)، فقط لبناء `PSMT-Update.exe`
- حزمة Android SDK، فقط لتطبيق Android. يثبّتها [Android Studio](https://developer.android.com/studio). تنزّل عملية البناء المنصة وأدوات البناء التي تحتاج إليها، وتعثر أيضًا على إصدار Java المناسب أو تنزّله
- جهاز Mac مع Xcode 26 أو أحدث، فقط لتطبيق iPhone وiPad

## المشاريع

| المجلد | المحتوى |
| --- | --- |
| `PSMultiTools` | البرنامج: النافذة والسمات والصفحات |
| `PSMultiTools.Core` | تنسيقات الملفات، والاتصال بأجهزة الألعاب، وفحص مجلدات المكتبات، والتنزيلات، والإعدادات. لا يستخدم واجهة المستخدم |
| `PSMultiTools.Updater` | ‏`PSMT-Update.exe` الذي يحدّث الإصدارات السابقة للإصدار 17 على Windows |
| `PSMultiTools.Android` | تطبيق Android، راجع [تطبيق Android](#تطبيق-android) |
| `PSMultiTools.iOS` | تطبيق iPhone وiPad، راجع [تطبيق iOS](#تطبيق-ios) |
| `Libraries/Managed` | المكتبتان LibOrbisPkg وLibProsperoPkg، مبنيتان من شفرتهما المصدرية العامة |
| `Tools`, `Libraries`, `Drivers` | البرامج الخارجية مع مكتباتها وبرامج تشغيلها، مجلد لكل نظام. المجلد `Tools/Common` لكل الأنظمة |
| `Translations` | نصوص البرنامج والأدلة بكل اللغات، راجع [الترجمات](Translations.md) |
| `www` | موقع الويب [psmulti.tools](https://psmulti.tools)، راجع `www/README.md` |
| `Build` | النصوص البرمجية التي تنشئ الإصدارات، وملفات لنظامي macOS وLinux |
| `Build/MacSignature` | يوقّع إصدار macOS. لا يحتاج إلى جهاز Mac |
| `Build/Translations` | يكتب نصوص البرنامج والتطبيقات والأدلة في ملفات المترجمين، ويفحصها، وينشئ الأدلة المترجمة |
| `Build/Website` | يكتب أسماء الأدوات وأوصافها في موقع الويب |
| `Build/Emulators.ps1`, `Build/Emulators.sh` | يجمعان المحاكيات في أرشيفات للإصدار |
| `Build/macOS/Tools` | نص برمجي وتعديلات لبرامج `fwpkg` و`pkg2zip` و`rcomage` على macOS |
| `Installers` | نصوص برمجية تثبّت الحزم اللازمة على Linux وFreeBSD |
| `.github/workflows` | تنشر موقع الويب وتعرض الإصدار الجديد على البرامج المثبّتة، راجع [نشر إصدار](#نشر-إصدار) |

لكل جهاز ألعاب مجلد خاص به في `PSMultiTools/Features`. فيه فئة وحدة (module class) تسجّل المكتبة والأدوات وصفحاتها.
تأتي كل الألوان من `PSMultiTools/Theme/Palettes.axaml`.

## البناء والتشغيل

```
dotnet build
dotnet run --project PSMultiTools
```

تنسخ عملية البناء البرامج الخارجية الخاصة بنظامك إلى مجلد الإخراج. الخيار ‎`-p:CopyTools=false`‎ يتخطى ذلك.

## تطبيق Android

يستخدم التطبيق Kotlin وJetpack Compose. افتح المجلد `PSMultiTools.Android` في Android Studio، أو ابنِ التطبيق من سطر الأوامر وشغّله على جهاز متصل:

```
cd PSMultiTools.Android
./gradlew :app:installDebug
```

| المجلد | المحتوى |
| --- | --- |
| `core` | تنسيقات الملفات، والاتصال بأجهزة الألعاب، والتنزيلات، وإعدادات الأدوات. لا يستخدم Android، لذلك تعمل اختباراته على الكمبيوتر |
| `app` | الصفحات والتخزين والإشعارات وكل شيء آخر يحتاج إلى Android |
| `buildSrc` | يأخذ النصوص والأيقونات والألوان والصور والتراخيص وقائمة التنزيلات من ملفات برنامج الكمبيوتر |

يشترك التطبيق وبرنامج الكمبيوتر في هذه الملفات. تضيف الترجمة أو الأيقونة أو التنزيل الجديد مرة واحدة فقط. يأخذ التطبيق رقم إصداره أيضًا من `Directory.Build.props`.

| الأمر | التأثير |
| --- | --- |
| `./gradlew :core:test` | يشغّل اختبارات تنسيقات الملفات والاتصالات |
| `./gradlew :app:connectedDebugAndroidTest` | يشغّل اختبارات التخزين وقواعد البيانات والصور والصفحات على جهاز متصل. بعد ذلك يزيل Gradle إصدار التصحيح من الجهاز |
| `./gradlew :app:lintRelease` | يبحث عن الأخطاء في التطبيق |
| `./gradlew :app:assembleRelease -PtestSigning` | يبني إصدار النشر بمفتاح اختبار لأجهزتك الخاصة |

اسم إصدار التصحيح هو `com.psmultitools.debug`، لذلك يمكن أن يوجد على الجهاز إلى جانب إصدار النشر `com.psmultitools`.

### مفتاح التوقيع

لا يثبّت Android التحديث إلا إذا كان يحمل توقيع الإصدار المثبّت نفسه. أنشئ مفتاحًا واحدًا لكل الإصدارات واحتفظ بنسخة منه في مكان آمن. من دون هذا المفتاح لن تتمكن من تحديث التطبيق بعد ذلك.

```
keytool -genkeypair -v -keystore psmultitools.jks -alias psmultitools -keyalg RSA -keysize 4096 -validity 10000
```

ضع الملف في `PSMultiTools.Android` وأنشئ `keystore.properties` بجانبه. يتجاهل git الملفين:

```
storeFile=psmultitools.jks
storePassword=...
keyAlias=psmultitools
keyPassword=...
```

## تطبيق iOS

يستخدم تطبيق iPhone وiPad لغة Swift وSwiftUI دون أي حزم من مطورين آخرين. افتح `PSMultiTools.iOS/PSMultiTools.xcodeproj` في Xcode، واختر جهاز محاكاة (simulator) بجانب المخطط (scheme) `PSMultiTools`، واضغط على **Run**.

على جهازك الخاص يحتاج التطبيق إلى توقيعك. يكفي حساب Apple مجاني:

1. سجّل الدخول بحساب Apple الخاص بك في إعدادات Xcode.
2. حدد المشروع، ثم الهدف (target) `PSMultiTools`، ثم **Signing & Capabilities**. اختر فريقك وأدخل معرّف حزمة (bundle identifier) خاصًا بك، مثل `com.example.psmultitools`.
3. وصّل الجهاز، واختره بجانب المخطط، واضغط على **Run**.
4. امنح الثقة لحسابك على الجهاز وفعّل نمط المطور، راجع [التشغيل الأول](Installation.md#التشغيل-الأول).

| المجلد | المحتوى |
| --- | --- |
| `Core` | تنسيقات الملفات، والاتصال بأجهزة الألعاب، والمكتبة، والتنزيلات. لا يستخدم واجهة المستخدم، لذلك تعمل اختباراته الموجودة في `CoreTests` على جهاز Mac |
| `App` | الصفحات والإعدادات والتخزين والعمل في الخلفية وكل شيء آخر يحتاج إلى iOS |
| `UITests` | اختبارات تستخدم التطبيق كما يستخدمه شخص |
| `Scripts` | يأخذ `prepare.sh` النصوص والأيقونات والألوان والصور والتراخيص والبيانات من ملفات برنامج الكمبيوتر. يشغّله Xcode قبل كل عملية بناء |

يشترك التطبيق في هذه الملفات مع برنامج الكمبيوتر وتطبيق Android. يأخذ رقم إصداره أيضًا من `Directory.Build.props`.

| الأمر | التأثير |
| --- | --- |
| ‏`swift test` في `PSMultiTools.iOS` | يشغّل اختبارات تنسيقات الملفات والاتصالات على جهاز Mac. هذا الأمر وحده يحتاج إلى `Package.swift` |
| ‏**Product > Test** في Xcode | يشغّل اختبارات واجهة المستخدم على جهاز المحاكاة أو الجهاز الذي اخترته. المخطط هو `PSMultiTools` |
| `./Build/iOS.sh` | يشغّل اختبارات `Core` وينشئ ملف الإصدار `artifacts/release/PS-Multi-Tools-<version>-ios.ipa` |

ملف الإصدار غير موقّع. يوقّعه المستخدمون بحساب Apple الخاص بهم [عند تثبيته](Installation.md#iphone-وipad).

| خيار `Build/iOS.sh` | التأثير |
| --- | --- |
| `--lists <folder>` | يضيف `ps1ids.txt` و`ps2ids.txt` و`dkeydb.html` من هذا المجلد إلى التطبيق |
| `--output <folder>` | يكتب ملف الإصدار في مجلد آخر |
| `--no-tests` | لا يشغّل الاختبارات |

## إنشاء الإصدارات

```
./Build/Publish.ps1
```

ينشئ النص البرمجي في المجلد `artifacts`:

- مجلدًا لكل نظام يحتوي على البرنامج جاهزًا للتشغيل
- المجلد `packages` مع حزم التحديث، والتطبيقين `AndroidUpdate.apk` و`iOSUpdate.ipa`، وقيم SHA-256 الخاصة بها في `LatestBuild.json`، والملف `PSMT-Update.exe`

يفحص الترجمات أولًا ويتوقف إذا كانت إحداها مفقودة. لتطبيق Android يحتاج إلى [مفتاح التوقيع](#مفتاح-التوقيع). لا يمكن بناء تطبيق iOS إلا على جهاز Mac: شغّل ‎`./Build/iOS.sh`‎ هناك وحدد ملفه بالخيار ‎`-IosPackage`‎.

يحصل إصدار macOS على توقيع دون شهادة. يشمل التوقيع كل الملفات، لذلك يسأل macOS المستخدم بدلًا من وصف البرنامج بأنه تالف. من أجل ذلك يجب ألا يحتوي `Contents/MacOS` إلا على برامج. يوجد كل شيء آخر في `Contents/Resources`، وتُبقيه الروابط في مكانه المعتاد. باستخدام شهادة مطور من Apple يمكنك توقيع `PSMultiTools.app` من جديد وطلب فحصه من Apple. عندها لا يظهر السؤال أبدًا.

| الخيار | التأثير |
| --- | --- |
| `-Targets win-x64` | يبني الأنظمة المذكورة فقط. `android` و`ios` هما التطبيقان |
| `-IosPackage <file>` | ملف ‎`.ipa`‎ الذي أنشأه `Build/iOS.sh` على جهاز Mac. عند تشغيل النص البرمجي على جهاز Mac، يبني التطبيق بنفسه |
| `-DataFolder <folder>` | يضيف ملفات ليست جزءًا من المستودع وينشئ إصدارات كاملة في `artifacts/release`، وعلى macOS بصيغة `PSMultiTools.app`. التطبيقان هما `PS-Multi-Tools-<version>-android.apk` و`PS-Multi-Tools-<version>-ios.ipa` في المجلد نفسه |
| `-PackageAddress <address>` | المجلد على الإنترنت الذي تنزّل منه البرامج المثبّتة الحزم. من دون هذا الخيار تأتي الحزم من المستودع. راجع [نشر إصدار](#نشر-إصدار) |
| `-UpdateRepository` | ينسخ الحزم إلى جذر المستودع، للإصدارات غير المنشورة ضمن GitHub Releases |
| `-Notes "..."` | نص قصير عن الإصدار |

رقم الإصدار موجود في `Directory.Build.props`.

### نشر إصدار

حزم الإصدار 17.1.0 والإصدارات الأحدث موجودة ضمن الإصدار المنشور على GitHub وليست في المستودع، لأن أكثر من 400 MB لكل إصدار كانت ستبقى في سجله.

1. حدد رقم الإصدار في `Directory.Build.props` ونفّذ `dotnet run --project Build/Website`.
2. نفّذ ‎`./Build/iOS.sh --lists <folder>`‎ على جهاز Mac.
3. شغّل النص البرمجي الذي ينشئ الإصدارات مع رابط الإصدار الجديد:

   ```
   ./Build/Publish.ps1 -DataFolder <folder> -IosPackage <file> -PackageAddress https://github.com/SvenGDK/PS-Multi-Tools/releases/download/v17.1.0
   ```

4. أنشئ إصدارًا على GitHub بحالة **مسودة** (draft) وبالوسم `v17.1.0`. ارفع الملفات من `artifacts/release` و`artifacts/packages`. الملفات `FreeBSDUpdate.zip` و`LatestBuild.txt` و`PSMT-Update.exe` مخصّصة فقط للإصدارات السابقة للإصدار 17، ولا مكان لها في هذا الإصدار.
5. انشر الإصدار عندما تكون كل الملفات موجودة.

يصبح التحديث متاحًا بمجرد النشر. تبحث البرامج المثبّتة في `LatestBuild.json` على الفرع `main`. يأخذ سير العمل **Update** هذا الملف من الإصدار المنشور، ويتحقق من وجود كل الحزم بالحجم الصحيح، ويكتبه في `main`. بعد ذلك تعرض كل نسخة من الإصدار 17 الإصدار الجديد. لا تغيّر المسودة (draft) ولا الإصدار التمهيدي (pre-release) أي شيء. يبدأ أيضًا سير العمل **Website**، فتعرض صفحة التنزيل الملفات الجديدة.

تنزّل الإصدارات السابقة للإصدار 17 الملف `PSMT-Update.exe` أو `PSMTUpdate.sh` من المستودع. يثبّت كلاهما الإصدار المذكور في `LatestBuild.json`. أما النسخة الأقدم من هذين الملفين فتستخدم الحزم الموجودة في المستودع. تبقى هذه الحزم عند الإصدار 17.0.0، الذي يعثر بعد ذلك على أحدث إصدار.

### ملفات الإصدارات الكاملة

تحتاج بعض الوظائف إلى ملفات ليست جزءًا من المستودع، لأنها ملك لمطورين آخرين أو لأنها كبيرة جدًا. ضعها في مجلد بيانات وشغّل النص البرمجي مع الخيار ‎`-DataFolder`‎. المجلد الفرعي `Common` لكل الأنظمة، أما `Windows` و`Linux` و`macOS` فكل منها لنظام واحد. في داخلها تكون الملفات في المكان نفسه كما في `Tools`:

| الملف أو المجلد | الوظيفة |
| --- | --- |
| `ps1ids.txt`, `ps2ids.txt` | عناوين ألعاب PS1 وPS2 |
| `libcrypt.txt` | حزم PS Classics لألعاب PS1 الأوروبية |
| `dkeydb.html` | مفاتيح الأقراص لصور PS3، والأسماء من قاعدة بيانات Redump |
| `KRYPTO.KHN`, `KRYPTO(CEX).KHN`, `KRYPTO(All).KHN` | تغليف KELF، ومشاريع PSX |
| `EXECUTE.KELF`, `OPL-Launcher.elf`, `POPSTARTER.KELF` | مشاريع PSX |
| `PS2/FMCB` | تثبيت FreeMcBoot على بطاقة ذاكرة |
| `PS4/emus`, `PS4/ps2-configs`, `PS4/lua_include` | حزم PS Classics |
| `PS4/stage1`, `PS4/stage2`, `PS4/goldhen.bin` | ‏PPPwn |
| `PS5/spoof.elf` | معلومات الجهاز والإجراءات السريعة |
| `NPXS40169`, `NPXS20102` | مثبّت متصفح الويب |

لا يؤثر الملف المفقود إلا على الوظيفة الخاصة به. تذكر الصفحة اسم الملف والمجلد.

يأخذ التطبيقان `ps1ids.txt` و`ps2ids.txt` و`dkeydb.html` من المجلد الفرعي `Common`. لتطبيق iOS حدد هذا المجلد الفرعي بالخيار ‎`--lists`‎ في `Build/iOS.sh`. في التطبيق الذي لا يحتوي على هذه الملفات، يضيف المستخدمون ملفاتهم في الإعدادات.

### المحاكيات

المحاكيات ليست جزءًا من البرنامج. ينزّل هذان النصان البرمجيان أحدث إصداراتها من صفحات مشاريعها، ويتحققان منها، وينشئان أرشيفًا لكل نظام في `artifacts/release`:

```
./Build/Emulators.ps1
./Build/Emulators.sh
```

ينشئ الأول أرشيفات Windows وLinux، وينشئ الثاني أرشيفات macOS ويحتاج إلى جهاز Mac. ارفع الأرشيفات مع الإصدار. يعرضها موقع الويب إذا كانت أسماؤها تحتوي على `Emulators` وتنتهي مثل أسماء ملفات البرنامج، كما في `Emulators-win-x64.zip`.

## عنوان خادم التنزيل

ليست لبعض الملفات القديمة صفحة رسمية. ينزّلها البرنامج من خادم المؤلف. عنوان هذا الخادم ليس جزءًا من الشفرة المصدرية. عند بناء إصدار النشر من البرنامج والتطبيقين، يُقرأ العنوان من `PSMultiTools.Core/Data/mirror.txt`، وهو ملف من سطر واحد يتجاهله git. من دون هذا الملف تعمل كلها، ويمكنك إدخال عنوان في الإعدادات.

</div>
