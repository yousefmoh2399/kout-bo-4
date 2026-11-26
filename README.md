# كوت بو ٤

لعبة كوت كويتية لأربعة لاعبين في فريقين. تشمل غرفاً خاصة بكود دعوة، وتحديات تفاعلية مبنية على قواعد اللعب، وطاولة تدريب فردي تُفتح من الإعدادات.

## التشغيل المحلي

```bash
flutter pub get
flutter run
flutter analyze
flutter test
```

تحديات الديوانية متاحة بلا اتصال. فعّل **الإعدادات ← أسلوب اللعب ← تدريب مع الكمبيوتر** لفتح الطاولة الفردية. تعمل مؤثرات الطاولة بلا اتصال. يتحكم زر **أصوات الشخصيات** في تسجيلات الرسائل الجاهزة بشكل مستقل عن المؤثرات.

## تسجيل أصوات الشخصيات

جهّز تسجيلات بشرية باللهجة الكويتية بحق استخدام داخل لعبة تجارية. يختار التطبيق التسجيل حسب المقعد والعبارة من جدول `kQuickVoiceIds` في `lib/data/emote.dart`. البورتريهات تقابل المقاعد 0 إلى 3 حسب ترتيب الملفات في `assets/diwaniya/`.

سلّم كل عبارة في ملف MP3 منفصل داخل `assets/sounds/` مثل `player_0_well_played.mp3` لعبارة «كفو والله» لصاحب المقعد الأول. كرر العبارات لكل صوت. تظل العبارة ظاهرة كنص عندما لا تتوفر لها نسخة صوتية. يعمل الزر داخل الطاولة وفي إعدادات الصوت.

## إعداد Supabase واستعادة الخدمة

