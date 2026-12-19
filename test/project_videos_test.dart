import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:senet_takip/models/app_models.dart';
import 'package:senet_takip/models/project_video.dart';
import 'package:senet_takip/screens/admin/project_videos_sheet.dart';
import 'package:senet_takip/screens/customer/customer_project_screen.dart';
import 'package:senet_takip/services/portal_repository.dart';
import 'package:senet_takip/widgets/instagram_preview.dart';

import 'fixtures/mehmet_customer.dart';

class _FakeRepository implements PortalRepository {
  _FakeRepository([List<ProjectVideo>? videos]) : videos = [...?videos];

  final List<ProjectVideo> videos;
  bool fail = false;

  @override
  Future<List<ProjectVideo>> loadProjectVideos({String? projectName}) async {
    if (fail) throw Exception('offline');
    return videos
        .where(
          (video) =>
              projectName == null ||
              projectKey(video.projectName) == projectKey(projectName),
        )
        .toList();
  }

  @override
  Future<void> addProjectVideo({
    required String projectName,
    required String title,
    required String url,
  }) async => videos.add(
    ProjectVideo(
      id: '${videos.length + 1}',
      projectName: projectName,
      title: title,
      url: url,
    ),
  );

  @override
  Future<void> deleteProjectVideo(String id) async =>
      videos.removeWhere((video) => video.id == id);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ProjectVideo _video(String id, String project, String title) => ProjectVideo(
  id: id,
  projectName: project,
  title: title,
  url: 'https://www.instagram.com/reel/VIDEO_$id/',
);

Customer _customer(String id, String project, {String status = 'approved'}) =>
    Customer(
      id: id,
      name: 'Müşteri $id',
      tcOrTaxNo: '',
      phone: '',
      email: '',
      address: '',
      contractNo: 'S-$id',
      projectName: project,
      contractStatus: status,
    );

void main() {
  test('Instagram links are reduced to one safe address', () {
    const reel = 'https://www.instagram.com/reel/DhDlEYfxrDC/';
    for (final input in [
      reel,
      ' https://www.instagram.com/reel/DhDlEYfxrDC/?igsh=abc&utm_source=x ',
      'instagram.com/reels/DhDlEYfxrDC',
      'https://www.instagram.com/demirturkinsaat/reel/DhDlEYfxrDC/',
    ]) {
      expect(normalizeInstagramVideoUrl(input), reel, reason: input);
    }
    expect(
      normalizeInstagramVideoUrl('https://www.instagram.com/p/De9NWEKsdxw/'),
      'https://www.instagram.com/p/De9NWEKsdxw/',
    );
    for (final input in [
      '',
      'https://www.instagram.com/demirturkinsaat/',
      'https://www.instagram.com/share/reel/BAabc123/',
      'https://instagram.com.evil.example/reel/DhDlEYfxrDC/',
      'https://evil.example/reel/DhDlEYfxrDC/',
      'javascript:alert(1)',
      'https://www.instagram.com/reel/"><script>/',
    ]) {
      expect(normalizeInstagramVideoUrl(input), isNull, reason: input);
    }
  });

  test('the date above a video is the day it was posted', () {
    String label(String code) =>
        projectVideoLabel('https://www.instagram.com/reel/$code/');
    // Posts of the company account and the dates Instagram shows for them.
    expect(label('Dg5LlfBtsmG'), '13 ARALIK 2026 • PROJE DURUMU');
    expect(label('DgzsPXxuS9F'), '11 ARALIK 2026 • PROJE DURUMU');
    expect(label('Df0CnSMMw9E'), '16 KASIM 2026 • PROJE DURUMU');
    // Too short for a post code, and a code that would lie in the future.
    expect(label('VIDEO_1'), 'PROJE DURUMU');
    expect(label('___________'), 'PROJE DURUMU');
  });

  test('project names compare as the database compares them', () {
    expect(projectKey('YENİŞEHİR  3'), 'yenisehir3');
    expect(projectKey('Yenişehir-3'), 'yenisehir3');
    expect(projectKey('ASEL DOĞA EVLERI'), projectKey('Asel Doğa Evleri'));
    expect(
      projectKey('Asel Doğa Evleri'),
      isNot(projectKey('Asel Doğa Evleri 3')),
    );
    expect(projectKey(null), '');
  });

  for (final scale in [1.0, 1.5]) {
    testWidgets('Evim shows only the own project videos at scale $scale', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(360, 2200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repository = _FakeRepository([
        _video('1', 'YENİŞEHİR 3', 'Kaba inşaat tamamlandı'),
        _video('2', 'Yenişehir 3', ''),
        _video('3', 'Asel Doğa Evleri', 'Başka proje'),
      ]);
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery.withClampedTextScaling(
            minScaleFactor: scale,
            maxScaleFactor: scale,
            child: Scaffold(
              body: CustomerProjectScreen(
                appState: demoFixture(),
                repository: repository,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('İnşa sürecinden'), findsOneWidget);
      expect(find.text('Kaba inşaat tamamlandı'), findsOneWidget);
      expect(find.text('İnşa süreci videosu'), findsOneWidget);
      expect(find.text('Başka proje'), findsNothing);
      expect(find.byType(InstagramPreview), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Evim hides the section without videos and can retry', (
    tester,
  ) async {
    final repository = _FakeRepository()..fail = true;
    await tester.binding.setSurfaceSize(const Size(360, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomerProjectScreen(
            appState: demoFixture(),
            repository: repository,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    repository.fail = false;
    await tester.tap(find.text('Videolar yüklenemedi. Tekrar dene'));
    await tester.pumpAndSettle();
    expect(find.text('İnşa sürecinden'), findsNothing);
    expect(find.text('Konut bilgileri'), findsOneWidget);
  });

  testWidgets('staff add a link to one project and remove it', (tester) async {
    final repository = _FakeRepository();
    await tester.binding.setSurfaceSize(const Size(400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProjectVideosSheet(
            repository: repository,
            customers: [
              _customer('1', 'Yenişehir 3'),
              _customer('2', 'YENİŞEHİR 3'),
              _customer('3', 'Yenişehir 3', status: 'pending'),
              _customer('4', 'Almina 2'),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Videoyu ekle'));
    await tester.pumpAndSettle();
    expect(find.text('Önce projeyi seçin.'), findsOneWidget);

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yenişehir 3 · 2 müşteri').last);
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'https://www.instagram.com/demirturk/');
    await tester.tap(find.text('Videoyu ekle'));
    await tester.pumpAndSettle();
    expect(repository.videos, isEmpty);
    expect(find.textContaining('Geçerli bir Instagram'), findsOneWidget);

    await tester.enterText(fields.at(0), 'instagram.com/reel/DhDlEYfxrDC/?igsh=1');
    await tester.enterText(fields.at(1), 'Çatı tamamlandı');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Videoyu ekle'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Videoyu ekle'));
    await tester.pumpAndSettle();
    expect(
      repository.videos.single.url,
      'https://www.instagram.com/reel/DhDlEYfxrDC/',
    );
    expect(repository.videos.single.projectName, 'Yenişehir 3');
    expect(find.text('Çatı tamamlandı'), findsOneWidget);

    await tester.tap(find.byTooltip('Videoyu kaldır'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kaldır'));
    await tester.pumpAndSettle();
    expect(repository.videos, isEmpty);
    expect(find.text('Bu projeye henüz video eklenmedi.'), findsOneWidget);
  });
}
