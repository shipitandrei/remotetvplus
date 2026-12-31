package com.shipitandrei.remotetvplus.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.spacer
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.PowerSettingsNew
import androidx.compose.material.icons.filled.Tv
import androidx.compose.material.icons.filled.VolumeDown
import androidx.compose.material.icons.filled.VolumeOff
import androidx.compose.material.icons.filled.VolumeUp
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.px
import com.shipitandrei.remotetvplus.R
import com.shipitandrei.remotetvplus.model.RemoteCommand
import com.shipitandrei.remotetvplus.model.SamsungTV
import com.shipitandrei.remotetvplus.viewmodel.RemoteStore
import kotlinx.coroutines.flow.collectAsStateWithLifecycle
import androidx.compose.foundation.layout.Arrangement.spacedBy
import androidx.compose.foundation.layout.Arrangement.SpaceBetween
import kotlin.math.abs

@Composable
fun RemoteScreen(remoteStore: RemoteStore) {
    val state by remoteStore.state.collectAsStateWithLifecycle()
    val televisions by remoteStore.televisions.collectAsStateWithLifecycle()
    val selectedTV by remoteStore.selectedTelevision.collectAsStateWithLifecycle()
    val savedTV by remoteStore.savedTelevision.collectAsStateWithLifecycle()

    var showTVPicker by remember { mutableStateOf(false) }

    Box(
        modifier = Modifier.fillMaxSize(),
        contentAlignment = Alignment.TopCenter
    ) {
        Column(
            modifier = Modifier.fillMaxWidth(),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            // Header
            HeaderBar(
                selectedTV = selectedTV,
                savedTV = savedTV,
                state = state,
                onTVClick = { showTVPicker = true },
                onPowerClick = { remoteStore.send(RemoteCommand.POWER) },
                onMuteClick = { remoteStore.send(RemoteCommand.MUTE) }
            )

            androidx.compose.foundation.layout.Spacer(modifier = androidx.compose.foundation.layout.height(40.dp))

            // Touchpad
            TouchpadArea(remoteStore = remoteStore)

            androidx.compose.foundation.layout.Spacer(modifier = androidx.compose.foundation.layout.height(16.dp))

            // Bottom controls
            BottomControls(remoteStore = remoteStore)
        }

        if (showTVPicker) {
            TVPickerDialog(
                televisions = televisions,
                state = state,
                onDismiss = { showTVPicker = false },
                onConnect = { tv ->
                    remoteStore.connect(to = tv)
                    showTVPicker = false
                },
                onScan = { remoteStore.search() }
            )
        }
    }
}

@Composable
fun HeaderBar(
    selectedTV: SamsungTV?,
    savedTV: SamsungTV?,
    state: RemoteStore.State,
    onTVClick: () -> Unit,
    onPowerClick: () -> Unit,
    onMuteClick: () -> Unit
) {
    val isConnected = state is RemoteStore.State.Connected

    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = SpaceBetween,
        verticalAlignment = Alignment.CenterVertically
    ) {
        // Mute button
        IconButton(onClick = onMuteClick) {
            Icon(
                imageVector = VolumeOff,
                contentDescription = stringResource(R.string.mute),
                tint = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.56f),
                modifier = Modifier.size(48.dp)
            )
        }

        // TV name / connection status - clickable to open picker
        Button(
            onClick = onTVClick,
            colors = androidx.compose.material3.ButtonDefaults.buttonColors(
                containerColor = MaterialTheme.colorScheme.surface,
                contentColor = MaterialTheme.colorScheme.onSurface
            ),
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 24.dp)
                .height(56.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.Center,
                verticalAlignment = Alignment.CenterVertically
            ) {
                when {
                    isConnected -> {
                        Icon(
                            imageVector = Tv,
                            contentDescription = null,
                            tint = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.56f),
                            modifier = Modifier.size(24.dp)
                        )
                        androidx.compose.foundation.layout.Spacer(modifier = androidx.compose.foundation.layout.width(12.dp))
                        Text(
                            text = selectedTV?.name ?: "Samsung TV",
                            fontSize = 20.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = MaterialTheme.colorScheme.onSurface
                        )
                    }
                    state is RemoteStore.State.Searching -> {
                        androidx.compose.material3.CircularProgressIndicator(
                            modifier = Modifier.size(24.dp),
                            color = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.56f)
                        )
                        androidx.compose.foundation.layout.Spacer(modifier = androidx.compose.foundation.layout.width(12.dp))
                        Text(
                            text = stringResource(R.string.searching),
                            fontSize = 20.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.56f)
                        )
                    }
                    state is RemoteStore.State.Connecting -> {
                        androidx.compose.material3.CircularProgressIndicator(
                            modifier = Modifier.size(24.dp),
                            color = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.56f)
                        )
                        androidx.compose.foundation.layout.Spacer(modifier = androidx.compose.foundation.layout.width(12.dp))
                        Text(
                            text = stringResource(R.string.connecting),
                            fontSize = 20.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.56f)
                        )
                    }
                    state is RemoteStore.State.WaitingForApproval -> {
                        androidx.compose.material3.CircularProgressIndicator(
                            modifier = Modifier.size(24.dp),
                            color = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.56f)
                        )
                        androidx.compose.foundation.layout.Spacer(modifier = androidx.compose.foundation.layout.width(12.dp))
                        Text(
                            text = stringResource(R.string.waiting_approval),
                            fontSize = 20.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.56f)
                        )
                    }
                    else -> {
                        Icon(
                            imageVector = Tv,
                            contentDescription = null,
                            tint = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.56f),
                            modifier = Modifier.size(24.dp)
                        )
                        androidx.compose.foundation.layout.Spacer(modifier = androidx.compose.foundation.layout.width(12.dp))
                        Text(
                            text = stringResource(R.string.tap_to_connect),
                            fontSize = 20.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.56f)
                        )
                    }
                }
            }
        }

        // Power button
        IconButton(onClick = onPowerClick) {
            Icon(
                imageVector = PowerSettingsNew,
                contentDescription = stringResource(R.string.power),
                tint = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.56f),
                modifier = Modifier.size(48.dp)
            )
        }
    }
}

