import 'dart:convert';

import 'package:anymex/controllers/service_handler/service_handler.dart';
import 'package:anymex/database/isar_models/custom_list.dart';
import 'package:anymex/database/isar_models/custom_list_data.dart';
import 'package:anymex/database/isar_models/offline_media.dart';
import 'package:anymex_extension_runtime_bridge/Models/Source.dart';
import 'package:sembast/sembast.dart';

import 'browser_library_store_factory.dart';

class BrowserCollectionConflict implements Exception {
  final int expectedRevision;
  final int actualRevision;

  const BrowserCollectionConflict(this.expectedRevision, this.actualRevision);

  @override
  String toString() =>
      'Browser collection changed (expected $expectedRevision, found $actualRevision).';
}

class BrowserLibrarySnapshot {
  final int revision;
  final List<CustomList> lists;

  const BrowserLibrarySnapshot({required this.revision, required this.lists});
}

class BrowserLibraryStore {
  static const _databaseName = 'anymex_library';
  static const _collectionStoreName = 'collections';
  static const _mediaStoreName = 'media';

  final Database _database;
  final StoreRef<String, Map<String, dynamic>> _collections =
      stringMapStoreFactory.store(_collectionStoreName);
  final StoreRef<String, Map<String, dynamic>> _media = stringMapStoreFactory
      .store(_mediaStoreName);

  BrowserLibraryStore._(this._database);

  static Future<BrowserLibraryStore> open({
    DatabaseFactory? factory,
    String databaseName = _databaseName,
  }) async {
    final database = await (factory ?? browserLibraryDatabaseFactory())
        .openDatabase(
          databaseName,
          version: 1,
          onVersionChanged: (database, oldVersion, newVersion) async {
            if (oldVersion != 0) return;
            final collections = stringMapStoreFactory.store(
              _collectionStoreName,
            );
            for (final type in ItemType.values) {
              await collections.record(type.name).put(database, {
                'revision': 0,
                'lists': [
                  CustomList(
                    listName: 'Default',
                    mediaIds: const <String>[],
                    mediaTypeIndex: type.index,
                  ).toJson(),
                ],
              });
            }
          },
        );
    return BrowserLibraryStore._(database);
  }

  static String mediaRecordKey({
    required ItemType itemType,
    required ServicesType serviceType,
    required String mediaId,
  }) {
    return jsonEncode([itemType.name, serviceType.name, mediaId]);
  }

  Future<int> revision(ItemType type) async {
    final record = await _collections.record(type.name).get(_database);
    return (record?['revision'] as num?)?.toInt() ?? 0;
  }

  Future<BrowserLibrarySnapshot> readCollections(ItemType type) async {
    final value = await _collections.record(type.name).get(_database);
    return _snapshotFromValue(type, value);
  }

  Future<CustomListEditorSnapshot> readEditableCollections(ItemType type) {
    return _database.transaction((transaction) async {
      final value = await _collections.record(type.name).get(transaction);
      final snapshot = _snapshotFromValue(type, value);
      final allKeys = snapshot.lists
          .expand((list) => list.mediaIds ?? const <String>[])
          .toSet()
          .toList(growable: false);
      final records = allKeys.isEmpty
          ? <RecordSnapshot<String, Map<String, dynamic>>?>[]
          : await _media.records(allKeys).getSnapshots(transaction);
      final byKey = <String, OfflineMedia>{
        for (final record in records)
          if (record != null) record.key: OfflineMedia.fromJson(record.value),
      };
      return CustomListEditorSnapshot(
        revision: snapshot.revision,
        lists: snapshot.lists.map((list) {
          final keys = list.mediaIds ?? const <String>[];
          final items = keys.map((key) => byKey[key]).whereType<OfflineMedia>();
          return CustomListData(
            listName: list.listName ?? '',
            listData: items.toList(growable: false),
            unresolvedMediaKeys: keys
                .where((key) => !byKey.containsKey(key))
                .toList(growable: false),
          );
        }).toList(growable: false),
      );
    });
  }

  Stream<List<CustomList>> watchCustomLists(ItemType type) async* {
    final record = _collections.record(type.name);
    yield (await readCollections(type)).lists;
    await for (final _ in record.onSnapshot(_database)) {
      yield (await readCollections(type)).lists;
    }
  }

  Stream<List<CustomList>> watchAllCustomLists() {
    return _collections.query().onSnapshots(_database).map((snapshots) {
      final lists = <CustomList>[];
      for (final snapshot in snapshots) {
        final type = ItemType.values.where(
          (value) => value.name == snapshot.key,
        );
        if (type.isEmpty) continue;
        lists.addAll(_snapshotFromValue(type.first, snapshot.value).lists);
      }
      return lists;
    });
  }

