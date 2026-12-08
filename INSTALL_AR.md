# تركيب أدوات بيانات الجهاز

## 1) فك الضغط داخل مجلد المشروع

فكّي محتوى الملف المضغوط داخل `C:\Users\PC\StudioProjects\rawaj` مع الحفاظ على المجلدات.
الملفات المضافة:

```
lib/features/demo_data/application/device_data_tools_service.dart
lib/features/demo_data/presentation/widgets/device_data_tools_card.dart
assets/demo/rawaj_demo_seed_v1.sql
tools/verify_seed.py
docs/DATA_RESET_AND_SEED.md
```

## 2) سطر واحد في `pubspec.yaml`

تحت `flutter:` ثم `assets:` أضيفي السطر:

```yaml
    - assets/demo/rawaj_demo_seed_v1.sql
```

## 3) سطران في شاشة مدير البيانات

في `lib/features/demo_data/presentation/screens/demo_data_manager_screen.dart`:

أضيفي الاستيراد مع باقي الاستيرادات:

```dart
import 'package:bizflow/features/demo_data/presentation/widgets/device_data_tools_card.dart';
```

وأضيفي السطر التالي داخل `Column` بعد `RawajAppBar` مباشرة (قبل تعليق
`// Safety Isolation Banner`):

```dart
              const DeviceDataToolsCard(),
              const SizedBox(height: BizDesignTokens.spaceLg),
```

## 4) التشغيل

```
flutter pub get
flutter run -d windows
```

افتحي «مدير البيانات التجريبية» من القائمة (`/demo-data-manager`) وستظهر أعلى الشاشة
بطاقة «أدوات بيانات الجهاز» فيها زرّان.

## 5) الترتيب المقترح

1. «مسح كل بيانات الجهاز» (يحتفظ بالترخيص).
2. «تحميل البيانات التجريبية الكبيرة» — يظهر تقرير بالأعداد وفحوص الاتساق.
3. سجّلي الدخول: المستخدم `demo_owner` وكلمة المرور `Rawaj@2026`.

كل التفاصيل في `docs/DATA_RESET_AND_SEED.md`.

## 6) إعادة التحقق بدون تشغيل التطبيق

```
python3 tools/verify_seed.py
```

يطبع عدد الأوامر، ويؤكد أن التحميل قابل للتكرار، وأن فحوص الاتساق سليمة.
