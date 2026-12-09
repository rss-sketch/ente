import "dart:io";

import "package:crypto/crypto.dart";
import "package:flutter/material.dart";
import "package:photo_manager/photo_manager.dart";
import "package:photo_manager_image_provider/photo_manager_image_provider.dart";
import "package:photos/service_locator.dart";
import "package:photos/utils/delete_file_util.dart";

class LocalDuplicatesPage extends StatefulWidget {
  static const title = "Dubletten auf diesem Gerät";

  const LocalDuplicatesPage({super.key});

  @override
  State<LocalDuplicatesPage> createState() => _LocalDuplicatesPageState();
}

class _LocalDuplicatesPageState extends State<LocalDuplicatesPage> {
  final _groups = <Digest, List<AssetEntity>>{};
  final _keepers = <Digest, String>{};
  bool _busy = false;
  String? _status;

  Future<void> _scan() async {
    setState(() {
      _busy = true;
      _status = null;
      _groups.clear();
      _keepers.clear();
    });
    try {
      var permission = await permissionService.getPermissionState();
      if (!permission.hasAccess) {
        permission = await permissionService.requestPhotoManagerPermissions();
      }
      if (!mounted) return;
      if (!permission.hasAccess) {
        _status = "Kein Fotozugriff. Du kannst ihn in Android erlauben.";
        return;
      }
      final albums = await PhotoManager.getAssetPathList(
        hasAll: false,
        type: RequestType.image,
        filterOption: FilterOptionGroup(
          imageOption: const FilterOption(
            needTitle: true,
            sizeConstraint: SizeConstraint(ignoreSize: true),
          ),
          createTimeCond: DateTimeCond.def().copyWith(ignore: true),
          orders: [const OrderOption(type: OrderOptionType.createDate)],
        ),
      );
      final matches = <Digest, List<AssetEntity>>{};
      final seen = <String>{};
      var unreadable = 0;
      const pageSize = 100;
      for (final album in albums) {
        for (var page = 0; mounted; page++) {
          final assets = await album.getAssetListPaged(
            page: page,
            size: pageSize,
          );
          for (final asset in assets) {
            if (!mounted) return;
            if (!seen.add(asset.id)) continue;
            final digest = await _fingerprint(asset);
            if (digest == null) {
              unreadable++;
            } else {
              (matches[digest] ??= []).add(asset);
            }
          }
          if (assets.length < pageSize) break;
        }
      }
      if (!mounted) return;
      matches.removeWhere((_, files) => files.length < 2);
      _groups.addAll(matches);
      final checked = seen.length - unreadable;
      _status = [
        if (checked == 0)
          "Es konnten keine freigegebenen Fotos geprüft werden."
        else
          "$checked Fotos geprüft.",
        if (checked > 0 && matches.isEmpty) "Keine exakt gleichen Dateien gefunden.",
        if (permission == PermissionState.limited)
          "Die Suche umfasst nur die unter Android freigegebenen Fotos.",
      ].join(" ");
      if (unreadable > 0) {
        _status = [
          if (_status != null) _status!,
          "$unreadable Fotos konnten nicht gelesen werden.",
        ].join(" ");
      }
    } catch (_) {
      _status = "Die Suche konnte nicht abgeschlossen werden.";
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<Digest?> _fingerprint(AssetEntity asset) async {
    try {
      final currentAsset = await AssetEntity.fromId(asset.id);
      final file = await currentAsset?.originFile;
      return file == null ? null : await sha256.bind(file.openRead()).first;
    } on FileSystemException {
      return null;
    } catch (_) {
      // Android can revoke access to individual assets during a scan.
      return null;
    }
  }

  String _name(AssetEntity asset) => asset.title ?? "Foto ${asset.id}";

  Future<void> _confirmRemoval(Digest digest, List<AssetEntity> copies) async {
    final keepID = _keepers[digest];
    if (keepID == null || _busy) return;
    final keeper = copies.firstWhere((asset) => asset.id == keepID);
    final removals = copies.where((asset) => asset.id != keepID).toList();
    setState(() => _busy = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text("Kopien vom Gerät entfernen?"),
          content: Text(
            "Behalten: ${_name(keeper)}\n"
            "Ordner: ${keeper.relativePath ?? 'Unbekannt'}\n\n"
            "${removals.length} andere Kopien werden nur auf dem Gerät entfernt. "
            "Bei älteren Android-Versionen kann das endgültig sein.",
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text("Abbrechen"),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text("Kopien entfernen"),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;

      final checkedIDs = <String>[];
      for (final asset in removals) {
        if (!mounted) return;
        if (await _fingerprint(asset) != digest) {
          _status = "Die Dateien haben sich geändert. Bitte suche erneut.";
          return;
        }
        checkedIDs.add(asset.id);
      }
      if (await _fingerprint(keeper) != digest || !mounted) {
        _status = "Das zu behaltende Foto ist nicht mehr verfügbar. "
            "Es wurde nichts entfernt.";
        return;
      }
      final removed = await removeDevicePhotoCopies(checkedIDs);
      if (!mounted) return;
      copies.removeWhere((asset) => removed.contains(asset.id));
      if (copies.length < 2) {
        _groups.remove(digest);
        _keepers.remove(digest);
      }
      _status = removed.isEmpty
          ? "Keine Kopien entfernt."
          : "${removed.length} von ${checkedIDs.length} Kopien entfernt.";
    } catch (_) {
      _status = "Der Vorgang konnte nicht abgeschlossen werden. "
          "Bitte suche erneut, um die verbleibenden Kopien zu prüfen.";
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final groups = _groups.entries.toList(growable: false);
    return Scaffold(
      appBar: AppBar(title: const Text(LocalDuplicatesPage.title)),
      body: Column(
        children: [
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              "Vergleicht freigegebene Fotos auf diesem Gerät ohne Upload. "
              "Wähle in jeder Gruppe das Foto, das du behalten möchtest.",
            ),
          ),
          FilledButton(
            onPressed: _busy ? null : _scan,
            child: const Text("Dubletten suchen"),
          ),
          if (_busy) const LinearProgressIndicator(),
          if (_status case final status?)
            Padding(padding: const EdgeInsets.all(16), child: Text(status)),
          Expanded(
            child: ListView.builder(
              itemCount: groups.length,
              itemBuilder: (context, index) {
                final MapEntry(key: digest, value: copies) = groups[index];
                return Card(
                  margin: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      ListTile(title: Text("${copies.length} identische Fotos")),
                      for (final asset in copies)
                        ListTile(
                          leading: Image(
                            image: AssetEntityImageProvider(
                              asset,
                              isOriginal: false,
                              thumbnailSize: const ThumbnailSize(96, 96),
                            ),
                            width: 56,
                            height: 56,
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) =>
                                const Icon(Icons.image),
                          ),
                          title: Text(_name(asset)),
                          subtitle: Text(
                            asset.relativePath ?? "Ordner unbekannt",
                          ),
                          trailing: _keepers[digest] == asset.id
                              ? const Icon(
                                  Icons.check,
                                  semanticLabel: "Behalten",
                                )
                              : const Icon(Icons.radio_button_unchecked),
                          selected: _keepers[digest] == asset.id,
                          enabled: !_busy,
                          onTap: _busy
                              ? null
                              : () => setState(() {
                                    _keepers[digest] = asset.id;
                                  }),
                        ),
                      TextButton(
                        onPressed: _busy || !_keepers.containsKey(digest)
                            ? null
                            : () => _confirmRemoval(digest, copies),
                        child: const Text("Andere Kopien entfernen"),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
