import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

import '../../core/theme.dart';
import 'incident.dart';
import 'incidents_repository.dart';
import 'widgets/ai_panel.dart';
import 'widgets/voice_recorder.dart';

/// Nouveau signalement. Dès qu'une photo ou une note vocale est ajoutée, l'IA analyse en arrière-plan
/// et complète les champs encore vides (marqués « IA ») ; l'inspecteur garde la main sur tout.
class NewIncidentScreen extends StatefulWidget {
  const NewIncidentScreen({
    super.key,
    required this.repository,
    this.languagePrefs,
    this.picker,
    this.locate = true,
    this.pollEvery = const Duration(seconds: 2),
  });

  final IncidentsRepository repository;
  final VoiceLanguagePrefs? languagePrefs;
  final ImagePicker? picker;

  /// false dans les tests (pas de GPS).
  final bool locate;
  final Duration pollEvery;

  @override
  State<NewIncidentScreen> createState() => _NewIncidentScreenState();
}

class _NewIncidentScreenState extends State<NewIncidentScreen> {
  final _formKey = GlobalKey<FormState>();
  final _draft = IncidentDraft(clientUuid: const Uuid().v4());
  late final ImagePicker _picker = widget.picker ?? ImagePicker();
  late final VoiceLanguagePrefs _languagePrefs = widget.languagePrefs ?? VoiceLanguagePrefs();

  final _title = TextEditingController();
  final _place = TextEditingController();
  final _description = TextEditingController();
  IncidentType? _type;
  Severity? _severity;

  /// Valeurs posées par l'IA, par champ. Un champ reste « IA » tant que sa valeur n'a pas été modifiée.
  final Map<String, Object> _ai = {};
  AiDraft? _aiDraft;
  final Map<String, TextEditingController> _answers = {};

  bool _analyzing = false;
  bool _analysisAgain = false;
  Future<void>? _analysisJob;
  SubmitStep? _aiStep;
  String? _aiError;

  String _gps = 'Recherche de la position…';
  bool _sending = false;
  SubmitStep? _sendStep;
  String? _error;

  static const _maxPhotos = 6;

  @override
  void initState() {
    super.initState();
    for (final c in [_title, _description]) {
      c.addListener(() => setState(() {})); // met à jour le badge « IA »
    }
    _languagePrefs.read().then((l) {
      if (mounted && _draft.audioPath == null) setState(() => _draft.voiceLanguage = l);
    });
    if (widget.locate) {
      _locate();
    } else {
      _gps = 'Position non utilisée';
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
      _ => false,
    };
  }

  // ---------- position ----------

