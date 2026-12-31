import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import '../../core/adaptive.dart';
import '../../core/icons.dart';
import '../../core/live.dart';

import '../../core/i18n.dart';
import '../../core/motion.dart';
import '../../core/sheets.dart';
import '../../core/success.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../weather/weather_widgets.dart';
import 'permit.dart';
import 'permit_steps.dart';

/// Un permis : où il en est, ce qu'il faut faire maintenant, et l'arrêt du travail toujours à portée de main.
class PermitDetailScreen extends StatefulWidget {
  const PermitDetailScreen({super.key, required this.repository, required this.permitId, this.preview, this.picker});

  final PermitsRepository repository;
  final String permitId;
  final Permit? preview;
  final ImagePicker? picker;

  @override
  State<PermitDetailScreen> createState() => _PermitDetailScreenState();
}

class _PermitDetailScreenState extends State<PermitDetailScreen> with LiveScreen {
  @override
  Live get live => widget.repository.api.live;
  @override
  Set<String> get liveTopics => const {'permits'};
  @override
  void onLive() => _load();

  late Permit? _p = widget.preview;
  late final _picker = widget.picker ?? ImagePicker();
  String? _error;
  bool _uploading = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    // Une signature ou un arrêt peuvent venir de quelqu'un d'autre.
    _timer = Timer.periodic(const Duration(seconds: 20), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final p = await widget.repository.get(widget.permitId);
      if (mounted) {
        setState(() {
          _p = p;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  void _snack(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _apply(Permit? next, {String? success, String? notice, String? subtitle}) async {
    if (next == null || !mounted) return;
    setState(() => _p = next);
    if (success != null) await showSuccess(context, title: success, subtitle: subtitle ?? next.reference);
    if (notice != null && mounted) _snack(notice);
  }

  // ---------- étapes ----------

  Future<void> _sign(Permit p) async {
    final clash = p.conflicts.where((c) => c.incompatible).toList();
    final next = await askText(context,
        title: tr('Signer le permis'),
        hint: tr('Vous confirmez que ce travail peut se faire à cet endroit, avec les précautions listées. Votre nom et l’heure sont enregistrés.'),
        label: clash.isEmpty ? tr('Remarque') : tr('Comment ces travaux sont-ils coordonnés ?'),
        required: clash.isNotEmpty,
        before: clash.isEmpty ? null : _Conflicts(clash),
        action: tr('Je signe'),
        onSend: (t) => widget.repository.approve(p.id, t));
    await _apply(next, success: tr('Permis signé'), subtitle: next?.status == PermitStatus.hseReview ? tr('Le responsable HSE doit encore signer.') : null);
  }

  Future<void> _reject(Permit p) async => _apply(
      await askText(context, title: tr('Refuser le permis'), label: tr('Motif'), required: true, danger: true, action: tr('Refuser'), onSend: (t) => widget.repository.reject(p.id, t)),
      notice: tr('Permis refusé'));

  Future<void> _cancel(Permit p) async => _apply(
      await askText(context, title: tr('Annuler le permis'), label: tr('Motif'), danger: true, action: tr('Annuler ce permis'), onSend: (t) => widget.repository.cancel(p.id, t)),
      notice: tr('Permis annulé'));

  Future<void> _move(Permit p) async => _apply(await askReschedule(context, p, widget.repository), notice: tr('Horaires changés'));

  Future<void> _stop(Permit p) async {
    HapticFeedback.heavyImpact();
    final next = await askText(context,
        title: tr('Arrêter le travail'),
        hint: tr('Prévenez aussi l’équipe de vive voix. Le responsable et le superviseur reçoivent une alerte.'),
        label: tr('Quel est le danger ?'),
        required: true,
        danger: true,
        quick: const ['Odeur de gaz', 'EPI manquant', 'Vent trop fort', 'Zone non balisée', 'Personne blessée'],
        action: tr('Arrêter maintenant'),
        onSend: (t) => widget.repository.suspend(p.id, t));
    await _apply(next, notice: tr('Travail arrêté'));
  }

  Future<void> _resume(Permit p) async => _apply(
      await askText(context, title: tr('Autoriser la reprise'), label: tr('Ce qui a été corrigé'), action: tr('Reprendre'), onSend: (t) => widget.repository.resume(p.id, t)),
      success: tr('Reprise autorisée'));

  Future<void> _gas(Permit p) async {
    final next = await askGas(context, p, (v) => widget.repository.gasTest(p.id, v));
    final ok = next?.gasTests.lastOrNull?.ok ?? false;
    await _apply(next, notice: ok ? tr('Mesure conforme enregistrée') : tr('Hors limites : le HSE est prévenu'));
  }

  Future<void> _start(Permit p) async {
    final next = await Navigator.push<Permit>(
        context,
        appRoute<Permit>(
            (_) => PermitChecksScreen(
                title: tr('Commencer le travail'),
                intro: tr('Vérifiez chaque point sur place, avec l’équipe.'),
                items: p.checks,
                action: tr('Commencer le travail'),
                onSend: (a) => widget.repository.start(p.id, a))));
    await _apply(next, success: tr('Travail commencé'), subtitle: tr('Jusqu’à {0}', [hourText(p.endAt)]));
  }

  Future<void> _handBack(Permit p) async {
    final next = await Navigator.push<Permit>(
        context,
        appRoute<Permit>(
            (_) => PermitChecksScreen(
                title: tr('Rendre la zone'),
                intro: tr('Le superviseur viendra vérifier.'),
                items: p.closing,
                action: tr('Rendre la zone'),
                onSend: (a) => widget.repository.handBack(p.id, a))));
    await _apply(next, success: tr('Zone rendue'));
  }

  Future<void> _close(Permit p) async {
    final next = await askClose(context, p, (ok, t) => widget.repository.close(p.id, accepted: ok, comment: t));
    final closed = next?.status == PermitStatus.closed;
    await _apply(next, success: closed ? tr('Permis clos') : null, notice: closed ? null : tr('Zone à reprendre'));
  }

  Future<void> _photo(Permit p) async {
    final x = await _picker.pickImage(source: ImageSource.camera, imageQuality: 75, maxWidth: 1600, maxHeight: 1600);
    if (x == null || !mounted) return;
    setState(() => _uploading = true);
    try {
      await widget.repository.addPhoto(p.id, x.path, before: !p.started);
      await _load();
    } catch (e) {
      if (mounted) _snack(errorText(e));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  /// L'action du moment, une seule : le reste est plus discret.
  ({String key, String label, IconData icon, void Function() run})? _main(Permit p) {
    final needsGas = p.gasRequired && !p.gasReady && p.can('gasTest');
    if (p.can('approve')) return (key: 'sign', label: tr('Signer'), icon: Icons.draw_rounded, run: () => _sign(p));
    if (needsGas && (p.can('start') || p.can('resume'))) return (key: 'gas', label: tr('Mesurer le gaz'), icon: Icons.air_rounded, run: () => _gas(p));
    if (p.can('start')) return (key: 'start', label: tr('Commencer'), icon: Icons.play_arrow_rounded, run: () => _start(p));
    if (p.can('resume')) return (key: 'resume', label: tr('Autoriser la reprise'), icon: Icons.play_arrow_rounded, run: () => _resume(p));
    if (p.can('close')) return (key: 'close', label: tr('Vérifier la zone'), icon: Icons.fact_check_rounded, run: () => _close(p));
    if (p.can('handBack')) return (key: 'hand-back', label: tr('Rendre la zone'), icon: Icons.assignment_turned_in_rounded, run: () => _handBack(p));
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    if (p == null) {
      return Scaffold(
        appBar: TopBar(title: tr('Permis de travail')),
        body: _error != null ? EmptyState(icon: Icons.wifi_off_rounded, text: _error!, photo: Photos.platform, action: tr('Réessayer'), onAction: _load) : const SkeletonList(),
      );
    }
    final now = DateTime.now();
    final main = _main(p);
    final clash = p.conflicts.where((c) => c.incompatible).toList();
    return Scaffold(
      body: RefreshIndicator.adaptive(
        onRefresh: _load,
        color: SafeLensColors.orange,
        edgeOffset: 160,
        child: CustomScrollView(slivers: [
          PhotoAppBar(title: p.title, subtitle: '${p.reference} · ${permitTypeLabel(p.type)}', iosTitle: permitTypeLabel(p.type), iosSubtitle: p.title, photo: Photos.platform, dust: Dust.none),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            sliver: SliverList.list(children: [
              _StatusCard(permit: p, now: now),
              if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: TextStyle(color: SafeLensColors.muted))),
              if (p.weather.isNotEmpty) ...[
                const SizedBox(height: 12),
                WorkWeather(p.weather, action: p.can('reschedule') ? _MoveButton(onTap: () => _move(p)) : null),
              ],
              if (clash.isNotEmpty) ...[const SizedBox(height: 12), _Conflicts(clash)],
              if (p.incidents.isNotEmpty) ...[
                const SizedBox(height: 12),
                _Notice(
                  title: tr('Incidents graves encore ouverts sur ce site'),
                  lines: [for (final i in p.incidents) '${i.reference} · ${i.title}'],
                ),
              ],
              const SizedBox(height: 12),
              _Section(tr('Chantier'), [
                _Fact(Icons.place_rounded, tr('Lieu'), [p.siteName, p.zoneName, p.place].whereType<String>().join(' · ')),
                _Fact(Icons.schedule_rounded, tr('Horaires'), spanText(p.startAt, p.endAt)),
                _Fact(Icons.engineering_rounded, tr('Responsable des travaux'), p.holder ?? '—'),
                _Fact(Icons.groups_rounded, tr('Intervenants'), p.workers.join(', ')),
                if (p.company.isNotEmpty) _Fact(Icons.business_rounded, tr('Entreprise'), p.company),
                if (p.isolations.isNotEmpty) _Fact(Icons.lock_rounded, tr('Consignations'), p.isolations),
                if (p.description.isNotEmpty) _Fact(Icons.notes_rounded, tr('Détails'), p.description),
              ]),
              if (p.gasRequired || p.gasTests.isNotEmpty) ...[const SizedBox(height: 12), _GasCard(permit: p, onMeasure: p.can('gasTest') && main?.key != 'gas' ? () => _gas(p) : null)],
              const SizedBox(height: 12),
              _Section(tr('Précautions avant de commencer'), [for (final c in p.checks) _CheckRow(c)]),
              if (const {PermitStatus.handedBack, PermitStatus.closed}.contains(p.status)) ...[
                const SizedBox(height: 12),
                _Section(tr('Remise en état'), [for (final c in p.closing) _CheckRow(c)]),
              ],
              if (p.photos.isNotEmpty || p.can('photo')) ...[
                const SizedBox(height: 12),
                _Section(tr('Photos'), [_Photos(repository: widget.repository, photos: p.photos, busy: _uploading, onAdd: p.can('photo') ? () => _photo(p) : null)]),
              ],
              const SizedBox(height: 12),
              _Section(tr('Signatures et suivi'), [for (final e in p.events.reversed) _EventRow(e)]),
              if (p.can('reschedule') && p.weather.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: TextButton(key: const Key('move'), onPressed: () => _move(p), child: Text(tr('Changer les horaires'))),
                ),
              if (p.can('cancel'))
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: TextButton(key: const Key('cancel'), onPressed: () => _cancel(p), child: Text(tr('Annuler le permis'))),
                ),
            ]),
          ),
        ]),
      ),
      bottomNavigationBar: main == null && !p.can('suspend')
          ? null
          : BottomActions(
              bar: BoxDecoration(color: SafeLensColors.card, boxShadow: [BoxShadow(color: SafeLensColors.night.withValues(alpha: 0.08), blurRadius: 24, offset: const Offset(0, -4))]),
              child: SafeArea(
                minimum: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: Row(children: [
                  if (p.can('suspend')) Expanded(child: _StopButton(onTap: () => _stop(p))),
                  if (p.can('reject')) Expanded(child: _QuietButton(key: const Key('reject'), label: tr('Refuser'), onTap: () => _reject(p))),
                  if ((p.can('suspend') || p.can('reject')) && main != null) const SizedBox(width: 10),
                  if (main != null)
                    Expanded(flex: p.can('reject') ? 2 : 1, child: GradientButton(key: Key('main-${main.key}'), label: main.label, icon: main.icon, onPressed: main.run)),
                ]),
              ),
            ),
    );
  }
}

class _MoveButton extends StatelessWidget {
  const _MoveButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        key: const Key('move'),
        onPressed: onTap,
        style: OutlinedButton.styleFrom(backgroundColor: SafeLensColors.card, foregroundColor: SafeLensColors.ink, minimumSize: const Size.fromHeight(48), side: isIos ? BorderSide.none : BorderSide(color: SafeLensColors.line)),
        icon: const AppIcon(Icons.edit_calendar_rounded, size: 19),
        label: Text(tr('Changer les horaires')),
      );
}

class _StopButton extends StatelessWidget {
  const _StopButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GradientButton(
        key: const Key('stop'),
        label: tr('Arrêter'),
        icon: Icons.back_hand_rounded,
        onPressed: onTap,
        gradient: stopGradient,
        glow: SafeLensColors.red,
      );
}

class _QuietButton extends StatelessWidget {
  const _QuietButton({super.key, required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          minimumSize: Size.fromHeight(isIos ? 52 : 56),
          foregroundColor: isIos ? SafeLensColors.stop : SafeLensColors.readable(SafeLensColors.red),
          side: isIos ? BorderSide.none : BorderSide(color: SafeLensColors.line, width: 1.5),
          textStyle: TextStyle(fontFamily: SafeLensTheme.font, fontSize: 16, fontWeight: FontWeight.w700),
        ),
        child: Text(label),
      );
}

/// Pastille d'état.
class PermitChip extends StatelessWidget {
  const PermitChip(this.status, {super.key});
  final PermitStatus status;

  @override
  Widget build(BuildContext context) {
    final bg = Color.alphaBlend(status.color.withValues(alpha: 0.14), SafeLensColors.card);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Text(status.label, style: TextStyle(color: SafeLensColors.readable(status.color, on: bg), fontWeight: FontWeight.w700, fontSize: 12.5)),
    );
  }
}

/// Barre du temps écoulé : verte, ambre dans la dernière demi-heure, rouge une fois dépassée.
class PermitTimeBar extends StatelessWidget {
  const PermitTimeBar({super.key, required this.permit, required this.now, this.height = 6});

