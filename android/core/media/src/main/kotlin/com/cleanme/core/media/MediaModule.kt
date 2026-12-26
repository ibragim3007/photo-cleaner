package com.cleanme.core.media

import dagger.Binds
import dagger.Module
import dagger.hilt.InstallIn
import dagger.hilt.components.SingletonComponent

@Module
@InstallIn(SingletonComponent::class)
abstract class MediaModule {
    @Binds
    abstract fun library(library: MediaStoreLibrary): MediaLibrary

    @Binds
    abstract fun trash(trash: MediaStoreTrash): MediaTrash
}
