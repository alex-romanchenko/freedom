import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../config/api_config.dart';
import '../localization/app_localizations.dart';
import '../models/photo_model.dart';
import '../services/photo_service.dart';
import '../widgets/cached_media.dart';
import 'photo_details_screen.dart';

class PhotosScreen extends StatefulWidget {
  final int userId;
  final bool canManage;

  const PhotosScreen({super.key, required this.userId, this.canManage = false});

  @override
  State<PhotosScreen> createState() => _PhotosScreenState();
}

class _PhotosScreenState extends State<PhotosScreen> {
  final PhotoService _photoService = PhotoService();
  final ImagePicker _picker = ImagePicker();

  List<PhotoModel> photos = [];
  bool loading = true;
  bool uploading = false;
  String? error;

  @override
  void initState() {
    super.initState();
    loadPhotos();
  }

  Future<void> loadPhotos() async {
    setState(() {
      loading = true;
      error = null;
    });

    try {
      final data = await _photoService.getUserPhotos(widget.userId);

      if (!mounted) return;

      setState(() {
        photos = data;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        error = e.toString();
        loading = false;
      });
    }
  }

  Future<void> addPhoto() async {
    final image = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 80,
    );
    if (image == null || !mounted) return;

    setState(() => uploading = true);
    try {
      await _photoService.uploadPhoto(filePath: image.path);
      await loadPhotos();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => uploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(
          context.tr('photos'),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
        backgroundColor: colors.surface,
        actions: widget.canManage
            ? [
                TextButton.icon(
                  onPressed: uploading ? null : addPhoto,
                  icon: uploading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.add_photo_alternate_outlined),
                  label: Text(context.tr('add')),
                ),
              ]
            : null,
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : error != null
          ? Center(child: Text(error!))
          : photos.isEmpty
          ? Center(child: Text(context.tr('no_photos')))
          : RefreshIndicator(
              onRefresh: loadPhotos,
              child: GridView.builder(
                padding: const EdgeInsets.all(10),
                itemCount: photos.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 6,
                  crossAxisSpacing: 6,
                ),
                itemBuilder: (_, index) {
                  final photo = photos[index];

                  return GestureDetector(
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => PhotoDetailsScreen(
                            photo: photo,
                            canManage: widget.canManage,
                            onChanged: loadPhotos,
                          ),
                        ),
                      );
                    },
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: CachedAppImage(
                        imageUrl: ApiConfig.fileUrl(photo.image),
                        fit: BoxFit.cover,
                        memCacheWidth: 360,
                      ),
                    ),
                  );
                },
              ),
            ),
    );
  }
}