  final Permit permit;
  final DateTime now;
  final double height;

  @override
  Widget build(BuildContext context) {
    final left = permit.endAt.difference(now);
    return LinearProgressIndicator(
      value: permit.progress(now),
      minHeight: height,
      borderRadius: BorderRadius.circular(height),
      backgroundColor: SafeLensColors.line,
      color: left.isNegative ? SafeLensColors.red : left.inMinutes < 30 ? SafeLensColors.amber : SafeLensColors.teal,
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.permit, required this.now});

  final Permit permit;
  final DateTime now;

  String get _next {
    final p = permit;
    switch (p.status) {
      case PermitStatus.requested:
        return p.can('approve') ? tr('Vérifiez les précautions, puis signez.') : tr('Un superviseur du site doit signer. Le travail ne commence pas avant.');
      case PermitStatus.hseReview:
        return p.can('approve') ? tr('Vérifiez les précautions, puis signez.') : tr('Le responsable HSE doit signer. Le travail ne commence pas avant.');
      case PermitStatus.approved:
        if (!p.can('start')) return tr('Le responsable des travaux peut commencer.');
        return p.gasRequired && !p.gasReady ? tr('Mesurez le gaz sur place, puis confirmez les précautions.') : tr('Confirmez les précautions sur place pour commencer.');
      case PermitStatus.active:
        return tr('Au moindre danger, arrêtez le travail : tout le monde en a le droit.');
      case PermitStatus.suspended:
        if (p.can('resume')) return p.gasRequired && !p.gasReady ? tr('Refaites une mesure de gaz avant de reprendre.') : tr('Vérifiez que le danger a disparu avant de reprendre.');
        return tr('Personne ne travaille avant la décision du superviseur ou du HSE.');
      case PermitStatus.expired:
        return p.overdue ? tr('L’heure est dépassée : arrêtez, mettez la zone en sécurité et rendez-la.') : tr('Ce permis n’a pas été utilisé. Demandez-en un nouveau.');
      case PermitStatus.handedBack:
        return p.can('close') ? tr('Allez voir la zone, puis fermez le permis.') : tr('Le superviseur doit vérifier la zone.');
      case PermitStatus.closed:
        return tr('Zone vérifiée, travail terminé.');
      case PermitStatus.rejected || PermitStatus.cancelled:
        return tr('Ce travail ne doit pas être fait avec ce permis.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = permit;
    final stopped = p.status == PermitStatus.suspended || p.overdue;
    final reason = p.status == PermitStatus.suspended || p.status == PermitStatus.rejected
        ? p.events.where((e) => const {'suspended', 'hand_back_refused', 'rejected'}.contains(e.event)).lastOrNull?.comment ?? ''
        : '';
    return Container(
      key: const Key('permit-status'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: SafeLensColors.card,
        borderRadius: BorderRadius.circular(22),
        boxShadow: SafeLensShadows.card,
        border: stopped ? Border.all(color: SafeLensColors.red, width: 2) : null,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 6, children: [
          PermitChip(p.status),
          if (p.running)
            Text(p.timeLeft(now), style: TextStyle(fontWeight: FontWeight.w700, color: p.overdue ? SafeLensColors.readable(SafeLensColors.red) : SafeLensColors.ink)),
        ]),
        if (p.running) ...[const SizedBox(height: 12), PermitTimeBar(permit: p, now: now, height: 8)],
        const SizedBox(height: 14),
        _Steps(permit: p),
        const SizedBox(height: 14),
        if (reason.isNotEmpty) ...[
          Text(reason, style: TextStyle(fontWeight: FontWeight.w700, height: 1.35, color: SafeLensColors.readable(SafeLensColors.red))),
          const SizedBox(height: 6),
        ],
        Text(_next, style: const TextStyle(fontWeight: FontWeight.w600, height: 1.4)),
      ]),
    );
  }
}

/// Parcours du permis en points : où il est, ce qui reste.
class _Steps extends StatelessWidget {
  const _Steps({required this.permit});
  final Permit permit;

