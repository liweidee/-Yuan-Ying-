import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/services/magnet/magnet_episode_adapter.dart';
import 'package:yuanying/services/magnet/magnet_models.dart';
import 'package:yuanying/services/magnet/magnet_plugin_service.dart';

void main() {
  test('uses the same dm_init options as DSPlayer', () {
    expect(magnetInitOptions, {
      'upload': false,
      'readahead': 16777216,
      'metaTimeoutSec': 30,
    });
  });

  group('MagnetUri', () {
    test('parses hexadecimal btih magnet', () {
      const hash = '0123456789abcdef0123456789abcdef01234567';
      const magnet = 'magnet:?xt=urn:btih:$hash&dn=test.mkv';

      expect(MagnetUri.isMagnet(magnet), isTrue);
      expect(MagnetUri.infoHashFromMagnet(magnet), hash);
      expect(MagnetUri.displayNameFromMagnet(magnet), 'test.mkv');
    });

    test('parses base32 btih magnet', () {
      const magnet = 'magnet:?xt=urn:btih:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA';

      expect(
        MagnetUri.infoHashFromMagnet(magnet),
        '0000000000000000000000000000000000000000',
      );
    });

    test('round-trips magnetplay identity', () {
      const hash = '0123456789abcdef0123456789abcdef01234567';
      const magnet = 'magnet:?xt=urn:btih:$hash';
      final value = MagnetUri.build(
        infoHash: hash,
        fileIndex: 3,
        originalMagnet: magnet,
        fileName: 'video.mkv',
      );
      final parsed = MagnetUri.parse(value);

      expect(parsed, isNotNull);
      expect(parsed!.infoHash, hash);
      expect(parsed.fileIndex, 3);
      expect(parsed.originalMagnet, magnet);
      expect(parsed.fileName, 'video.mkv');
    });

    test('adds the verified HTTP tracker to a trackerless magnet', () {
      const magnet =
          'magnet:?xt=urn:btih:2FAFA93452926F66AE699F3A488CB318572F92E9';

      final prepared = MagnetUri.ensureFallbackTracker(magnet);

      expect(
        prepared,
        contains(
          'tr=https%3A%2F%2Ftracker.opentrackr.org%3A443%2Fannounce',
        ),
      );
      expect(RegExp(r'[?&]tr=').allMatches(prepared), hasLength(1));
    });

    test('does not modify a magnet with explicit trackers', () {
      const magnet =
          'magnet:?xt=urn:btih:2FAFA93452926F66AE699F3A488CB318572F92E9'
          '&tr=udp%3A%2F%2Ftracker.example%3A1337';

      expect(MagnetUri.ensureFallbackTracker(magnet), magnet);
    });
  });

  test('parses magnet task snapshot', () {
    final snapshot = MagnetTaskSnapshot.fromJson({
      'state': 'ready',
      'error': '',
      'infoHash': '0123456789abcdef0123456789abcdef01234567',
      'files': [
        {'name': 'movie.mkv', 'size': 1024, 'mimeType': 'video/x-matroska'},
        {'name': 'sample.mp4', 'size': 32, 'mimeType': 'video/mp4'},
      ],
    });

    expect(snapshot.isReady, isTrue);
    expect(snapshot.files, hasLength(2));
    expect(snapshot.files.first.index, 0);
    expect(snapshot.files.first.name, 'movie.mkv');
    expect(snapshot.files.first.mimeType, 'video/x-matroska');
    expect(snapshot.files.first.isLikelyVideo, isTrue);
  });

  test('formats byte values', () {
    expect(formatMagnetBytes(0), '0 B');
    expect(formatMagnetBytes(1024), '1.0KB');
    expect(formatMagnetBytes(1024 * 1024), '1.0MB');
  });

  test('builds episodes from torrent files and selects a video', () {
    const hash = '0123456789abcdef0123456789abcdef01234567';
    const magnet = 'magnet:?xt=urn:btih:$hash&dn=test';
    final detail = MagnetEpisodeAdapter.buildPushDetail(
      magnet: magnet,
      expansion: const MagnetExpansion(
        originalMagnet: magnet,
        infoHash: hash,
        files: [
          MagnetFileInfo(index: 0, name: 'readme.txt', size: 10),
          MagnetFileInfo(index: 1, name: 'movie.mkv', size: 2048),
        ],
      ),
    );

    expect(detail, isNotNull);
    final playableDetail = detail!;
    expect(playableDetail.playSources.single.episodes, hasLength(1));
    expect(
      playableDetail.playSources.single.episodes.single.name,
      contains('movie.mkv'),
    );
    final selected = MagnetEpisodeAdapter.selectDefaultEpisode(playableDetail);
    expect(selected, isNotNull);
    expect(selected!.name, contains('movie.mkv'));
    final ref = MagnetUri.parse(selected.url);
    expect(ref?.infoHash, hash);
    expect(ref?.fileIndex, 1);
  });

  test('does not build a playable list without video files', () {
    const hash = '0123456789abcdef0123456789abcdef01234567';
    const magnet = 'magnet:?xt=urn:btih:$hash&dn=test';
    final detail = MagnetEpisodeAdapter.buildPushDetail(
      magnet: magnet,
      expansion: const MagnetExpansion(
        originalMagnet: magnet,
        infoHash: hash,
        files: [
          MagnetFileInfo(index: 0, name: 'readme.txt', size: 10),
          MagnetFileInfo(
            index: 1,
            name: 'cover.jpg',
            size: 20,
            mimeType: 'image/jpeg',
          ),
        ],
      ),
    );

    expect(detail, isNull);
  });
}
