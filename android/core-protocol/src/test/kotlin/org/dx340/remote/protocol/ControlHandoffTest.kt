package org.dx340.remote.protocol

import org.junit.Assert.*
import org.junit.Test

class ControlHandoffTest {
    @Test fun onlyOneNewcomerFitsBesideVerifiedPeersDuringAnOwnerWindow() {
        for (live in 1 until PeerAdmission.MAX_CONTROLLERS) {
            assertTrue(PeerAdmission.canInvite(live, live))
            assertTrue(PeerAdmission.allowed(live, false, false, true, controlling = live))
            assertTrue(PeerAdmission.allowed(live, false, true, true, controlling = live))
            assertFalse(PeerAdmission.allowed(live, false, true, false, controlling = live))
            assertFalse(PeerAdmission.allowed(live, false, true, true, draining = true, controlling = live))
            assertFalse(PeerAdmission.canInvite(live, live - 1))
            assertFalse(PeerAdmission.allowed(live, false, true, true, controlling = live - 1))
            assertTrue(PeerAdmission.allowed(live, true, true, true, controlling = live - 1))
        }
        val full = PeerAdmission.MAX_CONTROLLERS
        assertFalse(PeerAdmission.canInvite(full, full))
        assertFalse(PeerAdmission.allowed(full, false, true, true, controlling = full))
    }

    @Test fun aNewSubscriptionCannotInheritAnOutstandingIndicationOnTheSameDevice() {
        for (approved in listOf(true, false)) {
            assertFalse(PeerAdmission.allowed(0, approved, bonded = true, pairingOpen = true, draining = true))
            assertTrue(PeerAdmission.allowed(0, approved, bonded = true, pairingOpen = true, draining = false))
        }
        assertFalse(PeerAdmission.allowed(0, approved = false, bonded = true, pairingOpen = false))
        assertFalse(PeerAdmission.allowed(0, approved = true, bonded = false, pairingOpen = false))
    }

