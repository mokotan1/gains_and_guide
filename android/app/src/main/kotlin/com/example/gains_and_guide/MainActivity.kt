package com.example.gains_and_guide

import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

/**
 * The `health` plugin registers Health Connect permissions with
 * `ComponentActivity.registerForActivityResult`, which needs [FlutterFragmentActivity].
 */
class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.platformViewsController.registry.registerViewFactory(
            AndroidProductPreviewFactory.VIEW_TYPE,
            AndroidProductPreviewFactory(),
        )
    }
}