  @override
  Widget build(BuildContext context) {
    final p = permit;
    final names = [tr('Demande'), tr('Superviseur'), if (p.needsHse) tr('HSE'), tr('Travail'), tr('Rendu'), tr('Clos')];
    final hse = p.needsHse ? 1 : 0;
    // Nombre d'étapes terminées.
    final done = switch (p.status) {
      PermitStatus.requested || PermitStatus.rejected || PermitStatus.cancelled => 1,
      PermitStatus.hseReview => 2,
      PermitStatus.approved || PermitStatus.active || PermitStatus.suspended => 2 + hse,
      PermitStatus.expired => p.started ? 2 + hse : 1,
      PermitStatus.handedBack => 4 + hse,
      PermitStatus.closed => 5 + hse,
    };
    final live = p.running || p.status == PermitStatus.handedBack;
    return Semantics(
      label: done < names.length ? tr('Étape : {0}', [names[done]]) : tr('Clos'),
      excludeSemantics: true,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final (i, name) in names.indexed)
          Expanded(
            child: Column(children: [
              Row(children: [
                Expanded(child: Container(height: 3, color: i == 0 ? Colors.transparent : i <= done && (live || i < done) ? SafeLensColors.teal : SafeLensColors.line)),
                Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i < done ? SafeLensColors.teal : SafeLensColors.card,
                    border: Border.all(color: i < done ? SafeLensColors.teal : i == done && live ? p.status.color : SafeLensColors.line, width: i == done && live ? 5 : 2),
                  ),
                  child: i < done ? const AppIcon(Icons.check_rounded, size: 13, color: Colors.white) : null,
                ),
                Expanded(child: Container(height: 3, color: i == names.length - 1 ? Colors.transparent : i < done && (live || i < done - 1) ? SafeLensColors.teal : SafeLensColors.line)),
              ]),
              const SizedBox(height: 5),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(name,
                      style: TextStyle(fontSize: 11, fontWeight: i == done && live ? FontWeight.w700 : FontWeight.w500, color: i == done && live ? SafeLensColors.ink : SafeLensColors.muted)),
                ),
              ),
            ]),
          ),
      ]),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title, this.children);
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [SectionTitle(title), const SizedBox(height: 10), ...children]),
      );
}

