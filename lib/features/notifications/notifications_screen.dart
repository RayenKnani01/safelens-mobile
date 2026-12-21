import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../../core/i18n.dart';

import '../../core/theme.dart';
import '../../core/ui.dart';
import 'app_notification.dart';

/// Mes notifications ; un appui ouvre l'incident ou l'action concernés.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key, required this.repository, required this.onOpen, this.onUnreadChanged});

  final NotificationsRepository repository;
  final Future<void> Function(AppNotification n) onOpen;
  final ValueChanged<int>? onUnreadChanged;

  @override
  State<NotificationsScreen> createState() => NotificationsScreenState();
}

class NotificationsScreenState extends State<NotificationsScreen> {
  List<AppNotification>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    try {
      final r = await widget.repository.list();
      widget.onUnreadChanged?.call(r.unread);
      if (mounted) {
        setState(() {
          _items = r.items;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _tap(AppNotification n) async {
    if (!n.read) {
      setState(() => n.read = true);
      try {
        await widget.repository.read(n.id);
      } catch (_) {}
      widget.onUnreadChanged?.call(_items?.where((x) => !x.read).length ?? 0);
    }
    await widget.onOpen(n);
  }

  Future<void> _readAll() async {
    try {
      await widget.repository.readAll();
    } catch (_) {}
    await reload();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final unread = items?.where((n) => !n.read).length ?? 0;
    return RefreshIndicator(
      onRefresh: reload,
      color: SafeLensColors.orange,
      child: CustomScrollView(slivers: [
        SliverToBoxAdapter(
          child: SizedBox(
            height: 150,
            child: GradientHeader(
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(22, 18, 12, 0),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(tr('Notifications'), style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 4),
                        Text(unread == 0 ? tr('Tout est lu') : tr('{0} non lue{1}', [unread, unread > 1 ? 's' : '']),
                            style: TextStyle(color: Colors.white.withValues(alpha: 0.9))),
                      ]),
                    ),
                    if (unread > 0)
                      TextButton(
                        onPressed: _readAll,
                        child: Text(tr('Tout lire'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                      ),
                  ]),
                ),
              ),
            ),
          ),
        ),
        if (_error != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(children: [
                Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: SafeLensColors.muted)),
                TextButton(onPressed: reload, child: Text(tr('Réessayer'))),
              ]),
            ),
          )
        else if (items == null)
          const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())))
        else if (items.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(40),
              child: Column(children: [
                const Icon(Icons.notifications_off_outlined, size: 48, color: SafeLensColors.muted),
                const SizedBox(height: 10),
                Text(tr('Aucune notification pour l’instant.'), style: const TextStyle(color: SafeLensColors.muted)),
              ]),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
            sliver: SliverList.separated(
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (_, k) {
                final n = items[k];
                return AppCard(
                  key: Key('notification-${n.id}'),
                  onTap: () => _tap(n),
                  padding: const EdgeInsets.all(14),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SoftIcon(n.icon, color: n.color, background: n.color.withValues(alpha: 0.12), size: 20),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(n.title, style: TextStyle(fontWeight: n.read ? FontWeight.w500 : FontWeight.w800)),
                        if (n.body.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(n.body, style: const TextStyle(color: SafeLensColors.muted, fontSize: 13)),
                        ],
                        const SizedBox(height: 4),
                        Text(timeAgo(n.createdAt), style: const TextStyle(color: SafeLensColors.muted, fontSize: 11.5)),
                      ]),
                    ),
                    if (!n.read)
                      Container(
                        margin: const EdgeInsets.only(top: 4, left: 6),
                        width: 9,
                        height: 9,
                        decoration: const BoxDecoration(color: SafeLensColors.orange, shape: BoxShape.circle),
                      ),
                  ]),
                ).animate(delay: (40 * k.clamp(0, 10)).ms).fadeIn(duration: 280.ms);
              },
            ),
          ),
      ]),
    );
  }
}
