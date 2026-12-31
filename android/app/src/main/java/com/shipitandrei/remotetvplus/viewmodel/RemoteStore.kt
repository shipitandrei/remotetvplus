package com.shipitandrei.remotetvplus.viewmodel

import android.app.Application
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.preferencesDataStore
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.shipitandrei.remotetvplus.discovery.TVDiscovery
import com.shipitandrei.remotetvplus.model.RemoteCommand
import com.shipitandrei.remotetvplus.model.RemotePreferences
import com.shipitandrei.remotetvplus.model.SamsungTV
import com.shipitandrei.remotetvplus.network.SamsungTVClient
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.channels.ReceiveChannel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

class RemoteStore(
    application: Application,
    private val tvDiscovery: TVDiscovery,
    private val samsungTVClient: SamsungTVClient
) : ViewModel() {

    private val dataStore = application.preferencesDataStore("remotetvplus_prefs")

    sealed interface State {
        data class Idle() : State
        data class Searching() : State
        data class Connecting(val tv: SamsungTV) : State
        data class WaitingForApproval(val tv: SamsungTV) : State
        data class Connected(val tv: SamsungTV) : State
        data class Disconnected(val error: String?) : State
        data class Failed(val error: String) : State
    }

    private val _state = MutableStateFlow<State>(State.Idle())
    val state = _state.asStateFlow()

    private val _televisions = MutableStateFlow<List<SamsungTV>>(emptyList())
    val televisions = _televisions.asStateFlow()

    private val _selectedTelevision = MutableStateFlow<SamsungTV?>(null)
    val selectedTelevision = _selectedTelevision.asStateFlow()

    private val _savedTelevision = MutableStateFlow<SamsungTV?>(null)
    val savedTelevision = _savedTelevision.asStateFlow()

    private var discoveryChannel: ReceiveChannel<SamsungTV>? = null
    private var reconnectJob: kotlinx.coroutines.Job? = null

    init {
        loadSavedTelevision()
        setupClientCallbacks()
    }

    private fun setupClientCallbacks() {
        samsungTVClient.onStateChange = { clientState ->
            viewModelScope.launch {
                when (clientState) {
                    is SamsungTVClient.ConnectionState.Connecting -> {
                        _state.value = State.Connecting(clientState.tv)
                    }
                    is SamsungTVClient.ConnectionState.WaitingForApproval -> {
                        _state.value = State.WaitingForApproval(clientState.tv)
                    }
                    is SamsungTVClient.ConnectionState.Connected -> {
                        _state.value = State.Connected(clientState.tv)
                        _selectedTelevision.value = clientState.tv
                        _savedTelevision.value = clientState.tv
                        saveTelevision(clientState.tv, samsungTVClient.authToken)
                    }
                    is SamsungTVClient.ConnectionState.Disconnected -> {
                        _state.value = State.Disconnected(clientState.error)
                        _selectedTelevision.value = null
                    }
                    is SamsungTVClient.ConnectionState.Idle -> {
                        _state.value = State.Idle()
                    }
                }
            }
        }

        samsungTVClient.onMessage = { message ->
            // Handle incoming messages if needed
        }
    }

    private fun loadSavedTelevision() {
        viewModelScope.launch {
            val prefs = dataStore.data.firstOrNull()
            prefs?.let {
                val host = it[RemotePreferences.SAVED_TV_HOST]
                val name = it[RemotePreferences.SAVED_TV_NAME]
                val token = it[RemotePreferences.SAVED_TV_TOKEN]
                if (host != null && name != null) {
                    val tv = SamsungTV(id = host, name = name, host = host)
                    _savedTelevision.value = tv
                    samsungTVClient.authToken = token
                }
            }
        }
    }

    private fun saveTelevision(tv: SamsungTV, token: String?) {
        viewModelScope.launch {
            dataStore.edit {
                it[RemotePreferences.SAVED_TV_HOST] = tv.host
                it[RemotePreferences.SAVED_TV_NAME] = tv.name
                token?.let { it[RemotePreferences.SAVED_TV_TOKEN] = it }
            }
        }
    }

    private fun clearSavedTelevision() {
        viewModelScope.launch {
            dataStore.edit {
                it[RemotePreferences.SAVED_TV_HOST] = null
                it[RemotePreferences.SAVED_TV_NAME] = null
                it[RemotePreferences.SAVED_TV_TOKEN] = null
            }
        }
    }

    fun search() {
        if (_state.value is State.Searching) return
        _state.value = State.Searching()
        _televisions.value = emptyList()

        discoveryChannel?.cancel()
        discoveryChannel = tvDiscovery.discover()
        viewModelScope.launch {
            discoveryChannel?.consumeEach { tv ->
                _televisions.value = (_televisions.value + tv).distinctBy { it.host }
            }
            _state.value = State.Idle()
        }
    }

    private suspend fun getTokenForHost(host: String): String? {
        return try {
            dataStore.data.firstOrNull()?.let { prefs ->
                prefs[RemotePreferences.SAVED_TV_TOKEN]
            }
        } catch (e: Exception) {
            null
        }
    }

    fun connect(tv: SamsungTV) {
        reconnectJob?.cancel()
        _state.value = State.Connecting(tv)
        val token = if (tv.host == _savedTelevision.value?.host) {
            // Get token synchronously via coroutine
            getTokenForHost(tv.host)
        } else {
            null
        }
        samsungTVClient.connect(tv, token)
    }

    fun connectToSavedTelevisionIfPossible() {
        viewModelScope.launch {
            val saved = _savedTelevision.value
            if (_selectedTelevision.value == null && saved != null) {
                connect(saved)
            } else if (_selectedTelevision.value == null) {
                search()
            }
        }
    }

    fun forget(tv: SamsungTV? = null) {
        val targetTv = tv ?: _savedTelevision.value
        targetTv?.let { samsungTVClient.authToken = null }
        clearSavedTelevision()
        samsungTVClient.disconnect()
        _selectedTelevision.value = null
        _savedTelevision.value = null
    }

    fun testConnection(): Boolean {
        return true
    }

    fun send(command: RemoteCommand, action: String = "Click") {
        if (_state.value is State.Connected) {
            samsungTVClient.sendCommand(command, action)
        } else if (_selectedTelevision.value != null) {
            viewModelScope.launch {
                connect(_selectedTelevision.value!!)
            }
        }
    }

    fun begin(command: RemoteCommand) {
        send(command, "Press")
    }

    fun end(command: RemoteCommand) {
        send(command, "Release")
    }

    fun moveCursor(dx: Int, dy: Int) {
        if (_state.value is State.Connected) {
            samsungTVClient.moveCursor(dx, dy)
        }
    }

    fun mouseClick(right: Boolean = false) {
        if (_state.value is State.Connected) {
            samsungTVClient.mouseClick(right)
        }
    }

    fun scrollWheel(dx: Int, dy: Int) {
        if (_state.value is State.Connected) {
            samsungTVClient.scrollWheel(dx, dy)
        }
    }

    fun sendText(text: String) {
        if (_state.value is State.Connected) {
            samsungTVClient.sendText(text)
        }
    }

    fun endTextInput() {
        if (_state.value is State.Connected) {
            samsungTVClient.endTextInput()
        }
    }

    fun disconnect() {
        samsungTVClient.disconnect()
    }

    fun applicationDidBecomeActive() {
        viewModelScope.launch {
            val tv = _selectedTelevision.value
            if (tv != null && _state.value !is State.Connected && reconnectJob == null) {
                reconnectJob = launch {
                    kotlinx.coroutines.delay(350)
                    connect(tv)
                    reconnectJob = null
                }
            }
        }
    }

    override fun onCleared() {
        super.onCleared()
        discoveryChannel?.cancel()
        reconnectJob?.cancel()
        samsungTVClient.disconnect()
    }
}