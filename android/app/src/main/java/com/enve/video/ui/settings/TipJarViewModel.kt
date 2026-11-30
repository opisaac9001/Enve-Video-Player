package com.enve.video.ui.settings

import android.app.Activity
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.enve.video.core.iap.BillingManager
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

// Fixed tip tiers mirroring iOS TipAmount; fallback prices show when Play
// Billing has no configured products (e.g. debug builds / sideload).
enum class TipTier(val productId: String, val title: String, val description: String, val fallbackPrice: String) {
    COFFEE(BillingManager.tipProductIds[0], "Coffee", "Buy me a coffee", "$0.99"),
    GENEROUS(BillingManager.tipProductIds[1], "Generous Coffee", "Buy me a fancy coffee", "$2.99"),
    VERY_GENEROUS(BillingManager.tipProductIds[2], "Very Generous", "Support development", "$4.99"),
    EXTREMELY_GENEROUS(BillingManager.tipProductIds[3], "Extremely Generous", "Amazing support!", "$9.99"),
}

data class TipJarUiState(
    val prices: Map<String, String> = emptyMap(),
    val purchasing: String? = null,
    val showThankYou: Boolean = false,
    val error: String? = null,
)

@HiltViewModel
class TipJarViewModel @Inject constructor(
    private val billing: BillingManager,
) : ViewModel() {

    private val _state = MutableStateFlow(TipJarUiState())
    val state: StateFlow<TipJarUiState> = _state.asStateFlow()

    init {
        billing.start()
        viewModelScope.launch {
            billing.products.collect { list ->
                _state.value = _state.value.copy(prices = list.associate { it.productId to (it.oneTimePurchaseOfferDetails?.formattedPrice ?: "") })
            }
        }
        viewModelScope.launch {
            billing.purchaseResult.collect { result ->
                _state.value = result.fold(
                    onSuccess = { _state.value.copy(purchasing = null, showThankYou = true) },
                    onFailure = { _state.value.copy(purchasing = null, error = it.message) },
                )
            }
        }
    }

    fun purchase(activity: Activity, tier: TipTier) {
        val product = billing.products.value.firstOrNull { it.productId == tier.productId }
        if (product == null) {
            _state.value = _state.value.copy(error = "Tips aren't available — Play Store products aren't configured for this build.")
            return
        }
        _state.value = _state.value.copy(purchasing = tier.productId, error = null)
        billing.purchase(activity, product)
    }

    fun dismissThankYou() { _state.value = _state.value.copy(showThankYou = false) }
    fun dismissError() { _state.value = _state.value.copy(error = null) }
}
