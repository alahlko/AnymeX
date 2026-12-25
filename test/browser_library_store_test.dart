import 'package:anymex/controllers/service_handler/service_handler.dart';
import 'package:anymex/database/browser_library_store.dart';
import 'package:anymex/database/browser_library_store_factory.dart';
import 'package:anymex/database/isar_models/custom_list_data.dart';
import 'package:anymex/database/isar_models/offline_media.dart';
import 'package:anymex_extension_runtime_bridge/Models/Source.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:sembast/sembast_memory.dart';

void main() {
  late BrowserLibraryStore store;

  setUp(() async {
    store = await BrowserLibraryStore.open(factory: newDatabaseFactoryMemory());
  });

  tearDown(() async {
    await store.close();
  });

  OfflineMedia media(String title, ServicesType service) => OfflineMedia(
    mediaId: '900001',
    name: title,
    english: title,
    mediaTypeIndex: ItemType.anime.index,
    serviceIndex: service.index,
  );

  test('creates independent default collections for each media type', () async {
    final anime = await store.readCollections(ItemType.anime);
    final manga = await store.readCollections(ItemType.manga);
    final novel = await store.readCollections(ItemType.novel);

    expect(anime.revision, 0);
    expect(anime.lists.map((list) => list.listName), ['Default']);
    expect(anime.lists.single.mediaTypeIndex, ItemType.anime.index);
    expect(manga.lists.single.mediaTypeIndex, ItemType.manga.index);
    expect(novel.lists.single.mediaTypeIndex, ItemType.novel.index);
  });

  test(
    'trims names, rejects duplicate names, and preserves list order',
    () async {
      var snapshot = await store.addCollection(
        ' Favorites ',
        ItemType.anime,
        expectedRevision: 0,
      );
      expect(snapshot.lists.map((list) => list.listName), [
        'Default',
        'Favorites',
      ]);

      snapshot = await store.addCollection(
        'Favorites',
        ItemType.anime,
        expectedRevision: snapshot.revision,
      );
      expect(snapshot.revision, 1);
      expect(snapshot.lists, hasLength(2));

      snapshot = await store.addCollection(
        'Watch later',
        ItemType.anime,
        expectedRevision: snapshot.revision,
      );
      final reordered = await store.replaceCollections(ItemType.anime, [
        CustomListData(listName: 'Watch later', listData: []),
        CustomListData(listName: 'Default', listData: []),
        CustomListData(listName: 'Favorites', listData: []),
      ], expectedRevision: snapshot.revision);

      expect(reordered.lists.map((list) => list.listName), [
        'Watch later',
        'Default',
        'Favorites',
      ]);
      expect((await store.readCollections(ItemType.manga)).lists, hasLength(1));
    },
  );

  test(
    'keeps provider ids distinct and does not create history progress',
    () async {
      final anilistMedia = media('AniList title', ServicesType.anilist);
      final malMedia = media('MAL title', ServicesType.mal);
      var revision = await store.revision(ItemType.anime);

      var snapshot = await store.saveMemberships(
        anilistMedia,
        type: ItemType.anime,
        serviceType: ServicesType.anilist,
        mediaId: anilistMedia.mediaId!,
        selectedByName: const {'Default': true},
        expectedRevision: revision,
      );
      snapshot = await store.saveMemberships(
        malMedia,
        type: ItemType.anime,
        serviceType: ServicesType.mal,
        mediaId: malMedia.mediaId!,
        selectedByName: const {'Default': true},
        expectedRevision: snapshot.revision,
      );

      final list = snapshot.lists.single;
      expect(list.mediaIds, hasLength(2));
      expect(list.mediaIds!.toSet(), hasLength(2));
      final saved = await store.readMediaByKeys(list.mediaIds!);
      expect(saved.map((item) => item.name).toSet(), {
        'AniList title',
        'MAL title',
      });
      expect(saved.every((item) => !item.hasRequiredHistoryMedia()), isTrue);
    },
  );

  test('removing membership leaves saved metadata intact', () async {
    final item = media('Persistent title', ServicesType.anilist);
    final key = BrowserLibraryStore.mediaRecordKey(
      itemType: ItemType.anime,
      serviceType: ServicesType.anilist,
      mediaId: item.mediaId!,
    );
    final added = await store.saveMemberships(
      item,
      type: ItemType.anime,
      serviceType: ServicesType.anilist,
      mediaId: item.mediaId!,
      selectedByName: const {'Default': true},
      expectedRevision: 0,
    );
    final removed = await store.saveMemberships(
      item,
      type: ItemType.anime,
      serviceType: ServicesType.anilist,
      mediaId: item.mediaId!,
      selectedByName: const {'Default': false},
      expectedRevision: added.revision,
    );

    expect(removed.lists.single.mediaIds, isEmpty);
    expect((await store.readMediaByKey(key))?.name, 'Persistent title');
    expect(await store.readLibraryMedia(type: ItemType.anime), isEmpty);
  });

  test('streams current collections and media when subscribed', () async {
    final item = OfflineMedia(
      mediaId: '900002',
      name: 'Saved manga',
      english: 'Saved manga',
      type: 'MANGA',
      mediaTypeIndex: ItemType.manga.index,
      serviceIndex: ServicesType.anilist.index,
    );
    final key = BrowserLibraryStore.mediaRecordKey(
      itemType: ItemType.manga,
      serviceType: ServicesType.anilist,
      mediaId: item.mediaId!,
    );
    await store.saveMemberships(
      item,
      type: ItemType.manga,
      serviceType: ServicesType.anilist,
      mediaId: item.mediaId!,
      selectedByName: const {'Default': true},
      expectedRevision: 0,
    );

    final collections = await store.watchCustomLists(ItemType.manga).first;
    final listData = await store
        .watchCustomListData('Default', ItemType.manga)
        .first;
    final library = await store.watchMedia(ItemType.manga).first;

    expect(collections.single.mediaIds, [key]);
    expect(listData.listData.single.name, 'Saved manga');
    expect(library.single.mediaId, item.mediaId);
  });

  test(
    'restores manga collection streams after reopening IndexedDB',
    () async {
      final factory = browserLibraryDatabaseFactory();
      final databaseName =
          'anymex_library_reopen_${DateTime.now().microsecondsSinceEpoch}';
      final firstOpen = await BrowserLibraryStore.open(
        factory: factory,
        databaseName: databaseName,
      );
      var firstOpenClosed = false;
      try {
        final item = OfflineMedia(
          mediaId: '900002',
          name: 'Saved manga',
          english: 'Saved manga',
          type: 'MANGA',
          mediaTypeIndex: ItemType.manga.index,
          serviceIndex: ServicesType.anilist.index,
        );
        await firstOpen.saveMemberships(
          item,
          type: ItemType.manga,
          serviceType: ServicesType.anilist,
          mediaId: item.mediaId!,
          selectedByName: const {'Default': true},
          expectedRevision: 0,
        );
        await firstOpen.close();
        firstOpenClosed = true;

        final reopened = await BrowserLibraryStore.open(
          factory: factory,
          databaseName: databaseName,
        );
        try {
          final collections =
              await reopened.watchCustomLists(ItemType.manga).first;
          final listData = await reopened
              .watchCustomListData('Default', ItemType.manga)
              .first;
          final library = await reopened.watchMedia(ItemType.manga).first;

          expect(collections.single.mediaIds, hasLength(1));
          expect(listData.listData.single.name, 'Saved manga');
          expect(library.single.mediaId, item.mediaId);
        } finally {
          await reopened.close();
        }
      } finally {
        if (!firstOpenClosed) await firstOpen.close();
        await factory.deleteDatabase(databaseName);
      }
    },
    skip: !kIsWeb,
  );

  test(
    'stale revision aborts before adding memberships or media rows',
    () async {
      final item = media('Must not be stored', ServicesType.anilist);
      final key = BrowserLibraryStore.mediaRecordKey(
        itemType: ItemType.anime,
        serviceType: ServicesType.anilist,
        mediaId: item.mediaId!,
      );
      await store.replaceCollections(
        ItemType.anime,
        const [],
        expectedRevision: 0,
      );

      await expectLater(
        store.saveMemberships(
          item,
          type: ItemType.anime,
          serviceType: ServicesType.anilist,
          mediaId: item.mediaId!,
          selectedByName: const {'Default': true},
          expectedRevision: 0,
        ),
        throwsA(isA<BrowserCollectionConflict>()),
      );

      expect((await store.readCollections(ItemType.anime)).lists, isEmpty);
      expect(await store.readMediaByKey(key), isNull);
    },
  );

  test('rejects blank and zero media ids', () async {
    for (final id in ['', '0']) {
      await expectLater(
        store.saveMemberships(
          OfflineMedia(mediaId: id),
          type: ItemType.anime,
          serviceType: ServicesType.anilist,
          mediaId: id,
          selectedByName: const {'Default': true},
          expectedRevision: 0,
        ),
        throwsArgumentError,
      );
    }
  });
}
