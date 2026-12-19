import 'package:flutter/material.dart';

import '../models/project_video.dart';
import '../services/portal_repository.dart';
import 'instagram_preview.dart';
import 'website_blurred_background.dart';

/// Construction videos of the customer's own project. Takes no space while the
/// project has none.
class ProjectVideosSection extends StatefulWidget {
  const ProjectVideosSection({
    super.key,
    required this.repository,
    required this.projectName,
  });

  final PortalRepository repository;
  final String projectName;

  @override
  State<ProjectVideosSection> createState() => _ProjectVideosSectionState();
}

class _ProjectVideosSectionState extends State<ProjectVideosSection> {
  late Future<List<ProjectVideo>> _videos = _load();

  /// Newest post first, whatever order the links were added in.
  Future<List<ProjectVideo>> _load() async {
    final videos = [
      ...await widget.repository.loadProjectVideos(
        projectName: widget.projectName,
      ),
    ];
    final oldest = DateTime.utc(0);
    DateTime posted(ProjectVideo video) =>
        instagramPostDate(video.url) ?? oldest;
    return videos..sort((a, b) => posted(b).compareTo(posted(a)));
  }

  @override
  void didUpdateWidget(ProjectVideosSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.projectName != widget.projectName) _videos = _load();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<ProjectVideo>>(
    future: _videos,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const SizedBox.shrink();
      }
      final videos = snapshot.data ?? const <ProjectVideo>[];
      if (videos.isEmpty && !snapshot.hasError) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 11),
              child: Text(
                'İnşa sürecinden',
                style: TextStyle(
                  color: AppGlass.textPrimary(context),
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.25,
                ),
              ),
            ),
            if (snapshot.hasError)
              TextButton.icon(
                onPressed: () => setState(() {
                  _videos = _load();
                }),
                style: TextButton.styleFrom(
                  foregroundColor: AppGlass.textPrimary(context),
                ),
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Videolar yüklenemedi. Tekrar dene'),
              )
            else
              LayoutBuilder(
                builder: (context, constraints) {
                  // With several videos the next card stays partly visible.
                  final width = videos.length == 1
                      ? constraints.maxWidth.clamp(0.0, 360.0)
                      : (constraints.maxWidth * .82).clamp(0.0, 300.0);
                  final preview = InstagramPreview.heightFor(width);
                  final scaler = MediaQuery.textScalerOf(context);
                  final caption = scaler.scale(38) + scaler.scale(15);
                  return SizedBox(
                    height: preview + caption + 74,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: videos.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 12),
                      itemBuilder: (context, index) => SizedBox(
                        width: width,
                        child: _VideoCard(
                          key: ValueKey(videos[index].id),
                          video: videos[index],
                          previewHeight: preview,
                        ),
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      );
    },
  );
}

class _VideoCard extends StatelessWidget {
  const _VideoCard({
    super.key,
    required this.video,
    required this.previewHeight,
  });

  final ProjectVideo video;
  final double previewHeight;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
        child: Text(
          projectVideoLabel(video.url),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: AppGlass.textMuted(context),
            fontSize: 11,
            height: 1.3,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.5,
          ),
        ),
      ),
      ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: SizedBox(
          height: previewHeight,
          width: double.infinity,
          child: InstagramPreview(url: video.url),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
        child: Text(
          video.displayTitle,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: AppGlass.textPrimary(context),
            fontSize: 13.5,
            height: 1.3,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      TextButton.icon(
        onPressed: () => openInstagram(context, video.url),
        style: TextButton.styleFrom(
          foregroundColor: AppGlass.textPrimary(context),
          padding: const EdgeInsets.symmetric(horizontal: 4),
        ),
        icon: const Icon(Icons.open_in_new, size: 16),
        label: const Text(
          'Instagram’da aç',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    ],
  );
}
