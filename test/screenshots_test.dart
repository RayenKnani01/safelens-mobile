import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:safelens_mobile/core/api_client.dart';
import 'package:safelens_mobile/core/i18n.dart';
import 'package:safelens_mobile/core/motion.dart';
import 'package:safelens_mobile/core/server_address.dart';
import 'package:safelens_mobile/core/success.dart';
import 'package:safelens_mobile/core/adaptive.dart';
import 'package:safelens_mobile/core/crop_screen.dart';
import 'package:safelens_mobile/core/theme.dart';
import 'package:safelens_mobile/core/token_storage.dart';
import 'package:safelens_mobile/core/ui.dart';
import 'package:safelens_mobile/features/actions/actions_screen.dart';
import 'package:safelens_mobile/features/actions/corrective_action.dart';
import 'package:safelens_mobile/features/auth/account_screen.dart';
import 'package:safelens_mobile/features/auth/auth_controller.dart';
import 'package:safelens_mobile/features/auth/forgot_screen.dart';
import 'package:safelens_mobile/features/auth/login_screen.dart';
import 'package:safelens_mobile/features/auth/onboarding_screen.dart';
import 'package:safelens_mobile/features/auth/register_screen.dart';
import 'package:safelens_mobile/features/auth/server_screen.dart';
import 'package:safelens_mobile/features/auth/user.dart';
import 'package:safelens_mobile/features/emergency/auto_evacuation_screen.dart';
import 'package:safelens_mobile/features/emergency/emergency.dart';
import 'package:safelens_mobile/features/emergency/emergency_screen.dart';
import 'package:safelens_mobile/features/emergency/sos_screen.dart';
import 'package:safelens_mobile/features/handovers/handovers_screen.dart';
import 'package:safelens_mobile/features/home/home_screen.dart';
import 'package:safelens_mobile/features/incidents/incident.dart';
import 'package:safelens_mobile/features/incidents/incident_detail_screen.dart';
import 'package:safelens_mobile/features/incidents/incidents_repository.dart';
import 'package:safelens_mobile/features/incidents/new_incident_screen.dart';
import 'package:safelens_mobile/features/incidents/review.dart';
import 'package:safelens_mobile/features/inspections/inspections_screen.dart';
import 'package:safelens_mobile/features/notifications/app_notification.dart';
import 'package:safelens_mobile/features/notifications/notifications_screen.dart';
import 'package:safelens_mobile/features/notifications/phone_alerts.dart';
import 'package:safelens_mobile/features/offline/offline_screen.dart';
import 'package:safelens_mobile/features/offline/voice_packs.dart';
import 'package:safelens_mobile/features/permits/permit.dart';
import 'package:safelens_mobile/features/permits/permit_detail_screen.dart';
import 'package:safelens_mobile/features/permits/permit_form_screen.dart';
import 'package:safelens_mobile/features/permits/permits_screen.dart';
import 'package:safelens_mobile/features/ppe/ppe.dart';
import 'package:safelens_mobile/features/ppe/ppe_request_screen.dart';
import 'package:safelens_mobile/features/ppe/ppe_screen.dart';
import 'package:safelens_mobile/features/sites/site.dart';
import 'package:safelens_mobile/features/sites/site_board.dart';
import 'package:safelens_mobile/features/sites/site_plan.dart';
import 'package:safelens_mobile/features/sites/site_screen.dart';
import 'package:safelens_mobile/features/weather/weather.dart';
import 'package:safelens_mobile/features/weather/weather_screen.dart';

import 'accounts_test.dart' show FakeApi, goodCode, meJson;
import 'live_updates_test.dart' show DangerApi, dangerJson;
import 'evacuation_alert_test.dart' show EscapeApi, evacuation, exit3;
import 'emergency_test.dart' show EmergencyApi, emergencyJson, here, nowhere, person, personJson;
import 'extensions_test.dart' show FakeHandovers, FakeInspections;
import 'incidents_test.dart' show incidentJson;
import 'outbox_actions_test.dart' show FakeActions, actionJson;
import 'permits_test.dart' show PermitApi, gasJson, hotWork, permitJson;
import 'ppe_test.dart' show PpeApi, bossApi, myPpe, userOf;
import 'review_test.dart' show ReviewApi, doneAction;
import 'site_board_test.dart' show HeardReports, SiteApi, SitePicker;
import 'weather_test.dart' show WeatherApi, WeatherReports, at, episodeJson, hourJson, siteWeatherJson;

/// Captures des écrans sans lancer l'application (rapport de stage, contrôle visuel).
///
///     $env:SCREENSHOTS="C:\...\captures"; flutter test test/screenshots_test.dart
///
/// SCREENSHOT_MODE : android-light (par défaut), android-dark, ios-light ou ios-dark.
/// SCREENSHOT_ONLY : ne garde que les captures dont le nom commence ainsi (ex. 36).
/// Sans la première variable, les captures sont ignorées.
final _out = Platform.environment['SCREENSHOTS'];
final _only = Platform.environment['SCREENSHOT_ONLY'];
final _mode = Platform.environment['SCREENSHOT_MODE'] ?? 'android-light';

