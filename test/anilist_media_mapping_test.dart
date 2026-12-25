import 'package:anymex/models/Media/media.dart';
import 'package:anymex_extension_runtime_bridge/anymex_extension_runtime_bridge.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Media parseMedia({
    required String type,
    String? format,
    required bool isManga,
  }) {
    return Media.fromSmallJson(
      {
        'id': 900003,
        'type': type,
        if (format != null) 'format': format,
        'title': {'english': 'AniList format mapping fixture'},
        'coverImage': {'large': '', 'extraLarge': ''},
        'averageScore': 0,
      },
      isManga,
    );
  }

  test('maps AniList MANGA NOVEL results to novel media', () {
    final media = parseMedia(type: 'MANGA', format: 'NOVEL', isManga: true);

    expect(media.mediaType, ItemType.novel);
    expect(media.type, 'MANGA');
    expect(media.format, 'NOVEL');
  });

  test('normalizes AniList novel format casing for media type', () {
    final media = parseMedia(type: 'MANGA', format: 'novel', isManga: true);

    expect(media.mediaType, ItemType.novel);
    expect(media.format, 'novel');
  });

  test('keeps AniList MANGA results with MANGA format as manga', () {
    final media = parseMedia(type: 'MANGA', format: 'MANGA', isManga: true);

    expect(media.mediaType, ItemType.manga);
    expect(media.format, 'MANGA');
  });

  test('keeps AniList anime results as anime', () {
    final media = parseMedia(type: 'ANIME', format: 'TV', isManga: false);

    expect(media.mediaType, ItemType.anime);
    expect(media.format, 'TV');
  });

  test('uses the requested manga type when AniList omits format', () {
    final media = parseMedia(type: 'MANGA', isManga: true);

    expect(media.mediaType, ItemType.manga);
    expect(media.format, '?');
  });
}
