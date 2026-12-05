package com.ryanheise.audioservice

import android.app.Service
import android.support.v4.media.session.MediaControllerCompat
import android.support.v4.media.session.PlaybackStateCompat

internal object TunliAudioServiceLifecycle {
    fun exitForeground() {
        val service = AudioService.instance ?: return
        // stopSelf() on idle leaves a bound service alive and in the foreground.
        // Wait for audio_service to apply the idle state before leaving it.
        if (service.playbackState == PlaybackStateCompat.STATE_NONE) {
            service.stopForeground(Service.STOP_FOREGROUND_REMOVE)
            return
        }

        val token = service.sessionToken ?: return
        val controller = MediaControllerCompat(service, token)
        controller.registerCallback(object : MediaControllerCompat.Callback() {
            override fun onPlaybackStateChanged(state: PlaybackStateCompat?) {
                if (state?.state == PlaybackStateCompat.STATE_NONE) {
                    controller.unregisterCallback(this)
                    if (service.playbackState == PlaybackStateCompat.STATE_NONE) {
                        service.stopForeground(Service.STOP_FOREGROUND_REMOVE)
                    }
                }
            }

            override fun onSessionDestroyed() {
                controller.unregisterCallback(this)
            }
        })
    }
}
