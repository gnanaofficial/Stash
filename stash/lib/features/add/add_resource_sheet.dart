import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../core/models/resource.dart';
import '../../core/providers/app_providers.dart';
import '../../core/services/cloudflare_r2_service.dart';
import '../../core/services/auto_file.dart';
import '../../core/services/haptics.dart';
import '../../core/services/link_intake.dart';
import '../../core/services/link_parser.dart';
import '../../core/services/link_preview_service.dart';
import '../../core/services/location_service.dart';
import '../../core/services/place_finder.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../../core/theme/resource_components.dart';
import 'item_actions.dart';

class AddResourceSheet extends ConsumerStatefulWidget {
  final String? prefillUrl;
  final String? prefillNotes;
  final File? prefillFile;
  final String? preselectedCollectionId;

  /// Set to edit a saved item instead of adding one.
  final ResourceModel? existing;

  const AddResourceSheet({
    super.key,
    this.prefillUrl,
    this.prefillNotes,
    this.prefillFile,
    this.preselectedCollectionId,
    this.existing,
  });

  @override
  ConsumerState<AddResourceSheet> createState() => _AddResourceSheetState();
}

class _AddResourceSheetState extends ConsumerState<AddResourceSheet> {
  final _urlController = TextEditingController();
  final _titleController = TextEditingController();
  final _noteController = TextEditingController();
  final _tagController = TextEditingController();

