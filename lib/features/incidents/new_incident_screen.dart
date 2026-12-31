import 'dart:async';
import 'dart:io';
import '../../core/i18n.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/animate.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';
import '../../core/adaptive.dart';
import '../../core/api_client.dart';
import '../../core/glass.dart';
import '../../core/icons.dart';

import '../../core/success.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../sites/site.dart';
import '../sites/site_picker_screen.dart';
import '../sites/zone_chips.dart';
import 'incident.dart';
import 'incidents_repository.dart';
import 'outbox.dart';
import '../detection/on_device_detector.dart';
import '../detection/suggestions.dart';
import '../emergency/auto_evacuation_screen.dart';
import '../offline/local_report.dart';
import '../offline/local_voice.dart';
import 'widgets/fill_panel.dart';
import 'widgets/voice_recorder.dart';

/// Nouveau signalement. Dès qu'une photo ou une note vocale est ajoutée, l'IA analyse en arrière-plan
/// et complète les champs encore vides ; l'inspecteur garde la main sur tout.
class NewIncidentScreen extends StatefulWidget {
  const NewIncidentScreen({
    super.key,
    required this.repository,
    this.languagePrefs,
    this.sites,
    this.picker,
    this.locate = true,
    this.pollEvery = const Duration(seconds: 2),
    this.outbox,
    this.detector,
    this.voice,
    this.mySites = const {},
  });

  final IncidentsRepository repository;
  final VoiceLanguagePrefs? languagePrefs;
  final SitesRepository? sites;
  final ImagePicker? picker;

  /// false dans les tests (pas de GPS).
  final bool locate;
  final Duration pollEvery;

  /// File d'attente hors ligne : sans réseau, le rapport y est mis de côté.
  final Outbox? outbox;

  /// Détection sur le téléphone (par défaut le modèle TFLite embarqué ; les tests en passent un autre).
  final Future<OnDeviceDetector?> Function()? detector;

  /// Lecture de la note vocale sur le téléphone, sans réseau.
  final LocalVoice? voice;

  /// Sites où l'inspecteur travaille.
  final Set<String> mySites;

  @override
  State<NewIncidentScreen> createState() => _NewIncidentScreenState();
}

class _NewIncidentScreenState extends State<NewIncidentScreen> {
  final _formKey = GlobalKey<FormState>();
  final _draft = IncidentDraft(clientUuid: const Uuid().v4());
  late final ImagePicker _picker = widget.picker ?? ImagePicker();
  late final VoiceLanguagePrefs _languagePrefs = widget.languagePrefs ?? VoiceLanguagePrefs();
  late final SitesRepository _sites = widget.sites ?? SitesRepository(widget.repository.api);

  /// Site choisi ; [_siteSuggested] = proposé d'après le GPS, pas encore confirmé.
  Site? _site;
  bool _siteSuggested = false;

  /// Zone du site choisi, si l'administrateur en a créé.
  String? _zone;

  /// Champs que l'inspecteur a modifiés lui-même après la proposition de l'IA.
  final Set<String> _touched = {};

  static Map<String, String> get _fieldLabels => {
    'type': tr('Type'),
    'severity': tr('Gravité'),
    'place': tr('Lieu'),
    'description': tr('Description'),
    'site': tr('Site'),
  };

  final _title = TextEditingController();
  final _place = TextEditingController();
  final _description = TextEditingController();
  IncidentType? _type;
  Severity? _severity;

  /// Dangers vus sur chaque photo par le téléphone (sans réseau).
  final Map<String, DeviceResult> _device = {};

  /// Valeurs posées par l'IA, par champ. Un champ reste suivi tant que sa valeur n'a pas été modifiée.
  final Map<String, Object> _ai = {};
  AiDraft? _aiDraft;
  final Map<String, TextEditingController> _answers = {};

  late final LocalVoice _voice = widget.voice ?? LocalVoice.instance;
  late final _online = widget.repository.api.online;

  /// Le rapport a été rempli par le téléphone : le serveur le complétera s'il redevient joignable.
  bool _filledHere = false;

  /// Feu, fumée ou gaz reconnus sans réseau : l'évacuation ne peut pas partir d'ici.
  bool _dangerHere = false;
  String? _offlineHint;