@Composable
fun TouchpadArea(remoteStore: RemoteStore) {
    val touchpadSize = 320.dp

    Card(
        modifier = Modifier.size(touchpadSize),
        shape = RoundedCornerShape(40.dp),
        colors = androidx.compose.material3.CardDefaults.cardColors(
            containerColor = MaterialTheme.colorScheme.surfaceVariant,
            contentColor = MaterialTheme.colorScheme.onSurfaceVariant
        ),
        elevation = CardDefaults.cardElevation(defaultElevation = 0.dp)
    ) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(MaterialTheme.colorScheme.surfaceVariant, RoundedCornerShape(40.dp))
                .pointerInput(Unit) {
                    detectDragGestures(
                        onDragStart = { offset ->
                            onTouchStart(offset.x, offset.y)
                        },
                        onDrag = { change, dragAmount ->
                            val dx = dragAmount.x
                            val dy = dragAmount.y
                            if (abs(dx) > abs(dy)) {
                                if (dx > 0) remoteStore.send(RemoteCommand.RIGHT) else remoteStore.send(RemoteCommand.LEFT)
                            } else {
                                if (dy > 0) remoteStore.send(RemoteCommand.DOWN) else remoteStore.send(RemoteCommand.UP)
                            }
                        },
                        onDragEnd = {
                            onTouchEnd()
                        }
                    )
                }
                .pointerInput(Unit) {
                    detectTapGestures(
                        onTap = { offset ->
                            val width = touchpadSize.roundToPx()
                            val height = touchpadSize.roundToPx()
                            val x = offset.x
                            val y = offset.y

                            val edgeThreshold = 0.18f
                            if (y < height * edgeThreshold) {
                                remoteStore.send(RemoteCommand.UP)
                            } else if (y > height * (1 - edgeThreshold)) {
                                remoteStore.send(RemoteCommand.DOWN)
                            } else if (x < width * edgeThreshold) {
                                remoteStore.send(RemoteCommand.LEFT)
                            } else if (x > width * (1 - edgeThreshold)) {
                                remoteStore.send(RemoteCommand.RIGHT)
                            } else {
                                remoteStore.send(RemoteCommand.SELECT)
                            }
                        }
                    )
                }
        ) {
            // Visual indicator for touchpad
            CenteredText("Touchpad", MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.3f))
        }
    }
}

@Composable
fun BottomControls(remoteStore: RemoteStore) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = SpaceBetween,
        verticalAlignment = Alignment.CenterVertically
    ) {
        // Left group: TV button, Play/Pause
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = spacedBy(20.dp)
        ) {
            CircleButton(
                icon = Tv,
                contentDescription = stringResource(R.string.home),
                onClick = { remoteStore.send(RemoteCommand.TV) }
            )
            CircleButton(
                icon = PlayArrow,
                contentDescription = stringResource(R.string.play_pause),
                onClick = { remoteStore.send(RemoteCommand.PLAY_PAUSE) }
            )
        }

        // Center: Back button (larger)
        CircleButton(
            icon = ArrowBack,
            contentDescription = stringResource(R.string.back),
            onClick = { remoteStore.send(RemoteCommand.BACK) },
            size = 136.dp,
            iconSize = 36.dp
        )

        // Right group: Volume rocker
        VolumeRocker(remoteStore = remoteStore)
    }
}

