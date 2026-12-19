import 'package:flutter/material.dart';

import '../../models/app_models.dart';
import '../../models/project_video.dart';
import '../../services/portal_repository.dart';
import '../../services/user_facing_error.dart';
import '../../widgets/instagram_preview.dart';
import '../../widgets/website_blurred_background.dart';

Future<void> showProjectVideosSheet(
  BuildContext context, {
  required PortalRepository repository,
  required List<Customer> customers,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Theme.of(context).colorScheme.surface,
  builder: (_) =>
      ProjectVideosSheet(repository: repository, customers: customers),
);

/// Lets full staff attach Instagram links to a project customers belong to.
class ProjectVideosSheet extends StatefulWidget {
  const ProjectVideosSheet({
    super.key,
    required this.repository,
    required this.customers,
  });

  final PortalRepository repository;
  final List<Customer> customers;

  @override
  State<ProjectVideosSheet> createState() => _ProjectVideosSheetState();
}

class _ProjectVideosSheetState extends State<ProjectVideosSheet> {
  final _link = TextEditingController();
  final _title = TextEditingController();
  List<ProjectVideo> _videos = [];
  String? _project;
  String? _error;
  bool _busy = false;

  /// Project key → name and number of customers who will see its videos.
  late final Map<String, ({String name, int customers})> _projects = () {
    final result = <String, ({String name, int customers})>{};
    for (final customer in widget.customers) {
      final name = customer.projectName?.trim() ?? '';
      final key = projectKey(name);
      if (key.isEmpty) continue;
      final known = result[key];
      result[key] = (
        name: known?.name ?? name,
        customers:
            (known?.customers ?? 0) + (customer.contractPending ? 0 : 1),
      );
    }
    final sorted = result.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    return Map.fromEntries(sorted);
  }();

  @override
  void initState() {
    super.initState();
    _run(() async {});
  }

  @override
  void dispose() {
    _link.dispose();
    _title.dispose();
    super.dispose();
  }

  /// Runs [action], then shows the list as the server now has it.
  Future<bool> _run(Future<void> Function() action) async {
    if (_busy) return false;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      final videos = await widget.repository.loadProjectVideos();
      if (mounted) setState(() => _videos = videos);
      return true;
    } catch (error) {
      if (mounted) setState(() => _error = userFacingError(error));
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add() async {
    final project = _projects[_project];
    final url = normalizeInstagramVideoUrl(_link.text);
    if (project == null || url == null) {
      setState(
        () => _error = project == null
            ? 'Önce projeyi seçin.'
            : 'Geçerli bir Instagram video bağlantısı girin. Örnek: instagram.com/reel/…',
      );
      return;
    }
    final added = await _run(
      () => widget.repository.addProjectVideo(
        projectName: project.name,
        title: _title.text,
        url: url,
      ),
    );
    if (!added || !mounted) return;
    _link.clear();
    _title.clear();
  }

  Future<void> _delete(ProjectVideo video) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Video kaldırılsın mı?'),
        content: Text(
          '“${video.displayTitle}” artık ${video.projectName} müşterilerine gösterilmez. Instagram gönderisi silinmez.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            style: TextButton.styleFrom(
              foregroundColor: AppGlass.textPrimary(context),
            ),
            child: const Text('Vazgeç'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('Kaldır'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await _run(() => widget.repository.deleteProjectVideo(video.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = _project == null
        ? _videos
        : _videos.where((v) => projectKey(v.projectName) == _project).toList();
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .88,
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          18,
          18,
          18,
          18 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        children: [
          Text(
            'İnşa süreci videoları',
            style: TextStyle(
              color: AppGlass.textPrimary(context),
              fontWeight: FontWeight.w800,
              fontSize: 20,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Eklediğiniz video yalnızca seçtiğiniz projenin müşterilerine, Evim ekranında gösterilir. Instagram gönderisi herkese açık olmalıdır.',
            style: TextStyle(
              color: AppGlass.textSecondary(context),
              fontSize: 12,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _project,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Proje'),
            items: [
              for (final entry in _projects.entries)
                DropdownMenuItem(
                  value: entry.key,
                  child: Text(
                    '${entry.value.name} · ${entry.value.customers} müşteri',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: _busy
                ? null
                : (value) => setState(() {
                    _project = value;
                    _error = null;
                  }),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _link,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'Instagram bağlantısı',
              hintText: 'https://www.instagram.com/reel/…',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _title,
            maxLength: 120,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Başlık (isteğe bağlı)',
              hintText: 'Örneğin: B Blok kaba inşaat tamamlandı',
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          FilledButton.icon(
            onPressed: _busy ? null : _add,
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFE11D48),
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.add),
            label: const Text('Videoyu ekle'),
          ),
          const SizedBox(height: 14),
          if (_busy) const LinearProgressIndicator(),
          for (final video in visible)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.play_circle_outline),
              title: Text(video.displayTitle),
              subtitle: Text(
                '${video.projectName}\n${projectVideoLabel(video.url)}',
              ),
              onTap: () => openInstagram(context, video.url),
              trailing: IconButton(
                tooltip: 'Videoyu kaldır',
                onPressed: _busy ? null : () => _delete(video),
                icon: const Icon(Icons.delete_outline),
              ),
            ),
          if (!_busy && _error == null && visible.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Text(
                _project == null
                    ? 'Henüz video eklenmedi.'
                    : 'Bu projeye henüz video eklenmedi.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppGlass.textSecondary(context)),
              ),
            ),
        ],
      ),
    );
  }
}
