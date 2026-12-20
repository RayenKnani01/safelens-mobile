import 'dart:io';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

import '../../core/theme.dart';
import 'ai_review_screen.dart';
import 'incident.dart';
import 'incidents_repository.dart';
import 'widgets/voice_recorder.dart';

class NewIncidentScreen extends StatefulWidget {
  const NewIncidentScreen({super.key, required this.repository, this.picker, this.locate = true});

  final IncidentsRepository repository;
  final ImagePicker? picker;

  /// false dans les tests (pas de GPS).
  final bool locate;

  @override
  State<NewIncidentScreen> createState() => _NewIncidentScreenState();
}

class _NewIncidentScreenState extends State<NewIncidentScreen> {
  final _formKey = GlobalKey<FormState>();
  final _draft = IncidentDraft(clientUuid: const Uuid().v4());
  final _uploaded = <String>{};
  late final ImagePicker _picker = widget.picker ?? ImagePicker();

  String _gps = 'Recherche de la position…';
  bool _busy = false;
  SubmitStep? _step;
  String? _error;

  static const _maxPhotos = 6;

  @override
  void initState() {
    super.initState();
    if (widget.locate) {
      _locate();
    } else {
      _gps = 'Position non utilisée';
    }
  }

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

  Future<void> _addPhoto(ImageSource source) async {
    final x = await _picker.pickImage(source: source, imageQuality: 80, maxWidth: 1920);
    if (x != null) setState(() => _draft.photoPaths.add(x.path));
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

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    _formKey.currentState!.save();
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    void step(SubmitStep s) => mounted ? setState(() => _step = s) : null;
    try {
      final prepared = await widget.repository.prepare(_draft, uploaded: _uploaded, onStep: step);
      AcceptedFields? accepted;
      if (prepared.aiDraft.isReady && mounted) {
        accepted = await Navigator.push<AcceptedFields>(
          context,
          MaterialPageRoute(builder: (_) => AiReviewScreen(incident: prepared)),
        );
        if (accepted == null) return; // retour arrière : le brouillon reste, rien n'est envoyé
      }
      final incident = await widget.repository.finalize(prepared, _draft, accepted: accepted, onStep: step);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${incident.reference} envoyé au superviseur')));
      Navigator.pop(context, incident);
    } catch (e) {
      if (mounted) setState(() => _error = '$e\nVos données sont conservées : appuyez à nouveau sur Envoyer.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String get _stepLabel => switch (_step) {
        SubmitStep.creating => 'Création du rapport…',
        SubmitStep.uploadingPhotos => 'Envoi des photos…',
        SubmitStep.uploadingAudio => 'Envoi de la note vocale…',
        SubmitStep.transcribing => 'Transcription de la note…',
        SubmitStep.analyzing => 'Analyse par l’IA…',
        SubmitStep.sending => 'Envoi au superviseur…',
        _ => 'Envoi…',
      };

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
                  for (final p in _draft.photoPaths)
                    _PhotoTile(path: p, onRemove: _busy ? null : () => setState(() => _draft.photoPaths.remove(p))),
                ]),
              ),
              const SizedBox(height: 20),
              _section('Note vocale'),
              VoiceRecorder(onChanged: (p) => _draft.audioPath = p),
              const SizedBox(height: 20),
              _section('Détails'),
              TextFormField(
                key: const Key('title'),
                decoration: const InputDecoration(labelText: 'Titre *', hintText: 'Ex. : Fuite sur la pompe P-102'),
                textCapitalization: TextCapitalization.sentences,
                maxLength: 150,
                validator: (v) => (v == null || v.trim().length < 3) ? 'Au moins 3 caractères' : null,
                onSaved: (v) => _draft.title = v ?? '',
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<IncidentType>(
                key: const Key('type'),
                initialValue: _draft.type,
                decoration: const InputDecoration(labelText: 'Type'),
                items: [
                  for (final t in IncidentType.values)
                    DropdownMenuItem(value: t, child: Row(children: [Icon(t.icon, size: 20), const SizedBox(width: 10), Text(t.label)])),
                ],
                onChanged: (t) => setState(() => _draft.type = t ?? IncidentType.other),
              ),
              const SizedBox(height: 16),
              const Text('Gravité', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              SegmentedButton<Severity>(
                key: const Key('severity'),
                segments: [for (final s in Severity.values) ButtonSegment(value: s, label: Text(s.label))],
                selected: {_draft.severity},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() => _draft.severity = s.first),
              ),
              const SizedBox(height: 16),
              TextFormField(
                decoration: const InputDecoration(labelText: 'Lieu', hintText: 'Zone, unité, équipement'),
                onSaved: (v) => _draft.place = v ?? '',
              ),
              const SizedBox(height: 12),
              TextFormField(
                decoration: const InputDecoration(
                  labelText: 'Description',
                  hintText: 'Facultatif : la note vocale sera transcrite ici',
                  alignLabelWithHint: true,
                ),
                minLines: 3,
                maxLines: 6,
                onSaved: (v) => _draft.description = v ?? '',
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
              onPressed: _busy ? null : _submit,
              icon: _busy
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                  : const Icon(Icons.send),
              label: Text(_busy ? _stepLabel : 'Envoyer', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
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
