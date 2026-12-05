package com.example.job_card

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createNotificationChannel()
    }

    // "New cards": the channel the server names in every push, so a new card
    // pops up with sound instead of arriving silently. The id is also in
    // AndroidManifest.xml and in the server's push/fcm.ts.
    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel("cards", "New cards", NotificationManager.IMPORTANCE_HIGH)
        channel.description = "A colleague added a job card"
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
    }
}
