import 'dart:async';
import 'dart:io';
import '../../core/i18n.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

import '../../core/success.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../sites/site.dart';
import '../sites/site_picker_screen.dart';
import 'incident.dart';
import 'incidents_repository.dart';
import 'outbox.dart';
import '../detection/on_device_detector.dart';
import '../detection/detection_view.dart';
import '../detection/scan_effect.dart';
import 'widgets/ai_panel.dart';
import 'widgets/voice_recorder.dart';

/// Nouveau signalement. Dès qu'une photo ou une note vocale est ajoutée, l'IA analyse en arrière-plan
/// et complète les champs encore vides (marqués « IA ») ; l'inspecteur garde la main sur tout.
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

  /// Valeurs posées par l'IA, par champ. Un champ reste « IA » tant que sa valeur n'a pas été modifiée.
  final Map<String, Object> _ai = {};
  AiDraft? _aiDraft;
  final Map<String, TextEditingController> _answers = {};

  bool _analyzing = false;
  bool _analysisAgain = false;
  Future<void>? _analysisJob;
  SubmitStep? _aiStep;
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
      c.addListener(() => setState(() {})); // met à jour le badge « IA » et les champs à compléter
    }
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
        });
      }
    } catch (_) {
      // hors ligne : l'inspecteur choisira sur la carte
    }
  }

  Future<void> _pickSite() async {
    final s = await Navigator.push<Site>(
      context,
      MaterialPageRoute(
        builder: (_) => SitePickerScreen(repository: _sites, lat: _draft.lat, lng: _draft.lng, selectedId: _site?.id, mine: widget.mySites),
      ),
    );
    if (s != null && mounted) {
      setState(() {
        _site = s;
        _siteSuggested = false;
      });
    }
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

  void _photoSource() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: Text(tr('Prendre une photo')),
            onTap: () {
              Navigator.pop(ctx);
              _addPhoto(ImageSource.camera);
            },
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: Text(tr('Choisir dans la galerie')),
            onTap: () {
              Navigator.pop(ctx);
              _addPhoto(ImageSource.gallery);
            },
          ),
        ]),
      ),
    );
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
      ..siteId = _site?.id;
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

  /// Proposition locale tant que l'analyse du serveur n'est pas là (badge « IA »). Elle suit les photos :
  /// une photo changée ou retirée met à jour ce qu'elle avait proposé, jamais ce que l'inspecteur a saisi.
  void _applyDevice() {
    final seen = {for (final r in _device.values) ...r.detections.map((d) => d.label)};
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
    });
    try {
      do {
        _analysisAgain = false;
        _copyFormToDraft();
        final incident = await widget.repository.analyze(
          _draft,
          pollEvery: widget.pollEvery,
          onStep: (s) => mounted ? setState(() => _aiStep = s) : null,
        );
        if (!mounted) return;
        setState(() => _applyAi(incident.aiDraft));
      } while (_analysisAgain && _draft.hasMedia && mounted);
    } catch (e) {
      if (mounted) setState(() => _aiError = '$e');
    } finally {
      if (mounted) setState(() => _analyzing = false);
    }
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
            content: Text(tr('L’IA a complété le rapport : vérifiez les champs marqués « IA », puis envoyez.')),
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
      final aiFields = ['title', 'description', 'type', 'severity', 'place', 'site'].where(_isAi).toList();
      final incident = await widget.repository.send(_draft, aiFields: aiFields, onStep: step, pollEvery: widget.pollEvery);
      if (!mounted) return;
      await showSuccess(context, title: tr('Rapport envoyé'), subtitle: tr('{0} envoyé au superviseur', [incident.reference]));
      if (mounted) Navigator.pop(context, incident);
    } catch (e) {
      final outbox = widget.outbox;
      if (outbox != null && isNetworkError(e)) {
        // Pas de réseau : le rapport part tout seul dès que la connexion revient.
        final aiFields = ['title', 'description', 'type', 'severity', 'place', 'site'].where(_isAi).toList();
        await outbox.add(_draft, aiFields: aiFields);
        if (!mounted) return;
        await showSuccess(
          context,
          offline: true,
          title: tr('Enregistré sur le téléphone'),
          subtitle: tr('Pas de réseau : rapport enregistré sur le téléphone, envoi automatique au retour de la connexion.'),
        );
        if (mounted) Navigator.pop(context);
        return;
      }
      if (mounted) setState(() => _error = '$e\nVos données sont conservées : appuyez à nouveau sur Envoyer.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  String get _sendLabel => switch (_sendStep) {
        SubmitStep.analyzing => tr('Fin de l’analyse IA…'),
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
        appBar: AppBar(
          leading: IconButton(
            tooltip: tr('Fermer'),
            icon: const Icon(Icons.close_rounded),
            onPressed: _busy ? null : () => Navigator.maybePop(context),
          ),
          title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('Nouveau signalement')),
            Text(tr('Photo + voix, l’IA s’occupe du reste'),
                style: const TextStyle(fontSize: 12, color: SafeLensColors.muted, fontWeight: FontWeight.w500)),
          ]),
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
                    _AddTile(key: const Key('add-photo'), onTap: _busy ? null : _photoSource),
                  for (final p in _draft.photoPaths)
                    _PhotoTile(
                      key: ValueKey(p),
                      path: p,
                      result: _device[p],
                      onRemove: _busy ? null : () => _removePhoto(p),
                      onOpen: _device[p] == null ? null : () => showDetections(context, p, _device[p]!),
                    )
                        .animate()
                        .scale(begin: const Offset(0.6, 0.6), curve: Curves.easeOutBack, duration: 400.ms)
                        .fadeIn(),
                ]),
              ),
              const SizedBox(height: 22),
              _section(tr('Note vocale'), Icons.mic_rounded, SafeLensColors.pink),
              SegmentedButton<VoiceLanguage>(
                key: const Key('voice-language'),
                segments: [for (final l in VoiceLanguage.values) ButtonSegment(value: l, label: Text(l.label))],
                selected: {_draft.voiceLanguage},
                showSelectedIcon: false,
                onSelectionChanged: _busy ? null : (s) => _setVoiceLanguage(s.first),
              ),
              const SizedBox(height: 10),
              VoiceRecorder(onChanged: (p) {
                _draft.audioPath = p;
                _scheduleAnalysis();
              }),
              const SizedBox(height: 22),
              AiPanel(
                key: const Key('ai-panel'),
                hasMedia: _draft.hasMedia,
                photo: _draft.photoPaths.firstOrNull,
                deviceResult: _device[_draft.photoPaths.firstOrNull],
                analyzing: _analyzing,
                step: _aiStep,
                error: _aiError,
                draft: _aiDraft,
                answers: _answers,
                toComplete: [for (final f in _toComplete) _fieldLabels[f]!],
                onRetry: _busy ? null : _scheduleAnalysis,
              ),
              const SizedBox(height: 22),
              _section(tr('Site'), Icons.map_rounded, SafeLensColors.teal),
              _ToComplete(
                on: _mustComplete('site'),
                child: AiReveal(
                  on: _isAi('site'),
                  value: _ai['site'],
                  radius: 22,
                  child: _SiteField(
                    site: _site,
                    suggested: _siteSuggested,
                    fromAi: _isAi('site'),
                    onTap: _busy ? null : _pickSite,
                  ),
                ),
              ),
              const SizedBox(height: 22),
              _section(tr('Détails'), Icons.edit_note_rounded, SafeLensColors.violet),
              AppCard(
                padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  AiReveal(
                    order: 1,
                    on: _isAi('title'),
                    value: _ai['title'],
                    child: TextFormField(
                      key: const Key('title'),
                      controller: _title,
                      decoration: InputDecoration(
                        labelText: tr('Titre *'),
                        hintText: _analyzing ? tr('L’IA va proposer un titre…') : tr('Ex. : Fuite sur la pompe P-102'),
                        suffixIcon: _isAi('title') ? const AiBadge() : null,
                        suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
                      ),
                      textCapitalization: TextCapitalization.sentences,
                      maxLength: 150,
                      validator: (v) => (v == null || v.trim().length < 3) ? tr('Titre obligatoire (au moins 3 caractères)') : null,
                    ),
                  ),
                  const SizedBox(height: 6),
                  _ToComplete(
                    on: _mustComplete('type'),
                    child: AiReveal(
                    order: 2,
                    on: _isAi('type'),
                    value: _ai['type'],
                    child: DropdownButtonFormField<IncidentType>(
                      key: ValueKey('type-$_type'),
                      initialValue: _type,
                      borderRadius: BorderRadius.circular(18),
                      decoration: InputDecoration(
                        labelText: tr('Type'),
                        hintText: tr('Autre'),
                        suffixIcon: _isAi('type') ? const AiBadge() : null,
                        suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
                      ),
                      items: [
                        for (final t in IncidentType.values)
                          DropdownMenuItem(value: t, child: Row(children: [Icon(t.icon, size: 20), const SizedBox(width: 10), Text(t.label)])),
                      ],
                      onChanged: (t) => setState(() {
                        _type = t;
                        _touched.add('type');
                      }),
                    ),
                  ),
                  ),
                  const SizedBox(height: 18),
                  Row(children: [
                    Text(tr('Gravité'), style: const TextStyle(fontWeight: FontWeight.w700)),
                    if (_isAi('severity')) ...[const SizedBox(width: 8), const AiBadge()],
                  ]),
                  if (_isAi('severity') && _aiDraft?.riskReason != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(_aiDraft!.riskReason!, style: const TextStyle(color: SafeLensColors.muted, fontSize: 12.5)),
                    ),
                  const SizedBox(height: 10),
                  _ToComplete(
                    on: _mustComplete('severity'),
                    child: AiReveal(
                      order: 3,
                      on: _isAi('severity'),
                      value: _ai['severity'],
                      child: _SeverityPicker(
                        key: const Key('severity'),
                        value: _severity ?? Severity.medium,
                        onChanged: (s) => setState(() {
                          _severity = s;
                          _touched.add('severity');
                        }),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  _ToComplete(
                    on: _mustComplete('place'),
                    child: AiReveal(
                      order: 4,
                      on: _isAi('place'),
                      value: _ai['place'],
                      child: TextFormField(
                        key: const Key('place'),
                        controller: _place,
                        decoration: InputDecoration(
                          labelText: tr('Lieu'),
                          hintText: tr('Zone, unité, équipement'),
                          prefixIcon: const Icon(Icons.place_outlined),
                          suffixIcon: _isAi('place') ? const AiBadge() : null,
                          suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  _ToComplete(
                    on: _mustComplete('description'),
                    child: AiReveal(
                    order: 5,
                    on: _isAi('description'),
                    value: _ai['description'],
                    child: TextFormField(
                      key: const Key('description'),
                      controller: _description,
                      decoration: InputDecoration(
                        labelText: tr('Description'),
                        hintText: tr('Facultatif : l’IA ou la note vocale la rempliront'),
                        alignLabelWithHint: true,
                        suffixIcon: _isAi('description') ? const AiBadge() : null,
                        suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
                      ),
                      minLines: 3,
                      maxLines: 8,
                    ),
                  ),
                  ),
                  const SizedBox(height: 12),
                  Row(children: [
                    const Icon(Icons.my_location_rounded, size: 16, color: SafeLensColors.teal),
                    const SizedBox(width: 6),
                    Expanded(child: Text(_gps, style: const TextStyle(color: SafeLensColors.muted, fontSize: 12.5))),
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
        bottomNavigationBar: SafeArea(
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
        ),
      ),
    );
  }

  Widget _section(String t, IconData icon, Color color, {String? trailing}) => Padding(
        padding: const EdgeInsets.only(bottom: 10, left: 2, right: 2),
        child: Row(children: [
          SoftIcon(icon, color: color, background: color.withValues(alpha: 0.12), size: 16, padding: 6),
          const SizedBox(width: 10),
          Expanded(child: Text(t, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
          if (trailing != null) Text(trailing, style: const TextStyle(color: SafeLensColors.muted, fontSize: 12.5, fontWeight: FontWeight.w600)),
        ]),
      );
}

/// Champ « Site » : ouvre la carte des sites pétroliers.
class _SiteField extends StatelessWidget {
  const _SiteField({required this.site, required this.suggested, this.fromAi = false, this.onTap});

  final Site? site;
  final bool suggested;
  final bool fromAi;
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
            borderRadius: BorderRadius.circular(18),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFDDF4FF), Color(0xFFE9E4FF)],
            ),
          ),
          child: Stack(alignment: Alignment.center, children: [
            Icon(Icons.map_outlined, size: 40, color: SafeLensColors.sky.withValues(alpha: 0.35)),
            Icon(s?.kind.icon ?? Icons.add_location_alt_rounded, color: s?.kind.color ?? SafeLensColors.violet, size: 26),
          ]),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s?.name ?? tr('Choisir sur la carte'),
                maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            const SizedBox(height: 2),
            Text(
              s == null
                  ? tr('Champ, plateforme, terminal…')
                  : [
                      if (fromAi) tr('Reconnu dans votre note') else if (suggested) tr('Suggéré d’après votre position'),
                      s.kind.label,
                      if (s.distanceLabel != null) s.distanceLabel!,
                    ].join(' · '),
              style: TextStyle(color: suggested || fromAi ? SafeLensColors.violet : SafeLensColors.muted, fontSize: 12.5,
                  fontWeight: suggested || fromAi ? FontWeight.w600 : FontWeight.w400),
            ),
          ]),
        ),
        if (fromAi) const AiBadge(),
        const Icon(Icons.chevron_right_rounded, color: SafeLensColors.muted),
      ]),
    );
  }
}

