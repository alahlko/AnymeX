import 'offline_media.dart';

class CustomListData {
  String listName;
  List<OfflineMedia> listData;
  List<String> unresolvedMediaKeys;

  CustomListData({
    required this.listData,
    required this.listName,
    List<String>? unresolvedMediaKeys,
  }) : unresolvedMediaKeys = unresolvedMediaKeys ?? <String>[];
}

class CustomListEditorSnapshot {
  final int? revision;
  final List<CustomListData> lists;

  const CustomListEditorSnapshot({required this.lists, this.revision});
}
