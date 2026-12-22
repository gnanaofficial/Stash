import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:uuid/uuid.dart';
import '../models/resource.dart';
import '../providers/app_providers.dart';
import 'auto_file.dart';
import 'link_parser.dart';
import 'link_preview_service.dart';
import 'place_finder.dart';

enum IntakeOutcome { saved, savedUnconfirmed, savedOffline, duplicate, broken }

class IntakeResult {
  final String url;
  final IntakeOutcome outcome;

  /// The saved or already existing item. Null only when [outcome] is broken.
  final ResourceModel? resource;
  final String reason;

  const IntakeResult(this.url, this.outcome, {this.resource, this.reason = ''});

  bool get isNew =>
      outcome != IntakeOutcome.duplicate && outcome != IntakeOutcome.broken;
}

final linkPreviewProvider = Provider((_) => LinkPreviewService());
final linkIntakeProvider = Provider(LinkIntake.new);

/// Takes links in, checks them, files them and saves them.
class LinkIntake {
  final Ref _ref;
  LinkIntake(this._ref);

  ResourceModel? findExisting(String url) {
    final key = linkKey(url);
    return _ref
        .read(resourcesProvider)
        .where((r) => linkKey(r.url) == key)
        .firstOrNull;
  }

  Future<List<IntakeResult>> addFromText(String text) async {
    final urls = extractUrls(text);
    // A note only makes sense when it is about one link.
    final note = urls.length == 1 ? textWithoutUrls(text) : '';
    final results = <IntakeResult>[];
    for (var i = 0; i < urls.length; i += 5) {
      final batch = urls.skip(i).take(5).toList();
      final checks = await Future.wait(batch.map((url) async =>
          findExisting(url) != null
              ? null
              : await _ref.read(linkPreviewProvider).check(url)));
      for (final (j, check) in checks.indexed) {
        results.add(await _store(batch[j], check, note));
      }
    }
    return results;
  }

  Future<IntakeResult> _store(String url, LinkCheck? check, String note) async {
    // Checked again here because a short link can lead to a saved page.
    final existing = findExisting(check?.url ?? url);
    if (existing != null) {
      return IntakeResult(url, IntakeOutcome.duplicate, resource: existing);
    }
    if (check!.status == LinkStatus.broken) {
      return IntakeResult(url, IntakeOutcome.broken, reason: check.reason);
    }

    final preview = check.preview;
    final filed = _file(check, note);
    final collections = _ref.read(collectionsProvider.notifier);
    final ids = await collections.ensureAll(filed.all);
    final filedSomewhere = ids.isNotEmpty;
    if (ids.isEmpty) ids.add(await collections.ensureUnsorted());
    final place = check.status == LinkStatus.offline
        ? null
        : await _place(
            check.url, preview.title, preview.description, note, filed);
    final resource = ResourceModel(
      id: const Uuid().v4(),
      collectionId: ids.first,
      collectionIds: ids,
      url: check.url,
      title: preview.title,
      description: preview.description,
      thumbnailUrl: preview.thumbnailUrl,
      type: preview.type,
      source: preview.source,
      createdAt: DateTime.now(),
      notes: note,
      tags: filed.tags,
      locationName: place?.name,
      latitude: place?.latitude,
      longitude: place?.longitude,
      processingState: _state(check.status, filedSomewhere),
    );
    await _ref.read(resourcesProvider.notifier).addResource(resource);
    return IntakeResult(
      check.url,
      switch (check.status) {
        LinkStatus.offline => IntakeOutcome.savedOffline,
        LinkStatus.unconfirmed => IntakeOutcome.savedUnconfirmed,
        _ => IntakeOutcome.saved,
      },
      resource: resource,
    );
  }

  FileSuggestion _file(LinkCheck check, String note) => autoFile(
        url: check.url,
        title: check.preview.title,
        description: check.preview.description,
        note: note,
        type: check.preview.type,
        collections: _ref.read(collectionsProvider),
      );