- اربط Flutter بمفتاح المشروع القابل للنشر عبر `SUPABASE_URL` و`SUPABASE_ANON_KEY`. استخدم `PRIVACY_URL` لرابط سياسة الخصوصية العام.
- تتوفر [سياسة الخصوصية العامة للعبة](https://xuptmbpeumjcksiehkcl.supabase.co/functions/v1/privacy) عبر Supabase. هذا هو الرابط الافتراضي داخل iOS ويمكن إضافته مباشرة في App Store Connect. [الدعم الفني](https://github.com/yousefmoh2399/kout-bo-4/issues)
- لقاعدة جديدة، طبّق `supabase/schema.sql` ثم `supabase/points_and_economy.sql` ثم ملفات `supabase/migrations/` بالترتيب. فعّل تسجيل الدخول المطلوب من إعدادات Auth وانشر دالتي `payments` و`payments-hooks` من `supabase/functions/`. تتطلب `payments` جلسة، وتتحقق `payments-hooks` من إشعارات المزود.
- عند تعطل قاعدة قائمة، استعد النسخة الاحتياطية الرسمية في بيئة اختبار أولاً. افحص سجلات `payments` و`coin_transactions` وأعد تطبيق التغييرات الناقصة قبل توصيل التطبيق. عند انقطاع التحقق اترك المعاملة معلقة وأعد المطابقة من رقمها عند عودة الخدمة. يحسم سجل الدفع وقاعدة البيانات رصيد النقاط.
- يشغّل المضيف منطق الطاولة. يحمل كل مقعد رسائله ويده عبر قناتين خاصتين، ويتحقق الخادم من هوية مرسل الرسائل. عند انقطاع المضيف تنتظر الطاولة عودته. تتطلب الطاولة أربعة لاعبين يستخدمون إصدار القنوات الخاصة نفسه. راجع إعداد **Allow public access** في Realtime عند اكتمال ترقية العملاء القدامى.
- أوقات الغرف المدفوعة محفوظة في قاعدة البيانات. ينفّذ `extend_live_room` تمديد الغرفة وخصم النقاط في معاملة واحدة.

## إعداد الدفع

افتح [أسرار Edge Functions لمشروع game](https://supabase.com/dashboard/project/xuptmbpeumjcksiehkcl/functions/secrets)، وأضف مفتاحاً لكل اسم مطلوب. استخدم بيانات Test أثناء تجربة ماي فاتورة ثم بدّل إلى مفتاح Live عند تفعيل البيع الفعلي. [توثيق أسرار Supabase](https://supabase.com/docs/guides/functions/secrets)

من **App Store Connect → Users and Access → Integrations → In-App Purchase** انسخ Issuer ID وKey ID ونزّل ملف `.p8`، ثم خزّن القيم الثلاث في Supabase. تدار حسابات الاستلام البنكية والتقارير المالية في App Store Connect. [توثيق مفاتيح Apple](https://developer.apple.com/help/app-store-connect/configure-in-app-purchase-settings/generate-keys-for-in-app-purchases)

| الاسم | الاستخدام |
| --- | --- |
| `MYFATOORAH_TOKEN` | API Token من حساب ماي فاتورة في البلد الصحيح |
| `MYFATOORAH_ENV` | `test` للاختبار أو `live` للمعاملات الفعلية |
| `MYFATOORAH_WEBHOOK_SECRET` | مفتاح توقيع Webhook V2. مطلوب لمعالجة الاسترداد |
| `PAYMENT_TEST_USER_IDS` | معرفات UUID لحسابات اللعبة المخصصة لتجربة الدفع، مفصولة بفاصلة. أضف حساب App Review هنا قبل تقديم التطبيق |
| `APPLE_IAP_ISSUER_ID` و`APPLE_IAP_KEY_ID` و`APPLE_IAP_PRIVATE_KEY` | بيانات App Store Server API للاستعلام من Apple عن المعاملة. المفتاح هو محتوى ملف `.p8` |
| `APPLE_SIGN_IN_KEY_ID` و`APPLE_SIGN_IN_PRIVATE_KEY` | بيانات مفتاح **Sign in with Apple** من Apple Developer → Certificates, Identifiers & Profiles → Keys. الصق محتوى ملف `.p8` كاملاً. |
| `APPLE_SIGN_IN_TEAM_ID` | فريق Apple المرتبط بمفتاح تسجيل الدخول. القيمة الافتراضية `9SGAUMPF23`. |

يدفع مستخدم iOS للنقاط عبر StoreKit وتظهر الأسعار بعملة متجره. ينشئ الويب فواتير ماي فاتورة من السيرفر. مسار Android الخارجي موقوف في البناء الافتراضي ويُفعّل فقط لبناء يُوزّع حيث يُسمح بهذا الدفع، عبر `EXTERNAL_ANDROID_CHECKOUT=true`. يحمل سجل `payments` مشتريات المزودين، وتحتفظ كل عملية بمعرّفها لدى الجهة التي حصّلت المبلغ. تحوّل Apple عائدات مشتريات App Store إلى الحساب البنكي المسجّل لديها. تظهر فواتير الدفع التي أنشأتها ماي فاتورة في لوحة ماي فاتورة. [استلام عائدات Apple](https://developer.apple.com/help/app-store-connect/getting-paid/overview-of-receiving-payments)

انشر متجر الويب بشكل مستقل عن شاشة متجر iOS. عند استخدام الرصيد عبر المنصتين، وفّر النقاط نفسها عبر StoreKit داخل iOS وفق البند 3.1.3(b). [قواعد الدفع في App Review](https://developer.apple.com/app-store/review/guidelines/#3.1.3)

لبناء نسخة الويب، شغّل `flutter build web --release` وانشر محتويات `build/web` عبر HTTPS. سجّل الدخول بحساب اختبار مدرج في `PAYMENT_TEST_USER_IDS` وتأكد من تطابق رقم الفاتورة وحالتها بين ماي فاتورة ولوحة الإدارة، ومن إضافة النقاط مرة واحدة.

في App Store Connect اضبط إشعارات App Store Server Notifications V2 إلى `/functions/v1/payments-hooks?type=apple` على رابط مشروع Supabase. في بوابة ماي فاتورة اضبط Webhook V2 إلى `/functions/v1/payments-hooks?type=mf_webhook`. اختبر اكتمال الدفع، وإلغاءه، وعودة الاتصال أثناء التحقق، وإعادة إرسال الإشعار، والاسترداد. حسابات Sandbox المخصصة تستخدم حساب لعبة منفصلاً عن حسابات العملاء. ملفات StoreKit المحلية تصلح لاختبار واجهة الشراء، بينما يستلزم التحقق المالي شراء Apple Sandbox موقّعاً.

## إعادة الإرسال إلى App Review

اربط باقات `Consumable` بإصدار iOS في App Store Connect. راجع تطابق المعرفات مع `ios/Runner/Products.storekit`. أرفق صوراً محدثة تعرض التحديات ومجلس الديوانية والطاولة ومنتجات StoreKit. وفّر حساب مراجعة صالحاً ورابط سياسة الخصوصية العام.

- أنشئ أرشيفاً موقّعاً من آخر نسخة مع `PRIVACY_URL` ثم اختبره على iPhone عبر TestFlight. اختبر الشراء والإلغاء وانقطاع الشبكة والاسترداد والتأكد من إضافة النقاط مرة واحدة فقط. ابدأ غرفة بأربعة حسابات واختبر عودة اللاعب بعد فقدان الاتصال.
- عند حذف الحساب المرتبط بـ **Sign in with Apple** يطلب iOS تفويضاً جديداً، وتستبدل دالة `account-delete` الرمز على الخادم وتطابق هوية Apple قبل إبطال التفويض. أضف مفاتيح `APPLE_SIGN_IN_*` لتفعيل الإبطال التلقائي. في حال عدم توفر تفويض قابل للإبطال، يبقى حذف حساب اللعبة متاحاً ويعرض التطبيق إعدادات Apple للإبطال اليدوي. [متطلبات حذف الحساب](https://developer.apple.com/documentation/technotes/tn3194-handling-account-deletions-and-revoking-tokens-for-sign-in-with-apple)
- عند الرد على ملاحظة 4.3(a)، وضّح ما يستطيع المراجع فعله في تحديات الديوانية وكيف يصل إليها. استخدم صوراً من نفس البناء المرفوع.

نص مقترح لملاحظات المراجعة بعد اجتياز Sandbox

> Digital points on iOS are purchased through Apple In-App Purchase. Use the review account provided above and open the points store from the balance on the home screen. The home screen also includes Diwaniya Challenges, an interactive Kuwaiti Kout rules mode with playable hands and explanations. Private multiplayer rooms support four human players and team seating. Points pay for room access and play time. They have no cash value and cannot be withdrawn.

لبناء ملف الرفع بعد إعداد التوقيع لفريق التطبيق، شغّل `flutter build ipa --release` من مجلد المشروع. البناء الافتراضي `1.0.5+15`. استخدم `--build-number` بقيمة أعلى إذا سبق رفع هذا الرقم. اختر البناء في App Store Connect وأرفق باقات StoreKit والمعلومات المطلوبة. خيار **Automatically release this version** ينشره بعد الموافقة.

## لوحة الإدارة

راجع [إعداد لوحة الإدارة](admin/README.md) لتسجيل حساب مدير وتفعيل التحقق بخطوتين. تعرض اللوحة سجلات StoreKit وماي فاتورة مع مرجع كل مزوّد.

## الهيكل
- `lib/domain/` منطق نقي (أوراق، قوانين، بوتات) • `lib/bloc/` (`GameBloc`, `AuthCubit`, `LobbyCubit`, `GameCodec`)
- `lib/data/` مستودعات Supabase وجلسة اللعب الأونلاين • `lib/ui/` الشاشات • `lib/core/` الثيم والصوت والإعدادات
- `assets/sounds/` مؤثرات مولّدة بـ `tool/gen_sounds.py` (يمكنك استبدالها بملفات أفضل بنفس الأسماء)

## ملاحظة تفسير القوانين
نص القوانين يقول إن نوع الورقة التالية بعد البدء الإجباري بالجيكر "هو الحكم"؛ طُبّق على أنه **نوع اللمة** (`Rules.leadSuit`).
