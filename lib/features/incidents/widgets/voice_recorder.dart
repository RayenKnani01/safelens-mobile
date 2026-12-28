import 'dart:async';
import 'dart:io';
import '../../../core/i18n.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import '../../../core/icons.dart';

import '../../../core/theme.dart';

/// Enregistre une note vocale (AAC .m4a). [onChanged] reçoit le chemin, ou null si supprimée.
class VoiceRecorder extends StatefulWidget {
  const VoiceRecorder({
    super.key,
    required this.onChanged,
    this.maxDuration = const Duration(minutes: 3),
    this.uncompressed = false,
    @visibleForTesting this.recorder,
    @visibleForTesting this.folder,
  });

  final ValueChanged<String?> onChanged;
  final Duration maxDuration;
  /// Enregistre en WAV : le téléphone sait alors lire la note lui-même, sans réseau.
  final bool uncompressed;
  final AudioRecorder? recorder;
  final Directory? folder;

  /// Sous cette taille, le fichier ne contient que son en-tête : aucun son n'a été enregistré.
  static const minBytes = 1000;

  /// Réglages d'enregistrement. L'encodeur d'Apple n'accepte pas l'AAC à 16 kHz avec les 128 kbit/s par
  /// défaut du paquet : il laisse un fichier de 28 octets, sans signaler d'erreur. D'où 44,1 kHz et 64 kbit/s.
  /// [wav] : sans encodeur, si l'AAC échoue quand même sur un appareil.
  @visibleForTesting
  static RecordConfig config({required bool ios, required bool wav}) => wav
      ? const RecordConfig(encoder: AudioEncoder.wav, sampleRate: 16000, numChannels: 1)
      : ios
          ? const RecordConfig(encoder: AudioEncoder.aacLc, sampleRate: 44100, bitRate: 64000, numChannels: 1)
          : const RecordConfig(encoder: AudioEncoder.aacLc, sampleRate: 16000, numChannels: 1);

  @override
  State<VoiceRecorder> createState() => _VoiceRecorderState();
}

class _VoiceRecorderState extends State<VoiceRecorder> {
  late final _recorder = widget.recorder ?? AudioRecorder();
  Timer? _ticker;
  Duration _elapsed = Duration.zero;
  bool _recording = false;
  String? _path;
  String? _error;

  /// Passe à true après un enregistrement vide : le suivant se fait sans encodeur.
  bool _failed = false;
  bool get _wav => _failed || widget.uncompressed;
  StreamSubscription<Amplitude>? _amp;

  /// Niveaux sonores récents (0 à 1), pour la forme d'onde.
  final List<double> _levels = [];
  static const _bars = 34;

  @override
  void dispose() {
    _ticker?.cancel();
    _amp?.cancel();
    _recorder.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    setState(() => _error = null);
    try {
      if (!await _recorder.hasPermission()) {
        _fail(tr('Autorisez le micro dans les réglages du téléphone.'));
        return;
      }
      final dir = widget.folder ?? await getTemporaryDirectory();
      final path = '${dir.path}${Platform.pathSeparator}note_${DateTime.now().millisecondsSinceEpoch}.${_wav ? 'wav' : 'm4a'}';
      await _recorder.start(VoiceRecorder.config(ios: defaultTargetPlatform == TargetPlatform.iOS, wav: _wav), path: path);
    } catch (_) {
      _failed = true;
      _fail(tr('L’enregistrement n’a pas démarré. Réessayez.'));
      return;
    }
    if (!mounted) return;
    _elapsed = Duration.zero;
    _levels.clear();
    _amp = _recorder.onAmplitudeChanged(const Duration(milliseconds: 90)).listen((a) {
      // dBFS : -60 (silence) … 0 (fort)
      final v = ((a.current + 50) / 50).clamp(0.06, 1.0);
      setState(() {
        _levels.add(v);
        if (_levels.length > 400) _levels.removeAt(0);
      });
    });
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() => _elapsed += const Duration(seconds: 1));
      if (_elapsed >= widget.maxDuration) _stop();
    });
    setState(() => _recording = true);
  }

  Future<void> _stop() async {
    _ticker?.cancel();
    await _amp?.cancel();
    _amp = null;
    final path = await _recorder.stop();
    if (!mounted) return;
    if (_isEmpty(path)) {
      if (path != null) File(path).delete().ignore();
      _failed = true;
      _elapsed = Duration.zero;
      _levels.clear();
      _fail(tr('Aucun son enregistré. Réessayez.'));
      return;
    }
    setState(() {
      _recording = false;
      _path = path;
    });
    widget.onChanged(path);
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _recording = false;
      _error = message;
    });
  }

  static bool _isEmpty(String? path) {
    if (path == null) return true;
    try {
      return File(path).lengthSync() < VoiceRecorder.minBytes;
    } on FileSystemException {
      return true;
    }
  }

  void _delete() {
    final p = _path;
    if (p != null) File(p).delete().ignore();
    setState(() {
      _path = null;
      _elapsed = Duration.zero;
      _levels.clear();
    });
    widget.onChanged(null);
  }

  String get _time => '${_elapsed.inMinutes}:${(_elapsed.inSeconds % 60).toString().padLeft(2, '0')}';

  /// [_bars] barres : en direct les derniers niveaux, après l'enregistrement un résumé de toute la note.
  List<double> get _shown {
    if (_levels.isEmpty) return List.filled(_bars, 0.08);
    if (_recording) {
      final tail = _levels.length > _bars ? _levels.sublist(_levels.length - _bars) : _levels;
      return [...List.filled(_bars - tail.length, 0.08), ...tail];
    }
    return [
      for (var i = 0; i < _bars; i++) _levels[(i * _levels.length / _bars).floor().clamp(0, _levels.length - 1)],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final hasNote = _path != null && !_recording;
    final active = _recording || hasNote;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: SafeLensColors.card,
        borderRadius: BorderRadius.circular(isIos ? SafeLensRadius.card : 24),
        border: Border.all(color: _recording ? SafeLensColors.pink : Colors.transparent, width: 1.5),
        boxShadow: _recording ? SafeLensShadows.glow(SafeLensColors.pink) : SafeLensShadows.card,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          _RecordButton(
            recording: _recording,
            enabled: !hasNote,
            onTap: hasNote ? null : (_recording ? _stop : _start),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                _recording ? tr('Enregistrement… {0}', [_time]) : hasNote ? tr('Note vocale · {0}', [_time]) : tr('Appuyez pour parler'),
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
              ),
              const SizedBox(height: 2),
              Text(
                _recording
                    ? tr('Décrivez ce que vous voyez, puis appuyez sur stop.')
                    : hasNote
                        ? tr('Elle complète le rapport.')
                        : tr('Décrivez le danger avec vos mots.'),
                style: TextStyle(color: SafeLensColors.muted, fontSize: 12.5),
              ),
            ]),
          ),
          if (hasNote)
            IconButton(
              tooltip: tr('Supprimer la note'),
              onPressed: _delete,
              icon: const AppIcon(Icons.delete_outline_rounded, color: SafeLensColors.red),
            ),
        ]),
        AnimatedSize(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          child: active
              ? Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: SizedBox(height: 44, child: _Waveform(levels: _shown, live: _recording)),
                )
              : const SizedBox(width: double.infinity),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: const TextStyle(color: SafeLensColors.red)),
        ],
      ]),
    );
  }
}