class _PhoneApi extends _Api {
  @override
  Future<Map<String, dynamic>> get(String path, {Map<String, dynamic>? query}) async =>
      {'available': true, 'enabled': true, 'topic': 'safelens-3f1c9a7be204d58c6a1e0f42b7d9c853', 'server': 'https://ntfy.sh'};
}

class _OfflineApi extends _Api {
  @override
  Future<Map<String, dynamic>> get(String path) async => {'packs': []};
  @override
  Future<List<dynamic>> getList(String path) async => [];
}

/// Français sur le téléphone, arabe en cours de téléchargement.
class _Packs extends VoicePacks {
  static const fr = VoicePack(id: 'fr-en', languages: ['fr', 'en'], size: 132469191), ar = VoicePack(id: 'ar', languages: ['ar'], size: 173900930);
  @override
  List<VoicePack> get all => const [fr, ar];
  @override
  bool isInstalled(String id) => id == 'fr-en';
  @override
  bool isLoading(String id) => id == 'ar';
  @override
  bool get busy => true;
  @override
  double progress(VoicePack p) => 0.42;
  @override
  Future<void> refresh(ApiClient api) async {}
}

/// Rapport en cours : l'analyse a rempli les champs, il manque le lieu.
class _Filled extends _Reports {
  _Filled() : super(true);

  @override
  Future<Incident> analyze(IncidentDraft d, {void Function(SubmitStep step)? onStep, Duration transcriptWait = Duration.zero, Duration aiWait = Duration.zero, Duration pollEvery = Duration.zero}) async => Incident.fromJson({
        ...incidentJson(status: 'draft'),
        'aiDraft': {
          'status': 'done',
          'proposal': {
            'title': 'Fuite d’huile sous la pompe 3',
            'description': 'De l’huile s’écoule sous la pompe numéro 3 ; le sol est glissant.',
            'type': 'leak',
            'actions': ['Baliser la zone', 'Poser un absorbant'],
            'questions': ['La pompe est-elle à l’arrêt ?'],
          },
          'suggestedSeverity': 'high',
          'missingFields': ['place'],
        },
      });
}

/// Adresse déjà choisie, sinon l'iPhone ouvre d'abord l'écran « Serveur ».
T _at<T extends ApiClient>(T api) => api..dio.options.baseUrl = 'http://192.168.1.20:3000';

AuthController _auth() => AuthController(_at(ApiClient(tokens: TokenStorage())))
  ..user = User.fromJson({'id': 'u', 'fullName': 'Sami Ben Ali', 'email': 'inspecteur@safelens.tn', 'role': 'inspector', 'siteId': null});

/// Sans jeton : le stockage sécurisé n'existe pas dans les tests.
class _Api extends ApiClient {
  _Api() : super(tokens: TokenStorage());

  @override
  Future<Map<String, String>> authHeaders() async => {};
}

class _Reports extends IncidentsRepository {
  _Reports(this.empty) : super(_Api());
  final bool empty;

  @override
  Future<List<Incident>> mine() async => empty
      ? []
      : [
          for (final (i, s) in ['submitted', 'returned', 'closed', 'actions_in_progress'].indexed)
            Incident.fromJson({
              ...incidentJson(status: s),
              'id': 'i$i',
              'title': ['Fuite d’huile au parc à tubes', 'Agent sans casque', 'Câble dénudé', 'Échafaudage instable'][i],
              'severity': ['high', 'critical', 'medium', 'low'][i],
              'occurredAt': DateTime.now().toIso8601String(),
            }),
        ];
}

class _Alerted extends IncidentsRepository {
  _Alerted(super.api);

  @override
  Future<List<Incident>> mine() async => _Reports(false).mine();
}

class _Notifications extends NotificationsRepository {
  _Notifications() : super(ApiClient(tokens: TokenStorage()));

  @override
  Future<({List<AppNotification> items, int unread})> list() async => (
        items: [
          for (var i = 0; i < 5; i++)
            AppNotification.fromJson({
              'id': 'n$i',
              'kind': 'inspection_assigned',
              'title': 'Inspection à faire demain',
              'body': 'Port des EPI · El Borma',
              'targetId': 'i',
              'read': i > 1,
              'createdAt': '2026-12-22T06:00:00.000Z',
            }),
        ],
        unread: 2,
      );
}

/// Page ouverte depuis une autre : bouton de retour compris.
class _Pushed extends StatefulWidget {
  const _Pushed(this.page);
  final Widget page;

  @override
  State<_Pushed> createState() => _PushedState();
}

class _PushedState extends State<_Pushed> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => Navigator.push(context, appRoute<void>((_) => widget.page)));
  }

  @override
  Widget build(BuildContext context) => const Scaffold();
}

