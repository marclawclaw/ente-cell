package io.github.marclawclaw.ente_cell

import android.annotation.SuppressLint
import android.app.Activity
import android.app.ActivityManager
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings

/** What Android lets the app do while the user is elsewhere, and where to change it. */
object BackgroundUse {
    fun read(context: Context): Map<String, Boolean> = mapOf(
        "batteryOptimised" to !context.getSystemService(PowerManager::class.java)
            .isIgnoringBatteryOptimizations(context.packageName),
        "restricted" to (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P &&
            context.getSystemService(ActivityManager::class.java).isBackgroundRestricted),
        "dataSaved" to (context.getSystemService(ConnectivityManager::class.java)
            .restrictBackgroundStatus == ConnectivityManager.RESTRICT_BACKGROUND_STATUS_ENABLED),
    )

    // Google Play only allows some apps to ask this directly. This one is not there,
    // and only asks when the user taps the button for it.
    @SuppressLint("BatteryLife")
    fun fix(activity: Activity, what: String) {
        val page = when (what) {
            "battery" -> Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS
            "data" -> Settings.ACTION_IGNORE_BACKGROUND_DATA_RESTRICTIONS_SETTINGS
            else -> Settings.ACTION_APPLICATION_DETAILS_SETTINGS
        }
        val app = Uri.parse("package:${activity.packageName}")
        try {
            activity.startActivity(Intent(page, app))
        } catch (_: ActivityNotFoundException) {
            // Some devices lack a page. Everything can be reached from this one.
            activity.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, app))
        }
    }
}
