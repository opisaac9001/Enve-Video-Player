package com.enve.video.core.connections

import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Test

class ConnectionCredentialMigrationTest {
    @Test
    fun removesUnusedConnectCredentialAndPreservesConnectionMetadata() {
        val input = """[{"id":"emby-1","type":"EMBY","providerData":{"connectAccessKey":"synthetic-access-key","connectUserId":"user-1"},"name":"Media"}]"""
        val expected = """[{"id":"emby-1","type":"EMBY","providerData":{"connectUserId":"user-1"},"name":"Media"}]"""

        val result = requireNotNull(removeLegacyConnectAccessKeys(input))

        assertEquals(Json.parseToJsonElement(expected), Json.parseToJsonElement(result))
        assertFalse(result.contains("synthetic-access-key"))
        assertNull(removeLegacyConnectAccessKeys(result))
    }

    @Test
    fun preservesUnknownProvidersFieldsAndNonObjectEntries() {
        val input = """[{"type":"FUTURE_PROVIDER","future":{"nested":[1,2]}},{"type":"EMBY","newField":true,"providerData":{"connectAccessKey":"synthetic-access-key"}},null,17]"""
        val expected = """[{"type":"FUTURE_PROVIDER","future":{"nested":[1,2]}},{"type":"EMBY","newField":true,"providerData":{}},null,17]"""

        assertEquals(Json.parseToJsonElement(expected), Json.parseToJsonElement(removeLegacyConnectAccessKeys(input)!!))
    }

    @Test
    fun leavesMalformedDataUntouched() {
        assertNull(removeLegacyConnectAccessKeys("[{"))
        assertNull(removeLegacyConnectAccessKeys("{\"type\":\"EMBY\"}"))
        assertNull(removeLegacyConnectAccessKeys("[{\"type\":\"EMBY\",\"providerData\":17}]"))
    }

    @Test
    fun leavesOtherProvidersAndCleanRecordsUntouched() {
        assertNull(removeLegacyConnectAccessKeys("[]"))
        assertNull(removeLegacyConnectAccessKeys("""[{"type":"EMBY","providerData":{"connectUserId":"user-1"}}]"""))
        assertNull(removeLegacyConnectAccessKeys("""[{"type":"FUTURE_PROVIDER","providerData":{"connectAccessKey":"unrelated-field"}}]"""))
    }
}