  bool _analyzing = false;
  bool _analysisAgain = false;
  Future<void>? _analysisJob;
  String? _aiError;

  String _gps = tr('Recherche de la position…');
  bool _sending = false;
  SubmitStep? _sendStep;
  String? _error;

  static const _maxPhotos = 6;

  @override
  void initState() {
    super.initState();
    for (final c in [_title, _description, _place]) {
      c.addListener(() => setState(() {})); // met à jour les champs à compléter
    }
    _online.addListener(_onNetwork);
    // Le modèle embarqué se charge pendant que l'inspecteur prend sa photo.
    if (widget.detector == null) OnDeviceDetector.load();
    _languagePrefs.read().then((l) {
      if (mounted && _draft.audioPath == null) setState(() => _draft.voiceLanguage = l);
    });
    if (widget.locate) {
      _locate();
    } else {
      _gps = tr('Position non utilisée');
    }
  }

  @override
  void dispose() {
    _online.removeListener(_onNetwork);
    for (final c in [_title, _place, _description, ..._answers.values]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _busy => _sending;

  bool _isAi(String field) {
    final v = _ai[field];
    if (v == null) return false;
    return switch (field) {
      'title' => _title.text == v,
      'description' => _description.text == v,
      'type' => _type == v,
      'severity' => _severity == v,
      'place' => _place.text == v,
      'site' => _site?.id == v,
      _ => false,
    };
  }

  /// Champs que la note n'a pas permis de remplir et que l'inspecteur n'a pas encore complétés.
  List<String> get _toComplete {
    final missing = _aiDraft?.isReady ?? false ? _aiDraft!.missingFields : const <String>[];
    return [
      for (final f in missing)
        if (switch (f) {
          'type' || 'severity' => !_touched.contains(f),
          'place' => _place.text.trim().isEmpty,
          'description' => _description.text.trim().isEmpty,
          'site' => _site == null,
          _ => false,
        })
          f,
    ];
  }

  bool _mustComplete(String f) => _toComplete.contains(f);

  // ---------- position ----------

  Future<void> _locate() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        setState(() => _gps = tr('GPS désactivé : activez la localisation'));
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        setState(() => _gps = tr('Position refusée (facultatif)'));
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 15)),
      );
      _draft.lat = pos.latitude;
      _draft.lng = pos.longitude;
      _suggestSite();
      if (mounted) {
        final inTunisia = pos.latitude >= 30 && pos.latitude <= 37.6 && pos.longitude >= 7.4 && pos.longitude <= 12.5;
        setState(() => _gps = '${pos.latitude.toStringAsFixed(5)}, ${pos.longitude.toStringAsFixed(5)} (±${pos.accuracy.round()} m)'
            '${inTunisia ? '' : ' · hors de Tunisie : GPS simulé ?'}');
      }
    } catch (_) {
      if (mounted) setState(() => _gps = tr('Position indisponible (facultatif)'));
    } finally {
      if (_draft.lat == null) _suggestSite(); // sans GPS : son seul site, s'il n'en a qu'un
    }
  }

  // ---------- site ----------

  /// Propose un site (voir [siteToSuggest]) tant que l'inspecteur n'en a pas choisi.
  Future<void> _suggestSite() async {
    try {
      final list = await _sites.list(lat: _draft.lat, lng: _draft.lng);
      final near = siteToSuggest(list, widget.mySites);
      if (mounted && near != null && _site == null) {
        setState(() {
          _site = near;
          _siteSuggested = true;
          _fitZone();
        });
      }
    } catch (_) {
      // hors ligne : l'inspecteur choisira sur la carte
    }
  }

  Future<void> _pickSite() async {
    final s = await Navigator.push<Site>(
      context,
      appRoute(
        (_) => SitePickerScreen(repository: _sites, lat: _draft.lat, lng: _draft.lng, selectedId: _site?.id, mine: widget.mySites),
      ),
    );
    if (s != null && mounted) {
      setState(() {
        _site = s;
        _siteSuggested = false;
        _fitZone();
      });
    }
  }

  /// La zone suit le site : celle d'un autre site s'enlève, celle nommée dans la note se propose.
  void _fitZone() {
    final zones = _site?.zones ?? const <SiteZone>[];
    if (_zone != null && !zones.any((z) => z.id == _zone)) {
      _zone = null;
      _touched.remove('zone');
    }
    final heard = _aiDraft?.suggestedZoneId;
    if (heard != null && !_touched.contains('zone') && zones.any((z) => z.id == heard)) _zone = heard;
  }

  // ---------- photos et note ----------

  Future<void> _addPhoto(ImageSource source) async {
    final x = await _picker.pickImage(source: source, imageQuality: 75, maxWidth: 1600, maxHeight: 1600);
    if (x == null) return;
    setState(() => _draft.photoPaths.add(x.path));
    _scheduleAnalysis();
    _detectOnDevice(x.path);
  }

  void _removePhoto(String p) {
    setState(() {
      _draft.photoPaths.remove(p);
      _device.remove(p);
      if (!(_aiDraft?.isReady ?? false)) _applyDevice();
    });
    _scheduleAnalysis();
  }

  Future<void> _photoSource(BuildContext from) async {
    final source = await chooseAction<ImageSource>(context, from: from, [
      (value: ImageSource.camera, label: tr('Prendre une photo'), icon: Icons.photo_camera_outlined),
      (value: ImageSource.gallery, label: tr('Choisir dans la galerie'), icon: Icons.photo_library_outlined),
    ]);
    if (source != null) await _addPhoto(source);
  }

  void _setVoiceLanguage(VoiceLanguage l) {
    if (l == _draft.voiceLanguage) return;
    setState(() => _draft.voiceLanguage = l);
    _languagePrefs.write(l);
    if (_draft.audioPath != null) _scheduleAnalysis(); // nouvelle transcription dans la bonne langue
  }

  // ---------- analyse IA ----------

  void _copyFormToDraft() {
    _draft
      ..title = _title.text
      ..place = _place.text
      ..description = _description.text
      ..type = _type
      ..severity = _severity
      ..siteId = _site?.id
      ..zoneId = _zone;
  }

  /// Détection instantanée sur le téléphone ; sans réseau, elle pré-remplit le type, la gravité et le titre.
  Future<void> _detectOnDevice(String path) async {
    final detector = await (widget.detector ?? OnDeviceDetector.load)();
    if (detector == null) return;
    try {
      final r = await detector.detect(path);
      if (!mounted || !_draft.photoPaths.contains(path)) return;
      setState(() {
        _device[path] = r;
        if (!(_aiDraft?.isReady ?? false)) _applyDevice();
      });
    } catch (e) {
      debugPrint('Détection sur le téléphone : $e');
    }
  }

  /// Proposition locale tant que l'analyse du serveur n'est pas là. Elle suit les photos :
  /// une photo changée ou retirée met à jour ce qu'elle avait proposé, jamais ce que l'inspecteur a saisi.
  void _applyDevice() {
    final seen = labelsSeen(_device.values.expand((r) => r.detections));
    final guess = guessFromDetections(seen);
    final description = describeDetections(_device.values.expand((r) => r.detections));
    void setText(String key, TextEditingController c, String? v) {
      if (c.text.trim().isNotEmpty && !_isAi(key)) return; // saisi par l'inspecteur
      c.text = v ?? '';
      if (v == null) {
        _ai.remove(key);
      } else {
        _ai[key] = v;
      }
    }

    if (_type == null || _isAi('type')) {
      _type = guess?.type;
      if (guess == null) {
        _ai.remove('type');
      } else {
        _ai['type'] = guess.type;
      }
    }
    if (_severity == null || _isAi('severity')) {
      _severity = guess?.severity;
      if (guess == null) {
        _ai.remove('severity');
      } else {
        _ai['severity'] = guess.severity;
      }
    }
    setText('title', _title, guess?.title);
    setText('description', _description, guess == null ? null : description);
  }

  void _scheduleAnalysis() {
    if (!_draft.hasMedia || _sending) return;
    if (_analyzing) {
      _analysisAgain = true; // une photo ou une note est arrivée pendant l'analyse
      return;
    }
    _analysisJob = _runAnalysis();
  }

  Future<void> _runAnalysis() async {
    setState(() {
      _analyzing = true;
      _aiError = null;
      _offlineHint = null;
    });
    try {
      do {
        _analysisAgain = false;
        _copyFormToDraft();
        if (!_online.value) {
          await _fillHere();
          continue;
        }
        final incident = await widget.repository.analyze(
          _draft,
          pollEvery: widget.pollEvery,
          onStep: (_) {},
        );
        if (!mounted) return;
        // Le serveur a répondu sans rien proposer (service arrêté) : le téléphone fait ce qu'il peut.
        if (!incident.aiDraft.isReady && _voice.ready(_draft.voiceLanguage) && _draft.audioPath != null) {
          await _fillHere();
          if (_filledHere) continue;
        }
        setState(() {
          _filledHere = _dangerHere = false;
          _applyAi(incident.aiDraft);
        });
        unawaited(_askEvacuation(incident));
      } while (_analysisAgain && _draft.hasMedia && mounted);
    } catch (e) {
      if (isNetworkError(e)) {
        await _fillHere();
      } else if (mounted) {
        setState(() => _aiError = errorText(e));
      }
    } finally {
      if (mounted) setState(() => _analyzing = false);
    }
  }

  /// Danger qui s'étend : le site va être évacué, sauf si la personne dit non.
  Future<void> _askEvacuation(Incident i) async {
    final site = await AutoEvacuationScreen.show(context, widget.repository, i, sites: _sites, mySites: widget.mySites);
    if (site == null || !mounted) return;
    setState(() {
      _site = site;
      _siteSuggested = false;
      _fitZone();
    });
  }

  /// Le réseau revient pendant la saisie : le serveur, plus précis, reprend ce que le téléphone avait rempli.
  void _onNetwork() {
    if (_online.value && mounted && (_filledHere || _offlineHint != null)) _scheduleAnalysis();
  }

  /// Sans réseau : la note est lue sur le téléphone, les photos ont déjà été regardées.
  Future<void> _fillHere() async {
    final audio = _draft.audioPath;
    final note = audio == null ? null : await _voice.transcribe(audio, _draft.voiceLanguage);
    if (!mounted) return;
    if (note == null || note.isEmpty) {
      setState(() {
        _filledHere = false;
        _offlineHint = audio == null
            ? tr('Sans réseau : complétez le formulaire, il partira tout seul.')
            : note != null
                ? tr('Aucun mot reconnu dans la note. Complétez le formulaire.')
                : tr('Sans réseau, cette note sera jointe sans remplir le rapport. Pour qu’elle le remplisse : Profil → Mode hors ligne.');
      });
      return;
    }
    List<Site> sites = const [];
    try {
      sites = await _sites.list(lat: _draft.lat, lng: _draft.lng);
    } catch (_) {} // jamais connecté sur ce téléphone : pas de liste
    if (!mounted) return;
    final detections = _device.values.expand((r) => r.detections);
    setState(() {
      _filledHere = true;
      _offlineHint = null;
      _applyAi(LocalReport.build(note: note, seen: labelsSeen(detections), photos: describeDetections(detections), sites: sites, chosen: _site));
      _dangerHere = LocalReport.mustEvacuate(note, _aiDraft?.type, _aiDraft?.suggestedSeverity);
    });
  }

  /// Complète les champs vides, ou encore inchangés depuis une proposition précédente.
  /// Retourne true si au moins un champ a changé.
  bool _applyAi(AiDraft ai) {
    _aiDraft = ai;
    if (!ai.isReady) return false;
    var changed = false;
    void text(String key, TextEditingController c, String? v) {
      if (v == null || v.trim().isEmpty) return;
      if (c.text.trim().isEmpty || _isAi(key)) {
        if (c.text != v) changed = true;
        c.text = v;
        _ai[key] = v;
      }
    }

    text('title', _title, ai.title);
    text('description', _description, ai.description);
    text('place', _place, ai.place);
    final siteId = ai.suggestedSiteId;
    if (siteId != null && (_site == null || _siteSuggested || _isAi('site'))) {
      _applySite(siteId, ai.suggestedSiteName);
    }
    _fitZone();
    if (ai.type != null && (_type == null || _isAi('type'))) {
      changed |= _type != ai.type;
      _type = ai.type;
      _ai['type'] = ai.type!;
    }
    if (ai.suggestedSeverity != null && (_severity == null || _isAi('severity'))) {
      changed |= _severity != ai.suggestedSeverity;
      _severity = ai.suggestedSeverity;
      _ai['severity'] = ai.suggestedSeverity!;
    }
    for (final q in ai.questions) {
      _answers.putIfAbsent(q, TextEditingController.new);
    }
    return changed;
  }

  /// Site reconnu dans la note : on retrouve sa fiche (type, distance) dans la liste des sites.
  Future<void> _applySite(String id, String? name) async {
    Site? s;
    try {
      s = (await _sites.list(lat: _draft.lat, lng: _draft.lng)).where((x) => x.id == id).firstOrNull;
    } catch (_) {}
    s ??= name == null ? null : Site(id: id, name: name, kind: SiteKind.field);
    if (s == null || !mounted) return;
    setState(() {
      _site = s;
      _siteSuggested = false;
      _ai['site'] = id;
      _fitZone();
    });
  }

  // ---------- envoi ----------

  /// Description finale : texte du formulaire + réponses aux questions de l'IA.
  String get _finalDescription {
    final qa = [
      for (final q in _aiDraft?.questions ?? const <String>[])
        if ((_answers[q]?.text.trim() ?? '').isNotEmpty) '- $q ${_answers[q]!.text.trim()}',
    ];
    final base = _description.text.trim();
    if (qa.isEmpty) return base;
    return [if (base.isNotEmpty) base, tr('Précisions :'), ...qa].join('\n');
  }

  Future<void> _send() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _sending = true;
      _error = null;
    });
    void step(SubmitStep s) => mounted ? setState(() => _sendStep = s) : null;
    try {
      // Une analyse en cours se termine d'abord : ses propositions doivent être vues avant l'envoi.
      if (_analyzing && _analysisJob != null) {
        setState(() => _sendStep = SubmitStep.analyzing);
        final before = _aiDraft;
        await _analysisJob;
        if (!mounted) return;
        if (_aiDraft != before && (_aiDraft?.isReady ?? false)) {
          _formKey.currentState!.validate();
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(tr('Vérifiez les champs avant d’envoyer.')),
          ));
          return;
        }
      }
      if (!_formKey.currentState!.validate()) return;
      final todo = _toComplete;
      if (todo.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(tr('À compléter (absent de la note) : {0}', [todo.map((f) => _fieldLabels[f]).join(', ')])),
        ));
        return;
      }
      _copyFormToDraft();
      _draft.description = _finalDescription;
      if (!_online.value && widget.outbox != null) return await _keep();
      final incident = await widget.repository.send(_draft, aiFields: _aiFields, onStep: step, pollEvery: widget.pollEvery);
      if (!mounted) return;
      await showSuccess(context, title: tr('Rapport envoyé'), subtitle: tr('{0} envoyé au superviseur', [incident.reference]));
      if (mounted) Navigator.pop(context, incident);
    } catch (e) {
      if (widget.outbox != null && isNetworkError(e)) return await _keep();
      if (mounted) setState(() => _error = '${errorText(e)}\n${tr('Vos données sont conservées : appuyez à nouveau sur Envoyer.')}');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// Champs gardés tels qu'ils ont été remplis automatiquement.
  List<String> get _aiFields => ['title', 'description', 'type', 'severity', 'place', 'site'].where(_isAi).toList();

  /// Pas de réseau : le rapport reste sur le téléphone et part tout seul dès que la connexion revient.
  Future<void> _keep() async {
    await widget.outbox!.add(_draft, aiFields: _aiFields);
    if (!mounted) return;
    await showSuccess(
      context,
      offline: true,
      title: tr('Enregistré sur le téléphone'),
      subtitle: tr('Pas de réseau : rapport enregistré sur le téléphone, envoi automatique au retour de la connexion.'),
    );
    if (mounted) Navigator.pop(context);
  }

  String get _sendLabel => switch (_sendStep) {
        SubmitStep.analyzing => tr('Préparation du rapport…'),
        SubmitStep.uploadingPhotos => tr('Envoi des photos…'),
        SubmitStep.uploadingAudio => tr('Envoi de la note vocale…'),
        SubmitStep.transcribing => tr('Transcription de la note…'),
        SubmitStep.sending => tr('Envoi au superviseur…'),
        _ => tr('Envoi…'),
      };

  // ---------- interface ----------

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: isIos
            ? TopBar(
                title: tr('Nouveau signalement'),
                leading: GlassButton(key: const Key('close'), icon: Icons.close_rounded, label: tr('Annuler'), onTap: _busy ? null : () => Navigator.maybePop(context)),
              )
            : AppBar(
                leading: IconButton(
                  tooltip: tr('Fermer'),
                  icon: const AppIcon(Icons.close_rounded),
                  onPressed: _busy ? null : () => Navigator.maybePop(context),
                ),
                title: Text(tr('Nouveau signalement')),
              ),
        body: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
            children: [
              _section(tr('Photos'), Icons.photo_camera_rounded, SafeLensColors.orange, trailing: '${_draft.photoPaths.length}/$_maxPhotos'),
              SizedBox(
                height: 110,
                child: ListView(scrollDirection: Axis.horizontal, clipBehavior: Clip.none, children: [
                  if (_draft.photoPaths.length < _maxPhotos)
                    Builder(builder: (tile) => _AddTile(key: const Key('add-photo'), onTap: _busy ? null : () => _photoSource(tile))),
                  for (final p in _draft.photoPaths)
                    _PhotoTile(
                      key: ValueKey(p),
                      path: p,
                      onRemove: _busy ? null : () => _removePhoto(p),
                    )
                        .animate()
                        .scale(begin: const Offset(0.8, 0.8), curve: Curves.easeOutCubic, duration: 300.ms)
                        .fadeIn(),
                ]),
              ),
              const SizedBox(height: 22),
              _section(tr('Note vocale'), Icons.mic_rounded, SafeLensColors.orange),
              AppSegmented<VoiceLanguage>(
                key: const Key('voice-language'),
                segments: {for (final l in VoiceLanguage.values) l: l.label},
                value: _draft.voiceLanguage,
                onChanged: _busy ? null : _setVoiceLanguage,
              ),
              const SizedBox(height: 10),
              VoiceRecorder(uncompressed: _voice.ready(_draft.voiceLanguage), onChanged: (p) {
                _draft.audioPath = p;
                _scheduleAnalysis();
              }),
              const SizedBox(height: 22),
              if (_dangerHere) const OfflineDangerCard(key: Key('danger-offline')),
              FillPanel(
                key: const Key('fill-panel'),
                busy: _analyzing,
                error: _aiError,
                draft: _aiDraft,
                hint: _offlineHint,
                answers: _answers,
                toComplete: [for (final f in _toComplete) _fieldLabels[f]!],
                onRetry: _busy ? null : _scheduleAnalysis,
              ),
              _section(tr('Site'), Icons.map_rounded, SafeLensColors.teal),
              _ToComplete(
                on: _mustComplete('site'),
                child: _SiteField(site: _site, suggested: _siteSuggested, onTap: _busy ? null : _pickSite),
              ),
              if (_site?.zones.isNotEmpty ?? false) ...[
                const SizedBox(height: 12),
                ZoneChips(
                  zones: _site!.zones,
                  value: _zone,
                  onChanged: _busy
                      ? null
                      : (id) => setState(() {
                            _zone = id;
                            _touched.add('zone');
                          }),
                ),
              ],
              const SizedBox(height: 22),
              _section(tr('Détails'), Icons.edit_note_rounded, SafeLensColors.petrol),
              AppCard(
                padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  TextFormField(
                    key: const Key('title'),
                    controller: _title,
                    decoration: InputDecoration(labelText: tr('Titre *'), hintText: tr('Ex. : Fuite sur la pompe P-102')),
                    textCapitalization: TextCapitalization.sentences,
                    maxLength: 150,
                    validator: (v) => (v == null || v.trim().length < 3) ? tr('Titre obligatoire (au moins 3 caractères)') : null,
                  ),
                  const SizedBox(height: 6),
                  _ToComplete(
                    on: _mustComplete('type'),
                    child: AppSelect<IncidentType>(
                      key: ValueKey('type-$_type'),
                      label: tr('Type'),
                      hint: tr('Autre'),
                      value: _type,
                      options: [for (final t in IncidentType.values) (value: t, label: t.label, icon: t.icon)],
                      onChanged: (t) => setState(() {
                        _type = t;
                        _touched.add('type');
                      }),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(tr('Gravité'), style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 10),
                  _ToComplete(
                    on: _mustComplete('severity'),
                    child: _SeverityPicker(
                      key: const Key('severity'),
                      value: _severity ?? Severity.medium,
                      onChanged: (s) => setState(() {
                        _severity = s;
                        _touched.add('severity');
                      }),
                    ),
                  ),
                  const SizedBox(height: 18),
                  _ToComplete(
                    on: _mustComplete('place'),
                    child: TextFormField(
                      key: const Key('place'),
                      controller: _place,
                      decoration: InputDecoration(labelText: tr('Lieu'), hintText: tr('Zone, unité, équipement'), prefixIcon: const AppIcon(Icons.place_outlined)),
                    ),
                  ),
                  const SizedBox(height: 14),
                  _ToComplete(
                    on: _mustComplete('description'),
                    child: TextFormField(
                      key: const Key('description'),
                      controller: _description,
                      decoration: InputDecoration(labelText: tr('Description'), hintText: tr('Facultatif avec une note vocale'), alignLabelWithHint: true),
                      minLines: 3,
                      maxLines: 8,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(children: [
                    const AppIcon(Icons.my_location_rounded, size: 16, color: SafeLensColors.teal),
                    const SizedBox(width: 6),
                    Expanded(child: Text(_gps, style: TextStyle(color: SafeLensColors.muted, fontSize: 12.5))),
                  ]),
                ]),
              ),
              if (_error != null) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: SafeLensColors.softRed, borderRadius: BorderRadius.circular(16)),
                  child: Text(_error!, style: const TextStyle(color: SafeLensColors.red, fontWeight: FontWeight.w600)),
                ).animate().shake(hz: 3, offset: const Offset(5, 0)),
              ],
            ],
          ),
        ),
        bottomNavigationBar: BottomActions(child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: GradientButton(
              key: const Key('send'),
              label: _busy ? _sendLabel : tr('Envoyer au superviseur'),
              icon: Icons.send_rounded,
              busy: _busy,
              onPressed: _send,
            ),
          ),
        )),
      ),
    );
  }

  Widget _section(String t, IconData icon, Color color, {String? trailing}) => Padding(
        padding: const EdgeInsets.only(bottom: 10, left: 2, right: 2),
        child: Row(children: [
          if (!isIos) ...[SoftIcon(icon, color: color, background: color.withValues(alpha: 0.12), size: 16, padding: 6), const SizedBox(width: 10)],
          Expanded(child: Text(t, style: TextStyle(fontSize: isIos ? 20 : 16, fontWeight: FontWeight.w700))),
          if (trailing != null) Text(trailing, style: TextStyle(color: SafeLensColors.muted, fontSize: 12.5, fontWeight: FontWeight.w600)),
        ]),
      );
}

