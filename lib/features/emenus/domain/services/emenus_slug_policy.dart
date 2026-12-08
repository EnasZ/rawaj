/// Validation for public e-menu slugs.
///
/// The hardened backend enforces slug uniqueness **globally across companies**,
/// because a slug becomes the public address of a menu
/// (`https://menu.example.com/<slug>`). The app therefore validates the shape
/// locally, and checks uniqueness across all companies rather than only the
/// current one, so a clash with another tenant is caught before publishing.
class EMenuSlugValidation {
  const EMenuSlugValidation({
    required this.normalized,
    required this.isValid,
    this.code,
    this.messageAr,
    this.messageEn,
  });

  /// The slug after normalisation. Safe to store even when [isValid] is false
  /// (it is then empty or too short).
  final String normalized;
  final bool isValid;
  final String? code;
  final String? messageAr;
  final String? messageEn;
}

abstract final class EMenuSlugPolicy {
  static const int minLength = 3;
  static const int maxLength = 48;

  /// Slugs the public menu host reserves for its own routes and assets.
  static const Set<String> reserved = <String>{
    'api',
    'admin',
    'app',
    'www',
    'static',
    'public',
    'health',
    'assets',
  };

  /// Lowercases, trims, collapses separators, and keeps Latin letters, digits
  /// and Arabic letters (an Arabic menu name is a legitimate slug for an
  /// Egyptian shop; it is percent-encoded in the public URL).
  static String normalize(String input) {
    final lower = input.trim().toLowerCase();
    final replaced = lower
        .replaceAll(RegExp(r'[^a-z0-9\u0600-\u06FF]+'), '-')
        .replaceAll(RegExp(r'-+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
    return replaced;
  }

  static EMenuSlugValidation validate(String input) {
    final slug = normalize(input);
    if (slug.isEmpty) {
      return const EMenuSlugValidation(
        normalized: '',
        isValid: false,
        code: 'ERR_EMENU_REQUIRED_FIELDS',
        messageAr: 'الرابط المختصر مطلوب: استخدمي حروفًا إنجليزية أو أرقامًا.',
        messageEn: 'A menu slug is required: use Latin letters or digits.',
      );
    }
    if (slug.length < minLength) {
      return EMenuSlugValidation(
        normalized: slug,
        isValid: false,
        code: 'ERR_EMENU_SLUG_TOO_SHORT',
        messageAr: 'الرابط المختصر قصير جدًا: $minLength أحرف على الأقل.',
        messageEn: 'The menu slug is too short: at least $minLength characters.',
      );
    }
    if (slug.length > maxLength) {
      return EMenuSlugValidation(
        normalized: slug,
        isValid: false,
        code: 'ERR_EMENU_SLUG_TOO_LONG',
        messageAr: 'الرابط المختصر طويل جدًا: $maxLength حرفًا كحد أقصى.',
        messageEn: 'The menu slug is too long: $maxLength characters maximum.',
      );
    }
    if (reserved.contains(slug)) {
      return EMenuSlugValidation(
        normalized: slug,
        isValid: false,
        code: 'ERR_EMENU_SLUG_RESERVED',
        messageAr: 'الرابط "$slug" محجوز لصفحات النظام. اختاري رابطًا آخر.',
        messageEn: 'The slug "$slug" is reserved. Choose another one.',
      );
    }
    return EMenuSlugValidation(normalized: slug, isValid: true);
  }

  /// Message shown when the slug is already taken by any company on the server.
  static const String takenMessageAr =
      'الرابط المختصر مستخدم بالفعل على الخادم (الروابط فريدة على مستوى كل الشركات). '
      'اختاري رابطًا مختلفًا.';
  static const String takenMessageEn =
      'This menu slug is already taken on the server (slugs are unique across all '
      'companies). Choose a different one.';
}
