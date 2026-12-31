package com.shipitandrei.remotetvplus.ui

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import com.shipitandrei.remotetvplus.RemoteTVPlusApplication
import com.shipitandrei.remotetvplus.ui.theme.RemoteTVPlusTheme
import com.shipitandrei.remotetvplus.viewmodel.RemoteStore

class MainActivity : ComponentActivity() {

    private val remoteStore: RemoteStore by lazy {
        (application as RemoteTVPlusApplication).getRemoteStore()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent {
            RemoteTVPlusTheme {
                RemoteScreen(remoteStore = remoteStore)
            }
        }
    }

    override fun onResume() {
        super.onResume()
        remoteStore.applicationDidBecomeActive()
    }
}