/// Champ « Site » : ouvre la carte des sites pétroliers.
class _SiteField extends StatelessWidget {
  const _SiteField({required this.site, required this.suggested, this.onTap});

  final Site? site;
  final bool suggested;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final s = site;
    return AppCard(
      key: const Key('site-field'),
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      child: Row(children: [
        Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(isIos ? 10 : 18),
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [SafeLensColors.softSky, SafeLensColors.softPetrol]),
          ),
          child: Stack(alignment: Alignment.center, children: [
            AppIcon(Icons.map_outlined, size: 40, color: SafeLensColors.sky.withValues(alpha: 0.35)),
            AppIcon(s?.kind.icon ?? Icons.add_location_alt_rounded, color: s?.kind.color ?? SafeLensColors.petrol, size: 26),
          ]),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s?.name ?? tr('Choisir sur la carte'),
                maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            const SizedBox(height: 2),
            Text(
              s == null
                  ? tr('Champ, plateforme, terminal…')
                  : [
                      if (suggested) tr('Suggéré d’après votre position'),
                      s.kind.label,
                      if (s.distanceLabel != null) s.distanceLabel!,
                    ].join(' · '),
              style: TextStyle(color: suggested ? SafeLensColors.petrol : SafeLensColors.muted, fontSize: 12.5,
                  fontWeight: suggested ? FontWeight.w600 : FontWeight.w400),
            ),
          ]),
        ),
        AppIcon(Icons.chevron_right_rounded, color: SafeLensColors.muted),
      ]),
    );
  }
}