  Stream<CustomListData> watchCustomListData(
    String listName,
    ItemType type,
  ) async* {
    final record = _collections.record(type.name);
    yield await _readCustomListData(listName, type);
    await for (final _ in record.onSnapshot(_database)) {
      yield await _readCustomListData(listName, type);
    }
  }

  Stream<List<OfflineMedia>> watchMedia(ItemType type) async* {
    final record = _collections.record(type.name);
    yield await _readMediaForType(type);
    await for (final _ in record.onSnapshot(_database)) {
      yield await _readMediaForType(type);
    }
  }

  Future<CustomListData> _readCustomListData(
    String listName,
    ItemType type,
  ) async {
    final snapshot = await readCollections(type);
    final matches = snapshot.lists.where((item) => item.listName == listName);
    final list = matches.isEmpty ? null : matches.first;
    if (list == null) {
      return CustomListData(listName: listName, listData: const []);
    }
    final keys = list.mediaIds ?? const <String>[];
    final media = await readMediaByKeys(keys);
    final resolvedKeys = media
        .map(
          (item) => mediaRecordKey(
            itemType: ItemType.values[item.mediaTypeIndex ?? 0],
            serviceType: ServicesType.values[item.serviceIndex ?? 0],
            mediaId: item.mediaId ?? '',
          ),
        )
        .toSet();
    return CustomListData(
      listName: listName,
      listData: media,
      unresolvedMediaKeys: keys
          .where((key) => !resolvedKeys.contains(key))
          .toList(growable: false),
    );
  }

  Future<List<OfflineMedia>> _readMediaForType(ItemType type) async {
    final snapshot = await readCollections(type);
    final keys = snapshot.lists
        .expand((list) => list.mediaIds ?? const <String>[])
        .toSet();
    return readMediaByKeys(keys);
  }

  Future<List<OfflineMedia>> readLibraryMedia({ItemType? type}) async {
    final types = type == null ? ItemType.values : [type];
    final keys = <String>{};
    for (final mediaType in types) {
      final value = await _collections.record(mediaType.name).get(_database);
      keys.addAll(
        _snapshotFromValue(mediaType, value).lists.expand(
          (list) => list.mediaIds ?? const <String>[],
        ),
      );
    }
    return readMediaByKeys(keys);
  }

  Future<List<OfflineMedia>> readMediaByKeys(Iterable<String> keys) async {
    final requested = keys.toList(growable: false);
    if (requested.isEmpty) return const <OfflineMedia>[];
    final snapshots = await _media.records(requested).getSnapshots(_database);
    final byKey = <String, OfflineMedia>{
      for (final snapshot in snapshots)
        if (snapshot != null)
          snapshot.key: OfflineMedia.fromJson(snapshot.value),
    };
    return requested
        .map((key) => byKey[key])
        .whereType<OfflineMedia>()
        .toList(growable: false);
  }

  Future<OfflineMedia?> readMediaByKey(String key) async {
    final value = await _media.record(key).get(_database);
    return value == null ? null : OfflineMedia.fromJson(value);
  }

  Future<BrowserLibrarySnapshot> addCollection(
    String rawName,
    ItemType type, {
    required int expectedRevision,
  }) {
    final name = rawName.trim();
    if (name.isEmpty) throw ArgumentError.value(rawName, 'name');
    return _database.transaction((transaction) async {
      final record = _collections.record(type.name);
      final current = await record.get(transaction);
      final snapshot = _snapshotFromValue(type, current);
      _checkRevision(expectedRevision, snapshot.revision);
      if (snapshot.lists.any((list) => list.listName == name)) {
        return snapshot;
      }
      final lists = snapshot.lists.map(_copyList).toList(growable: true)
        ..add(
          CustomList(
            listName: name,
            mediaIds: const <String>[],
            mediaTypeIndex: type.index,
          ),
        );
      final updated = BrowserLibrarySnapshot(
        revision: snapshot.revision + 1,
        lists: lists,
      );
      await record.put(transaction, _valueFromSnapshot(updated));
      return updated;
    });
  }