  final List<String> _selectedColIds = [];
  LinkPreviewData? _preview;
  bool _loading = false;
  bool _uploadingFile = false;
  bool _fetchingLocation = false;
  String? _detectedLocation;
  double? _latitude;
  double? _longitude;
  final List<String> _tags = [];
  File? _pickedFile;
  String? _uploadedPdfUrl;
  LinkCheck? _check;
  String? _problem;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (widget.existing case final item?) {
      // Stand-in titles are left empty so there is nothing to delete first.
      _titleController.text =
          standInTitles.contains(item.title) ? '' : item.title;
      _urlController.text = item.url;
      _noteController.text = item.notes;
      _tags.addAll(item.tags);
      // Unsorted means "none chosen", so picking any collection leaves it.
      _selectedColIds
          .addAll(item.collectionIds.where((id) => id != unsortedId));
      _detectedLocation = item.locationName;
      _latitude = item.latitude;
      _longitude = item.longitude;
    }
    if (widget.preselectedCollectionId != null) {
      _selectedColIds.add(widget.preselectedCollectionId!);
    }
    if (widget.prefillNotes != null && widget.prefillNotes!.isNotEmpty) {
      _noteController.text = widget.prefillNotes!;
    }
    if (widget.prefillFile != null) {
      _pickedFile = widget.prefillFile;
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _uploadGivenFile(widget.prefillFile!));
    }
    if (widget.prefillUrl != null) {
      _urlController.text = widget.prefillUrl!;
      WidgetsBinding.instance.addPostFrameCallback((_) => _fetchMetadata());
    }
  }

  @override
  void dispose() {
    _urlController.dispose();
    _titleController.dispose();
    _noteController.dispose();
    _tagController.dispose();
    super.dispose();
  }

  /// Fills in a collection and tags the user has not chosen themselves.
  void _suggest(String url, String title, [String description = '']) {
    final filed = autoFile(
      url: url,
      title: title,
      description: description,
      note: _noteController.text,
      collections: ref.read(collectionsProvider),
    );
    setState(() {
      if (_selectedColIds.isEmpty) {
        final known = ref.read(collectionsProvider).map((c) => c.id).toSet();
        _selectedColIds.addAll(filed.all.where(known.contains));
      }
      if (_tags.isEmpty) _tags.addAll(filed.tags);
    });
  }

  Future<void> _uploadGivenFile(File file) async {
    final fileName = file.path.split(Platform.pathSeparator).last;
    setState(() {
      _pickedFile = file;
      _uploadingFile = true;
    });

    final cloudUrl = await CloudflareR2Service.instance.uploadFile(
      file: file,
      customFileName: fileName,
      folder: 'vault_documents',
    );

    if (mounted) {
      setState(() {
        _uploadingFile = false;
        _uploadedPdfUrl = cloudUrl;
        if (_urlController.text.isEmpty && cloudUrl != null) {
          _urlController.text = cloudUrl;
        }
        if (!_tags.contains('pdf') && fileName.toLowerCase().endsWith('.pdf')) {
          _tags.add('pdf');
        }
      });
      _suggest(_urlController.text, fileName);
    }
  }

  Future<void> _fetchMetadata() async {
    final url = extractUrls(_urlController.text).firstOrNull;
    if (url == null) {
      setState(() => _problem = 'That does not look like a link.');
      return;
    }
    setState(() {
      _loading = true;
      _problem = null;
    });
    final check = await ref.read(linkPreviewProvider).check(url);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _check = check;
      _preview = check.status == LinkStatus.broken ? null : check.preview;
      _problem = switch (check.status) {
        LinkStatus.broken => check.reason,
        LinkStatus.unconfirmed => check.preview.source == 'instagram'
            ? 'Instagram did not share what this is about. '
                'Add a few words so you can find this later.'
            : 'The site would not let Stash confirm this link. You can still save it.',
        LinkStatus.offline =>
          'Could not check it right now. Stash will try again later.',
        LinkStatus.ok => null,
      };
      // A made-up title such as "Instagram reel" is only a hint, not a value.
      if (check.status == LinkStatus.ok) {
        _titleController.text = check.preview.title;
      }
    });
    if (check.status == LinkStatus.ok) {
      _suggest(url, check.preview.title, check.preview.description);
    }
  }

  Future<void> _pickAndUploadPdf() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'doc', 'docx', 'txt', 'png', 'jpg'],
    );

    if (result != null && result.files.single.path != null) {
      final file = File(result.files.single.path!);
      final fileName = result.files.single.name;

      setState(() {
        _pickedFile = file;
        _uploadingFile = true;
      });

      final cloudUrl = await CloudflareR2Service.instance.uploadFile(
        file: file,
        customFileName: fileName,
        folder: 'vault_documents',
      );

      if (mounted) {
        setState(() {
          _uploadingFile = false;
          _uploadedPdfUrl = cloudUrl;
          if (_urlController.text.isEmpty && cloudUrl != null) {
            _urlController.text = cloudUrl;
          }
          if (!_tags.contains('pdf')) {
            _tags.add('pdf');
          }
        });
      }
    }
  }

  /// Asks for a place by name, or uses where the phone is now.
  Future<void> _addLocation() async {
    final typed =
        await showAppSheet<String>(context, (_) => const _PlaceSheet());
    if (typed == null || !mounted) return;
    setState(() {
      _fetchingLocation = true;
      _problem = null;
    });
    FoundPlace? place;
    try {
      place = typed.isEmpty
          ? await currentPlace()
          : await ref.read(geocoderProvider)(typed).then(
              (at) => at == null ? null : FoundPlace(typed, at.$1, at.$2));
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _fetchingLocation = false;
      if (place == null) {
        _problem = typed.isEmpty
            ? 'Could not get your location.'
            : 'Could not find "$typed" on the map. Try adding the city.';
      } else {
        _detectedLocation = place.name;
        _latitude = place.latitude;
        _longitude = place.longitude;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final collections = ref.watch(collectionsProvider);

    return AppSheet(
      title: widget.existing == null ? 'Save to Stash' : 'Edit item',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: AppField(
                  controller: _urlController,
                  placeholder: 'Paste a link',
                  icon: CupertinoIcons.link,
                  keyboardType: TextInputType.url,
                  onSubmitted: (_) => _fetchMetadata(),
                ),
              ),
              const SizedBox(width: 8),
              _loading
                  ? const SizedBox.square(
                      dimension: 52,
                      child: CupertinoActivityIndicator(color: AppColors.ink),
                    )
                  : RoundIconButton(
                      icon: CupertinoIcons.arrow_right,
                      label: 'Load preview',
                      size: 52,
                      background: AppColors.canvas,
                      onTap: _fetchMetadata,
                    ),
            ],
          ),
          if (_problem != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _problem!,
                  style: AppText.label.copyWith(
                    color: _check?.status == LinkStatus.unconfirmed ||
                            _check?.status == LinkStatus.offline
                        ? AppColors.warning
                        : AppColors.danger,
                  ),
                ),
              ),
            ),
          AnimatedSize(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _preview == null
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: _buildPreview(_preview!),
                  ),
          ),
          if (widget.existing != null || _preview != null) ...[
            const SizedBox(height: 10),
            AppField(
              controller: _titleController,
              placeholder: _check?.status == LinkStatus.unconfirmed ||
                      standInTitles.contains(widget.existing?.title)
                  ? 'What is it about?'
                  : 'Title',
              icon: CupertinoIcons.textformat,
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  label: _uploadedPdfUrl != null
                      ? 'File uploaded'
                      : (_pickedFile != null ? 'File attached' : 'Upload file'),
                  icon: _pickedFile != null
                      ? CupertinoIcons.checkmark_alt
                      : CupertinoIcons.paperclip,
                  style: AppButtonStyle.soft,
                  height: 48,
                  loading: _uploadingFile,
                  onTap: _pickAndUploadPdf,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: AppButton(
                  label: _detectedLocation != null
                      ? 'Location added'
                      : 'Add location',
                  icon: _detectedLocation != null
                      ? CupertinoIcons.checkmark_alt
                      : CupertinoIcons.location,
                  style: AppButtonStyle.soft,
                  height: 48,
                  loading: _fetchingLocation,
                  onTap: _addLocation,
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(child: Text('Collections', style: AppText.label)),
              Text(
                _selectedColIds.isEmpty
                    ? (widget.existing == null ? 'Chosen for you' : 'Unsorted')
                    : '${_selectedColIds.length} selected',
                style: AppText.label,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final col in collections)
                if (col.id != unsortedId)
                  AppChip(
                    label: col.name,
                    icon: _selectedColIds.contains(col.id)
                        ? CupertinoIcons.checkmark_alt
                        : collectionIcon(col),
                    selected: _selectedColIds.contains(col.id),
                    background: AppColors.tone(col.colorIndex),
                    onTap: () => setState(() {
                      if (!_selectedColIds.remove(col.id)) {
                        _selectedColIds.add(col.id);
                      }
                    }),
                  ),
            ],
          ),
          const SizedBox(height: 24),
          AppField(
            controller: _noteController,
            placeholder: 'Note',
            icon: CupertinoIcons.pencil,
          ),
          const SizedBox(height: 10),
          AppField(
            controller: _tagController,
            placeholder: 'Add a tag and press enter',
            icon: CupertinoIcons.number,
            onSubmitted: (_) => setState(_commitTag),
          ),
          if (_tags.isNotEmpty || _detectedLocation != null) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (_detectedLocation != null)
                  RemovableTag(
                    label: _detectedLocation!,
                    icon: CupertinoIcons.location_solid,
                    onRemove: () => setState(() {
                      _detectedLocation = null;
                      _latitude = null;
                      _longitude = null;
                    }),
                  ),
                for (final tag in _tags)
                  RemovableTag(
                    label: '#$tag',
                    onRemove: () => setState(() => _tags.remove(tag)),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 24),
          AppButton(label: 'Save', loading: _saving, onTap: _save),
        ],
      ),
    );
  }

  Widget _buildPreview(LinkPreviewData preview) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.canvas,
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.thumb),
            child: SizedBox.square(
              dimension: 60,
              child: NetImage(
                url: preview.thumbnailUrl,
                icon: CupertinoIcons.link,
                tone: AppColors.sourceTone(preview.source),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  preview.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.bodyStrong,
                ),
                if (preview.description.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    preview.description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.label,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _commitTag() {
    final t = _tagController.text.trim().toLowerCase().replaceFirst('#', '');
    if (t.isNotEmpty && !_tags.contains(t)) _tags.add(t);
    _tagController.clear();
  }

  Future<void> _save() async {
    if (_saving) return;
    final typed = _urlController.text.trim();
    final urls = extractUrls(typed);
    if (urls.isEmpty) {
      setState(() => _problem = 'Paste a link first.');
      return;
    }
    final intake = ref.read(linkIntakeProvider);
    final container = ProviderScope.containerOf(context, listen: false);

    // Several links at once are checked and filed on their own.
    if (urls.length > 1) {
      setState(() => _saving = true);
      final results = await intake.addFromText(typed);
      final added = results.where((r) => r.isNew).length;
      if (mounted) Navigator.pop(context);
      showNotice('Saved $added of ${results.length} links');
      return;
    }

    final url = urls.single;
    final existing = widget.existing;
    final twin = intake.findExisting(url);
    if (twin != null && twin.id != existing?.id) {
      setState(() =>
          _problem = 'Already saved in ${collectionNameOf(container, twin)}.');
      return;
    }

    // Check a link that was never checked, or was changed since. A broken link
    // stops the first tap; a second tap saves it anyway.
    final isFile = _pickedFile != null;
    if (!isFile &&
        url != existing?.url &&
        _check?.url != url &&
        _checkedUrl != url) {
      setState(() => _saving = true);
      await _fetchMetadata();
      if (!mounted) return;
      _checkedUrl = url;
      setState(() => _saving = false);
      if (_check?.status == LinkStatus.broken) {
        setState(() =>
            _problem = '${_check!.reason} Tap Save again to keep it anyway.');
        return;
      }
    }

    setState(() => _saving = true);
    _commitTag();
    // Nothing chosen: file it by the words typed here.
    if (_selectedColIds.isEmpty) _suggest(url, _titleController.text);
    if (_latitude == null && existing == null) {
      final place = await findPlace(
        ref.read(geocoderProvider),
        url: _check?.url ?? url,
        text: [
          _noteController.text,
          _titleController.text,
          _preview?.description ?? '',
        ].join('\n'),
        aboutPlaces: const {'food', 'travel', 'shopping'}.any(_tags.contains),
      );
      if (!mounted) return;
      _detectedLocation = place?.name;
      _latitude = place?.latitude;
      _longitude = place?.longitude;
    }
    final collectionIds = _selectedColIds.isNotEmpty
        ? [..._selectedColIds]
        : [await ref.read(collectionsProvider.notifier).ensureUnsorted()];
    final fileName = _pickedFile?.path.split(Platform.pathSeparator).last;
    final title = _titleController.text.trim();
    final preview = _preview;
    final sameLink = existing != null && existing.url == url && preview == null;
    final broken = _check?.status == LinkStatus.broken;

    final resource = ResourceModel(
      id: existing?.id ?? const Uuid().v4(),
      collectionId: collectionIds.first,
      collectionIds: collectionIds,
      url: preview != null ? (_check?.url ?? url) : url,
      title: title.isNotEmpty
          ? title
          : (fileName ?? preview?.title ?? existing?.title ?? url),
      description: sameLink ? existing.description : preview?.description ?? '',
      thumbnailUrl:
          sameLink ? existing.thumbnailUrl : preview?.thumbnailUrl ?? '',
      type: isFile
          ? ResourceType.document
          : sameLink
              ? existing.type
              : preview?.type ?? ResourceModel.detectType(url),
      source: isFile
          ? 'pdf'
          : sameLink
              ? existing.source
              : preview?.source ?? ResourceModel.detectSource(url),
      createdAt: existing?.createdAt ?? DateTime.now(),
      notes: _noteController.text.trim(),
      tags: [..._tags],
      locationName: _detectedLocation,
      latitude: _detectedLocation == null ? null : _latitude,
      longitude: _detectedLocation == null ? null : _longitude,
      isFavorite: existing?.isFavorite ?? false,
      processingState: _check?.status == LinkStatus.offline
          ? 'pending'
          : broken || collectionIds.first == unsortedId
              ? 'needs_review'
              : 'organized',
    );

    await ref.read(resourcesProvider.notifier).addResource(resource);
    if (mounted) Navigator.pop(context);
    Haptics.success();
    showNotice(existing != null
        ? 'Changes saved'
        : 'Saved to ${collectionNameOf(container, resource)}');
  }

  String? _checkedUrl;
}

/// Returns the typed place, or an empty string for "where I am now".
class _PlaceSheet extends StatefulWidget {
  const _PlaceSheet();

  @override
  State<_PlaceSheet> createState() => _PlaceSheetState();
}

class _PlaceSheetState extends State<_PlaceSheet> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _done() {
    final text = _controller.text.trim();
    if (text.isNotEmpty) Navigator.pop(context, text);
  }

  @override
  Widget build(BuildContext context) {
    return AppSheet(
      title: 'Where is it?',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppField(
            controller: _controller,
            placeholder: 'Place and city, e.g. Charminar, Hyderabad',
            icon: CupertinoIcons.location,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _done(),
          ),
          const SizedBox(height: 12),
          AppButton(label: 'Find on map', onTap: _done),
          const SizedBox(height: 10),
          AppButton(
            label: 'Use where I am now',
            icon: CupertinoIcons.location_fill,
            style: AppButtonStyle.soft,
            onTap: () => Navigator.pop(context, ''),
          ),
        ],
      ),
    );
  }
}