class _Fact extends StatelessWidget {
  const _Fact(this.icon, this.label, this.value);
  final IconData icon;
  final String label, value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          AppIcon(icon, size: 20, color: SafeLensColors.petrol),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: TextStyle(color: SafeLensColors.muted, fontSize: 12.5)),
              Text(value, style: const TextStyle(fontWeight: FontWeight.w600, height: 1.35)),
            ]),
          ),
        ]),
      );
}

class _CheckRow extends StatelessWidget {
  const _CheckRow(this.check);
  final Check check;

  @override
  Widget build(BuildContext context) {
    final c = check;
    final (icon, color) = switch (c.value) {
      'ok' => (Icons.check_circle_rounded, SafeLensColors.teal),
      'na' => (Icons.remove_circle_outline_rounded, SafeLensColors.petrol),
      _ => (Icons.circle_outlined, SafeLensColors.muted),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        AppIcon(icon, size: 20, color: color),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(c.text, style: const TextStyle(height: 1.35)),
            if (c.value == 'na') Text('${tr('Sans objet')} : ${c.comment}', style: TextStyle(color: SafeLensColors.muted, fontSize: 12.5)),
          ]),
        ),
      ]),
    );
  }
}

class _GasCard extends StatelessWidget {
  const _GasCard({required this.permit, required this.onMeasure});
  final Permit permit;
  final VoidCallback? onMeasure;