  Future<BrowserLibrarySnapshot> saveMemberships(
    OfflineMedia offlineMedia, {
    required ItemType type,
    required ServicesType serviceType,
    required String mediaId,
    required Map<String, bool> selectedByName,
    required int expectedRevision,
  }) {
    if (mediaId.trim().isEmpty || mediaId == '0') {
      return Future<BrowserLibrarySnapshot>.error(
        ArgumentError.value(mediaId, 'mediaId'),
      );
    }
    final key = mediaRecordKey(
      itemType: type,
      serviceType: serviceType,
      mediaId: mediaId,
    );

    return _database.transaction((transaction) async {
      final collectionRecord = _collections.record(type.name);
      final current = await collectionRecord.get(transaction);
      final snapshot = _snapshotFromValue(type, current);
      _checkRevision(expectedRevision, snapshot.revision);
      final lists = snapshot.lists.map(_copyList).toList(growable: false);
      var changed = false;
      var needsMediaRecord = false;
      for (final list in lists) {
        final name = list.listName ?? '';
        if (!selectedByName.containsKey(name)) continue;
        final selected = selectedByName[name] ?? false;
        final ids = List<String>.from(list.mediaIds ?? const <String>[]);
        final contains = ids.contains(key);
        if (selected && !contains) {
          ids.add(key);
          needsMediaRecord = true;
          changed = true;
        } else if (!selected && contains) {
          ids.removeWhere((id) => id == key);
          changed = true;
        }
        list.mediaIds = ids;
      }

      if (!changed) return snapshot;

      if (needsMediaRecord &&
          await _media.record(key).get(transaction) == null) {
        await _media.record(key).put(transaction, offlineMedia.toJson());
      }
      final updated = BrowserLibrarySnapshot(
        revision: snapshot.revision + 1,
        lists: lists,
      );
      await collectionRecord.put(transaction, _valueFromSnapshot(updated));
      return updated;
    });
  }

  Future<BrowserLibrarySnapshot> replaceCollections(
    ItemType type,
    List<CustomListData> updatedLists, {
    required int expectedRevision,
  }) {
    return _database.transaction((transaction) async {
      final record = _collections.record(type.name);
      final current = await record.get(transaction);
      final snapshot = _snapshotFromValue(type, current);
      _checkRevision(expectedRevision, snapshot.revision);
      final seenNames = <String>{};
      final lists = <CustomList>[];
      for (final data in updatedLists) {
        final name = data.listName.trim();
        if (name.isEmpty || !seenNames.add(name)) {
          throw ArgumentError.value(data.listName, 'updatedLists');
        }
        final ids = <String>[];
        for (final media in data.listData) {
          final id = media.mediaId ?? '';
          if (id.trim().isEmpty || id == '0') continue;
          final service = ServicesType.values[media.serviceIndex ?? 0];
          final key = mediaRecordKey(
            itemType: type,
            serviceType: service,
            mediaId: id,
          );
          if (!ids.contains(key)) ids.add(key);
        }
        for (final missingKey in data.unresolvedMediaKeys) {
          if (!ids.contains(missingKey)) ids.add(missingKey);
        }
        lists.add(
          CustomList(listName: name, mediaIds: ids, mediaTypeIndex: type.index),
        );
      }
      if (_sameLists(snapshot.lists, lists)) return snapshot;
      final updated = BrowserLibrarySnapshot(
        revision: snapshot.revision + 1,
        lists: lists,
      );
      await record.put(transaction, _valueFromSnapshot(updated));
      return updated;
    });
  }

  Future<void> close() => _database.close();

  static BrowserLibrarySnapshot _snapshotFromValue(
    ItemType type,
    Map<String, dynamic>? value,
  ) {
    final rawLists = value?['lists'];
    final lists = rawLists is List
        ? rawLists
              .whereType<Map>()
              .map((map) => CustomList.fromJson(Map<String, dynamic>.from(map)))
              .where((list) => list.mediaTypeIndex == type.index)
              .toList(growable: true)
        : <CustomList>[];
    for (var index = 0; index < lists.length; index++) {
      lists[index].id = index + 1;
      lists[index].mediaIds = List<String>.from(
        lists[index].mediaIds ?? const [],
      );
    }
    return BrowserLibrarySnapshot(
      revision: (value?['revision'] as num?)?.toInt() ?? 0,
      lists: lists,
    );
  }

  static Map<String, dynamic> _valueFromSnapshot(
    BrowserLibrarySnapshot snapshot,
  ) => {
    'revision': snapshot.revision,
    'lists': snapshot.lists.map((list) => list.toJson()).toList(),
  };

  static CustomList _copyList(CustomList list) => CustomList(
    listName: list.listName,
    mediaIds: List<String>.from(list.mediaIds ?? const []),
    mediaTypeIndex: list.mediaTypeIndex,
  )..id = list.id;

  static bool _sameLists(List<CustomList> left, List<CustomList> right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      final a = left[index];
      final b = right[index];
      if (a.listName != b.listName ||
          a.mediaTypeIndex != b.mediaTypeIndex ||
          !_sameValues(a.mediaIds ?? const [], b.mediaIds ?? const [])) {
        return false;
      }
    }
    return true;
  }

  static bool _sameValues(List<String> left, List<String> right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (left[index] != right[index]) return false;
    }
    return true;
  }

  static void _checkRevision(int expected, int actual) {
    if (expected != actual) throw BrowserCollectionConflict(expected, actual);
  }
}
