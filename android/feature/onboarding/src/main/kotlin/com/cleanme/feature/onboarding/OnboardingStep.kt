package com.cleanme.feature.onboarding

import com.cleanme.core.model.PhotoAccess

/** The first launch, page by page. */
enum class OnboardingStep(val id: String) {
    Welcome("welcome"), Features("features"), Privacy("privacy"), Photos("photos"), Library("library"), Tour("tour"), Paywall("paywall"), Notifications("notifications");

    /** The demos draw their own progress in the same spot; the swipes and Premium stand apart. */
    val showsProgress: Boolean get() = this != Welcome && this != Features && this != Tour && this != Paywall

    /** Premium isn't counted: notifications stay the last of the segments. */
    val progressIndex: Int get() = if (this == Notifications) PROGRESS_COUNT - 1 else ordinal - 1

    companion object {
        val PROGRESS_COUNT = entries.size - 2

        /** The short intro before photo access simply plays again. */
        fun isSaved(step: OnboardingStep) = step >= Photos

        /** The step to open on launch, given what photo access is by now. */
        fun resume(saved: String?, access: PhotoAccess, isPremium: Boolean): OnboardingStep {
            val step = entries.firstOrNull { it.id == saved } ?: return Welcome
            return when (step) {
                Welcome, Features, Privacy -> Welcome
                // Access was turned on in the settings: straight to the library report.
                Photos -> if (access.isGranted) Library else Photos
                Library, Tour -> if (access.isGranted) step else Photos
                Paywall -> if (isPremium) Notifications else Paywall
                Notifications -> Notifications
            }
        }
    }
}