@Composable
fun CircleButton(
    icon: ImageVector,
    contentDescription: String,
    onClick: () -> Unit,
    size: Dp = 64.dp,
    iconSize: Dp = 24.dp
) {
    Button(
        onClick = onClick,
        modifier = Modifier.size(size),
        shape = androidx.compose.foundation.shape.CircleShape,
        colors = androidx.compose.material3.ButtonDefaults.buttonColors(
            containerColor = MaterialTheme.colorScheme.surfaceVariant,
            contentColor = MaterialTheme.colorScheme.onSurfaceVariant
        )
    ) {
        Icon(
            imageVector = icon,
            contentDescription = contentDescription,
            modifier = Modifier.size(iconSize)
        )
    }
}

@Composable
fun VolumeRocker(remoteStore: RemoteStore) {
    Column(
        modifier = Modifier
            .fillMaxHeight()
            .width(64.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center
    ) {
        CircleButton(
            icon = VolumeUp,
            contentDescription = stringResource(R.string.volume_up),
            onClick = { remoteStore.send(RemoteCommand.VOLUME_UP) },
            size = 64.dp,
            iconSize = 24.dp
        )
        androidx.compose.foundation.layout.Spacer(modifier = androidx.compose.foundation.layout.height(8.dp))
        Text(
            text = "VOL",
            fontSize = 12.sp,
            fontWeight = FontWeight.SemiBold,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
        androidx.compose.foundation.layout.Spacer(modifier = androidx.compose.foundation.layout.height(8.dp))
        CircleButton(
            icon = VolumeDown,
            contentDescription = stringResource(R.string.volume_down),
            onClick = { remoteStore.send(RemoteCommand.VOLUME_DOWN) },
            size = 64.dp,
            iconSize = 24.dp
        )
    }
}

@Composable
fun CenteredText(text: String, color: Color) {
    Box(
        modifier = Modifier.fillMaxSize(),
        contentAlignment = Alignment.Center
    ) {
        Text(text = text, color = color)
    }
}

@Composable
fun TVPickerDialog(
    televisions: List<SamsungTV>,
    state: RemoteStore.State,
    onDismiss: () -> Unit,
    onConnect: (SamsungTV) -> Unit,
    onScan: () -> Unit
) {
    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black.copy(alpha = 0.5f))
            .pointerInput(Unit) {
                detectTapGestures(onTap = { onDismiss() })
            }
    ) {
        Card(
            modifier = Modifier
                .fillMaxWidth()
                .height(400.dp)
                .padding(16.dp),
            shape = RoundedCornerShape(16.dp)
        ) {
            Column(
                modifier = Modifier.fillMaxSize(),
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                Text(
                    text = stringResource(R.string.choose_tv),
                    fontSize = 24.sp,
                    fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.padding(16.dp)
                )

                if (televisions.isEmpty()) {
                    if (state is RemoteStore.State.Searching) {
                        androidx.compose.material3.CircularProgressIndicator(
                            modifier = Modifier
                                .fillMaxSize()
                                .padding(16.dp)
                                .wrapContentSize(Alignment.Center),
                            color = MaterialTheme.colorScheme.primary
                        )
                        Text(
                            text = stringResource(R.string.searching_tvs),
                            fontSize = 16.sp,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.padding(16.dp)
                        )
                    } else {
                        Text(
                            text = stringResource(R.string.no_tvs_found),
                            fontSize = 16.sp,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier
                                .fillMaxSize()
                                .padding(16.dp)
                                .wrapContentSize(Alignment.Center)
                        )
                    }
                } else {
                    androidx.compose.foundation.lazy.LazyColumn(
                        modifier = Modifier
                            .fillMaxSize()
                            .weight(1f)
                    ) {
                        items(televisions) { tv ->
                            androidx.compose.material3.ListItem(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(16.dp),
                                headlineContent = {
                                    Text(text = tv.name, fontSize = 16.sp)
                                },
                                leadingContent = {
                                    Icon(
                                        imageVector = Tv,
                                        contentDescription = null,
                                        tint = MaterialTheme.colorScheme.onSurfaceVariant,
                                        modifier = Modifier.size(24.dp).padding(start = 16.dp)
                                    )
                                },
                                onClick = { onConnect(tv) }
                            )
                        }
                    }
                }

                Row(
                    modifier = Modifier.fillMaxWidth().padding(16.dp),
                    horizontalArrangement = SpaceBetween
                ) {
                    androidx.compose.material3.OutlinedButton(
                        onClick = onScan,
                        enabled = state !is RemoteStore.State.Searching
                    ) {
                        Text(text = stringResource(R.string.scan_again))
                    }

                    // Manual IP entry could be added here
                }
            }
        }
    }
}

@Composable
fun RemoteTVPlusIcons() {
    // Icons are imported directly from androidx.compose.material.icons.filled
}