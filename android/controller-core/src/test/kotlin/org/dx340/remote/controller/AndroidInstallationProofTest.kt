package org.dx340.remote.controller

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class AndroidInstallationProofTest {
    @Test fun firstGrantCanEnableOwnerSetupWithoutAnExtraConnection() {
        val hello = JSONObject().put("supportsDirectCheck", true).put("needsCertificate", false)
        assertFalse(AndroidInstallationProof.canConfirmOwner(hello))
        val grant = JSONObject().put("authorized", true).put("canConfirmOwner", true)
        assertTrue(AndroidInstallationProof.canConfirmOwner(grant))
        assertFalse(AndroidInstallationProof.canConfirmOwner(grant.put("canConfirmOwner", false)))
    }

    @Test fun unapprovedOrMalformedMessagesNeverEnableOwnerSetup() {
        for (value in listOf(null, "true", 1, JSONObject.NULL, false)) {
            assertFalse(AndroidInstallationProof.canConfirmOwner(
                JSONObject().put("authorized", value).put("canConfirmOwner", true)))
            assertFalse(AndroidInstallationProof.canConfirmOwner(
                JSONObject().put("authorized", true).put("canConfirmOwner", value)))
        }
    }
}
