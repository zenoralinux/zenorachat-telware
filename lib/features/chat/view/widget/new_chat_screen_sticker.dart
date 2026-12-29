import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/view/widget/lottie_viewer.dart';

class NewChatScreenSticker extends StatelessWidget {
  const NewChatScreenSticker({
    super.key,
    required String chosenAnimation,
    this.onStickerTap,
    this.isSending = false,
  }) : _chosenAnimation = chosenAnimation;

  final String _chosenAnimation;
  final VoidCallback? onStickerTap;
  final bool isSending;

  @override
  Widget build(BuildContext context) {
    Palette.bind(context);
    return Center(
      child: Container(
        width: 210,
        margin: const EdgeInsets.symmetric(horizontal: 24.0),
        padding: const EdgeInsets.all(22.0),
        decoration: BoxDecoration(
          color: const Color.fromRGBO(4, 86, 57, 0.30),
          borderRadius: BorderRadius.circular(16.0),
          boxShadow: const [
            BoxShadow(
              color: Colors.black26,
              blurRadius: 4.0,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
             Text(
              'No messages here yet...',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: Palette.primaryText,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 10),
             Text(
              'Send a message or tap the greeting below.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: Palette.primaryText,
              ),
            ),
            const SizedBox(height: 20),
            Stack(
              alignment: Alignment.center,
              children: [
                LottieViewer(
                  path: _chosenAnimation,
                  width: 100,
                  height: 100,
                  isLooping: true,
                  onTap: isSending ? null : onStickerTap,
                ),
                if (isSending)
                  const Positioned.fill(
                    child: ColoredBox(
                      color: Color(0x55000000),
                      child: Center(
                        child: SizedBox(
                          width: 26,
                          height: 26,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