  Future<void> _locate() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        setState(() => _gps = 'GPS désactivé : activez la localisation');
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        setState(() => _gps = 'Position refusée (facultatif)');
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 15)),
      );
      _draft.lat = pos.latitude;
      _draft.lng = pos.longitude;
      if (mounted) {
        setState(() => _gps = '${pos.latitude.toStringAsFixed(5)}, ${pos.longitude.toStringAsFixed(5)} (±${pos.accuracy.round()} m)');
      }
    } catch (_) {
      if (mounted) setState(() => _gps = 'Position indisponible (facultatif)');
    }
  }

  // ---------- photos et note ----------

  Future<void> _addPhoto(ImageSource source) async {
    final x = await _picker.pickImage(source: source, imageQuality: 80, maxWidth: 1920);
    if (x == null) return;
    setState(() => _draft.photoPaths.add(x.path));
    _scheduleAnalysis();
  }

  void _removePhoto(String p) {
    setState(() => _draft.photoPaths.remove(p));
    _scheduleAnalysis();
  }

  void _photoSource() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('Prendre une photo'),
            onTap: () {
              Navigator.pop(ctx);
              _addPhoto(ImageSource.camera);
            },
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Choisir dans la galerie'),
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
      ..severity = _severity;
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

  // ---------- envoi ----------

  /// Description finale : texte du formulaire + réponses aux questions de l'IA.
  String get _finalDescription {
    final qa = [
      for (final q in _aiDraft?.questions ?? const <String>[])
        if ((_answers[q]?.text.trim() ?? '').isNotEmpty) '- $q ${_answers[q]!.text.trim()}',
    ];
    final base = _description.text.trim();
    if (qa.isEmpty) return base;
    return [if (base.isNotEmpty) base, 'Précisions :', ...qa].join('\n');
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
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('L’IA a complété le rapport : vérifiez les champs marqués « IA », puis envoyez.'),
          ));
          return;
        }
      }
      if (!_formKey.currentState!.validate()) return;
      _copyFormToDraft();
      _draft.description = _finalDescription;
      final aiFields = ['title', 'description', 'type', 'severity'].where(_isAi).toList();
      final incident = await widget.repository.send(_draft, aiFields: aiFields, onStep: step, pollEvery: widget.pollEvery);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${incident.reference} envoyé au superviseur')));
      Navigator.pop(context, incident);
    } catch (e) {
      if (mounted) setState(() => _error = '$e\nVos données sont conservées : appuyez à nouveau sur Envoyer.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  String get _sendLabel => switch (_sendStep) {
        SubmitStep.analyzing => 'Fin de l’analyse IA…',
        SubmitStep.uploadingPhotos => 'Envoi des photos…',
        SubmitStep.uploadingAudio => 'Envoi de la note vocale…',
        SubmitStep.transcribing => 'Transcription de la note…',
        SubmitStep.sending => 'Envoi au superviseur…',
        _ => 'Envoi…',
      };

  // ---------- interface ----------

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: const Text('Nouveau signalement')),
        body: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
            children: [
              _section('Photos'),
              SizedBox(
                height: 96,
                child: ListView(scrollDirection: Axis.horizontal, children: [
                  if (_draft.photoPaths.length < _maxPhotos)
                    _AddTile(key: const Key('add-photo'), onTap: _busy ? null : _photoSource),
                  for (final p in _draft.photoPaths) _PhotoTile(path: p, onRemove: _busy ? null : () => _removePhoto(p)),
                ]),
              ),
              const SizedBox(height: 20),
              _section('Note vocale'),
              Row(children: [
                const Text('Langue parlée', style: TextStyle(color: SafeLensColors.muted, fontSize: 13)),
                const SizedBox(width: 10),
                Expanded(
                  child: SegmentedButton<VoiceLanguage>(
                    key: const Key('voice-language'),
                    segments: [for (final l in VoiceLanguage.values) ButtonSegment(value: l, label: Text(l.label))],
                    selected: {_draft.voiceLanguage},
                    showSelectedIcon: false,
                    style: const ButtonStyle(visualDensity: VisualDensity.compact),
                    onSelectionChanged: _busy ? null : (s) => _setVoiceLanguage(s.first),
                  ),
                ),
              ]),
              const SizedBox(height: 8),
              VoiceRecorder(onChanged: (p) {
                _draft.audioPath = p;
                _scheduleAnalysis();
              }),
              const SizedBox(height: 16),
              AiPanel(
                key: const Key('ai-panel'),
                hasMedia: _draft.hasMedia,
                analyzing: _analyzing,
                step: _aiStep,
                error: _aiError,
                draft: _aiDraft,
                answers: _answers,
                onRetry: _busy ? null : _scheduleAnalysis,
              ),
              const SizedBox(height: 20),
              _section('Détails'),
              TextFormField(
                key: const Key('title'),
                controller: _title,
                decoration: InputDecoration(
                  labelText: 'Titre *',
                  hintText: _analyzing ? 'L’IA va proposer un titre…' : 'Ex. : Fuite sur la pompe P-102',
                  suffixIcon: _isAi('title') ? const AiBadge() : null,
                ),
                textCapitalization: TextCapitalization.sentences,
                maxLength: 150,
                validator: (v) => (v == null || v.trim().length < 3) ? 'Titre obligatoire (au moins 3 caractères)' : null,
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<IncidentType>(
                key: ValueKey('type-$_type'),
                initialValue: _type,
                decoration: InputDecoration(
                  labelText: 'Type',
                  hintText: 'Autre',
                  suffixIcon: _isAi('type') ? const AiBadge() : null,
                ),
                items: [
                  for (final t in IncidentType.values)
                    DropdownMenuItem(value: t, child: Row(children: [Icon(t.icon, size: 20), const SizedBox(width: 10), Text(t.label)])),
                ],
                onChanged: (t) => setState(() => _type = t),
              ),
              const SizedBox(height: 16),
              Row(children: [
                const Text('Gravité', style: TextStyle(fontWeight: FontWeight.w600)),
                if (_isAi('severity')) ...[const SizedBox(width: 8), const AiBadge()],
              ]),
              if (_isAi('severity') && _aiDraft?.riskReason != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(_aiDraft!.riskReason!, style: const TextStyle(color: SafeLensColors.muted, fontSize: 12.5)),
                ),
              const SizedBox(height: 8),
              SegmentedButton<Severity>(
                key: const Key('severity'),
                segments: [for (final s in Severity.values) ButtonSegment(value: s, label: Text(s.label))],
                selected: {_severity ?? Severity.medium},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() => _severity = s.first),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _place,
                decoration: const InputDecoration(labelText: 'Lieu', hintText: 'Zone, unité, équipement'),
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('description'),
                controller: _description,
                decoration: InputDecoration(
                  labelText: 'Description',
                  hintText: 'Facultatif : l’IA ou la note vocale la rempliront',
                  alignLabelWithHint: true,
                  suffixIcon: _isAi('description') ? const AiBadge() : null,
                ),
                minLines: 3,
                maxLines: 8,
              ),
              const SizedBox(height: 12),
              Row(children: [
                const Icon(Icons.place_outlined, size: 18, color: SafeLensColors.muted),
                const SizedBox(width: 6),
                Expanded(child: Text(_gps, style: const TextStyle(color: SafeLensColors.muted, fontSize: 13))),
              ]),
              if (_error != null) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: const Color(0xFFFEF3F2), borderRadius: BorderRadius.circular(12)),
                  child: Text(_error!, style: const TextStyle(color: SafeLensColors.critical)),
                ),
              ],
            ],
          ),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: FilledButton.icon(
              key: const Key('send'),
              onPressed: _busy ? null : _send,
              icon: _busy
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                  : const Icon(Icons.send),
              label: Text(_busy ? _sendLabel : 'Envoyer', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _section(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(t, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      );
}

class _AddTile extends StatelessWidget {
  const _AddTile({super.key, this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 10),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Ink(
            width: 96,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: SafeLensColors.orange, width: 1.5),
            ),
            child: const Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.add_a_photo_outlined, color: SafeLensColors.orange, size: 28),
              SizedBox(height: 4),
              Text('Photo', style: TextStyle(color: SafeLensColors.orange, fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
      );
}

class _PhotoTile extends StatelessWidget {
  const _PhotoTile({required this.path, this.onRemove});

  final String path;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 10),
        child: Stack(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Image.file(File(path), width: 96, height: 96, fit: BoxFit.cover),
          ),
          if (onRemove != null)
            Positioned(
              top: 4,
              right: 4,
              child: Material(
                color: Colors.black54,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: onRemove,
                  child: const Padding(padding: EdgeInsets.all(4), child: Icon(Icons.close, color: Colors.white, size: 18)),
                ),
              ),
            ),
        ]),
      );
}
