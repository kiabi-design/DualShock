package com.control4free.common.di

import android.content.Context
import com.control4free.data.haptics.HapticsRepositoryImpl
import com.control4free.data.input.InputRepositoryImpl
import com.control4free.data.network.DiscoveryRepositoryImpl
import com.control4free.data.prefs.LayoutRepositoryImpl
import com.control4free.data.prefs.PreferencesRepositoryImpl
import com.control4free.data.qr.QRRepositoryImpl
import com.control4free.data.webrtc.PS4Client
import com.control4free.data.webrtc.PS4RepositoryImpl
import com.control4free.data.webrtc.WebRTCFactory
import com.control4free.domain.repository.DiscoveryRepository
import com.control4free.domain.repository.HapticsRepository
import com.control4free.domain.repository.InputRepository
import com.control4free.domain.repository.LayoutRepository
import com.control4free.domain.repository.PS4Repository
import com.control4free.domain.repository.PreferencesRepository
import com.control4free.domain.repository.QRRepository
import com.control4free.presentation.connect.ConnectViewModel
import com.control4free.presentation.controller.ControllerViewModel
import com.control4free.presentation.keymapping.KeyMappingViewModel
import com.control4free.presentation.padselect.PadSelectViewModel
import com.control4free.presentation.settings.SettingsViewModel
import kotlinx.serialization.json.Json
import org.koin.core.context.startKoin
import org.koin.core.module.Module
import org.koin.core.parameter.get
import org.koin.core.qualifier.named
import org.koin.dsl.module
import org.koin.dsl.single
import org.koin.dsl.factory
import org.koin.dsl.get
import org.koin.dsl.viewModel
import org.koin.dsl.definition.BeanDefinition
import org.webrtc.PeerConnectionFactory

fun appModule(context: Context): Module = module {
    // JSON
    single { Json { ignoreUnknownKeys = true } }

    // WebRTC Factory (initialized in Application)
    single<PeerConnectionFactory> { WebRTCFactory.get()!! }

    // PS4 WebRTC Client & Repository
    single { PS4Client(get(), get()) }
    single<PS4Repository> { PS4RepositoryImpl(get()) }

    // Discovery
    single<DiscoveryRepository> { DiscoveryRepositoryImpl() }

    // Input
    single<InputRepository> { InputRepositoryImpl(context, get()) }

    // Haptics
    single<HapticsRepository> { HapticsRepositoryImpl(context) }

    // QR
    single<QRRepository> { QRRepositoryImpl(context) }

    // Layout
    single<LayoutRepository> { LayoutRepositoryImpl(context, get()) }

    // Preferences
    single<PreferencesRepository> { PreferencesRepositoryImpl(context) }

    // ViewModels - correct number of arguments per constructor
    factory { ConnectViewModel(get(), get(), get(), get()) }
    factory { PadSelectViewModel(get()) }
    factory { ControllerViewModel(get(), get(), get(), get(), get()) }
    factory { SettingsViewModel(get(), get(), get(), get(), get(), get()) }
    factory { KeyMappingViewModel(get()) }
}

fun startKoin(context: Context) {
    WebRTCFactory.initialize()
    startKoin {
        modules(appModule(context))
    }
}