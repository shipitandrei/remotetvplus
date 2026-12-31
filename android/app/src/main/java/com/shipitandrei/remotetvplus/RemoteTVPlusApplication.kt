package com.shipitandrei.remotetvplus

import android.app.Application
import com.shipitandrei.remotetvplus.discovery.TVDiscovery
import com.shipitandrei.remotetvplus.network.SamsungTVClient
import com.shipitandrei.remotetvplus.viewmodel.RemoteStore
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob

class RemoteTVPlusApplication : Application() {

    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    private lateinit var tvDiscovery: TVDiscovery
    private lateinit var samsungTVClient: SamsungTVClient
    private lateinit var remoteStore: RemoteStore

    override fun onCreate() {
        super.onCreate()

        tvDiscovery = TVDiscovery(this, scope)
        samsungTVClient = SamsungTVClient(this, scope, ::onClientStateChange, ::onClientMessage)
        remoteStore = RemoteStore(this, tvDiscovery, samsungTVClient)
    }

    private fun onClientStateChange(state: SamsungTVClient.ConnectionState) {
        // State changes are handled in RemoteStore via callback
    }

    private fun onClientMessage(message: String) {
        // Messages handled in RemoteStore via callback
    }

    fun getRemoteStore(): RemoteStore = remoteStore
    fun getTVDiscovery(): TVDiscovery = tvDiscovery
    fun getSamsungTVClient(): SamsungTVClient = samsungTVClient
    fun getScope(): CoroutineScope = scope
}