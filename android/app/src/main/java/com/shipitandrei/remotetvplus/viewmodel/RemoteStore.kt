package com.shipitandrei.remotetvplus.viewmodel

import android.app.Application
import android.content.Context
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.preferencesDataStore
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.shipitandrei.remotetvplus.discovery.TVDiscovery
import com.shipitandrei.remotetvplus.model.RemoteCommand
import com.shipitandrei.remotetvplus.model.SamsungTV
import com.shipitandrei.remotetvplus.network.SamsungTVClient
import kotlinx.coroutines.Job
import kotlinx.coroutines.channels.ReceiveChannel
import kotlinx.coroutines.channels.consumeEach
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.firstOrNull
import kotlinx.coroutines.launch

private val Context.remoteDataStore by preferencesDataStore(name = "remotetvplus_prefs")

class RemoteStore(
    application: Application,
    private val tvDiscovery: TVDiscovery,
    private val samsungTVClient: SamsungTVClient
) : ViewModel() {

    private val dataStore = application.applicationContext.remoteDataStore

    private val SAVED_TV_HOST = stringPreferencesKey("savedTvHost")
    private val SAVED_TV_NAME = stringPreferencesKey("savedTvName")
    private val SAVED_TV_TOKEN = stringPreferencesKey("savedTvToken")

    sealed interface State {
        object Idle : State
        object Searching : State
        data class Connecting(val tv: SamsungTV) : State
        data class WaitingForApproval(val tv: SamsungTV) : State
        data class Connected(val tv: SamsungTV) : State
        data class Disconnected(val error: String?) : State
        data class Failed(val error: String) : State
    }

    private val _state = MutableStateFlow<State>(State.Idle)
    val state = _state.asStateFlow()

    private val _televisions = MutableStateFlow<List<SamsungTV>>(emptyList())
    val televisions = _televisions.asStateFlow()

    private val _selectedTelevision = MutableStateFlow<SamsungTV?>(null)
    val selectedTelevision = _selectedTelevision.asStateFlow()

    private val _savedTelevision = MutableStateFlow<SamsungTV?>(null)
    val savedTelevision = _savedTelevision.asStateFlow()

    private var discoveryChannel: ReceiveChannel<SamsungTV>? = null
    private var reconnectJob: Job? = null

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
                        _state.value = State.Idle
                    }
                }
            }
        }

        samsungTVClient.onMessage = { _ ->
        }
    }

    private fun loadSavedTelevision() {
        viewModelScope.launch {
            val prefs = dataStore.data.firstOrNull() ?: return@launch
            val host = prefs[SAVED_TV_HOST]
            val name = prefs[SAVED_TV_NAME]
            val token = prefs[SAVED_TV_TOKEN]
            if (host != null && name != null) {
                _savedTelevision.value = SamsungTV(id = host, name = name, host = host)
                samsungTVClient.authToken = token
            }
        }
    }

    private fun saveTelevision(tv: SamsungTV, token: String?) {
        viewModelScope.launch {
            dataStore.edit { prefs ->
                prefs[SAVED_TV_HOST] = tv.host
                prefs[SAVED_TV_NAME] = tv.name
                token?.let { nonNullToken -> prefs[SAVED_TV_TOKEN] = nonNullToken }
            }
        }
    }

    private fun clearSavedTelevision() {
        viewModelScope.launch {
            dataStore.edit { prefs ->
                prefs.remove(SAVED_TV_HOST)
                prefs.remove(SAVED_TV_NAME)
                prefs.remove(SAVED_TV_TOKEN)
            }
        }
    }

    fun search() {
        if (_state.value is State.Searching) return
        _state.value = State.Searching
        _televisions.value = emptyList()

        discoveryChannel?.cancel()
        discoveryChannel = tvDiscovery.discover()
        viewModelScope.launch {
            val channel = discoveryChannel
            if (channel != null) {
                channel.consumeEach { tv ->
                    _televisions.value = (_televisions.value + tv).distinctBy { it.host }
                }
            }
            _state.value = State.Idle
        }
    }

    private suspend fun getTokenForHost(): String? {
        return try {
            dataStore.data.firstOrNull()?.get(SAVED_TV_TOKEN)
        } catch (e: Exception) {
            null
        }
    }

    fun connect(tv: SamsungTV) {
        reconnectJob?.cancel()
        _state.value = State.Connecting(tv)
        viewModelScope.launch {
            val saved = _savedTelevision.value
            val token = if (tv.host == saved?.host) getTokenForHost() else null
            samsungTVClient.connect(tv, token)
        }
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
        samsungTVClient.authToken = null
        clearSavedTelevision()
        samsungTVClient.disconnect()
        _selectedTelevision.value = null
        _savedTelevision.value = null
    }

    fun send(command: RemoteCommand, action: String = "Click") {
        if (_state.value is State.Connected) {
            samsungTVClient.sendCommand(command, action)
        } else if (_selectedTelevision.value != null) {
            connect(_selectedTelevision.value!!)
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
        val tv = _selectedTelevision.value
        if (tv != null && _state.value !is State.Connected && reconnectJob == null) {
            reconnectJob = viewModelScope.launch {
                delay(350)
                connect(tv)
                reconnectJob = null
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
