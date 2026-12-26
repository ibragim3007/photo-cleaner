package com.cleanme.core.premium

import com.cleanme.core.resources.R
import androidx.annotation.StringRes

/** What to tell the user, in a line under the button. */
@get:StringRes
val BillingError.message: Int
    get() = when (this) {
        BillingError.Network -> R.string.cant_connect_to_the_store_check
        BillingError.NotAllowed -> R.string.purchases_are_blocked_on_this_phone
        BillingError.PlanUnavailable -> R.string.this_plan_isnt_available_right_now
        BillingError.Store -> R.string.the_store_didnt_respond_try_again
        BillingError.InProgress -> R.string.your_purchase_is_already_being_processed
        BillingError.OtherAccount -> R.string.this_purchase_is_linked_to_a
        BillingError.NotActiveYet -> R.string.payment_went_through_but_premium_isnt
        BillingError.Unavailable -> R.string.purchases_arent_available_in_this_build
        BillingError.NoPlans -> R.string.plans_arent_available_yet_try_again
        BillingError.Unknown -> R.string.couldnt_reach_the_store_try_again
    }