    @Test fun legacyControlRequestJoinsAndNeverDisplacesAnApprovedController() {
        val authorization = AuthorizationSession()
        val a = authorization.authorize("phone-A")
        val revisionA = authorization.ownershipRevision()
        assertSame(a, authorization.authorize("phone-A"))
        assertEquals(revisionA, authorization.ownershipRevision())
        val b = authorization.takeControl("phone-B", revisionA)
        assertTrue(authorization.isCurrent(a)); assertTrue(authorization.isCurrent(b))
        authorization.revoke("phone-A") // An independent disconnect.
        assertTrue(authorization.isCurrent(b))
        assertThrows(IllegalArgumentException::class.java) { authorization.takeControl("phone-C", revisionA) }
        assertTrue(authorization.isCurrent(b))
        val aAgain = authorization.takeControl("phone-A", authorization.ownershipRevision())
        assertNotSame(a, aAgain); assertFalse(authorization.isCurrent(a)); assertTrue(authorization.isCurrent(b))
    }
    @Test fun revokedOrDisconnectedOwnerMakesPendingTakeoverProposalStale() {
        val authorization = AuthorizationSession(); authorization.authorize("phone-A")
        val revision = authorization.ownershipRevision()
        authorization.revoke("phone-A")
        assertThrows(IllegalArgumentException::class.java) { authorization.takeControl("phone-B", revision) }
        val b = authorization.authorize("phone-B")
        assertTrue(authorization.isCurrent(b))
    }
    @Test fun proposalRequiresObservedHostAndCannotBeReplayedAfterSendFailureOrReconnect() {
        val proposal = ControlProposal()
        proposal.observeBusy("other-host", "host-A", "revision-1"); assertFalse(proposal.available)
        proposal.observeBusy("host-A", "host-A", "revision-1")
        assertEquals("revision-1", proposal.consume()); assertNull(proposal.consume())
        proposal.observeBusy("host-A", "host-A", "revision-2"); proposal.clear(); assertNull(proposal.consume())
        for (bad in listOf("", "unsafe:value", "字", "a".repeat(65))) {
            proposal.observeBusy("host-A", "host-A", bad); assertFalse(proposal.available)
        }
        proposal.observeBusy("", "", "revision-1"); assertFalse(proposal.available)
    }
    @Test fun staleHandoffOrIncompleteGrantRequiresFreshConnection() {
        val proposal = ControlProposal()
        fun check(op: String, type: String, granted: Boolean = false, error: String = "", rev: String = "") =
            proposal.reply(op, type, granted, error, "host", "host", rev)
        assertEquals(ControlProposal.Reply.OFFER, check("AUTHORIZE", "ERROR", error = "CONTROLLER_BUSY", rev = "rev"))
        assertEquals("rev", proposal.consume())
        assertEquals(ControlProposal.Reply.PENDING, check("REQUEST_CONTROL", "ACCEPTED", true))
        for (code in listOf("STALE_CONTROL", "CONTROL_REQUEST_USED", "LOCAL_APPROVAL_REQUIRED", "CONTROLLER_BUSY")) {
            assertEquals(ControlProposal.Reply.FAILED, check("REQUEST_CONTROL", "ERROR", true, code, "rev"))
            assertNull(proposal.consume())
        }
        assertEquals(ControlProposal.Reply.APPROVAL, check("AUTHORIZE", "ERROR", error = "LOCAL_APPROVAL_REQUIRED"))
        assertEquals(ControlProposal.Reply.FAILED, check("AUTHORIZE", "ERROR", error = "CONTROLLER_BUSY"))
        for (op in listOf("REQUEST_CONTROL", "AUTHORIZE")) {
            assertEquals(ControlProposal.Reply.FAILED, check(op, "RESULT"))
            assertEquals(ControlProposal.Reply.FAILED, proposal.reply(op, "RESULT", true, "", "old", "host", ""))
            assertEquals(ControlProposal.Reply.GRANTED, check(op, "RESULT", true))
        }
        assertNull(proposal.consume())
    }
    @Test fun secondTransportRequiresExistingApprovalAndBondEvenWhilePairingIsOpen() {
        assertTrue(PeerAdmission.allowed(0, false, false, true))
        // An old approval with a missing OS bond cannot bootstrap as a new peer.
        assertFalse(PeerAdmission.allowed(0, true, false, true))
        assertTrue(PeerAdmission.allowed(0, false, true, true))
        assertFalse(PeerAdmission.allowed(0, false, true, false))
        assertTrue(PeerAdmission.allowed(0, true, true, false))
        assertTrue(PeerAdmission.allowed(1, true, true, false))
        assertFalse(PeerAdmission.allowed(1, false, true, true))
        assertFalse(PeerAdmission.allowed(1, true, false, true))
        for (existing in 1 until PeerAdmission.MAX_CONTROLLERS) {
            assertTrue(PeerAdmission.allowed(existing, true, true, true))
            assertTrue(PeerAdmission.allowed(existing, true, true, false))
            assertFalse(PeerAdmission.allowed(existing, false, true, true))
            assertFalse(PeerAdmission.allowed(existing, true, false, true))
        }
        for (existing in listOf(-1, 8, 9)) assertFalse(PeerAdmission.allowed(existing, true, true, true))
    }
    @Test fun controlLossNoticeIsApprovedOnlyAndDoesNotAuthorizeSourceReplies() {
        assertTrue(ReplyAccess.maySend("CONTROL_CHANGED", true, true, false))
        assertFalse(ReplyAccess.maySend("CONTROL_CHANGED", true, false, false))
        assertFalse(ReplyAccess.maySend("CONTROL_CHANGED", false, true, true))
        assertFalse(ReplyAccess.maySend("STATE_CHANGED", true, true, false))
        assertFalse(ReplyAccess.maySend("RESULT", true, true, false))
    }
}