/// Cadre ambre autour d'un champ que la note n'a pas permis de remplir : l'inspecteur doit le compléter.
class _ToComplete extends StatelessWidget {
  const _ToComplete({required this.on, required this.child});

  final bool on;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        padding: EdgeInsets.all(on ? 6 : 0),
        decoration: BoxDecoration(
          color: on ? SafeLensColors.softAmber : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: on ? SafeLensColors.amber : Colors.transparent, width: 1.5),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          child,
          AnimatedSize(
            duration: const Duration(milliseconds: 250),
            child: on
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(6, 6, 6, 2),
                    child: Row(children: [
                      AppIcon(Icons.edit_note_rounded, size: 16, color: SafeLensColors.onAmber),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(tr('À compléter'),
                            style: TextStyle(color: SafeLensColors.onAmber, fontSize: 12.5, fontWeight: FontWeight.w600)),
                      ),
                    ]),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ]),
      );
}

/// Choix de la gravité : quatre pastilles colorées.
class _SeverityPicker extends StatelessWidget {
  const _SeverityPicker({super.key, required this.value, required this.onChanged});

  final Severity value;
  final ValueChanged<Severity> onChanged;

  @override
  Widget build(BuildContext context) => Row(children: [
        for (final s in Severity.values) ...[
          Expanded(
            child: Pressable(
              onTap: () {
                HapticFeedback.selectionClick();
                onChanged(s);
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOut,
                padding: const EdgeInsets.symmetric(vertical: 11),
                decoration: BoxDecoration(
                  color: s == value ? s.color : s.softColor,
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: s == value ? SafeLensShadows.glow(s.color) : null,
                ),
                alignment: Alignment.center,
                child: Text(s.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: s == value ? Colors.white : SafeLensColors.readable(s.color, on: s.softColor),
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                    )),
              ),
            ),
          ),
          if (s != Severity.values.last) const SizedBox(width: 6),
        ],
      ]);
}

