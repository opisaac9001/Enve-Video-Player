package com.enve.video.core.iap

import com.android.billingclient.api.BillingFlowParams
import com.android.billingclient.api.ProductDetails

// Wraps a one-time product into launch params (no offer token for INAPP).
object BillingFlowParamsBuilder {
    fun build(product: ProductDetails): BillingFlowParams =
        BillingFlowParams.newBuilder().setProductDetailsParamsList(
            listOf(
                BillingFlowParams.ProductDetailsParams.newBuilder()
                    .setProductDetails(product)
                    .build(),
            ),
        ).build()
}
