import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../nutrition/data/mfds_food_catalog.dart';
import '../../nutrition/domain/food_search_filter.dart';

const _previewBuild = bool.fromEnvironment('GG_ANDROID_PREVIEW');

bool get androidProductPreviewEnabled =>
    _previewBuild && !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

class AndroidProductPreview extends StatefulWidget {
  const AndroidProductPreview({super.key});

  @override
  State<AndroidProductPreview> createState() => _AndroidProductPreviewState();
}

class _AndroidProductPreviewState extends State<AndroidProductPreview> {
  static const _catalogChannel =
      MethodChannel('gains_and_guide/preview_food_catalog');
  final _catalog = MfdsFoodCatalog();

  @override
  void initState() {
    super.initState();
    _catalogChannel.setMethodCallHandler(_search);
  }

  Future<String> _search(MethodCall call) async {
    if (call.method != 'search') throw MissingPluginException();
    final arguments = call.arguments;
    final query = arguments is Map ? arguments['query'] : null;
    final offset = arguments is Map ? arguments['offset'] : null;
    if (query is! String ||
        query.trim().isEmpty ||
        query.length > 80 ||
        offset is! int ||
        offset < 0 ||
        offset > 400000) {
      throw PlatformException(code: 'invalid_query');
    }
    final result = await _catalog.search(query,
        offset: offset, filter: const FoodSearchFilter());
    return jsonEncode({
      'items': [
        for (final food in result.items.take(foodSearchPageSize))
          {
            'id': food.id,
            'name': food.name,
            'basis': food.basisQuantity,
            'unit': food.unit,
            'calories': food.basisCalories,
            'portion': food.serving?.quantity,
            'manufacturer': food.manufacturer,
          },
      ],
      'nextOffset': result.items.length > foodSearchPageSize
          ? offset + foodSearchPageSize
          : null,
    });
  }

  @override
  void dispose() {
    _catalogChannel.setMethodCallHandler(null);
    unawaited(_catalog.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      title: 'Gains & Guide',
      debugShowCheckedModeBanner: false,
      home: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle(
          statusBarColor: Color(0xFFF2F4F1),
          statusBarIconBrightness: Brightness.dark,
          systemNavigationBarColor: Color(0xFFFFFFFF),
          systemNavigationBarIconBrightness: Brightness.dark,
        ),
        child: Scaffold(
          backgroundColor: Color(0xFFF2F4F1),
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