  @override
  Widget build(BuildContext context) {
    final last = permit.gasTests.lastOrNull;
    return AppCard(
      key: const Key('gas-card'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SectionTitle(tr('Gaz'), action: onMeasure == null ? null : tr('Nouvelle mesure'), onAction: onMeasure),
        const SizedBox(height: 10),
        if (last == null)
          Text(tr('Pas encore mesuré.'), style: TextStyle(color: SafeLensColors.muted))
        else ...[
          Row(children: [
            for (final (i, g) in Gas.values.indexed) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(child: _GasTile(gas: g, value: last.values[g]!, limits: permit.gasLimits)),
            ],
          ]),
          const SizedBox(height: 10),
          Text('${last.ok ? tr('Conforme') : tr('Hors limites')} · ${hourText(last.at)}${last.by == null ? '' : ' · ${last.by}'}',
              style: TextStyle(fontWeight: FontWeight.w700, color: SafeLensColors.readable(last.ok ? SafeLensColors.teal : SafeLensColors.red))),
          if (permit.gasTests.length > 1) Text(tr('{0} mesures en tout', [permit.gasTests.length]), style: TextStyle(color: SafeLensColors.muted, fontSize: 12.5)),
        ],
      ]),
    );
  }
}

class _GasTile extends StatelessWidget {
  const _GasTile({required this.gas, required this.value, required this.limits});
  final Gas gas;
  final double value;
  final GasLimits limits;

