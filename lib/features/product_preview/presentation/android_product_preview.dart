import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _previewBuild = bool.fromEnvironment('GG_ANDROID_PREVIEW');

bool get androidProductPreviewEnabled =>
    _previewBuild && !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

class AndroidProductPreview extends StatelessWidget {
  const AndroidProductPreview({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      title: 'Gains & Guide',
      debugShowCheckedModeBanner: false,
      home: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle(
          statusBarColor: Color(0xFFFFFFFF),
          statusBarIconBrightness: Brightness.dark,
          systemNavigationBarColor: Color(0xFFFFFFFF),
          systemNavigationBarIconBrightness: Brightness.dark,
        ),
        child: Scaffold(
          backgroundColor: Color(0xFFFFFFFF),
          resizeToAvoidBottomInset: true,
          body: SafeArea(
            child: AndroidView(
              viewType: 'gains_and_guide/android_product_preview',
            ),
          ),
        ),
      ),
    );
  }
}
