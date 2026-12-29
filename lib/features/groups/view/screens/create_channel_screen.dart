import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';

import '../../../user/view/screens/zenora_profile_photo_crop_screen.dart';

import '../../../../core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import '../../../../core/theme/sizes.dart';

class CreateChannelScreen extends StatefulWidget {
  static const String route = '/create-channel-screen';

  CreateChannelScreen({super.key});

  @override
  State<CreateChannelScreen> createState() => _CreateChannelScreenState();
}

class _CreateChannelScreenState extends State<CreateChannelScreen> {
  final TextEditingController nameController = TextEditingController();
  final TextEditingController descriptionController = TextEditingController();
  File? groupImage;
  String channelName = "";
  String channelDescription = "";

  late FocusNode nameFocusNode;
  late FocusNode descriptionFocusNode;

  bool _isEmojiKeyboardVisible = false;

  @override
  void initState() {
    super.initState();
    nameFocusNode = FocusNode();
    descriptionFocusNode = FocusNode();

    nameFocusNode.addListener(() {
      if (nameFocusNode.hasFocus) {
        setState(() {
          _isEmojiKeyboardVisible = false;
        });
      }
    });

    descriptionFocusNode.addListener(() {
      if (descriptionFocusNode.hasFocus) {
        setState(() {
          _isEmojiKeyboardVisible = false;
        });
      }
    });
  }

  @override
  void dispose() {
    nameController.dispose();
    descriptionController.dispose();
    nameFocusNode.dispose();
    descriptionFocusNode.dispose();
    super.dispose();
  }

  Future<File?> pickImageFromGallery() {
    return pickAndCropZenoraProfilePhoto(context, ImagePicker());
  }


  void _showAlert(BuildContext context, String message) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Error'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('OK'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ZenoraThemeColors.of(context).appBackground,
      appBar: AppBar(
        backgroundColor: ZenoraThemeColors.of(context).surface,
        leading: IconButton(
          icon: Icon(Icons.arrow_back),
          onPressed: () {
            context.pop();
          },
        ),
        title: Text(
          'New Channel',
          style: TextStyle(
            color: ZenoraThemeColors.of(context).primaryText,
            fontSize: Sizes.primaryText,
            fontWeight: FontWeight.w500,
          ),
        ),
        actions: [
          IconButton(
            icon: Icon(
              Icons.check,
              color: ZenoraThemeColors.of(context).primaryText,
            ),
            onPressed: () {
              if (channelName.trim().isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Channel name cannot be empty!',
                      style: TextStyle(color: Colors.white),
                    ),
                    backgroundColor: Colors.red,
                  ),
                );
              } else {
                context.push(
                  Routes.channelSettingsScreen,
                  extra: {
                    'channelName': channelName,
                    'channelDescription': channelDescription,
                    'channelImage': groupImage,
                  },
                );
              }
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 15),
            child: Container(
              color: ZenoraThemeColors.of(context).appBackground,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 15,
                  vertical: 15,
                ),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: () async {
                        final image = await pickImageFromGallery();
                        if (!mounted || image == null) return;
                        setState(() => groupImage = image);
                      },
                      child: CircleAvatar(
                        backgroundColor: ZenoraThemeColors.of(context).primaryAccent,
                        radius: 35,
                        child: groupImage == null
                            ? Icon(
                          Icons.add_a_photo,
                          size: 30,
                        )
                            : ClipOval(
                          child: Image.file(
                            groupImage!,
                            width: 70,
                            height: 70,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 15),
                    Expanded(
                      child: Column(
                        children: [
                          TextField(
                            onChanged: (value) {
                              setState(() {
                                channelName = value;
                              });
                            },
                            focusNode: nameFocusNode,
                            controller: nameController,
                            decoration: InputDecoration(
                              hintText: 'Channel name',
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              hintStyle: TextStyle(color: Colors.white54),
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 8.0,
                                horizontal: 10.0,
                              ),
                              suffixIcon: IconButton(
                                icon: Icon(
                                  _isEmojiKeyboardVisible
                                      ? Icons.keyboard
                                      : Icons.emoji_emotions_outlined,
                                  color: ZenoraThemeColors.of(context).secondaryText,
                                ),
                                onPressed: () {
                                  setState(() {
                                    _isEmojiKeyboardVisible =
                                    !_isEmojiKeyboardVisible;
                                    if (_isEmojiKeyboardVisible) {
                                      FocusScope.of(context).unfocus();
                                    }
                                  });
                                },
                              ),
                            ),
                          ),
                          Container(
                            width: double.infinity,
                            height: 2,
                            color: ZenoraThemeColors.of(context).primaryAccent,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 15,
              vertical: 15,
            ),
            child: Column(
              children: [
                TextField(
                  onChanged: (value) {
                    setState(() {
                      channelDescription = value;
                    });
                  },
                  focusNode: descriptionFocusNode,
                  controller: descriptionController,
                  decoration: InputDecoration(
                    hintText: 'Description',
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    hintStyle: TextStyle(color: Colors.white54),
                    contentPadding: EdgeInsets.symmetric(
                      vertical: 8.0,
                      horizontal: 10.0,
                    ),
                  ),
                ),
                Container(
                  width: double.infinity,
                  height: 2,
                  color: ZenoraThemeColors.of(context).surface,
                ),
                const SizedBox(
                  height: 8,
                ),
                Text(
                  'You can provide an optional description for your channel',
                  style: TextStyle(
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