  static const _short = {Gas.o2: 'O₂ %', Gas.lel: 'LIE %', Gas.h2s: 'H₂S ppm', Gas.co: 'CO ppm'};

  @override
  Widget build(BuildContext context) {
    final ok = limits.ok(gas, value);
    final bg = ok ? SafeLensColors.softTeal : SafeLensColors.softRed;
    return Semantics(
      label: '${gas.label} ${number(value)} ${gas.unit}, ${limits.text(gas)}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
        child: Column(children: [
          FittedBox(child: Text(number(value), style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: SafeLensColors.readable(ok ? SafeLensColors.teal : SafeLensColors.red, on: bg)))),
          Text(_short[gas]!, style: TextStyle(fontSize: 11, color: SafeLensColors.muted, fontWeight: FontWeight.w600)),
        ]),
      ),
    );
  }
}

class _Conflicts extends StatelessWidget {
  const _Conflicts(this.items);
  final List<PermitConflict> items;

  @override
  Widget build(BuildContext context) => _Notice(
        key: const Key('conflicts'),
        title: tr('Travaux incompatibles au même moment sur ce site'),
        lines: [for (final c in items) '${c.reference} · ${permitTypeLabel(c.type)} · ${c.place}'],
      );
}

class _Notice extends StatelessWidget {
  const _Notice({super.key, required this.title, required this.lines});
  final String title;
  final List<String> lines;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: SafeLensColors.softAmber, borderRadius: BorderRadius.circular(18), border: Border.all(color: SafeLensColors.amber.withValues(alpha: 0.6))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          AppIcon(Icons.warning_amber_rounded, color: SafeLensColors.readable(SafeLensColors.amber, on: SafeLensColors.softAmber)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w700, height: 1.3)),
              for (final l in lines) Padding(padding: const EdgeInsets.only(top: 4), child: Text(l, style: const TextStyle(fontSize: 13.5, height: 1.35))),
            ]),
          ),
        ]),
      );
}