/// Bouton micro rond en dégradé, avec un halo qui pulse pendant l'enregistrement.
class _RecordButton extends StatefulWidget {
  const _RecordButton({required this.recording, required this.enabled, this.onTap});

  final bool recording;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  State<_RecordButton> createState() => _RecordButtonState();
}

class _RecordButtonState extends State<_RecordButton> with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));

  @override
  void didUpdateWidget(_RecordButton old) {
    super.didUpdateWidget(old);
    if (widget.recording && !_pulse.isAnimating) {
      _pulse.repeat();
    } else if (!widget.recording) {
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.recording ? tr('Arrêter') : tr('Enregistrer'),
      child: GestureDetector(
        key: const Key('record'),
        onTap: widget.onTap,
        child: SizedBox(
          width: 60,
          height: 60,
          child: AnimatedBuilder(
            animation: _pulse,
            builder: (_, child) => Stack(alignment: Alignment.center, children: [
              if (widget.recording)
                Container(
                  width: 60 + 22 * _pulse.value,
                  height: 60 + 22 * _pulse.value,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: SafeLensColors.pink.withValues(alpha: 0.35 * (1 - _pulse.value)),
                  ),
                ),
              child!,
            ]),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: widget.enabled
                    ? (widget.recording
                        ? const LinearGradient(colors: [SafeLensColors.pink, SafeLensColors.red])
                        : SafeLensGradients.brand)
                    : const LinearGradient(colors: [SafeLensColors.teal, Color(0xFF0EA5E9)]),
                boxShadow: SafeLensShadows.glow(widget.recording ? SafeLensColors.pink : SafeLensColors.orange),
              ),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                child: AppIcon(
                  widget.recording ? Icons.stop_rounded : (widget.enabled ? Icons.mic_rounded : Icons.check_rounded),
                  key: ValueKey('${widget.recording}${widget.enabled}'),
                  color: Colors.white,
                  size: 28,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Waveform extends StatelessWidget {
  const _Waveform({required this.levels, required this.live});

  final List<double> levels;
  final bool live;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (_, c) {
          final w = c.maxWidth / levels.length;
          return Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            for (var i = 0; i < levels.length; i++)
              SizedBox(
                width: w,
                child: Center(
                  child: AnimatedContainer(
                    duration: Duration(milliseconds: live ? 90 : 400),
                    curve: Curves.easeOut,
                    width: (w * 0.55).clamp(2, 6),
                    height: 4 + 40 * levels[i],
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(4),
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [SafeLensColors.orange, SafeLensColors.pink, SafeLensColors.violet],
                      ),
                    ),
                  ),
                ),
              ),
          ]);
        },
      );
}
