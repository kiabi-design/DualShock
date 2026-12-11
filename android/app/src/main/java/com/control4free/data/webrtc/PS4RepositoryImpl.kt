package com.control4free.data.webrtc

import com.control4free.domain.model.ClientState
import com.control4free.domain.model.PadInfo
import com.control4free.domain.model.PadState
import com.control4free.domain.model.RPCError
import com.control4free.domain.repository.PS4Repository
import kotlinx.coroutines.channels.ReceiveChannel
import kotlinx.coroutines.channels.receiveAsFlow
import kotlinx.coroutines.flow.Flow

/**
 * PS4Repository implementation that delegates to PS4Client.
 */
class PS4RepositoryImpl(private val client: PS4Client) : PS4Repository {

    override val state: Flow<ClientState> = client.state
    override val pads: Flow<List<PadInfo>> = client.pads
    override val rtt: Flow<Int> = client.rtt
    override val notice: Flow<String> = (client.notice as ReceiveChannel<String>).receiveAsFlow()
    override val padLost: Flow<Unit> = (client.padLost as ReceiveChannel<Unit>).receiveAsFlow()
    override val rumble: Flow<PS4Repository.RumbleEvent> = (client.rumble as ReceiveChannel<PS4Repository.RumbleEvent>).receiveAsFlow()

    override suspend fun connect(host: String) = client.connect(host)
    override suspend fun disconnect() = client.disconnect()
    override suspend fun testConnection(host: String) = client.testConnection(host)
    override suspend fun claimPad(padIndex: Int) = client.claimPad(padIndex)
    override suspend fun leavePad(padIndex: Int) = client.leavePad(padIndex)
    override fun setInput(state: PadState) = client.setInput(state)
}