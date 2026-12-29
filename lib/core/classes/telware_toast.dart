import 'package:flutter/material.dart';
import 'package:fluttertoast/fluttertoast.dart';

class TelwareToast{
  static String? _message;

  static Future<bool?> showToast({
    required String msg,
    Toast? toastLength,
    int timeInSecForIosWeb = 1,
    double? fontSize,
    String? fontAsset,
    ToastGravity? gravity,
    Color? backgroundColor,
    Color? textColor,
    bool webShowClose = false,
    webBgColor = "linear-gradient(to right, #263746, #263746)",
    webPosition = "right",
  }) async {
    _message = msg;
    return await Fluttertoast.showToast(
      msg: msg,
      toastLength: toastLength,
      timeInSecForIosWeb: timeInSecForIosWeb,
      fontSize: fontSize,
      fontAsset: fontAsset,
      gravity: gravity,
      backgroundColor: backgroundColor ?? const Color(0xFF263746),
      textColor: textColor ?? const Color(0xFFFFFFFF),
      webShowClose: webShowClose,
      webBgColor: webBgColor,
      webPosition: webPosition,
    );
  }

  static Future<bool?> cancel() async {
    return await Fluttertoast.cancel();
  }

  static String? get message => _message;

  TelwareToast._();
}