class _Wheel extends StatelessWidget {
  const _Wheel();

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: const TopBar(title: 'Nouveau signalement'),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: AppCard(
            child: AppSelect<int>(label: 'Type', value: 1, onChanged: (_) {}, options: const [(value: 0, label: 'Chute', icon: null), (value: 1, label: 'Fuite', icon: null), (value: 2, label: 'Incendie', icon: null), (value: 3, label: 'Électricité', icon: null)]),
          ),
        ),
      );
}

class _Picker extends ImagePicker {
  _Picker(this.path);
  final String? path;

  @override
  Future<XFile?> pickImage({required ImageSource source, double? maxWidth, double? maxHeight, int? imageQuality, CameraDevice preferredCameraDevice = CameraDevice.rear, bool requestFullMetadata = true}) async =>
      path == null ? null : XFile(path!);
}

Future<void> _fonts() async {
  final sans = FontLoader('PlusJakartaSans');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    sans.addFont(rootBundle.load('assets/fonts/PlusJakartaSans-$w.ttf'));
  }
  await sans.load();
  await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  await (FontLoader('packages/cupertino_icons/CupertinoIcons')..addFont(rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf'))).load();
  // San Francisco n'existe que sur les appareils Apple : une police proche du PC la remplace sur les captures.
  final near = [for (final n in ['segoeui', 'seguisb', 'segoeuib']) File('C:/Windows/Fonts/$n.ttf')].where((f) => f.existsSync()).toList();
  for (final family in ['CupertinoSystemText', 'CupertinoSystemDisplay', '.SF Pro Text', '.SF Pro Display', '.AppleSystemUIFont', '.SF UI Text', '.SF UI Display']) {
    final l = FontLoader(family);
    for (final f in near) {
      l.addFont(f.readAsBytes().then((b) => ByteData.sublistView(b)));
    }
    if (near.isNotEmpty) await l.load();
  }
}

void main() {
  final photo = Platform.environment['SCREENSHOT_PHOTO'];

  Future<void> shoot(WidgetTester t, String name, Widget screen, {Future<void> Function()? before, bool settle = true}) async {
    if (_only != null && !RegExp(_only!).hasMatch(name)) return;
    const key = Key('shot');
    await t.pumpWidget(RepaintBoundary(key: key, child: MaterialApp(key: UniqueKey(), debugShowCheckedModeBanner: false, theme: SafeLensTheme.light, themeAnimationDuration: Duration.zero, home: screen)));
    await t.runAsync(() async {
      final c = t.element(find.byType(MaterialApp));
      for (final p in [...Photos.all, 'assets/logo/logo_white.png', 'assets/logo/symbol_white.png']) {
        await precacheImage(AssetImage(p), c);
      }
      if (photo != null) await precacheImage(ResizeImage(FileImage(File(photo)), width: 900), c);
    });
    // Images animées ou non : on laisse passer deux secondes, sans attendre la fin des boucles.
    for (var i = 0; i < (settle ? 20 : 6); i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    if (before != null) await before();
    await t.runAsync(() async {
      final image = await (t.renderObject(find.byKey(key)) as RenderRepaintBoundary).toImage(pixelRatio: 1.5);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_out/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  testWidgets('captures des écrans', skip: _out == null, (t) async {
    AppSettings.instance.reset();
    SafeLensColors.dark = _mode.endsWith('dark');
    if (_mode.startsWith('ios')) debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final iphone = _mode.startsWith('ios'); // iPhone 15 : 393 × 852 points
    t.view
      ..physicalSize = iphone ? const Size(393 * 2.0, 852 * 2.0) : const Size(412 * 2.0, 892 * 2.0)
      ..devicePixelRatio = 2
      ..padding = iphone ? const FakeViewPadding(top: 59 * 2.0, bottom: 34 * 2.0) : const FakeViewPadding(top: 48 * 2.0, bottom: 20 * 2.0);
    addTearDown(t.view.reset);
    await t.runAsync(_fonts);
    // Le micro n'existe pas dans les tests.
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('com.llfbandit.record/messages'), (_) async => null);
    debugDisableShadows = false; // vraies ombres sur les captures

    await shoot(t, '01-accueil-1', OnboardingScreen(key: UniqueKey(), onDone: () {}));
    for (final n in [2, 3]) {
      await shoot(t, '01-accueil-$n', OnboardingScreen(key: UniqueKey(), onDone: () {}), before: () async {
        for (var i = 1; i < n; i++) {
          await t.tap(find.byKey(const Key('onboarding-next')));
          for (var k = 0; k < 14; k++) {
            await t.pump(const Duration(milliseconds: 100));
          }
        }
      });
    }
    await shoot(t, '02-connexion', LoginScreen(auth: _auth()));
    await shoot(t, '32-serveur', ServerScreen(api: FakeApi(), server: ServerAddress()));
    await shoot(t, '03-tableau', HomeScreen(key: UniqueKey(), auth: _auth(), repository: _Reports(false), syncEvery: const Duration(days: 1)));
    await shoot(t, '04-tableau-vide', HomeScreen(key: UniqueKey(), auth: _auth(), repository: _Reports(true), syncEvery: const Duration(days: 1)));
    await shoot(t, '05-profil', HomeScreen(key: UniqueKey(), auth: _auth(), repository: _Reports(true), syncEvery: const Duration(days: 1)),
        before: () async {
      await t.tap(find.text(tr('Profil')).last);
      for (var k = 0; k < 14; k++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    });
    await shoot(t, '06-actions', Scaffold(
        body: ActionsScreen(
            repository: FakeActions([CorrectiveAction.fromJson(actionJson(overdue: true)), CorrectiveAction.fromJson(actionJson(status: 'done'))]))));
    await shoot(t, '07-notifications', Scaffold(body: NotificationsScreen(repository: _Notifications(), onOpen: (_) async {})));
    await shoot(t, '08-inspections', InspectionsScreen(repository: FakeInspections()));
    await shoot(t, '09-passation', HandoversScreen(repository: FakeHandovers()));
    await shoot(t, '10-attente', Scaffold(body: ListView(children: const [SkeletonList()])), settle: false);
    NewIncidentScreen form(IncidentsRepository r) =>
        NewIncidentScreen(key: UniqueKey(), repository: r, locate: false, pollEvery: Duration.zero, detector: () async => null, picker: _Picker(photo));
    await shoot(t, '11-signalement', form(_Reports(true)));
    if (photo != null) {
      await shoot(t, '11-signalement-rempli', form(_Filled()), before: () async {
        await t.tap(find.byKey(const Key('add-photo')));
        for (var k = 0; k < 8; k++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        await t.tap(find.text('Choisir dans la galerie'));
        for (var k = 0; k < 20; k++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        await t.drag(find.byType(Scrollable).first, const Offset(0, -430));
        for (var k = 0; k < 10; k++) {
          await t.pump(const Duration(milliseconds: 100));
        }
      });
    }
    await shoot(t, '33-alertes', PhoneAlertsScreen(api: _PhoneApi()));
    await shoot(t, '34-hors-ligne', OfflineScreen(api: _OfflineApi(), packs: _Packs()));
    final off = _Reports(false);
    off.api.online.value = false;
    await shoot(t, '35-tableau-hors-ligne', HomeScreen(key: UniqueKey(), auth: _auth(), repository: off, syncEvery: const Duration(days: 1)));
    for (final offline in [false, true]) {
      await shoot(t, offline ? '13-hors-ligne' : '12-envoye', Builder(key: UniqueKey(), builder: (c) {
        return Scaffold(body: Center(child: TextButton(onPressed: () => showSuccess(c, title: offline ? 'Enregistré sur le téléphone' : 'Rapport envoyé', subtitle: 'INC-2026-0131 envoyé au superviseur', offline: offline), child: const Text('go'))));
      }), before: () async {
        await t.tap(find.text('go'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 780));
      });
      await t.pumpAndSettle();
    }
    // Comptes
    Future<void> tick([int n = 14]) async {
      for (var k = 0; k < n; k++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    AuthController signedIn() => AuthController(_at(FakeApi()))..user = User.fromJson(meJson);
    await shoot(t, '14-code', LoginScreen(key: UniqueKey(), auth: AuthController(_at(FakeApi()))), before: () async {
      await t.enterText(find.byKey(const Key('email')), 'sami@etap.com.tn');
      await t.enterText(find.byKey(const Key('password')), 'Sami2026');
      await t.tap(find.byKey(const Key('submit')));
      await tick();
      await t.enterText(find.byKey(const Key('code')), '1234');
      await tick(3);
    });
    await shoot(t, '15-demande', RegisterScreen(key: UniqueKey(), account: signedIn().account));
    await shoot(t, '16-oublie', ForgotScreen(key: UniqueKey(), account: signedIn().account, email: 'sami@etap.com.tn'), before: () async {
      await t.tap(find.byKey(const Key('submit')));
      await tick();
    });
    await shoot(t, '17-compte', AccountScreen(key: UniqueKey(), auth: signedIn()));
    await shoot(t, '18-application', TotpScreen(key: UniqueKey(), auth: signedIn()), before: () async {
      await t.enterText(find.byKey(const Key('current')), 'Sami2026');
      await t.tap(find.byKey(const Key('submit')));
      await tick();
    });
    await shoot(t, '19-secours', TotpScreen(key: UniqueKey(), auth: signedIn()), before: () async {
      await t.enterText(find.byKey(const Key('current')), 'Sami2026');
      await t.tap(find.byKey(const Key('submit')));
      await tick();
      await t.enterText(find.byKey(const Key('code')), goodCode);
      await tick();
    });
    // Urgence
    final names = ['Karim Jlassi', 'Leïla Mansour', 'Nizar Haddad', 'Salma Gharbi', 'Youssef Ayari'];
    List<Map<String, dynamic>> crew(String me, List<String> states, {bool lead = false}) => [
          personJson('sami', 'Sami Ben Ali', 'help', position: {'lat': 31.7031, 'lng': 9.2041, 'accuracy': 8}),
          personJson('u', 'Amira Trabelsi', me),
          for (final (i, s) in states.indexed) personJson('p$i', names[i], s, reachable: lead ? i != 1 : null, by: s == 'safe' && i == 2 ? 'Karim Jlassi' : null),
        ];
    EmergencyScreen live(Map<String, dynamic> e, {Role role = Role.inspector}) =>
        EmergencyScreen(key: UniqueKey(), center: EmergencyCenter(EmergencyRepository(EmergencyApi(now: e))), id: 'e1', user: person(role: role), locate: here, showMap: false);
    await shoot(t, '36-sos', SosScreen(key: UniqueKey(), center: EmergencyCenter(EmergencyRepository(EmergencyApi())), user: person(role: Role.supervisor), locate: here, showMap: false));
    final cut = EmergencyApi()..down = true;
    await shoot(t, '37-sos-attente', SosScreen(key: UniqueKey(), center: EmergencyCenter(EmergencyRepository(cut))..pending = PendingSos(uuid: 'x', at: DateTime.now()), user: person(), locate: nowhere, showMap: false));
    await shoot(t, '38-appel', live(emergencyJson(kind: 'gas', message: 'près du bac 3', people: crew('waiting', ['waiting', 'safe', 'waiting', 'away', 'safe']))));
    await shoot(t, '39-appel-responsable', live(emergencyJson(kind: 'gas', message: 'près du bac 3', lead: true, people: crew('safe', ['waiting', 'waiting', 'safe', 'away', 'safe'], lead: true)), role: Role.supervisor), before: () async {
      await t.drag(find.byType(Scrollable).first, const Offset(0, -620));
      await tick();
    });
    await shoot(t, '40-exercice', live(emergencyJson(type: 'evacuation', drill: true, starter: 'k', people: crew('waiting', ['safe', 'safe', 'waiting', 'away', 'safe']).skip(1).toList())));
    await shoot(t, '41-termine', live(emergencyJson(active: false, outcome: 'resolved', completeAfter: 130, comment: 'Vanne fermée, Sami vu à l’infirmerie.', people: crew('safe', ['safe', 'safe', 'safe', 'away', 'safe']))));
    final alert = EmergencyApi(now: emergencyJson(people: crew('safe', ['waiting', 'safe', 'waiting', 'away', 'safe'])));
    await shoot(t, '42-tableau-alerte', HomeScreen(key: UniqueKey(), auth: AuthController(_at(alert))..user = person(), repository: _Alerted(alert), syncEvery: const Duration(days: 1)));

    // Permis de travail
    const bad = 'gaz inflammable (12 % de la LIE, limite 10 %)';
    PermitApi permits(Map<String, dynamic> p) => PermitApi(permit: p, items: [
          permitJson(id: 'a', status: 'requested', type: 'hot_work', title: 'Soudure du support de la ligne 6 pouces', can: ['approve']),
          permitJson(id: 'b', status: 'suspended', title: 'Nettoyage du ballon V-3'),
          permitJson(id: 'c', status: 'active', type: 'height', title: 'Peinture du garde-corps du bac T-101'),
        ]);
    Widget permitScreen(Map<String, dynamic> p) => PermitDetailScreen(key: UniqueKey(), repository: PermitsRepository(permits(p)), permitId: 'p1');
    await shoot(t, '21-permis', PermitsScreen(repository: PermitsRepository(permits(permitJson()))));
    await shoot(t, '22-permis-demande', PermitFormScreen(repository: PermitsRepository(permits(permitJson())), sites: SitesRepository(permits(permitJson())), mySites: const {'s1'}),
        before: () async {
      await t.tap(find.byKey(const Key('type-confined_space')));
      await tick();
    });
    await shoot(t, '23-permis-signer', permitScreen(permitJson(status: 'requested', can: ['approve', 'reject'], conflicts: [hotWork])));
    await shoot(t, '24-permis-gaz', permitScreen(permitJson(status: 'active', can: ['suspend', 'handBack', 'gasTest'], gasReady: true, checked: 'ok', gasTests: [gasJson()])), before: () async {
      await t.drag(find.byType(Scrollable).first, const Offset(0, -160)); // sous le bouton du bas sur un petit écran
      await tick();
      await t.tap(find.text('Nouvelle mesure'));
      await tick();
      await t.enterText(find.byKey(const Key('gas-o2')), '20,9');
      await t.enterText(find.byKey(const Key('gas-lel')), '12');
      await tick(4);
    });
    await t.pumpWidget(const SizedBox()); // ferme le panneau du bas
    final stopped = permitJson(status: 'suspended', can: ['resume', 'gasTest'], checked: 'ok', gasTests: [gasJson(), gasJson(lel: 12, ok: false)], events: [
      {'event': 'suspended', 'at': DateTime.now().toUtc().toIso8601String(), 'by': null, 'comment': 'Mesure de gaz hors limites : $bad'},
    ]);
    await shoot(t, '25-permis-arrete', permitScreen(stopped));
    await shoot(t, '26-permis-depart', permitScreen(permitJson(can: ['start'], gasReady: true, gasTests: [gasJson()])), before: () async {
      await t.tap(find.byKey(const Key('main-start')));
      await tick();
      await t.tap(find.byKey(const Key('done-ppe')));
      await t.tap(find.byKey(const Key('na-marking')));
      await tick(4);
    });
    await t.pumpWidget(const SizedBox());
    // EPI
    await shoot(t, '28-epi', PpeScreen(repository: PpeRepository(PpeApi(mine: myPpe())), user: userOf('inspector')));
    await shoot(t, '29-epi-demande', PpeRequestScreen(repository: PpeRepository(PpeApi()), sites: SitesRepository(PpeApi()), mySites: const {'s1'}), before: () async {
      await t.tap(find.byKey(const Key('item-gloves')));
      await tick();
    });
    await shoot(t, '30-epi-traiter', PpeScreen(key: UniqueKey(), repository: PpeRepository(bossApi()), user: userOf('supervisor'), manage: true));
    await shoot(t, '31-epi-remettre', PpeScreen(key: UniqueKey(), repository: PpeRepository(bossApi()), user: userOf('supervisor'), manage: true), before: () async {
      await t.tap(find.byKey(const Key('give-r1')));
      await tick();
    });
    await t.pumpWidget(const SizedBox());
    // Météo
    final stormy = episodeJson('wind', 2, from: 13, to: 19, effect: 'stop');
    final sky = WeatherApi(sites: [siteWeatherJson(), siteWeatherJson(id: 's2', name: 'Terminal de La Skhira', level: 0), siteWeatherJson(id: 's3', name: 'Champ d’Oued Zar', level: 2)]);
    WeatherScreen weather(WeatherApi api) => WeatherScreen(key: UniqueKey(), repository: WeatherRepository(api), mySites: const {'s1', 's2'});
    await shoot(t, '43-meteo', weather(sky));
    await shoot(t, '44-meteo-demain', weather(sky), before: () async {
      await t.tap(find.byKey(const Key('day-1')));
      await tick();
      await t.drag(find.byType(Scrollable).first, const Offset(0, -420));
      await tick();
    });
    await shoot(t, '45-tableau-meteo', HomeScreen(key: UniqueKey(), auth: AuthController(_at(sky))..user = person(sites: const {'s1', 's3'}), repository: WeatherReports(sky), syncEvery: const Duration(days: 1)));
    final windy = WeatherApi(permit: permitJson(type: 'height', title: 'Peinture du garde-corps du bac T-101', can: ['start', 'reschedule'], weather: [stormy]))
      ..check = {
        'known': true, 'until': null, 'risks': [stormy],
        'better': {'from': at(6, 1).toUtc().toIso8601String(), 'to': at(13, 1).toUtc().toIso8601String(), 'clear': true},
      };
    await shoot(t, '46-permis-vent', PermitDetailScreen(key: UniqueKey(), repository: PermitsRepository(windy), permitId: 'p1'));
    await shoot(t, '47-permis-horaires', PermitDetailScreen(key: UniqueKey(), repository: PermitsRepository(windy), permitId: 'p1'), before: () async {
      await t.tap(find.byKey(const Key('move')));
      await tick();
    });
    await t.pumpWidget(const SizedBox());
    await shoot(t, '48-incident-meteo', IncidentDetailScreen(key: UniqueKey(), repository: WeatherReports(sky, {...incidentJson(), 'weather': hourJson(14, 41.6, heat: 3, gust: 33)}), incidentId: 'i1'));
    // Décisions du superviseur
    final boss = person(role: Role.supervisor);
    IncidentDetailScreen report(ReviewApi api) => IncidentDetailScreen(key: UniqueKey(), repository: IncidentsRepository(_at(api)), incidentId: 'i1');
    final running = ReviewApi(status: 'actions_in_progress', actions: [doneAction(), {...actionJson(overdue: true), 'id': 'a2', 'title': 'Baliser la zone', 'canComplete': false}]);
    await shoot(t, '50-tableau-superviseur', HomeScreen(key: UniqueKey(), auth: AuthController(_at(ReviewApi()))..user = boss, repository: IncidentsRepository(_at(ReviewApi())), syncEvery: const Duration(days: 1)));
    await shoot(t, '51-a-traiter', ReviewScreen(key: UniqueKey(), repository: IncidentsRepository(_at(ReviewApi())), user: boss));
    await shoot(t, '52-valider', report(ReviewApi()));
    await shoot(t, '53-actions', report(running), before: () async {
      await t.drag(find.byType(Scrollable).first, const Offset(0, -420));
      await tick();
    });
    await shoot(t, '54-assigner', report(ReviewApi(status: 'approved')), before: () async {
      await t.tap(find.byKey(const Key('decide-actionsInProgress')));
      await tick();
      await t.tap(find.byKey(const Key('idea-1')));
      await tick(4);
    });
    await t.pumpWidget(const SizedBox());
    await shoot(t, '55-preuve', ActionDetailScreen(key: UniqueKey(), repository: ActionsRepository(_at(ReviewApi())), action: CorrectiveAction.fromJson(doneAction())));
    // Photo de profil : portrait dessiné.
    final portrait = File('test/files/portrait.jpg').readAsBytesSync(), face = File('test/files/portrait-carre.jpg').readAsBytesSync();
    AuthController withPhoto() => _auth()
      ..user = User.fromJson({'id': 'u', 'fullName': 'Sami Ben Ali', 'email': 'inspecteur@safelens.tn', 'role': 'inspector', 'siteId': null, 'photo': '/users/u/photo?v=1'})
      ..photo = face;
    Future<void> decoded() async {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
      await tick();
    }

    await shoot(t, '70-compte-photo', AccountScreen(key: UniqueKey(), auth: withPhoto()), before: decoded);
    await shoot(t, '71-cadrage', CropScreen(key: UniqueKey(), data: portrait, onSave: (_) async {}), before: () async {
      await decoded();
      final f = t.getRect(find.byKey(const Key('crop')));
      final g = await t.startGesture(f.center - const Offset(40, 0)), h = await t.startGesture(f.center + const Offset(40, 0));
      await g.moveBy(const Offset(-14, 0));
      await h.moveBy(const Offset(14, 0));
      await g.up();
      await h.up();
      await tick();
    });
    await shoot(t, '72-accueil-photo', HomeScreen(key: UniqueKey(), auth: withPhoto(), repository: _Reports(false), syncEvery: const Duration(days: 1)), before: decoded);
    await shoot(t, '73-profil-photo', HomeScreen(key: UniqueKey(), auth: withPhoto(), repository: _Reports(false), syncEvery: const Duration(days: 1)), before: () async {
      await t.tap(find.text('Profil'));
      await tick();
      await decoded();
    });
    final sites = SiteApi(emergency: emergencyJson(type: 'evacuation', kind: 'fire'));
    Widget site({Role role = Role.supervisor, Set<String> mine = const {'s1', 's2'}, SiteApi? api}) => SiteScreen(key: UniqueKey(), repository: SiteBoardRepository(api ?? SiteApi()), incidents: _Reports(false), user: person(role: role, sites: mine), onEmergency: (_) {}, onWeather: (_) {}, showMap: false);
    Future<void> down(double y) async {
      await decoded();
      await t.drag(find.byType(Scrollable).first, Offset(0, -y));
      await tick();
      await decoded();
    }

    await shoot(t, '75-site', site(), before: decoded);
    await shoot(t, '76-site-suite', site(), before: () => down(620));
    await shoot(t, '77-site-fin', site(), before: () => down(1500));
    await shoot(t, '78-plan', PlanScreen(key: UniqueKey(), repository: SiteBoardRepository(SiteApi()), siteId: 's1'), before: decoded);
    await shoot(t, '79-plan-zoom', PlanScreen(key: UniqueKey(), repository: SiteBoardRepository(SiteApi()), siteId: 's1', only: MarkerKind.extinguisher), before: () async {
      await decoded();
      final c = t.getCenter(find.byKey(const Key('plan-image')));
      await t.tapAt(c);
      await t.pump(const Duration(milliseconds: 60));
      await t.tapAt(c);
      await tick();
    });
    await shoot(t, '80-urgence-plan', EmergencyScreen(key: UniqueKey(), center: EmergencyCenter(EmergencyRepository(sites)), id: 'e1', user: person(), locate: nowhere, showMap: false), before: decoded);
    Widget escape(Map<String, dynamic> e, {bool plan = true, Role role = Role.inspector, bool alarm = true}) =>
        EmergencyScreen(key: UniqueKey(), center: EmergencyCenter(EmergencyRepository(EscapeApi(now: e, plan: plan))), id: 'e1', preview: Emergency.fromJson(e), user: person(role: role), alarm: alarm, locate: nowhere, showMap: false);
    await shoot(t, '84-evacuation', escape(evacuation(avoid: [exit3], message: 'Fumée au deuxième étage')), before: decoded);
    await shoot(t, '85-evacuation-issue', escape(evacuation(avoid: [exit3])), before: () async {
      await decoded();
      await t.tap(find.byKey(const Key('exit-Escalier 1')));
      await tick();
    });
    await shoot(t, '86-evacuation-exercice', escape(evacuation(drill: true, kind: 'unknown')), before: decoded);
    await shoot(t, '87-evacuation-sans-plan', escape(evacuation(), plan: false), before: decoded);
    Widget danger(Map<String, dynamic> j) => AutoEvacuationScreen(key: UniqueKey(), repository: IncidentsRepository(DangerApi()..report = j), incident: Incident.fromJson(j), showMap: false);
    await shoot(t, '89-danger-compte', danger(dangerJson(site: 'Champ d’El Borma')), settle: false, before: tick);
    await shoot(t, '90-danger-site', danger(dangerJson(status: 'asking', left: 0, site: null, kind: 'gas')), settle: false, before: tick);
    await shoot(t, '91-danger-parti', danger(dangerJson(left: 0, site: 'Champ d’El Borma')), settle: false, before: tick);
    await shoot(t, '92-danger-sans-reseau', Scaffold(key: UniqueKey(), body: const SafeArea(child: Padding(padding: EdgeInsets.all(16), child: SingleChildScrollView(child: OfflineDangerCard())))), settle: false, before: tick);
    await shoot(t, '88-lancer-evacuation', SosScreen(key: UniqueKey(), center: EmergencyCenter(EmergencyRepository(EscapeApi())), user: person(role: Role.supervisor), locate: here, showMap: false), before: () async {
      await tick();
      await t.drag(find.byType(Scrollable).first, const Offset(0, -900));
      await tick();
      await t.tap(find.byKey(const Key('evacuate')));
      await tick();
      await decoded();
      await t.tap(find.byKey(const Key('avoid-2')));
      await tick();
    });
    await t.pumpWidget(const SizedBox());
    await shoot(t, '81-zone-signalement', NewIncidentScreen(key: UniqueKey(), repository: HeardReports(SiteApi()), locate: false, detector: () async => null, picker: SitePicker(), mySites: const {'s1'}), before: () async {
      await t.tap(find.byKey(const Key('add-photo')));
      await tick();
      await t.tap(find.text('Choisir dans la galerie'));
      await tick();
      await down(330);
    });
    await t.pumpWidget(const SizedBox());
    await shoot(t, '82-accueil-site', HomeScreen(key: UniqueKey(), auth: _auth(), repository: _Reports(false), syncEvery: const Duration(days: 1)), before: () => down(260));
    if (iphone) {
      Widget home() => HomeScreen(key: UniqueKey(), auth: _auth(), repository: _Reports(false), syncEvery: const Duration(days: 1));
      await shoot(t, '60-barre-repliee', home(), before: () async {
        await t.drag(find.byType(Scrollable).first, const Offset(0, -330));
        await tick();
      });
      await shoot(t, '61-page', _Pushed(PermitsScreen(repository: PermitsRepository(permits(permitJson())))));
      await shoot(t, '62-page-defilee', _Pushed(permitScreen(stopped)), before: () async {
        await t.drag(find.byType(Scrollable).last, const Offset(0, -260));
        await tick();
      });
      await shoot(t, '63-menu', NewIncidentScreen(key: UniqueKey(), repository: _Reports(false), locate: false, detector: () async => null, picker: _Picker(null)), before: () async {
        await t.tap(find.byKey(const Key('add-photo')));
        await tick();
      });
      await t.pumpWidget(const SizedBox());
      await shoot(t, '64-question', Scaffold(appBar: const TopBar(title: 'Urgence'), body: Builder(builder: (c) => TextButton(onPressed: () => confirmDialog(c, title: 'Fausse alerte ?', text: 'L’alerte s’arrête pour tout le monde.', action: 'Arrêter', danger: true), child: const Text('go')))), before: () async {
        await t.tap(find.text('go'));
        await tick();
      });
      await t.pumpWidget(const SizedBox());
      await shoot(t, '65-roue', const _Wheel(), before: () async {
        await t.tap(find.text('Fuite'));
        await tick();
      });
      await t.pumpWidget(const SizedBox());
    }
    AppSettings.instance.setLang(AppLang.ar).ignore();
    if (iphone) await shoot(t, '66-accueil-ar', Directionality(textDirection: TextDirection.rtl, child: HomeScreen(key: UniqueKey(), auth: _auth(), repository: _Reports(false), syncEvery: const Duration(days: 1))));
    await shoot(t, '74-compte-photo-ar', Directionality(textDirection: TextDirection.rtl, child: AccountScreen(key: UniqueKey(), auth: withPhoto())), before: decoded);
    await shoot(t, '49-meteo-ar', Directionality(textDirection: TextDirection.rtl, child: weather(sky)));
    await shoot(t, '83-site-ar', Directionality(textDirection: TextDirection.rtl, child: site()), before: decoded);
    await shoot(t, '27-permis-ar', Directionality(textDirection: TextDirection.rtl, child: permitScreen(stopped)));
    await shoot(t, '20-demande-ar', Directionality(textDirection: TextDirection.rtl, child: RegisterScreen(key: UniqueKey(), account: signedIn().account)));
    AppSettings.instance.reset();
    await t.pumpWidget(const SizedBox());
    await tick();
    debugDisableShadows = true;
    SafeLensColors.dark = false;
    debugDefaultTargetPlatformOverride = null;
  });
}
