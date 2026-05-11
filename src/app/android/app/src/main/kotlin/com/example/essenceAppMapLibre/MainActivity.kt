package com.example.essenceAppMapLibre

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import okhttp3.OkHttpClient
import org.maplibre.android.MapLibre
import org.maplibre.android.WellKnownTileServer
import org.maplibre.android.module.http.HttpRequestUtil

class MainActivity: FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // MapLibre.getInstance() must be called before any MapLibre API (including
        // HttpRequestUtil). The maplibre_gl plugin also calls this; calling twice is safe.
        MapLibre.getInstance(applicationContext, "", WellKnownTileServer.MapLibre)
        // Inject a fresh OkHttpClient so MapLibre's native HTTP layer uses the Android
        // system trust store and respects network_security_config.xml.
        HttpRequestUtil.setOkHttpClient(OkHttpClient.Builder().build())
    }
}
