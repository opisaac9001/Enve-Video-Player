package com.enve.video.core.iap

import android.app.Activity
import android.content.Context
import com.android.billingclient.api.AcknowledgePurchaseParams
import com.android.billingclient.api.BillingClient
import com.android.billingclient.api.BillingClientStateListener
import com.android.billingclient.api.BillingResult
import com.android.billingclient.api.ConsumeParams
import com.android.billingclient.api.ProductDetails
import com.android.billingclient.api.Purchase
import com.android.billingclient.api.PurchasesUpdatedListener
import com.android.billingclient.api.QueryProductDetailsParams
import dagger.hilt.android.qualifiers.ApplicationContext
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

// Google Play Billing analog of the iOS IAPManager. Tips are one-time
// consumable products so they can be purchased repeatedly.
@Singleton
class BillingManager @Inject constructor(
    @ApplicationContext private val context: Context,
) : PurchasesUpdatedListener {

    companion object {
        // Parallel to iOS IAPManager.tipProductIDs, in ascending order.
        val tipProductIds = listOf(
            "com.enve.video.tip.coffee",
            "com.enve.video.tip.generous_coffee",
            "com.enve.video.tip.very_generous",
            "com.enve.video.tip.extremely_generous",
        )
    }

    private val _products = MutableStateFlow<List<ProductDetails>>(emptyList())
    val products: StateFlow<List<ProductDetails>> = _products.asStateFlow()

    // Emits true on a completed tip, or a non-null error string on failure.
    val purchaseResult = MutableSharedFlow<Result<Unit>>(extraBufferCapacity = 1)

    private val client: BillingClient = BillingClient.newBuilder(context)
        .setListener(this)
        .enablePendingPurchases(com.android.billingclient.api.PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
        .enableAutoServiceReconnection()
        .build()

    fun start() {
        if (client.isReady) { queryProducts(); return }
        client.startConnection(object : BillingClientStateListener {
            override fun onBillingSetupFinished(result: BillingResult) {
                if (result.responseCode == BillingClient.BillingResponseCode.OK) queryProducts()
            }
            override fun onBillingServiceDisconnected() {}
        })
    }

    private fun queryProducts() {
        val params = QueryProductDetailsParams.newBuilder().setProductList(
            tipProductIds.map {
                QueryProductDetailsParams.Product.newBuilder()
                    .setProductId(it)
                    .setProductType(BillingClient.ProductType.INAPP)
                    .build()
            },
        ).build()
        client.queryProductDetailsAsync(params) { billingResult, productResult ->
            if (billingResult.responseCode == BillingClient.BillingResponseCode.OK) {
                _products.value = productResult.productDetailsList.sortedBy { tipProductIds.indexOf(it.productId) }
            }
        }
    }

    fun purchase(activity: Activity, product: ProductDetails) {
        val params = BillingFlowParamsBuilder.build(product)
        client.launchBillingFlow(activity, params)
    }

    override fun onPurchasesUpdated(result: BillingResult, purchases: List<Purchase>?) {
        when (result.responseCode) {
            BillingClient.BillingResponseCode.OK -> purchases?.forEach { finish(it) }
            BillingClient.BillingResponseCode.USER_CANCELED -> {} // silent, matches iOS
            else -> purchaseResult.tryEmit(Result.failure(BillingException(result.debugMessage.ifBlank { "Purchase failed." })))
        }
    }

    // Consume the tip so it can be bought again; acknowledge covers the edge case.
    private fun finish(purchase: Purchase) {
        if (purchase.purchaseState != Purchase.PurchaseState.PURCHASED) return
        client.consumeAsync(ConsumeParams.newBuilder().setPurchaseToken(purchase.purchaseToken).build()) { _, _ ->
            purchaseResult.tryEmit(Result.success(Unit))
        }
        if (!purchase.isAcknowledged) {
            client.acknowledgePurchase(AcknowledgePurchaseParams.newBuilder().setPurchaseToken(purchase.purchaseToken).build()) {}
        }
    }
}

class BillingException(message: String) : Exception(message)