class _Photos extends StatelessWidget {
  const _Photos({required this.repository, required this.photos, required this.busy, required this.onAdd});
  final PermitsRepository repository;
  final List<PermitPhoto> photos;
  final bool busy;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (photos.isNotEmpty)
          FutureBuilder<Map<String, String>>(
            future: repository.api.authHeaders(),
            builder: (_, h) => Wrap(spacing: 10, runSpacing: 10, children: [
              for (final p in photos)
                Column(children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: SizedBox(
                      width: 92,
                      height: 92,
                      child: h.hasData
                          ? Image.network(repository.api.absolute(p.url),
                              headers: h.data, fit: BoxFit.cover, errorBuilder: (_, __, ___) => ColoredBox(color: SafeLensColors.line, child: const AppIcon(Icons.broken_image_outlined)))
                          : ColoredBox(color: SafeLensColors.line),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(p.before ? tr('Avant') : tr('Après'), style: TextStyle(fontSize: 12, color: SafeLensColors.muted, fontWeight: FontWeight.w600)),
                ]),
            ]),
          ),
        if (onAdd != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const Key('add-photo'),
              onPressed: busy ? null : onAdd,
              icon: busy ? const Spinner(size: 18) : const AppIcon(Icons.add_a_photo_rounded),
              label: Text(tr('Prendre une photo')),
            ),
          ),
      ]);
}

class _EventRow extends StatelessWidget {
  const _EventRow(this.event);
  final PermitEvent event;

  @override
  Widget build(BuildContext context) {
    final e = event;
    final bad = const {'gas_bad', 'suspended', 'expired', 'rejected', 'hand_back_refused'}.contains(e.event);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(width: 10, height: 10, margin: const EdgeInsets.only(top: 5), decoration: BoxDecoration(shape: BoxShape.circle, color: bad ? SafeLensColors.red : SafeLensColors.teal)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(permitEventLabel(e.event), style: const TextStyle(fontWeight: FontWeight.w700)),
            Text('${dayText(e.at)} ${hourText(e.at)} · ${e.by ?? tr('DerrickSafe, automatique')}', style: TextStyle(color: SafeLensColors.muted, fontSize: 12.5)),
            if (e.comment.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(e.comment, style: const TextStyle(height: 1.35))),
          ]),
        ),
      ]),
    );
  }
}
