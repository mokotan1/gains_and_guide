package com.example.gains_and_guide

import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.view.View
import android.webkit.JavascriptInterface
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.FlutterInjector
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import org.json.JSONObject

internal class AndroidProductPreviewFactory(messenger: BinaryMessenger) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    private val foodCatalogChannel = MethodChannel(messenger, "gains_and_guide/preview_food_catalog")

    companion object {
        const val VIEW_TYPE = "gains_and_guide/android_product_preview"
        private const val PREVIEW_ORIGIN = "https://preview.gainsandguide.invalid/"
        private const val PREVIEW_ASSET = "outputs/android-product-prototype.html"
        private const val RESEARCH_URL = "https://pmc.ncbi.nlm.nih.gov/articles/PMC12488546/"
    }

    @SuppressLint("SetJavaScriptEnabled")
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val assetPath = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset(PREVIEW_ASSET)
        val html = context.assets.open(assetPath).bufferedReader(Charsets.UTF_8).use { it.readText() }
        var active = true
        val preview = WebView(context).apply {
            settings.apply {
                javaScriptEnabled = true
                domStorageEnabled = true
                allowFileAccess = false
                allowContentAccess = false
                blockNetworkLoads = true
            }
            addJavascriptInterface(PreviewFoodSearch { id, query, offset ->
                post {
                    if (active) foodCatalogChannel.invokeMethod("search", mapOf("query" to query, "offset" to offset), object : MethodChannel.Result {
                        private fun respond(payload: String) {
                            if (active) evaluateJavascript("window.ggPreviewFoodSearchResult($id, ${JSONObject.quote(payload)})", null)
                        }

                        override fun success(result: Any?) = respond(result as? String ?: "")
                        override fun error(code: String, message: String?, details: Any?) = respond("")
                        override fun notImplemented() = respond("")
                    })
                }
            }, "ggPreviewFoodCatalog")
            webViewClient = object : WebViewClient() {
                override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                    if (request.isForMainFrame && request.hasGesture() && request.url.toString() == RESEARCH_URL) {
                        val intent = Intent(Intent.ACTION_VIEW, request.url)
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        runCatching { context.startActivity(intent) }
                    }
                    return true
                }
            }
            loadDataWithBaseURL(PREVIEW_ORIGIN, html, "text/html", "UTF-8", null)
        }
        return object : PlatformView {
            override fun getView(): View = preview

            override fun dispose() {
                active = false
                preview.removeJavascriptInterface("ggPreviewFoodCatalog")
                preview.destroy()
            }
        }
    }

    private class PreviewFoodSearch(private val onSearch: (Int, String, Int) -> Unit) {
        @JavascriptInterface
        fun search(id: Int, query: String, offset: Int) {
            onSearch(id, query.take(80), offset.coerceAtLeast(0))
        }
    }
}
