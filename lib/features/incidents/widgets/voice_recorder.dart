import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../../core/theme.dart';

/// Enregistre une note vocale (AAC .m4a). [onChanged] reçoit le chemin, ou null si supprimée.
class VoiceRecorder extends StatefulWidget {
  const VoiceRecorder({super.key, required this.onChanged, this.maxDuration = const Duration(minutes: 3)});

  final ValueChanged<String?> onChanged;
  final Duration maxDuration;

  @override
  State<VoiceRecorder> createState() => _VoiceRecorderState();
}

class _VoiceRecorderState extends State<VoiceRecorder> {
  final _recorder = AudioRecorder();
  Timer? _ticker;
  Duration _elapsed = Duration.zero;
  bool _recording = false;
  String? _path;
  String? _error;

  @override
  void dispose() {
    _ticker?.cancel();
    _recorder.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    setState(() => _error = null);
    if (!await _recorder.hasPermission()) {
      setState(() => _error = 'Autorisez le micro dans les réglages du téléphone.');
      return;
    }
    final dir = await getTemporaryDirectory();
    final path = '${dir.path}${Platform.pathSeparator}note_${DateTime.now().millisecondsSinceEpoch}.m4a';
    await _recorder.start(const RecordConfig(encoder: AudioEncoder.aacLc, sampleRate: 16000, numChannels: 1), path: path);
    _elapsed = Duration.zero;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() => _elapsed += const Duration(seconds: 1));
      if (_elapsed >= widget.maxDuration) _stop();
    });
    setState(() => _recording = true);
  }

  Future<void> _stop() async {
    _ticker?.cancel();
    final path = await _recorder.stop();
    setState(() {
      _recording = false;
      _path = path;
    });
    widget.onChanged(path);
  }

  void _delete() {
    final p = _path;
    if (p != null) File(p).delete().ignore();
    setState(() {
      _path = null;
      _elapsed = Duration.zero;
    });
    widget.onChanged(null);
  }

  String get _time => '${_elapsed.inMinutes}:${(_elapsed.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final hasNote = _path != null && !_recording;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _recording ? SafeLensColors.critical : const Color(0xFFE3E8EF)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          SizedBox(
            width: 56,
            height: 56,
            child: FilledButton(
              key: const Key('record'),
              style: FilledButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(56, 56),
                shape: const CircleBorder(),
                backgroundColor: _recording ? SafeLensColors.critical : SafeLensColors.orange,
              ),
              onPressed: hasNote ? null : (_recording ? _stop : _start),
              child: Icon(_recording ? Icons.stop : Icons.mic, size: 28, semanticLabel: _recording ? 'Arrêter' : 'Enregistrer'),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                _recording ? 'Enregistrement… $_time' : hasNote ? 'Note vocale ($_time)' : 'Note vocale',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              Text(
                _recording
                    ? 'Décrivez ce que vous voyez, puis appuyez sur stop.'
                    : hasNote
                        ? 'Elle sera transcrite automatiquement.'
                        : 'Derja, français ou anglais.',
                style: const TextStyle(color: SafeLensColors.muted, fontSize: 13),
              ),
            ]),
          ),
          if (hasNote)
            IconButton(tooltip: 'Supprimer la note', onPressed: _delete, icon: const Icon(Icons.delete_outline)),
        ]),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: const TextStyle(color: SafeLensColors.critical)),
        ],
      ]),
    );
  }
}
