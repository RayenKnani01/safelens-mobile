import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'i18n_emergency.dart';
import 'i18n_permits.dart';
import 'i18n_phone.dart';
import 'i18n_ppe.dart';
import 'i18n_review.dart';
import 'i18n_weather.dart';

/// Langues de l'interface. Le français est la langue source (les clés de [tr] sont les textes français).
enum AppLang { fr, ar, en }

extension AppLangX on AppLang {
  String get label => switch (this) { AppLang.fr => 'Français', AppLang.ar => 'العربية', AppLang.en => 'English' };
  Locale get locale => Locale(name);
  bool get rtl => this == AppLang.ar;
}

/// Clair, sombre, ou comme le téléphone.
enum AppLook { system, light, dark }

/// Langue choisie (gardée sur le téléphone) et préférences d'ergonomie terrain.
class AppSettings extends ChangeNotifier {
  AppSettings._();

  static final instance = AppSettings._();
  static const _langKey = 'safelens.lang';
  static const _glovesKey = 'safelens.gloves';
  static const _lookKey = 'safelens.look';
  final _storage = const FlutterSecureStorage();

  AppLang _lang = AppLang.fr;
  bool _gloves = false;
  AppLook _look = AppLook.system;

  AppLang get lang => _lang;

  /// Mode gants : boutons et textes plus grands, pour le terrain.
  bool get gloves => _gloves;

  AppLook get look => _look;

