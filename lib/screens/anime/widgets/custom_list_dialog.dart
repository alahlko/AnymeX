import 'package:anymex/l10n/l10n_extension.dart';
import 'package:anymex/controllers/offline/offline_storage_controller.dart';
import 'package:anymex/database/browser_library_store.dart';
import 'package:anymex/models/Media/media.dart';
import 'package:anymex/utils/theme_extensions.dart';
import 'package:anymex/widgets/common/search_bar.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_dialog.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_section_builder.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:get/get.dart';

import '../../../database/isar_models/custom_list.dart';

import 'package:anymex/widgets/anymex_widgets/anymex_text.dart';

class CustomListDialog extends StatefulWidget {
  final Media original;

  const CustomListDialog({super.key, required this.original});

  @override
  State<CustomListDialog> createState() => _CustomListDialogState();
}

class _CustomListDialogState extends State<CustomListDialog> {
  late List<CustomList> modifiedLists;
  late Map<String, bool> initialState;
  final storage = Get.find<OfflineStorageController>();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  String _searchQuery = '';
  bool _isLoading = true;
  bool _isSaving = false;
  int? _revision;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      setState(() {
        _searchQuery = _searchController.text.toLowerCase();
      });
    });
    _init();
  }

  bool _isItemInList(CustomList list) {
    final targetId = storage.collectionMembershipKey(widget.original);
    if (targetId.isEmpty) return false;
    return list.mediaIds?.contains(targetId) ?? false;
  }

  Future<void> _init({Map<String, bool>? preserveMemberships}) async {
    if (!storage.collectionsAvailable) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = context.l10n.webLibraryStorageUnavailable;
        });
      }
      return;
    }
    try {
      final browserSnapshot = kIsWeb
          ? await storage.browserCollectionSnapshot(widget.original.mediaType)
          : null;
      final raw = browserSnapshot?.lists ??
          await storage.getCustomListsByType(widget.original.mediaType);
      final revision = browserSnapshot?.revision;
      if (!mounted) return;
      final lists = raw
          .where(
            (list) =>
                !storage.isCustomListHidden(
                  list.listName,
                  list.mediaTypeIndex,
                ),
          )
          .map(
            (list) => CustomList(
              listName: list.listName,
              mediaIds: List<String>.from(list.mediaIds ?? []),
              mediaTypeIndex: list.mediaTypeIndex,
            )..id = list.id,
          )
          .toList();
      final baseState = <String, bool>{
        for (final list in lists) list.listName ?? '': _isItemInList(list),
      };
      for (final list in lists) {
        final name = list.listName ?? '';
        final wanted = preserveMemberships?[name];
        if (wanted == null) continue;
        final ids = List<String>.from(list.mediaIds ?? const []);
        final key = storage.collectionMembershipKey(widget.original);
        if (wanted && !ids.contains(key)) ids.add(key);
        if (!wanted) ids.remove(key);
        list.mediaIds = ids;
      }
      setState(() {
        modifiedLists = lists;
        initialState = baseState;
        _revision = revision;
        _isLoading = false;
        _errorMessage = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = context.l10n.failedToSave;
      });
    }
  }

  Map<String, bool> _pendingMemberships() => {
    for (final list in modifiedLists)
      if ((initialState[list.listName ?? ''] ?? false) != _isItemInList(list))
        list.listName ?? '': _isItemInList(list),
  };

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _handleCheckboxChanged(bool? checked, CustomList list) {
    setState(() {
      list.mediaIds ??= <String>[];
      final key = storage.collectionMembershipKey(widget.original);
      if (checked ?? false) {
        if (!list.mediaIds!.contains(key)) {
          list.mediaIds!.add(key);
        }
      } else {
        list.mediaIds!.remove(key);
      }
    });
  }

  Future<void> _showCreateListDialog() async {
    final TextEditingController textController = TextEditingController();

    String? newListName = await showDialog<String>(
      context: context,
      builder: (BuildContext context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AnymeXDialog(
              title: context.l10n.newCollection,
              confirmText: context.l10n.create,
              onConfirm: () {},
              confirmResultGetter: () => textController.text.trim(),
              showCancelButton: true,
              contentWidget: TextField(
                controller: textController,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: context.l10n.collectionName,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 16,
                  ),
                ),
              ),
            );
          },
        );
      },
    );
    textController.dispose();

    final normalizedName = newListName?.trim() ?? '';
    if (normalizedName.isNotEmpty) {
      try {
        final pending = _pendingMemberships();
        await storage.addCustomList(
          normalizedName,
          mediaType: widget.original.mediaType,
          expectedRevision: _revision,
        );
        await _init(preserveMemberships: pending);
      } on BrowserCollectionConflict {
        await _reloadAfterConflict();
      } catch (_) {
        if (mounted) {
          setState(() => _errorMessage = context.l10n.failedToSave);
        }
      }
    }
  }

  Future<void> _handleOkPress() async {
    if (kIsWeb) {
      if (_revision == null || _isSaving) return;
      setState(() {
        _isSaving = true;
        _errorMessage = null;
      });
      try {
        await storage.saveBrowserCollectionMembership(widget.original, {
          for (final list in modifiedLists)
            list.listName ?? '': _isItemInList(list),
        }, expectedRevision: _revision!);
        if (!mounted) return;
        Navigator.of(context).pop();
      } on BrowserCollectionConflict {
        await _reloadAfterConflict();
      } catch (_) {
        if (mounted) {
          setState(() => _errorMessage = context.l10n.failedToSave);
        }
      } finally {
        if (mounted) setState(() => _isSaving = false);
      }
      return;
    }
    for (var list in modifiedLists) {
      final listName = list.listName ?? '';
      final wasChecked = initialState[listName] ?? false;
      final isCheckedNow = list.mediaIds?.contains(widget.original.id) ?? false;

      if (wasChecked != isCheckedNow) {
        if (isCheckedNow) {
          await storage.addMedia(listName, widget.original);
        } else {
          await storage.removeMedia(listName, widget.original);
        }
      }
    }
  }

  Future<void> _reloadAfterConflict() async {
    final pending = _pendingMemberships();
    await _init(preserveMemberships: pending);
    if (mounted) {
      setState(() => _errorMessage = context.l10n.webLibraryCollectionsChanged);
    }
  }

  List<CustomList> get filteredLists {
    if (_searchQuery.isEmpty) {
      return modifiedLists;
    }
    return modifiedLists
        .where(
          (list) => (list.listName?.toLowerCase() ?? '').contains(_searchQuery),
        )
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return AnymeXDialog(
      title: context.l10n.collections,
      confirmText: context.l10n.save,
      onConfirm: _handleOkPress,
      autoDismiss: !kIsWeb,
      isConfirmEnabled:
          !_isLoading &&
          !_isSaving &&
          storage.collectionsAvailable &&
          (!kIsWeb || _revision != null),
      showCancelButton: true,
      contentWidget: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_errorMessage != null) ...[
            AnymeXText(
              _errorMessage!,
              style: TextStyle(color: colorScheme.error),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
          ],
          if (_isLoading)
            const SizedBox(
              height: 96,
              child: Center(child: CircularProgressIndicator()),
            )
          else if (!storage.collectionsAvailable)
            AnymeXText(
              context.l10n.webLibraryStorageUnavailable,
              textAlign: TextAlign.center,
            )
          else ...[
            if (modifiedLists.length > 3) ...[
              CustomSearchBar(
                padding: const EdgeInsets.all(0),
                disableIcons: true,
                onSubmitted: (_) {},
                controller: _searchController,
                focusNode: _searchFocus,
              ),
              const SizedBox(height: 16),
            ],
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.4,
                minHeight: 80,
              ),
              child: filteredLists.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              _searchQuery.isNotEmpty
                                  ? Icons.search_off_outlined
                                  : Icons.playlist_add_outlined,
                              size: 48,
                              color: colorScheme.onSurfaceVariant.opaque(0.5),
                            ),
                            const SizedBox(height: 16),
                            AnymeXText(
                              _searchQuery.isNotEmpty
                                  ? context.l10n.noCollectionsFound
                                  : context.l10n.noCollectionsYet,
                              style: textTheme.bodyLarge?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : SingleChildScrollView(
                      child: AnymeXSectionBuilder(
                        margin: EdgeInsets.zero,
                        children: filteredLists.map((list) {
                          final listName =
                              list.listName ?? context.l10n.unnamedList;
                          final isChecked = _isItemInList(list);
                          final itemCount = list.mediaIds?.length ?? 0;

                          return Semantics(
                            identifier: 'anymex-collection-list-$listName',
                            checked: isChecked,
                            child: AnymeXTile.checkbox(
                              title: listName,
                              subtitle: itemCount > 0
                                  ? '$itemCount items'
                                  : context.l10n.noItems,
                              value: isChecked,
                              onChanged: (val) {
                                _handleCheckboxChanged(val, list);
                              },
                            ),
                          );
                        }).toList(),
                      ),
                    ),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              key: const ValueKey('anymex-collection-create'),
              onPressed: _showCreateListDialog,
              icon: const Icon(Icons.add, size: 18),
              label: AnymeXText(context.l10n.newCollection),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(double.infinity, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                side: BorderSide(color: colorScheme.outline.opaque(0.5)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

Future<void> showCustomListDialog(BuildContext context, Media media) {
  return showDialog(
    context: context,
    builder: (context) => CustomListDialog(original: media),
  );
}