  String _state(LinkStatus status, bool filed) => switch (status) {
        LinkStatus.offline => 'pending',
        LinkStatus.ok when filed => 'organized',
        _ => 'needs_review',
      };

  Future<FoundPlace?> _place(String url, String title, String description,
          String note, FileSuggestion filed) =>
      findPlace(
        _ref.read(geocoderProvider),
        url: url,
        text: '$note\n$title\n$description',
        aboutPlaces: filed.aboutPlaces,
      );

  static const _itemsVersion = 3;

  /// Brings items saved by earlier versions up to date, once: puts them in
  /// the YouTube and Reels collections and finds their place on the map.
  Future<void> updateOldItems() async {
    final app = Hive.box<dynamic>('app');
    if (app.get('itemsVersion') == _itemsVersion) return;
    final collections = _ref.read(collectionsProvider.notifier);
    await collections.ensureAll(siteCollectionIds.toList());
    for (final r in _ref.read(resourcesProvider)) {
      final filed = autoFile(
        url: r.url,
        title: r.title,
        description: r.description,
        note: r.notes,
        type: r.type,
        collections: _ref.read(collectionsProvider),
      );
      final unsorted = r.collectionIds.every((id) => id == unsortedId);
      final ids = {
        ...r.collectionIds.where((id) => id != unsortedId),
        ...await collections.ensureAll(unsorted ? filed.all : filed.siteIds),
      }.toList();
      final place = r.latitude != null
          ? null
          : await _place(r.url, r.title, r.description, r.notes, filed);
      final moved = ids.isNotEmpty && ids.length != r.collectionIds.length ||
          unsorted && ids.isNotEmpty;
      if (!moved && place == null) continue;
      if (moved) {
        r
          ..collectionIds = ids
          ..collectionId = ids.first;
        if (r.processingState == 'needs_review' &&
            !standInTitles.contains(r.title)) {
          r.processingState = 'organized';
        }
      }
      if (place != null) {
        r
          ..locationName = place.name
          ..latitude = place.latitude
          ..longitude = place.longitude;
      }
      await _ref.read(resourcesProvider.notifier).addResource(r);
    }
    await app.put('itemsVersion', _itemsVersion);
  }

  bool _rechecking = false;

  /// Finishes links that were saved without internet.
  Future<void> recheckPending() async {
    if (_rechecking) return;
    _rechecking = true;
    try {
      final pending = _ref
          .read(resourcesProvider)
          .where((r) => r.processingState == 'pending')
          .toList();
      for (final r in pending) {
        final check = await _ref.read(linkPreviewProvider).check(r.url);
        if (check.status == LinkStatus.offline) continue;
        final current = _ref
            .read(resourcesProvider)
            .where((x) => x.id == r.id && x.processingState == 'pending')
            .firstOrNull;
        if (current == null) continue; // edited or deleted meanwhile
        final filed = _file(check, current.notes);
        final ids =
            await _ref.read(collectionsProvider.notifier).ensureAll(filed.all);
        final place = current.latitude != null
            ? null
            : await _place(check.url, check.preview.title,
                check.preview.description, current.notes, filed);
        // A broken link stays visible for review; it is never deleted here.
        current
          ..processingState = check.status == LinkStatus.broken
              ? 'needs_review'
              : _state(check.status, ids.isNotEmpty)
          ..url = check.url
          ..title = check.preview.title
          ..description = check.preview.description
          ..thumbnailUrl = check.preview.thumbnailUrl
          ..type = check.preview.type
          ..source = check.preview.source
          ..tags = {...current.tags, ...filed.tags}.toList();
        if (ids.isNotEmpty && current.collectionId == unsortedId) {
          current
            ..collectionId = ids.first
            ..collectionIds = ids;
        }
        if (place != null) {
          current
            ..locationName = place.name
            ..latitude = place.latitude
            ..longitude = place.longitude;
        }
        await _ref.read(resourcesProvider.notifier).addResource(current);
      }
    } finally {
      _rechecking = false;
    }
  }
}