  Future<void> load() async {
    try {
      final l = await _storage.read(key: _langKey);
      _lang = AppLang.values.firstWhere((x) => x.name == l, orElse: () => AppLang.fr);
      _gloves = await _storage.read(key: _glovesKey) == '1';
      final k = await _storage.read(key: _lookKey);
      _look = AppLook.values.firstWhere((x) => x.name == k, orElse: () => AppLook.system);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> setLang(AppLang l) async {
    _lang = l;
    notifyListeners();
    try {
      await _storage.write(key: _langKey, value: l.name);
    } catch (_) {}
  }

  Future<void> setGloves(bool on) async {
    _gloves = on;
    notifyListeners();
    try {
      await _storage.write(key: _glovesKey, value: on ? '1' : '0');
    } catch (_) {}
  }

  Future<void> setLook(AppLook l) async {
    _look = l;
    notifyListeners();
    try {
      await _storage.write(key: _lookKey, value: l.name);
    } catch (_) {}
  }

  /// Pour les tests.
  @visibleForTesting
  void reset() {
    _lang = AppLang.fr;
    _gloves = false;
    _look = AppLook.system;
  }
}

/// Traduit un texte français de l'interface ; {0}, {1}… sont remplacés par [args].
String tr(String fr, [List<Object?> args = const []]) {
  final lang = AppSettings.instance.lang;
  var s = lang == AppLang.fr ? fr : (_table[fr]?.$1 == null ? fr : (lang == AppLang.ar ? _table[fr]!.$1 : _table[fr]!.$2));
  for (var i = 0; i < args.length; i++) {
    s = s.replaceAll('{$i}', '${args[i] ?? ''}');
  }
  return s;
}

/// Erreur montrée à l'utilisateur. Une réponse que l'application ne sait pas lire ne lui dirait rien : le détail va dans le journal.
String errorText(Object e) {
  if (e is! Error && e is! FormatException) return '$e';
  debugPrint('Réponse illisible : $e${e is Error ? '\n${e.stackTrace}' : ''}');
  return tr('L’application n’a pas compris la réponse du serveur. Réessayez, ou mettez-la à jour.');
}

/// Traduit une réponse du serveur, toujours en français, dont certaines contiennent un nombre.
String trServer(String message) {
  if (AppSettings.instance.lang == AppLang.fr || _table.containsKey(message)) return tr(message);
  for (final (pattern, key) in _serverPatterns) {
    final m = pattern.firstMatch(message);
    if (m != null) return tr(key, [for (var i = 1; i <= m.groupCount; i++) trServer(m[i]!)]);
  }
  // Plusieurs raisons à la suite : chacune est traduite.
  return message.contains(' ; ') ? message.split(' ; ').map(trServer).join(' ; ') : message;
}

final _serverPatterns = [
  (RegExp(r'^(\d+) personne\(s\) sans réponse'), '{0} personne(s) sans réponse ou en attente d’aide. Expliquez pourquoi vous terminez.'),
  (RegExp(r'^(?:Trop|Connexion bloquée).* (\d+) min'), 'Trop d’essais. Réessayez dans {0} min.'),
  (RegExp(r'^Attendez (\d+) s'), 'Attendez {0} s avant de demander un autre code.'),
  (RegExp(r'^Utilisez votre adresse professionnelle \((.*)\)'), 'Utilisez votre adresse professionnelle ({0}).'),
  (RegExp(r'^Un permis dure (\d+) heures'), 'Un permis dure {0} heures au plus. Pour plus longtemps, demandez-en un par poste.'),
  (RegExp(r'^Une mesure de gaz de moins de (\d+) minutes'), 'Une mesure de gaz de moins de {0} minutes est obligatoire avant de commencer.'),
  (RegExp(r'^Trop tôt : ce permis commence à (.+)\.$'), 'Trop tôt : ce permis commence à {0}.'),
  (RegExp(r'^Travaux incompatibles .* \((.+)\)\. '), 'Travaux incompatibles en même temps sur ce site ({0}). Écrivez comment ils sont coordonnés.'),
  (RegExp(r'^Travaux incompatibles à ce moment .* \((.+)\)\. '), 'Travaux incompatibles en même temps sur ce site ({0}). Écrivez comment ils sont coordonnés.'),
  (RegExp(r'^Stock insuffisant : (.+), il en reste (\d+)\.$'), 'Stock insuffisant : {0}, il en reste {1}.'),
  (RegExp(r'^N° (.+) doit être contrôlé avant d’être remis$'), 'N° {0} doit être contrôlé avant d’être remis'),
  (RegExp(r'^N° (.+) est déjà chez quelqu’un$'), 'N° {0} est déjà chez quelqu’un'),
  (RegExp(r'^Mesure de gaz hors limites : (.+)$'), 'Mesure de gaz hors limites : {0}'),
  (RegExp(r'^oxygène trop bas \(([\d,]+) %, minimum ([\d,]+) %\)$'), 'oxygène trop bas ({0} %, minimum {1} %)'),
  (RegExp(r'^oxygène trop haut \(([\d,]+) %, maximum ([\d,]+) %\)$'), 'oxygène trop haut ({0} %, maximum {1} %)'),
  (RegExp(r'^gaz inflammable \(([\d,]+) % de la LIE, limite ([\d,]+) %\)$'), 'gaz inflammable ({0} % de la LIE, limite {1} %)'),
  (RegExp(r'^H2S \(([\d,]+) ppm, limite ([\d,]+) ppm\)$'), 'H2S ({0} ppm, limite {1} ppm)'),
  (RegExp(r'^monoxyde de carbone \(([\d,]+) ppm, limite ([\d,]+) ppm\)$'), 'monoxyde de carbone ({0} ppm, limite {1} ppm)'),
];

/// Textes français → (arabe, anglais).
const Map<String, (String, String)> _table = {
  ...permitTexts,
  ...weatherTexts,
  ...reviewTexts,
  ...emergencyTexts,
  ...phoneTexts,
  ...ppeTexts,
  'Serveur': ('الخادم', 'Server'),
  'Serveur : {0}': ('الخادم: {0}', 'Server: {0}'),
  'Choisir le serveur': ('اختيار الخادم', 'Choose the server'),
  'L’ordinateur où DerrickSafe est installé.': ('الحاسوب الذي ثُبّت عليه DerrickSafe.', 'The computer where DerrickSafe is installed.'),
  'Chercher sur ce Wi-Fi': ('البحث على شبكة Wi-Fi هذه', 'Search this Wi-Fi'),
  'Recherche…': ('جارٍ البحث…', 'Searching…'),
  'Ou saisissez l’adresse affichée au démarrage du serveur :': ('أو أدخل العنوان الظاهر عند تشغيل الخادم:', 'Or type the address shown when the server starts:'),
  'Adresse du serveur': ('عنوان الخادم', 'Server address'),
  'Adresse incorrecte. Exemple : 192.168.1.20': ('عنوان غير صحيح. مثال: 192.168.1.20', 'Wrong address. Example: 192.168.1.20'),
  'DerrickSafe ne répond pas à cette adresse.': ('لا يستجيب DerrickSafe على هذا العنوان.', 'DerrickSafe does not answer at this address.'),
  'Aucun serveur trouvé. L’ordinateur et le téléphone doivent être sur le même Wi-Fi, et DerrickSafe démarré. Sur iPhone, acceptez l’accès au réseau local, puis réessayez.': (
    'لم يُعثر على خادم. يجب أن يكون الحاسوب والهاتف على نفس شبكة Wi-Fi وأن يكون DerrickSafe مشغّلًا. على iPhone اسمح بالوصول إلى الشبكة المحلية ثم أعد المحاولة.',
    'No server found. The computer and the phone must be on the same Wi-Fi, with DerrickSafe started. On iPhone, allow local network access, then try again.'
  ),
  'OK': ('سليم', 'OK'),
  'Départ de feu repéré': ('رُصد بداية حريق', 'Fire spotted'),
  'Fumée repérée': ('رُصد دخان', 'Smoke spotted'),
  'Déversement repéré': ('رُصد انسكاب', 'Spill spotted'),
  'Agent sans casque': ('عامل بدون خوذة', 'Worker without a helmet'),
  'Agent sans gilet': ('عامل بدون سترة', 'Worker without a vest'),
  'Langue de l’application': ('لغة التطبيق', 'App language'),
  'Mode gants': ('وضع القفازات', 'Gloves mode'),
  'Boutons et textes plus grands, contraste renforcé': ('أزرار ونصوص أكبر وتباين أقوى', 'Bigger buttons and text, stronger contrast'),
  '(rien de compréhensible)': ('(لا شيء مفهوم)', '(nothing intelligible)'),
  'Accueil': ('الرئيسية', 'Home'),
  'Action envoyée pour vérification': ('أُرسل الإجراء للتحقق', 'Action sent for review'),
  'Action réalisée': ('تم الإجراء', 'Action done'),
  'Action validée par le superviseur. Merci !': ('صادق المشرف على الإجراء. شكرًا!', 'The supervisor approved this action. Thank you!'),
  'Actions': ('الإجراءات', 'Actions'),
  'Actions en cours': ('إجراءات جارية', 'Actions in progress'),
  'Administrateur': ('مسؤول النظام', 'Administrator'),
  'Afficher': ('عرض', 'Show'),
  'Ajoutez une photo preuve': ('أضف صورة إثبات', 'Add a proof photo'),
  'Alertes': ('التنبيهات', 'Alerts'),
  'À ouvrir sur le site web, ou dans une version plus récente de DerrickSafe.': ('تُفتح على موقع الويب أو في نسخة أحدث من DerrickSafe.', 'Open this on the website, or in a newer version of DerrickSafe.'),
  'Annuler': ('إلغاء', 'Cancel'),
  'Appuyez pour parler': ('اضغط للتحدث', 'Tap to speak'),
  'Arabe, français ou anglais : la note est transcrite et le rapport est rédigé automatiquement.': ('بالعربية أو الفرنسية أو الإنجليزية: تُفرَّغ الملاحظة ويُكتب التقرير تلقائيًا.', 'Arabic, French or English: the note is transcribed and the report is written for you.'),
  'Arrêter': ('إيقاف', 'Stop'),
  'Assignée par {0}': ('أسندها {0}', 'Assigned by {0}'),
  'Aucun signalement pour l’instant.\nAppuyez sur « + » pour en créer un.': ('لا توجد بلاغات حاليًا.\nاضغط على « + » لإنشاء بلاغ.', 'No reports yet.\nTap « + » to create one.'),
  'Aucun site trouvé': ('لم يُعثر على أي موقع', 'No site found'),
  'Aucune action ne vous est confiée.': ('لا توجد إجراءات مسندة إليك.', 'No action is assigned to you.'),
  'Aucune description.': ('لا يوجد وصف.', 'No description.'),
  'Aucune notification pour l’instant.': ('لا توجد إشعارات حاليًا.', 'No notifications yet.'),
  'Aucun son enregistré. Réessayez.': ('لم يُسجَّل أي صوت. أعد المحاولة.', 'No sound was recorded. Try again.'),
  'Autorisez le micro dans les réglages du téléphone.': ('اسمح باستخدام الميكروفون من إعدادات الهاتف.', 'Allow the microphone in the phone settings.'),
  'Autre': ('أخرى', 'Other'),
  'Bon retour !': ('مرحبًا بعودتك!', 'Welcome back!'),
  'Bonjour,': ('مرحبًا،', 'Hello,'),
  'Brouillon': ('مسودة', 'Draft'),
  'Brouillon sans titre': ('مسودة بلا عنوان', 'Untitled draft'),
  'Brouillons': ('المسودات', 'Drafts'),
  'Bureau': ('مكتب', 'Office'),
  'Casque': ('خوذة', 'Helmet'),
  'Ce compte utilise le back-office web DerrickSafe.': ('يستخدم هذا الحساب واجهة الويب لـ DerrickSafe.', 'This account uses the DerrickSafe web back office.'),
  'Ce mois': ('هذا الشهر', 'This month'),
  'Ce qui a été fait': ('ما تم إنجازه', 'What was done'),
  'Champ': ('حقل', 'Field'),
  'Champ, plateforme, terminal…': ('حقل، منصة، محطة…', 'Field, platform, terminal…'),
  'Chargement…': ('جارٍ التحميل…', 'Loading…'),
  'Chercher un site, un code, une région…': ('ابحث عن موقع أو رمز أو منطقة…', 'Search a site, code or region…'),
  'Choisir ce site': ('اختيار هذا الموقع', 'Choose this site'),
  'Choisir dans la galerie': ('اختيار من المعرض', 'Choose from gallery'),
  'Choisir sur la carte': ('اختيار على الخريطة', 'Choose on the map'),
  'Chute / hauteur': ('سقوط / عمل في المرتفعات', 'Fall / height'),
  'Clôturé': ('مغلق', 'Closed'),
  'Clôturés': ('المغلقة', 'Closed'),
  'Commencer': ('ابدأ', 'Get started'),
  'Connectez-vous pour signaler un danger sur site.': ('سجّل الدخول للإبلاغ عن خطر في الموقع.', 'Sign in to report a hazard on site.'),
  'Connexion chiffrée · DerrickSafe pour ETAP': ('اتصال مشفّر · DerrickSafe لـ ETAP', 'Encrypted connection · DerrickSafe for ETAP'),
  'Connexion…': ('جارٍ تسجيل الدخول…', 'Signing in…'),
  'Corriger': ('تصحيح', 'Fix'),
  'Corriger la description': ('تصحيح الوصف', 'Fix the description'),
  'Critique': ('حرجة', 'Critical'),
  'Date': ('التاريخ', 'Date'),
  'Description': ('الوصف', 'Description'),
  'Direction': ('الإدارة', 'Management'),
  'Du signalement à la clôture, voyez où en est chaque incident, en temps réel.': ('من البلاغ إلى الإغلاق، تابع حالة كل حادث في الوقت الفعلي.', 'From report to closure, see where each incident stands, in real time.'),
  'Décrivez ce que vous voyez, puis appuyez sur stop.': ('صف ما تراه ثم اضغط على إيقاف.', 'Describe what you see, then tap stop.'),
  'Décrivez le danger avec vos mots.': ('صف الخطر بكلماتك.', 'Describe the hazard in your own words.'),
  'Détails': ('التفاصيل', 'Details'),
  'Déversement': ('انسكاب', 'Spill'),
  'E-mail professionnel': ('البريد الإلكتروني المهني', 'Work email'),
  'EPI manquant': ('غياب معدات الوقاية', 'Missing PPE'),
  'Effacer': ('مسح', 'Clear'),
  'En retard': ('متأخر', 'Late'),
  'En vérification': ('قيد التحقق', 'Under review'),
  'English': ('English', 'English'),
  'Enregistrement… {0}': ('جارٍ التسجيل… {0}', 'Recording… {0}'),
  'Enregistrer': ('حفظ', 'Save'),
  'Enregistrés sans réseau : ils partent automatiquement dès que la connexion revient.': ('حُفظت دون شبكة: ستُرسل تلقائيًا عند عودة الاتصال.', 'Saved without network: they are sent automatically when the connection is back.'),
  'Envoi au superviseur…': ('جارٍ الإرسال إلى المشرف…', 'Sending to the supervisor…'),
  'Envoi de la note vocale…': ('جارٍ إرسال الملاحظة الصوتية…', 'Uploading the voice note…'),
  'Envoi des photos…': ('جارٍ إرسال الصور…', 'Uploading photos…'),
  'Envoi…': ('جارٍ الإرسال…', 'Sending…'),
  'Envoyer': ('إرسال', 'Send'),
  'Envoyer au superviseur': ('إرسال إلى المشرف', 'Send to supervisor'),
  'Envoyé': ('مُرسل', 'Sent'),
  'Envoyés': ('المُرسلة', 'Sent'),
  'Erreur {0}': ('خطأ {0}', 'Error {0}'),
  'Ex. : Fuite sur la pompe P-102': ('مثال: تسرب في المضخة P-102', 'E.g. Leak on pump P-102'),
  'Faible': ('منخفضة', 'Low'),
  'Fermer': ('إغلاق', 'Close'),
  'Feu': ('حريق', 'Fire'),
  'Flammes': ('لهب', 'Flames'),
  'Français': ('Français', 'Français'),
  'Fuite': ('تسرب', 'Leak'),
  'Fumée': ('دخان', 'Smoke'),
  'GPS désactivé : activez la localisation': ('نظام تحديد المواقع معطّل: فعّل الموقع', 'GPS off: turn on location'),
  'Gilet': ('سترة', 'Vest'),
  'Gravité': ('الخطورة', 'Severity'),
  'Inspecteur': ('مفتش', 'Inspector'),
  'Inspectez.\nSignalez.\nProtégez.': ('افحص.\nأبلِغ.\nاحمِ.', 'Inspect.\nReport.\nProtect.'),
  'Le superviseur a renvoyé ce rapport.': ('أعاد المشرف هذا التقرير.', 'The supervisor sent this report back.'),
  'Lieu': ('المكان', 'Place'),
  'L’enregistrement n’a pas démarré. Réessayez.': ('لم يبدأ التسجيل. أعد المحاولة.', 'The recording did not start. Try again.'),
  'Ma position': ('موقعي', 'My location'),
  'Masquer': ('إخفاء', 'Hide'),
  'Mes actions': ('إجراءاتي', 'My actions'),
  'Mes signalements': ('بلاغاتي', 'My reports'),
  'Mot de passe': ('كلمة المرور', 'Password'),
  'Moyenne': ('متوسطة', 'Medium'),
  'Note (facultatif)': ('ملاحظة (اختياري)', 'Note (optional)'),
  'Note vocale': ('ملاحظة صوتية', 'Voice note'),
  'Note vocale · {0}': ('ملاحظة صوتية · {0}', 'Voice note · {0}'),
  'Notifications': ('الإشعارات', 'Notifications'),
  'Nouveau signalement': ('بلاغ جديد', 'New report'),
  'Offshore': ('بحري', 'Offshore'),
  'OpenStreetMap contributors': ('OpenStreetMap contributors', 'OpenStreetMap contributors'),
  'Parlez dans\nvotre langue.': ('تحدّث\nبلغتك.', 'Speak in\nyour language.'),
  'Pas de réseau : rapport enregistré sur le téléphone, envoi automatique au retour de la connexion.': ('لا توجد شبكة: حُفظ التقرير على الهاتف وسيُرسل تلقائيًا عند عودة الاتصال.', 'No network: report saved on the phone, sent automatically when the connection is back.'),
  'Passer': ('تخطٍّ', 'Skip'),
  'Personne': ('شخص', 'Person'),
  'Photo': ('صورة', 'Photo'),
  'Photographier le résultat': ('صوّر النتيجة', 'Photograph the result'),
  'Photos': ('الصور', 'Photos'),
  'Position GPS': ('الموقع الجغرافي', 'GPS position'),
  'Position approximative': ('موقع تقريبي', 'Approximate position'),
  'Position indisponible (facultatif)': ('الموقع غير متاح (اختياري)', 'Location unavailable (optional)'),
  'Position non utilisée': ('لم يُستخدم الموقع', 'Location not used'),
  'Position refusée (facultatif)': ('تم رفض الموقع (اختياري)', 'Location denied (optional)'),
  'Prendre une photo': ('التقاط صورة', 'Take a photo'),
  'Presque-accident': ('حادث وشيك', 'Near miss'),
  'Preuve de réalisation': ('إثبات الإنجاز', 'Proof of completion'),
  'Preuve envoyée{0}. En attente de vérification.': ('أُرسل الإثبات{0}. في انتظار التحقق.', 'Proof sent{0}. Waiting for review.'),
  'Profil': ('الملف الشخصي', 'Profile'),
  'Précisions :': ('توضيحات:', 'Details:'),
  'Raffinerie': ('مصفاة', 'Refinery'),
  'Rapport renvoyé au superviseur': ('أُعيد إرسال التقرير إلى المشرف', 'Report sent back to the supervisor'),
  'Rapports non envoyés': ('تقارير غير مُرسلة', 'Unsent reports'),
  'Recherche de la position…': ('جارٍ تحديد الموقع…', 'Finding your location…'),
  'Renvoyer au superviseur': ('إعادة الإرسال إلى المشرف', 'Send back to the supervisor'),
  'Responsable HSE': ('مسؤول الصحة والسلامة والبيئة', 'HSE manager'),
  'Retour': ('رجوع', 'Back'),
  'Rien dans cette catégorie.': ('لا شيء في هذه الفئة.', 'Nothing in this category.'),
  'Réessayer': ('إعادة المحاولة', 'Retry'),
  'Rôle': ('الدور', 'Role'),
  'Saisissez un e-mail valide': ('أدخل بريدًا إلكترونيًا صالحًا', 'Enter a valid email'),
  'Saisissez votre mot de passe': ('أدخل كلمة المرور', 'Enter your password'),
  'Sans casque': ('بدون خوذة', 'No helmet'),
  'Sans gilet': ('بدون سترة', 'No vest'),
  'Se connecter': ('تسجيل الدخول', 'Sign in'),
  'Se déconnecter': ('تسجيل الخروج', 'Sign out'),
  'Serveur injoignable. Vérifiez la connexion et que l\'API est démarrée.': ('تعذّر الوصول إلى الخادم. تحقّق من الاتصال ومن تشغيل الخادم.', 'Server unreachable. Check the connection and that the API is running.'),
  'Site': ('الموقع', 'Site'),
  'Sites pétroliers': ('المواقع النفطية', 'Oil sites'),
  'Suggéré d’après votre position': ('مقترح حسب موقعك', 'Suggested from your location'),
  'Suivant': ('التالي', 'Next'),
  'Suivez chaque\naction.': ('تابع كل\nإجراء.', 'Follow every\naction.'),
  'Suivi': ('المتابعة', 'Follow-up'),
  'Superviseur': ('مشرف', 'Supervisor'),
  'Supprimer la note': ('حذف الملاحظة', 'Delete the note'),
  'Terminal': ('محطة', 'Terminal'),
  'Titre *': ('العنوان *', 'Title *'),
  'Titre obligatoire (au moins 3 caractères)': ('العنوان إلزامي (3 أحرف على الأقل)', 'Title required (at least 3 characters)'),
  'Toujours pas de réseau : nouvel essai automatique.': ('لا توجد شبكة بعد: ستُعاد المحاولة تلقائيًا.', 'Still no network: it will retry automatically.'),
  'Tous': ('الكل', 'All'),
  'Tout est lu': ('تمت قراءة الكل', 'All read'),
  'Tout lire': ('قراءة الكل', 'Mark all read'),
  'Transcription de la note…': ('جارٍ تفريغ الملاحظة…', 'Transcribing the note…'),
  'Transcription en cours… tirez pour actualiser.': ('التفريغ جارٍ… اسحب للتحديث.', 'Transcribing… pull to refresh.'),
  'Transcription impossible.': ('تعذّر التفريغ.', 'Transcription failed.'),
  'Transcription non disponible.': ('التفريغ غير متاح.', 'Transcription not available.'),
  'Type': ('النوع', 'Type'),
  'Usine gaz': ('مصنع غاز', 'Gas plant'),
  'Validé': ('مُعتمد', 'Approved'),
  'Validée': ('مُعتمدة', 'Approved'),
  'Zone, unité, équipement': ('المنطقة، الوحدة، المعدّة', 'Area, unit, equipment'),
  'du plus proche': ('من الأقرب', 'nearest first'),
  'en quelques secondes': ('في ثوانٍ', 'in seconds'),
  'il y a {0} h': ('منذ {0} س', '{0} h ago'),
  'il y a {0} j': ('منذ {0} ي', '{0} d ago'),
  'il y a {0} min': ('منذ {0} د', '{0} min ago'),
  'sur place': ('في الموقع', 'on site'),
  '{0} action{1} à réaliser': ('{0} إجراء للتنفيذ', '{0} action{1} to do'),
  '{0} au total': ('{0} في المجموع', '{0} in total'),
  '{0} envoyé (enregistré hors ligne)': ('أُرسل {0} (محفوظ دون شبكة)', '{0} sent (saved offline)'),
  '{0} envoyé au superviseur': ('أُرسل {0} إلى المشرف', '{0} sent to the supervisor'),
  '{0} km': ('{0} كم', '{0} km'),
  '{0} non lue{1}': ('{0} غير مقروء', '{0} unread'),
  '{0} rapport(s) attendent le réseau. Ils seront envoyés à votre prochaine connexion sur ce téléphone.': ('{0} تقرير بانتظار الشبكة. ستُرسل عند تسجيل دخولك القادم على هذا الهاتف.', '{0} report(s) are waiting for the network. They will be sent at your next sign-in on this phone.'),
  '{0} rapports hors ligne envoyés': ('أُرسل {0} تقارير محفوظة دون شبكة', '{0} offline reports sent'),
  '{0} rapport{1} en attente d’envoi': ('{0} تقرير بانتظار الإرسال', '{0} report{1} waiting to be sent'),
  '{0} sites': ('{0} موقعًا', '{0} sites'),
  '« {0} » refusé : {1}': ('« {0} » مرفوض: {1}', '« {0} » rejected: {1}'),
  'À compléter (absent de la note) : {0}': ('للإكمال (غير موجود في الملاحظة): {0}', 'To complete (not in the note): {0}'),
  'À corriger': ('للتصحيح', 'To fix'),
  'À faire': ('للتنفيذ', 'To do'),
  'À reprendre : {0}': ('للإعادة: {0}', 'To redo: {0}'),
  'Échéance : {0}': ('الموعد النهائي: {0}', 'Due: {0}'),
  'Électrique': ('كهربائي', 'Electrical'),
  'Élevée': ('مرتفعة', 'High'),
  'à l’instant': ('الآن', 'just now'),
  // Sprint 8 : inspections et passations
  'Quelle check-list ?': ('أي قائمة تفتيش؟', 'Which checklist?'),
  '{0} points': ('{0} نقاط', '{0} items'),
  'Inspection sur place': ('تفتيش في الموقع', 'On-site inspection'),
  'Ajoutez une photo pour chaque point non conforme.': ('أضف صورة لكل نقطة غير مطابقة.', 'Add a photo for each non-compliant item.'),
  'Envoi des photos en cours…': ('جارٍ إرسال الصور…', 'Uploading photos…'),
  'Photo de l’écart': ('صورة المخالفة', 'Photo of the issue'),
  'Changer': ('تغيير', 'Change'),
  'Passation de poste': ('تسليم المناوبة', 'Shift handover'),
  'Ma passation': ('تسليمي', 'My handover'),
  'Aucune passation pour l’instant.': ('لا يوجد تسليم حتى الآن.', 'No handover yet.'),
  'Résumé en cours…': ('جارٍ التلخيص…', 'Summarising…'),
  'Échec': ('فشل', 'Failed'),
  'En cours': ('قيد التنفيذ', 'In progress'),
  'Risques': ('المخاطر', 'Risks'),
  '✓ Lu': ('✓ مقروء', '✓ Read'),
  'Accuser réception': ('تأكيد الاستلام', 'Acknowledge'),
  'Ma passation de poste': ('تسليم مناوبتي', 'My shift handover'),
  'Inspections': ('التفتيشات', 'Inspections'),
  'Passation': ('التسليم', 'Handover'),
  'Conforme': ('مطابق', 'Compliant'),
  'Non conforme': ('غير مطابق', 'Non-compliant'),
  'N/A': ('لا ينطبق', 'N/A'),
  'Mes inspections': ('تفتيشاتي', 'My inspections'),
  'Aucune inspection planifiée.': ('لا توجد تفتيشات مبرمجة.', 'No inspection planned.'),
  'échéance {0}': ('الموعد {0}', 'due {0}'),
  'Répondez à tous les points.': ('أجب عن كل النقاط.', 'Answer every item.'),
  'Décrivez chaque point non conforme.': ('صِف كل نقطة غير مطابقة.', 'Describe each non-compliant item.'),
  'Inspection envoyée : tout est conforme': ('أُرسل التفتيش: كل شيء مطابق', 'Inspection sent: all compliant'),
  'Inspection envoyée : {0} incident(s) ouvert(s)': ('أُرسل التفتيش: فُتح {0} حادث', 'Inspection sent: {0} incident(s) opened'),
  'Score {0} % · {1} écart(s)': ('النتيجة {0} % · {1} مخالفة', 'Score {0} % · {1} gap(s)'),
  'Qu’avez-vous constaté ?': ('ماذا لاحظت؟', 'What did you see?'),
  'Remarque générale (facultatif)': ('ملاحظة عامة (اختياري)', 'General remark (optional)'),
  'Envoyer l’inspection': ('إرسال التفتيش', 'Send inspection'),
  // Sites de l'inspecteur
  'vos sites d’abord': ('مواقعك أولاً', 'your sites first'),
  'Mon site': ('موقعي', 'My site'),
  // Refonte visuelle
  'Note vocale transcrite': ('تفريغ الملاحظة الصوتية', 'Voice note transcribed'),
  'Incident clôturé': ('أُغلق الحادث', 'Incident closed'),
  'preuve photo à l’appui': ('مع صورة إثبات', 'with photo evidence'),
  'Ce que l’équipe précédente vous laisse': ('ما تركه لكم الفريق السابق', 'What the previous shift leaves you'),
  '{0} à faire': ('{0} للإنجاز', '{0} to do'),
  'Passation envoyée': ('أُرسل التسليم', 'Handover sent'),
  'Inspection envoyée': ('أُرسل التفتيش', 'Inspection sent'),
  'Tout est conforme': ('كل شيء مطابق', 'All compliant'),
  '{0} incident(s) ouvert(s)': ('فُتح {0} حادث', '{0} incident(s) opened'),
  'Rapport envoyé': ('أُرسل التقرير', 'Report sent'),
  'Enregistré sur le téléphone': ('حُفظ على الهاتف', 'Saved on the phone'),
  // Comptes : connexion par code, demande, invitation, réglages
  'DerrickSafe pour ETAP': ('DerrickSafe لـ ETAP', 'DerrickSafe for ETAP'),
  'Vérification': ('التحقق', 'Verification'),
  'Nouvel appareil : un code a été envoyé à {0}. Il expire dans 10 minutes.': ('جهاز جديد: أُرسل رمز إلى {0}. تنتهي صلاحيته بعد 10 دقائق.', 'New device: a code was sent to {0}. It expires in 10 minutes.'),
  'Ouvrez votre application d’authentification et recopiez le code DerrickSafe.': ('افتح تطبيق المصادقة وانسخ رمز DerrickSafe.', 'Open your authenticator app and copy the DerrickSafe code.'),
  'Saisissez l’un de vos codes de secours. Il ne servira qu’une fois.': ('أدخل أحد رموز الطوارئ. يُستعمل مرة واحدة فقط.', 'Enter one of your recovery codes. It works only once.'),
  'Code à 6 chiffres': ('رمز من 6 أرقام', '6-digit code'),
  'Code de secours': ('رمز الطوارئ', 'Recovery code'),
  'Valider': ('تأكيد', 'Confirm'),
  'Vérification…': ('جارٍ التحقق…', 'Checking…'),
  'Renvoyer le code': ('إعادة إرسال الرمز', 'Resend the code'),
  'Rien reçu ? Regardez les indésirables, ou renvoyez le code dans {0} s.': ('لم يصلك شيء؟ راجع البريد غير المرغوب فيه، أو أعد الإرسال بعد {0} ث.', 'Nothing received? Check your spam folder, or resend the code in {0} s.'),
  'Nouveau code envoyé.': ('أُرسل رمز جديد.', 'New code sent.'),
  'Téléphone perdu ? Utiliser un code de secours': ('فقدت الهاتف؟ استعمل رمز طوارئ', 'Lost your phone? Use a recovery code'),
  'Utiliser l’application d’authentification': ('استعمال تطبيق المصادقة', 'Use the authenticator app'),
  'Retour à la connexion': ('العودة إلى تسجيل الدخول', 'Back to sign in'),
  'Mot de passe oublié ?': ('نسيت كلمة السر؟', 'Forgot your password?'),
  'Demander un compte': ('طلب حساب', 'Request an account'),
  'J’ai reçu une invitation': ('وصلتني دعوة', 'I received an invitation'),
  'Un administrateur valide chaque demande.': ('يراجع المسؤول كل طلب.', 'An administrator approves each request.'),
  'Les demandes de compte sont fermées. Demandez une invitation à un administrateur.': ('طلبات الحسابات مغلقة. اطلب دعوة من المسؤول.', 'Account requests are closed. Ask an administrator for an invitation.'),
  'Nom complet': ('الاسم الكامل', 'Full name'),
  'Saisissez votre nom complet': ('أدخل اسمك الكامل', 'Enter your full name'),
  'Votre fonction': ('وظيفتك', 'Your role'),
  'Message (facultatif)': ('رسالة (اختياري)', 'Message (optional)'),
  'Adresses acceptées : {0}': ('العناوين المقبولة: {0}', 'Accepted addresses: {0}'),
  'Recevoir le code': ('استلام الرمز', 'Get the code'),
  'Vérifiez votre adresse': ('تحقق من عنوانك', 'Check your address'),
  'Un code a été envoyé à {0}. Il expire dans 10 minutes.': ('أُرسل رمز إلى {0}. تنتهي صلاحيته بعد 10 دقائق.', 'A code was sent to {0}. It expires in 10 minutes.'),
  'Corriger mes informations': ('تصحيح معلوماتي', 'Correct my details'),
  'Demande envoyée': ('أُرسل الطلب', 'Request sent'),
  'Un administrateur va la vérifier et choisir vos sites. Vous recevrez un e-mail avec sa réponse.': ('سيراجعه المسؤول ويختار مواقعك. ستصلك إجابته عبر البريد الإلكتروني.', 'An administrator will review it and choose your sites. You will get the answer by e-mail.'),
  'Mot de passe oublié': ('نسيت كلمة السر', 'Forgot password'),
  'Saisissez votre adresse : vous recevrez un code.': ('أدخل عنوانك وسيصلك رمز.', 'Enter your address and you will receive a code.'),
  'Nouveau mot de passe': ('كلمة سر جديدة', 'New password'),
  'Si {0} a un compte actif, un code vient d’y être envoyé.': ('إذا كان لـ {0} حساب نشط، فقد أُرسل إليه رمز الآن.', 'If {0} has an active account, a code was just sent there.'),
  'Changer le mot de passe': ('تغيير كلمة السر', 'Change password'),
  'Changer d’adresse': ('تغيير العنوان', 'Use another address'),
  'Mot de passe changé': ('تغيّرت كلمة السر', 'Password changed'),
  'Connectez-vous avec le nouveau mot de passe.': ('سجّل الدخول بكلمة السر الجديدة.', 'Sign in with the new password.'),
  'Activer mon compte': ('تفعيل حسابي', 'Activate my account'),
  'Recopiez le code de l’invitation et choisissez votre mot de passe.': ('انسخ رمز الدعوة واختر كلمة السر.', 'Copy the invitation code and choose your password.'),
  'Code d’invitation': ('رمز الدعوة', 'Invitation code'),
  'Compte activé': ('فُعّل الحساب', 'Account activated'),
  'Connectez-vous avec votre nouveau mot de passe.': ('سجّل الدخول بكلمة السر التي اخترتها.', 'Sign in with the password you chose.'),
  'Votre rôle utilise le site web DerrickSafe.': ('دورك يستعمل موقع DerrickSafe على الويب.', 'Your role uses the DerrickSafe website.'),
  '8 caractères au moins, avec une lettre et un chiffre': ('8 أحرف على الأقل، مع حرف ورقم', 'At least 8 characters, with a letter and a digit'),
  'Mon compte': ('حسابي', 'My account'),
  'Nom, mot de passe, appareils connectés': ('الاسم وكلمة السر والأجهزة المتصلة', 'Name, password, connected devices'),
  'Adresse e-mail': ('البريد الإلكتروني', 'E-mail address'),
  'Nouvelle adresse e-mail': ('عنوان بريد جديد', 'New e-mail address'),
  'Mot de passe actuel': ('كلمة السر الحالية', 'Current password'),
  'Vos autres appareils seront déconnectés.': ('سيُقطع اتصال أجهزتك الأخرى.', 'Your other devices will be signed out.'),
  'Vos autres appareils ont été déconnectés': ('قُطع اتصال أجهزتك الأخرى', 'Your other devices were signed out'),
  'Adresse changée': ('تغيّر العنوان', 'Address changed'),
  'Application d’authentification': ('تطبيق المصادقة', 'Authenticator app'),
  'Activée': ('مفعّل', 'On'),
  'Désactivée': ('غير مفعّل', 'Off'),
  'Plus sûr que l’e-mail : le code vient de votre téléphone, même sans réseau.': ('أكثر أمانًا من البريد: يأتي الرمز من هاتفك حتى دون شبكة.', 'Safer than e-mail: the code comes from your phone, even offline.'),
  'Le code vient de votre application à chaque nouvel appareil.': ('يأتي الرمز من تطبيقك عند كل جهاز جديد.', 'Each new device asks for a code from your app.'),
  'Activer': ('تفعيل', 'Turn on'),
  'Désactiver': ('إيقاف', 'Turn off'),
  '1. Installez une application gratuite, par exemple Google Authenticator.\n2. Ajoutez DerrickSafe avec le bouton ou la clé.\n3. Saisissez le code affiché.': ('1. ثبّت تطبيقًا مجانيًا مثل Google Authenticator.\n2. أضف DerrickSafe بالزر أو بالمفتاح.\n3. أدخل الرمز الظاهر.', '1. Install a free app, for example Google Authenticator.\n2. Add DerrickSafe with the button or the key.\n3. Enter the code shown.'),
  'Ajouter à mon application': ('إضافة إلى تطبيقي', 'Add to my app'),
  'Aucune application d’authentification trouvée. Installez-en une ou copiez la clé.': ('لم يُعثر على تطبيق مصادقة. ثبّت واحدًا أو انسخ المفتاح.', 'No authenticator app found. Install one or copy the key.'),
  'Copier': ('نسخ', 'Copy'),
  'Copié': ('نُسخ', 'Copied'),
  'Codes de secours': ('رموز الطوارئ', 'Recovery codes'),
  'Notez ces codes maintenant : ils ne seront plus affichés. Chacun remplace une fois le téléphone perdu.': ('دوّن هذه الرموز الآن: لن تظهر مجددًا. كل رمز يعوّض الهاتف المفقود مرة واحدة.', 'Write these codes down now: they will not be shown again. Each one replaces a lost phone once.'),
  'C’est noté': ('دوّنتها', 'I have noted them'),
  'Appareils connectés': ('الأجهزة المتصلة', 'Connected devices'),
  'Cet appareil': ('هذا الجهاز', 'This device'),
  'Vu le {0}': ('آخر ظهور {0}', 'Seen {0}'),
  'Déconnecter': ('قطع الاتصال', 'Sign out'),
  'Déconnecter les autres': ('قطع اتصال البقية', 'Sign out the others'),
  'Déconnecter {0} ?': ('قطع اتصال {0}؟', 'Sign out {0}?'),
  'Il redemandera un code à la prochaine connexion.': ('سيطلب رمزًا عند الدخول القادم.', 'It will ask for a code at the next sign-in.'),
  'Profil enregistré': ('حُفظ الملف الشخصي', 'Profile saved'),
  'Email ou mot de passe incorrect': ('البريد أو كلمة السر غير صحيحة', 'Wrong e-mail or password'),
  'Code incorrect ou expiré': ('الرمز خاطئ أو منتهي الصلاحية', 'Wrong or expired code'),
  'Votre demande attend la validation d’un administrateur.': ('طلبك في انتظار موافقة المسؤول.', 'Your request is waiting for an administrator.'),
  'Votre demande de compte a été refusée.': ('رُفض طلب حسابك.', 'Your account request was declined.'),
  'Compte désactivé': ('الحساب معطّل', 'Account disabled'),
  'Mot de passe actuel incorrect': ('كلمة السر الحالية غير صحيحة', 'Wrong current password'),
  'Choisissez un mot de passe différent de l’actuel.': ('اختر كلمة سر مختلفة عن الحالية.', 'Choose a password different from the current one.'),
  'C’est déjà votre adresse.': ('هذا هو عنوانك الحالي.', 'This is already your address.'),
  'Cet email existe déjà': ('هذا البريد مستعمل', 'This e-mail is already used'),
  'Cette adresse ne peut pas recevoir d’e-mail.': ('لا يمكن لهذا العنوان استقبال الرسائل.', 'This address cannot receive e-mail.'),
  'L’envoi d’e-mails n’est pas configuré. Contactez un administrateur.': ('إرسال البريد غير مُعدّ. اتصل بالمسؤول.', 'E-mail sending is not set up. Contact an administrator.'),
  'L’e-mail n’a pas pu partir. Réessayez dans un instant.': ('تعذّر إرسال البريد. حاول بعد قليل.', 'The e-mail could not be sent. Try again in a moment.'),
  'Les demandes de compte sont fermées. Contactez un administrateur.': ('طلبات الحسابات مغلقة. اتصل بالمسؤول.', 'Account requests are closed. Contact an administrator.'),
  'Trop de codes demandés. Recommencez plus tard.': ('طلبت رموزًا كثيرة. أعد المحاولة لاحقًا.', 'Too many codes requested. Try again later.'),
  'Trop d’essais. Réessayez dans {0} min.': ('محاولات كثيرة. أعد المحاولة بعد {0} دقيقة.', 'Too many tries. Try again in {0} min.'),
  'Attendez {0} s avant de demander un autre code.': ('انتظر {0} ث قبل طلب رمز آخر.', 'Wait {0} s before asking for another code.'),
  'Utilisez votre adresse professionnelle ({0}).': ('استعمل عنوانك المهني ({0}).', 'Use your work address ({0}).'),
};