class _AddTile extends StatelessWidget {
  const _AddTile({super.key, this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 10),
        child: Pressable(
          onTap: onTap,
          child: Container(
            width: 104,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [SafeLensColors.softOrange, SafeLensColors.dark ? SafeLensColors.softOrange : const Color(0xFFFFE6D6)],
              ),
              borderRadius: BorderRadius.circular(SafeLensRadius.card),
              border: Border.all(color: SafeLensColors.orange.withValues(alpha: 0.35), width: 1.5),
            ),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(gradient: isIos ? null : SafeLensGradients.brand, color: isIos ? SafeLensColors.action : null, shape: BoxShape.circle,
                    boxShadow: SafeLensShadows.glow(SafeLensColors.orange)),
                child: const AppIcon(Icons.add_a_photo_rounded, color: Colors.white, size: 22),
              ),
              const SizedBox(height: 8),
              Text(tr('Photo'), style: TextStyle(color: SafeLensColors.accent, fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
      );
}

class _PhotoTile extends StatelessWidget {
  const _PhotoTile({super.key, required this.path, this.onRemove});

  final String path;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 10),
        child: Stack(children: [
          Container(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(SafeLensRadius.card), boxShadow: SafeLensShadows.card),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(SafeLensRadius.card),
              child: Image.file(File(path), width: 104, height: 110, fit: BoxFit.cover),
            ),
          ),
          if (onRemove != null)
            Positioned(
              top: 6,
              right: 6,
              child: Semantics(
                button: true,
                label: tr('Retirer la photo'),
                child: Material(
                  color: Colors.black54,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: onRemove,
                    child: const Padding(padding: EdgeInsets.all(6), child: AppIcon(Icons.close_rounded, color: Colors.white, size: 16)),
                  ),
                ),
              ),
            ),
        ]),
      );
}
