import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Langues de l'interface. Le français est la langue source (les clés de [tr] sont les textes français).
enum AppLang { fr, ar, en }

extension AppLangX on AppLang {
  String get label => switch (this) { AppLang.fr => 'Français', AppLang.ar => 'العربية', AppLang.en => 'English' };
  Locale get locale => Locale(name);
  bool get rtl => this == AppLang.ar;
}

/// Langue choisie (gardée sur le téléphone) et préférences d'ergonomie terrain.
class AppSettings extends ChangeNotifier {
  AppSettings._();

  static final instance = AppSettings._();
  static const _langKey = 'safelens.lang';
  static const _glovesKey = 'safelens.gloves';
  final _storage = const FlutterSecureStorage();

  AppLang _lang = AppLang.fr;
  bool _gloves = false;

  AppLang get lang => _lang;

  /// Mode gants : boutons et textes plus grands, pour le terrain.
  bool get gloves => _gloves;

  Future<void> load() async {
    try {
      final l = await _storage.read(key: _langKey);
      _lang = AppLang.values.firstWhere((x) => x.name == l, orElse: () => AppLang.fr);
      _gloves = await _storage.read(key: _glovesKey) == '1';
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

  /// Pour les tests.
  @visibleForTesting
  void reset() {
    _lang = AppLang.fr;
    _gloves = false;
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

/// Textes français → (arabe, anglais).
const Map<String, (String, String)> _table = {
  'OK': ('سليم', 'OK'),
  'Départ de feu repéré': ('رُصد بداية حريق', 'Fire spotted'),
  'Fumée repérée': ('رُصد دخان', 'Smoke spotted'),
  'Déversement repéré': ('رُصد انسكاب', 'Spill spotted'),
  'Agent sans casque': ('عامل بدون خوذة', 'Worker without a helmet'),
  'Agent sans gilet': ('عامل بدون سترة', 'Worker without a vest'),
  'Rien de repéré sur cette photo.': ('لم يُرصد شيء في هذه الصورة.', 'Nothing spotted on this photo.'),
  'Repéré sur le téléphone, sans réseau': ('رُصد على الهاتف دون شبكة', 'Spotted on the phone, no network needed'),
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
  'Actions immédiates suggérées': ('إجراءات فورية مقترحة', 'Suggested immediate actions'),
  'Administrateur': ('مسؤول النظام', 'Administrator'),
  'Afficher': ('عرض', 'Show'),
  'Ajoutez une photo ou une note vocale : l’IA proposera le titre, le type, la gravité et la description.': ('أضف صورة أو ملاحظة صوتية: سيقترح الذكاء الاصطناعي العنوان والنوع والخطورة والوصف.', 'Add a photo or a voice note: the AI will suggest the title, type, severity and description.'),
  'Ajoutez une photo preuve': ('أضف صورة إثبات', 'Add a proof photo'),
  'Alertes': ('التنبيهات', 'Alerts'),
  'Analyse IA': ('تحليل الذكاء الاصطناعي', 'AI analysis'),
  'Analyse impossible : {0}': ('تعذّر التحليل: {0}', 'Analysis failed: {0}'),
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
  'Autorisez le micro dans les réglages du téléphone.': ('اسمح باستخدام الميكروفون من إعدادات الهاتف.', 'Allow the microphone in the phone settings.'),
  'Autre': ('أخرى', 'Other'),
  'Bon retour !': ('مرحبًا بعودتك!', 'Welcome back!'),
  'Bonjour,': ('مرحبًا،', 'Hello,'),
  'Brouillon': ('مسودة', 'Draft'),
  'Brouillon sans titre': ('مسودة بلا عنوان', 'Untitled draft'),
  'Brouillons': ('المسودات', 'Drafts'),
  'Bureau': ('مكتب', 'Office'),
  'Casque': ('خوذة', 'Helmet'),
  'Ce compte utilise le back-office web SafeLens.': ('يستخدم هذا الحساب واجهة الويب لـ SafeLens.', 'This account uses the SafeLens web back office.'),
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
  'Connexion chiffrée · SafeLens pour ETAP': ('اتصال مشفّر · SafeLens لـ ETAP', 'Encrypted connection · SafeLens for ETAP'),
  'Connexion…': ('جارٍ تسجيل الدخول…', 'Signing in…'),
  'Corriger': ('تصحيح', 'Fix'),
  'Corriger la description': ('تصحيح الوصف', 'Fix the description'),
  'Critique': ('حرجة', 'Critical'),
  'Dangers repérés': ('الأخطار المرصودة', 'Hazards found'),
  'Date': ('التاريخ', 'Date'),
  'Description': ('الوصف', 'Description'),
  'Direction': ('الإدارة', 'Management'),
  'Du signalement à la clôture, voyez où en est chaque incident, en temps réel.': ('من البلاغ إلى الإغلاق، تابع حالة كل حادث في الوقت الفعلي.', 'From report to closure, see where each incident stands, in real time.'),
  'Décrivez ce que vous voyez, puis appuyez sur stop.': ('صف ما تراه ثم اضغط على إيقاف.', 'Describe what you see, then tap stop.'),
  'Décrivez le danger avec vos mots.': ('صف الخطر بكلماتك.', 'Describe the hazard in your own words.'),
  'Détails': ('التفاصيل', 'Details'),
  'Détection sur les photos pas encore disponible : proposition basée sur la note vocale.': ('الكشف في الصور غير متاح بعد: الاقتراح مبني على الملاحظة الصوتية.', 'Photo detection not available yet: suggestion based on the voice note.'),
  'Déversement': ('انسكاب', 'Spill'),
  'E-mail professionnel': ('البريد الإلكتروني المهني', 'Work email'),
  'EPI manquant': ('غياب معدات الوقاية', 'Missing PPE'),
  'Effacer': ('مسح', 'Clear'),
  'Elle est transcrite automatiquement.': ('تُفرَّغ تلقائيًا.', 'It is transcribed automatically.'),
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
  'Facultatif : l’IA ou la note vocale la rempliront': ('اختياري: سيملؤه الذكاء الاصطناعي أو الملاحظة الصوتية', 'Optional: the AI or the voice note will fill it'),
  'Faible': ('منخفضة', 'Low'),
  'Fermer': ('إغلاق', 'Close'),
  'Feu': ('حريق', 'Fire'),
  'Fin de l’analyse IA…': ('إنهاء تحليل الذكاء الاصطناعي…', 'Finishing the AI analysis…'),
  'Flammes': ('لهب', 'Flames'),
  'Français': ('Français', 'Français'),
  'Fuite': ('تسرب', 'Leak'),
  'Fumée': ('دخان', 'Smoke'),
  'GPS désactivé : activez la localisation': ('نظام تحديد المواقع معطّل: فعّل الموقع', 'GPS off: turn on location'),
  'Gilet': ('سترة', 'Vest'),
  'Gravité': ('الخطورة', 'Severity'),
  'IA indisponible pour le moment : remplissez le formulaire, il sera envoyé normalement.': ('الذكاء الاصطناعي غير متاح حاليًا: املأ النموذج وسيُرسل بشكل عادي.', 'AI unavailable right now: fill in the form, it will be sent normally.'),
  'Inspecteur': ('مفتش', 'Inspector'),
  'Inspectez.\nSignalez.\nProtégez.': ('افحص.\nأبلِغ.\nاحمِ.', 'Inspect.\nReport.\nProtect.'),
  'Le superviseur a renvoyé ce rapport.': ('أعاد المشرف هذا التقرير.', 'The supervisor sent this report back.'),
  'Les champs marqués « IA » ont été complétés : vérifiez-les et corrigez si besoin.': ('تم ملء الحقول المعلَّمة « IA »: راجعها وصحّحها عند الحاجة.', 'Fields marked « AI » were filled in: check them and fix if needed.'),
  'Lieu': ('المكان', 'Place'),
  'L’IA a complété le rapport : vérifiez les champs marqués « IA », puis envoyez.': ('أكمل الذكاء الاصطناعي التقرير: راجع الحقول المعلَّمة « IA » ثم أرسل.', 'The AI completed the report: check the fields marked « AI », then send.'),
  'L’IA analyse vos photos et votre note…': ('يحلّل الذكاء الاصطناعي صورك وملاحظتك…', 'The AI is analysing your photos and note…'),
  'L’IA va proposer un titre…': ('سيقترح الذكاء الاصطناعي عنوانًا…', 'The AI will suggest a title…'),
  'L’analyse n’a pas abouti : remplissez le formulaire, ou réessayez.': ('لم يكتمل التحليل: املأ النموذج أو أعد المحاولة.', 'The analysis did not finish: fill in the form, or try again.'),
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
  'Pas dans votre note, à compléter : {0}': ('غير مذكور في ملاحظتك، يُرجى الإكمال: {0}', 'Not in your note, to complete: {0}'),
  'Pas de réseau : rapport enregistré sur le téléphone, envoi automatique au retour de la connexion.': ('لا توجد شبكة: حُفظ التقرير على الهاتف وسيُرسل تلقائيًا عند عودة الاتصال.', 'No network: report saved on the phone, sent automatically when the connection is back.'),
  'Pas trouvé dans votre note : à compléter': ('غير موجود في ملاحظتك: يُرجى الإكمال', 'Not found in your note: please complete'),
  'Passer': ('تخطٍّ', 'Skip'),
  'Personne': ('شخص', 'Person'),
  'Photo': ('صورة', 'Photo'),
  'Photo + voix : l’IA rédige pour vous': ('صورة + صوت: الذكاء الاصطناعي يكتب عنك', 'Photo + voice: the AI writes it for you'),
  'Photo + voix, l’IA s’occupe du reste': ('صورة + صوت، والذكاء الاصطناعي يتكفّل بالباقي', 'Photo + voice, the AI does the rest'),
  'Photographier le résultat': ('صوّر النتيجة', 'Photograph the result'),
  'Photos': ('الصور', 'Photos'),
  'Position GPS': ('الموقع الجغرافي', 'GPS position'),
  'Position approximative': ('موقع تقريبي', 'Approximate position'),
  'Position indisponible (facultatif)': ('الموقع غير متاح (اختياري)', 'Location unavailable (optional)'),
  'Position non utilisée': ('لم يُستخدم الموقع', 'Location not used'),
  'Position refusée (facultatif)': ('تم رفض الموقع (اختياري)', 'Location denied (optional)'),
  'Pourquoi cette gravité': ('لماذا هذه الخطورة', 'Why this severity'),
  'Prendre une photo': ('التقاط صورة', 'Take a photo'),
  'Presque-accident': ('حادث وشيك', 'Near miss'),
  'Preuve de réalisation': ('إثبات الإنجاز', 'Proof of completion'),
  'Preuve envoyée{0}. En attente de vérification.': ('أُرسل الإثبات{0}. في انتظار التحقق.', 'Proof sent{0}. Waiting for review.'),
  'Profil': ('الملف الشخصي', 'Profile'),
  'Proposé par l’IA : modifiable': ('مقترح من الذكاء الاصطناعي: قابل للتعديل', 'Suggested by the AI: editable'),
  'Précisions :': ('توضيحات:', 'Details:'),
  'Précisions demandées': ('توضيحات مطلوبة', 'Questions to answer'),
  'Préparation…': ('جارٍ التحضير…', 'Preparing…'),
  'Raffinerie': ('مصفاة', 'Refinery'),
  'Rapport renvoyé au superviseur': ('أُعيد إرسال التقرير إلى المشرف', 'Report sent back to the supervisor'),
  'Rapport rédigé par l’IA': ('تقرير كتبه الذكاء الاصطناعي', 'Report written by the AI'),
  'Rapports non envoyés': ('تقارير غير مُرسلة', 'Unsent reports'),
  'Recherche de la position…': ('جارٍ تحديد الموقع…', 'Finding your location…'),
  'Reconnu dans votre note': ('تم التعرّف عليه في ملاحظتك', 'Recognised in your note'),
  'Renvoyer au superviseur': ('إعادة الإرسال إلى المشرف', 'Send back to the supervisor'),
  'Responsable HSE': ('مسؤول الصحة والسلامة والبيئة', 'HSE manager'),
  'Retour': ('رجوع', 'Back'),
  'Rien dans cette catégorie.': ('لا شيء في هذه الفئة.', 'Nothing in this category.'),
  'Rien à faire pour l’instant 🎉': ('لا شيء للقيام به حاليًا 🎉', 'Nothing to do for now 🎉'),
  'Réessayer': ('إعادة المحاولة', 'Retry'),
  'Rôle': ('الدور', 'Role'),
  'SAFELENS · ETAP': ('SAFELENS · ETAP', 'SAFELENS · ETAP'),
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
  'Une photo, une note vocale : l’IA détecte les dangers et rédige le rapport pour vous.': ('صورة وملاحظة صوتية: يكشف الذكاء الاصطناعي الأخطار ويكتب التقرير عنك.', 'A photo, a voice note: the AI spots hazards and writes the report for you.'),
  'Usine gaz': ('مصنع غاز', 'Gas plant'),
  'Validé': ('مُعتمد', 'Approved'),
  'Validée': ('مُعتمدة', 'Approved'),
  'Vous pouvez continuer à remplir le formulaire.': ('يمكنك متابعة ملء النموذج.', 'You can keep filling in the form.'),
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
  '✦ Proposée par l’IA': ('✦ اقترحها الذكاء الاصطناعي', '✦ Suggested by the AI'),
  // Sprint 8 : inspections et passations
  'Quelle check-list ?': ('أي قائمة تفتيش؟', 'Which checklist?'),
  '{0} points': ('{0} نقاط', '{0} items'),
  'Inspection sur place': ('تفتيش في الموقع', 'On-site inspection'),
  'Ajoutez une photo pour chaque point non conforme.': ('أضف صورة لكل نقطة غير مطابقة.', 'Add a photo for each non-compliant item.'),
  'Envoi des photos en cours…': ('جارٍ إرسال الصور…', 'Uploading photos…'),
  'Photo de l’écart': ('صورة المخالفة', 'Photo of the issue'),
  'Changer': ('تغيير', 'Change'),
  'Repéré sur les photos sans réseau : {0}. À compléter par l’inspecteur.': ('رُصد في الصور دون اتصال: {0}. يُكمله المفتش.', 'Spotted on the photos offline: {0}. To be completed by the inspector.'),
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
  'Dites ce qui est en cours, les risques et ce qui reste à faire. L’IA en fait un résumé pour l’équipe suivante.': ('اذكر ما هو قيد التنفيذ والمخاطر وما تبقى. يلخّصه الذكاء الاصطناعي للفريق التالي.', 'Say what is in progress, the risks and what is left to do. The AI summarises it for the next shift.'),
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
  'L’IA prépare le résumé pour l’équipe suivante.': ('يُعدّ الذكاء الاصطناعي الملخص للفريق التالي.', 'The AI is preparing the summary for the next shift.'),
  'Inspection envoyée': ('أُرسل التفتيش', 'Inspection sent'),
  'Tout est conforme': ('كل شيء مطابق', 'All compliant'),
  '{0} incident(s) ouvert(s)': ('فُتح {0} حادث', '{0} incident(s) opened'),
  'Rapport envoyé': ('أُرسل التقرير', 'Report sent'),
  'Enregistré sur le téléphone': ('حُفظ على الهاتف', 'Saved on the phone'),
};
