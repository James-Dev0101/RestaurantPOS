import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'brand.dart';
import 'pos.dart';

final _photos = FutureProvider.autoDispose.family<Uint8List, String>(
  (ref, path) => ref.watch(restaurantProvider)!.photoBytes(path),
);

class DishImage extends ConsumerWidget {
  const DishImage(
    this.path, {
    this.size = 52,
    this.placeholder = Icons.restaurant_rounded,
    super.key,
  });
  final IconData placeholder;
  final String? path;
  final double size;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget fallback(IconData icon) => ColoredBox(
      color: lavender,
      child: Center(child: Icon(icon, color: blue)),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox.square(
        dimension: size,
        child: path == null
            ? fallback(placeholder)
            : ref
                  .watch(_photos(path!))
                  .when(
                    data: (bytes) => Image.memory(
                      bytes,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) =>
                          fallback(Icons.broken_image_outlined),
                    ),
                    loading: () => const Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    error: (_, _) => IconButton(
                      tooltip: 'Retry photo',
                      icon: const Icon(Icons.refresh),
                      onPressed: () => ref.invalidate(_photos(path!)),
                    ),
                  ),
      ),
    );
  }
}

class PhotoDraft {
  Uint8List? bytes;
  bool removed = false, picking = false;
}

class PhotoField extends StatefulWidget {
  const PhotoField(this.draft, this.path, {super.key});
  final PhotoDraft draft;
  final String? path;
  @override
  State<PhotoField> createState() => _PhotoFieldState();
}

class _PhotoFieldState extends State<PhotoField> {
  String? error;
  Future<void> pick(ImageSource source) async {
    final draft = widget.draft;
    if (draft.picking) return;
    setState(() {
      draft.picking = true;
      error = null;
    });
    try {
      final file = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1200,
        maxHeight: 1200,
        requestFullMetadata: false,
      );
      if (file == null || !mounted) return;
      if (await file.length() == 0) {
        throw const FormatException(
          'The photo is empty. Choose another image.',
        );
      }
      if (await file.length() > 25 * 1024 * 1024) {
        throw const FormatException('Choose a photo under 25 MB.');
      }
      final buffer = await ui.ImmutableBuffer.fromUint8List(
        await file.readAsBytes(),
      );
      try {
        final descriptor = await ui.ImageDescriptor.encoded(buffer);
        try {
          final landscape = descriptor.width >= descriptor.height;
          final codec = await descriptor.instantiateCodec(
            targetWidth: landscape ? descriptor.width.clamp(1, 1000) : null,
            targetHeight: landscape ? null : descriptor.height.clamp(1, 1000),
          );
          try {
            final frame = await codec.getNextFrame();
            try {
              final png = await frame.image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              if (png == null || png.lengthInBytes > 5242880) {
                throw const FormatException('Choose a smaller photo.');
              }
              draft.bytes = png.buffer.asUint8List();
              draft.removed = false;
            } finally {
              frame.image.dispose();
            }
          } finally {
            codec.dispose();
          }
        } finally {
          descriptor.dispose();
        }
      } finally {
        buffer.dispose();
      }
    } on FormatException catch (e) {
      error = e.message;
    } on MissingPluginException {
      error =
          'Photo support is missing. Install the latest app build and reopen it.';
    } on PlatformException catch (e) {
      debugPrint('Menu photo ${source.name}: ${e.code}');
      error = switch (e.code) {
        'channel-error' =>
          'Photo support did not start. Close the app and reopen the latest installed build.',
        'camera_access_denied' || 'camera_access_restricted' =>
          'Allow camera access in Settings or select a gallery photo.',
        'photo_access_denied' || 'photo_access_restricted' =>
          'Allow access to photos in Settings and try again.',
        'no_available_camera' =>
          'No camera is available. Choose a gallery photo.',
        'already_active' => 'Finish the open photo selection first.',
        _ => 'Could not start ${source.name} (${e.code}). Please try again.',
      };
    } catch (e) {
      debugPrint('Menu photo ${source.name}: ${e.runtimeType}');
      error = 'Could not read this image. Try a different JPEG or PNG.';
    } finally {
      draft.picking = false;
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final draft = widget.draft;
    final camera =
        kIsWeb ||
        [
          TargetPlatform.android,
          TargetPlatform.iOS,
        ].contains(defaultTargetPlatform);
    return Column(
      children: [
        if (draft.picking)
          const LinearProgressIndicator()
        else if (draft.bytes != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Image.memory(
              draft.bytes!,
              height: 128,
              width: double.infinity,
              fit: BoxFit.cover,
            ),
          )
        else if (widget.path != null && !draft.removed)
          DishImage(widget.path, size: 120)
        else
          Container(
            width: double.infinity,
            height: 72,
            decoration: BoxDecoration(
              color: lavender,
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.add_photo_alternate_outlined,
              color: blue,
              size: 34,
            ),
          ),
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            TextButton.icon(
              onPressed: draft.picking ? null : () => pick(ImageSource.gallery),
              icon: const Icon(Icons.photo_library_outlined),
              label: Text(camera ? 'Gallery' : 'Choose photo'),
            ),
            if (camera)
              TextButton.icon(
                onPressed: draft.picking
                    ? null
                    : () => pick(ImageSource.camera),
                icon: const Icon(Icons.camera_alt_outlined),
                label: const Text('Camera'),
              ),
            if (!draft.picking &&
                (draft.bytes != null || widget.path != null && !draft.removed))
              IconButton(
                tooltip: 'Remove photo',
                onPressed: () => setState(() {
                  draft.removed = true;
                  draft.bytes = null;
                  error = null;
                }),
                icon: const Icon(Icons.delete_outline),
              ),
          ],
        ),
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        const SizedBox(height: 12),
      ],
    );
  }
}

List<String> categories(Iterable<Dish> menu) =>
    menu.expand((d) => d.categoryNames).toSet().toList()..sort();

class CategoryBar extends StatelessWidget {
  const CategoryBar(this.options, this.value, this.select, {super.key});
  final List<String> options;
  final String? value;
  final ValueChanged<String?> select;
  @override
  Widget build(BuildContext context) => options.isEmpty
      ? const SizedBox.shrink()
      : SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final c in <String?>[null, ...options])
                Padding(
                  padding: const EdgeInsets.only(right: 8, top: 6, bottom: 8),
                  child: ChoiceChip(
                    label: Text(c ?? 'All items'),
                    selected: value == c,
                    onSelected: (_) => select(c),
                  ),
                ),
            ],
          ),
        );
}
