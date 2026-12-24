import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/services/zenora_local_media_variant_service.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/core/theme/zenora_avatar_accent.dart';
import 'package:telware_cross_platform/features/user/view/widget/avatar_generator.dart';

class ProfileAvatarWidget extends StatelessWidget {
  final String? imagePath;
  final Uint8List? imageMemory;
  final double imageWidth;
  final double imageHeight;
  final String text;
  final double fontSize;
  final FontWeight? fontWeight;
  final double radius;
  final VoidCallback? onTap;
  final bool authenticatedImage;
  final String? avatarIdentity;

  const ProfileAvatarWidget({
    super.key,
    required this.text,
    this.imagePath,
    this.imageMemory,
    this.imageWidth = 50,
    this.imageHeight = 50,
    this.fontSize = 14,
    this.fontWeight = FontWeight.normal,
    this.radius = 50,
    this.onTap,
    this.authenticatedImage = false,
    this.avatarIdentity,
  });

  Widget _fallbackAvatar() {
    return AvatarGenerator(
      name: text,
      backgroundColor: (avatarIdentity?.trim().isNotEmpty ?? false)
          ? ZenoraAvatarAccent.forIdentityKey(avatarIdentity!.trim())
          : getRandomColor(text),
      size: imageWidth,
    );
  }

  Widget _memoryAvatar(Uint8List bytes) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Image.memory(
        bytes,
        width: imageWidth,
        height: imageHeight,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) => _fallbackAvatar(),
      ),
    );
  }

  Widget _pathAvatar(BuildContext context, String path) {
    if (authenticatedImage) {
      final edge = (imageWidth > imageHeight ? imageWidth : imageHeight) *
          MediaQuery.devicePixelRatioOf(context);
      final targetEdge = edge.ceil().clamp(48, 512).toInt();
      return FutureBuilder<Uint8List?>(
        future: ZenoraLocalMediaVariantService.instance.loadAvatarBytes(
          path,
          edge: targetEdge,
        ),
        builder: (context, snapshot) {
          final bytes = snapshot.data;
          if (bytes == null || bytes.isEmpty) return _fallbackAvatar();
          return _memoryAvatar(bytes);
        },
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Image.network(
        path,
        width: imageWidth,
        height: imageHeight,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) => _fallbackAvatar(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final memory = imageMemory;
    final path = imagePath;

    return Padding(
      padding: const EdgeInsets.only(right: 4.0),
      child: memory != null
          ? _memoryAvatar(memory)
          : path != null && path.isNotEmpty
              ? _pathAvatar(context, path)
              : _fallbackAvatar(),
    );
  }
}