/// Cadre ambre autour d'un champ que l'IA n'a pas pu remplir : l'inspecteur doit le compléter.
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
                      const Icon(Icons.edit_note_rounded, size: 16, color: Color(0xFF9A6200)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(tr('Pas trouvé dans votre note : à compléter'),
                            style: const TextStyle(color: Color(0xFF9A6200), fontSize: 12.5, fontWeight: FontWeight.w600)),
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
                      color: s == value ? Colors.white : s.color,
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
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [SafeLensColors.softOrange, Color(0xFFFFE4EE)],
              ),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: SafeLensColors.orange.withValues(alpha: 0.35), width: 1.5),
            ),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(gradient: SafeLensGradients.brand, shape: BoxShape.circle,
                    boxShadow: SafeLensShadows.glow(SafeLensColors.orange)),
                child: const Icon(Icons.add_a_photo_rounded, color: Colors.white, size: 22),
              ),
              const SizedBox(height: 8),
              Text(tr('Photo'), style: const TextStyle(color: SafeLensColors.orange, fontWeight: FontWeight.w800)),
            ]),
          ),
        ),
      );
}

class _PhotoTile extends StatelessWidget {
  const _PhotoTile({super.key, required this.path, this.result, this.onRemove, this.onOpen});

  final String path;
  final DeviceResult? result;
  final VoidCallback? onRemove;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final hazards = result?.detections.where((d) => isHazard(d.label)).length ?? 0;
    return Padding(
        padding: const EdgeInsets.only(right: 10),
        child: Stack(children: [
          GestureDetector(
            onTap: onOpen,
            child: Container(
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), boxShadow: SafeLensShadows.card),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: Image.file(File(path), width: 104, height: 110, fit: BoxFit.cover),
              ),
            ),
          ),
          if (result != null)
            Positioned(
              left: 6,
              bottom: 6,
              child: Container(
                key: Key('device-badge-$path'),
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: hazards > 0 ? SafeLensColors.red : SafeLensColors.teal,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(hazards > 0 ? Icons.warning_amber_rounded : Icons.check_rounded, size: 13, color: Colors.white),
                  const SizedBox(width: 3),
                  Text(hazards > 0 ? '$hazards' : tr('OK'),
                      style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800)),
                ]),
              ),
            ),
          if (onRemove != null)
            Positioned(
              top: 6,
              right: 6,
              child: Material(
                color: Colors.black54,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: onRemove,
                  child: const Padding(padding: EdgeInsets.all(5), child: Icon(Icons.close_rounded, color: Colors.white, size: 16)),
                ),
              ),
            ),
        ]),
      );
  }
}
