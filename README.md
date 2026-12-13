# FluxTV

تطبيق IPTV حديث لـ iOS (آيفون وآيباد) وApple TV من قاعدة كود واحدة، بواجهة عربية (RTL) وإنجليزية (LTR)، ودعم مخطط له للإيقاف والرجوع في البث المباشر (Timeshift) بنوعيه: أرشيف الخادم والتخزين المحلي المؤقت.

> FluxTV مشغّل فقط: لا يحتوي أي قنوات أو قوائم جاهزة. تضيف أنت قائمة M3U أو حساب Xtream Codes الخاص بك.

## الحالة الحالية: الإصدار 1.0.0 — المراحل الأربع مكتملة

- هيكل المستودع: `Packages/FluxCore` المشتركة، و`Apps/iOS`، و`Apps/tvOS`، وتوليد المشروع بـ XcodeGen من `project.yml`.
- محلل M3U/M3U8 كامل: `tvg-id` و`tvg-name` و`tvg-logo` و`group-title` ووسوم `catchup` و`catchup-days` و`catchup-source` ورابط EPG من `x-tvg-url`.
- عميل Xtream Codes: التحقق، تصنيفات وقنوات البث المباشر والأفلام والمسلسلات، رابط XMLTV، وروابط البث والأرشيف `timeshift`، مع كشف `tv_archive`.
- محلل XMLTV يدعم `.xml` و`.xml.gz` مع برنامج الآن/التالي.
- مكتبة محلية محفوظة: مصادر متعددة، مفضلة، شاهدتها مؤخراً، بحث فوري، وتصنيفات، وبيانات اعتماد Xtream في Keychain.
- صفحة إعداد Apple TV بـ QR: خادم محلي `NWListener` على المنفذ 8080 يستقبل رابط M3U أو رفع ملف `.m3u` أو حساب Xtream من متصفح الآيفون.
- بناء تلقائي لملفي `.ipa` غير موقّعين محلياً وعبر GitHub Actions.

- محرك تشغيل VLCKit 3.7.3 (MobileVLCKit/TVVLCKit عبر CocoaPods) خلف بروتوكول `PlaybackEngine`، مع بديل AVPlayer لبث HLS وPiP عند فشل التشغيل.
- Timeshift مزدوج: أرشيف خادم من Xtream أو قالب catchup-source مع قائمة برامج سابقة من EPG، وTimeshift محلي عبر بروكسي HTTP على 127.0.0.1 وذاكرة دائرية على القرص (15/30/60 دقيقة) للإيقاف والرجوع والتقديم ومؤشر التأخير عن LIVE.
- شاشة مشغّل مشتركة: تنقل سريع بين القنوات، شريط تنقل، مسارات صوت وترجمة، سرعات تشغيل، وشريط الآن/التالي.

- أفلام ومسلسلات Xtream بملصقات ومواسم وحلقات، ودليل برامج الآن/التالي مع شريط تقدم.
- قفل رقابة أبوية برمز PIN (تجزئة مملّحة في Keychain) وقفل تصنيفات كاملة في المنصتين.
- إيماءات iOS: سحب عمودي للسطوع والصوت، نقر مزدوج للتنقل، وزر ملء الشاشة لنسبة العرض.
- أيقونة تطبيق iOS وأصول Apple TV كاملة (أيقونة طبقية وصور Top Shelf).

انظر `docs/ROADMAP.md` لتفاصيل المراحل وقرارات المحرك.

## البناء محلياً (macOS)

المتطلبات: Xcode حديث وHomebrew.

```bash
./scripts/build_ipas.sh
```

ينتج:

- `dist/FluxTV-iOS.ipa`
- `dist/FluxTV-tvOS.ipa`

السكربت يثبّت `xcodegen` و`CocoaPods` إن لم يوجدا، ويولّد `FluxTV.xcodeproj`، ويثبّت VLCKit بـ `pod install`، ويبني Release بدون توقيع (`CODE_SIGNING_ALLOWED=NO`) من `FluxTV.xcworkspace`، ثم يغلّف كل `.app` داخل `Payload/`.

لفتح المشروع في Xcode للتجربة على المحاكي:

```bash
brew install xcodegen cocoapods
xcodegen generate
pod install
open FluxTV.xcworkspace
```

## البناء عبر GitHub Actions

كل دفع إلى `main` أو طلب سحب أو تشغيل يدوي (Actions ثم Build FluxTV IPAs ثم Run workflow) يبني الملفين على `macos-latest` ويرفعهما كـ Artifacts باسمَي `FluxTV-iOS` و`FluxTV-tvOS` لتنزيلهما من صفحة التشغيل. وعند دفع وسم مثل `v0.1.0` تُرفق الملفات تلقائياً بإصدار GitHub Release.

## التثبيت والتوقيع الجانبي

الملفات الناتجة **غير موقّعة**، فلا تُثبّت مباشرة. وقّعها بحسابك عبر أداة تثق بها، مثل AltStore أو SideStore أو Sideloadly أو ESign، أو افتح المشروع في Xcode ووقّعه بفريقك الشخصي. تذكّر أن التوقيع بالحساب المجاني ينتهي عادة بعد 7 أيام ويحتاج تجديداً، وأن نسخة tvOS تحتاج أداة تدعم Apple TV.

## الهوية

- iOS: `com.fluxtv.ios` — الحد الأدنى iOS 17
- tvOS: `com.fluxtv.tvos` — الحد الأدنى tvOS 17
- Swift 5.10+ وSwiftUI وSwift Concurrency
