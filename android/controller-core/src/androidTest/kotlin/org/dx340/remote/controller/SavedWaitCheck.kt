package org.dx340.remote.controller

import android.annotation.SuppressLint
import android.app.Activity
import android.app.Instrumentation
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.os.SystemClock
import org.dx340.remote.protocol.InstallationRequest
import org.dx340.remote.protocol.PlayerLinkRecovery
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/** Isolated library instrumentation only. Requires a disposable Android Emulator
 * with one existing virtual bond and the corresponding virtual player silent.
 * Except in empty and service modes, provide a virtual advertiser without a GATT service.
 * Exercises Android timers and callbacks. No grant or pairing is created. */
@SuppressLint("MissingPermission")
internal class SavedWaitCheck(private val test: Instrumentation) {
    enum class Scenario(val mode: String) {
        EMPTY("saved-wait"),
        SERVICE("saved-wait-service"),
        ALTERNATE("saved-wait-alternate"),
        LATE("saved-wait-late"),
        SWITCH("saved-wait-switch"),
        RETURN("saved-wait-return")
    }
    private val context get() = test.targetContext
    private lateinit var model: RemoteModel
    private var stage = "preflight"

    private fun main(block: RemoteModel.() -> Unit) {
        // Capture assertions here instead of crashing the emulator's main looper.
        var result: Result<Unit>? = null
        test.runOnMainSync { result = runCatching { model.block() } }
        checkNotNull(result).getOrThrow()
    }

    private fun await(limitMs: Long, condition: RemoteModel.() -> Boolean): Long {
        val start = SystemClock.elapsedRealtime()
        while (SystemClock.elapsedRealtime() - start < limitMs) {
            var done = false
            main { done = condition() }
            if (done) return SystemClock.elapsedRealtime() - start
            SystemClock.sleep(150)
        }
        error("timeout")
    }

    private fun returningPlayer(ticket: String, choice: String, saved: String, result: Bundle) {
        stage = "saved player return"
        val radio = context.getSystemService(BluetoothManager::class.java)
        val original = radio.adapter.getRemoteDevice(saved)
        // Observe the first service-discovery callback, before a later
        // disconnect or handshake can hide a stale chooser. Never authorize.
        var discovered = false
        var retired = false
        main {
            check(connectionSetup.optString("nearbyPhase") == "ready")
            observer = {
                if (!discovered && connectionSetup.optString("phase") == "connecting" &&
                    radio.getConnectionState(original, BluetoothProfile.GATT) == BluetoothProfile.STATE_CONNECTED) {
                    discovered = true
                    retired = !authorized && !connectionSetup.has("waitTicket") &&
                        !connectionSetup.has("nearbyTicket") && found.isEmpty()
                }
            }
        }
        test.sendStatus(1, Bundle().apply { putString("signal", "resume-virtual-player") })
        result.putLong("returnMs", await(35_000) { discovered })
        main {
            observer = null
            check(retired)
            check(runCatching { switchPlayer(ticket, choice) }.isFailure)
            check(context.getSharedPreferences("approved-player", Context.MODE_PRIVATE)
                .getString("id", null) == saved)
            disconnect()
        }
        result.putString("result", "saved-player-returned")
    }

    /** Use the actual started service. A bound-only service would disappear as soon as
     * the activity goes away. The virtual player stays silent for the entire check. */
    private fun serviceWait(saved: String, result: Bundle) {
        val intent = Intent(context, RemoteService::class.java)
        fun bind(block: (RemoteService) -> Unit) {
            val ready = CountDownLatch(1)
            var service: RemoteService? = null
            val client = object : ServiceConnection {
                override fun onServiceConnected(name: ComponentName, binder: IBinder) {
                    service = (binder as RemoteService.LocalBinder).service
                    ready.countDown()
                }
                override fun onServiceDisconnected(name: ComponentName) = Unit
            }
            check(context.bindService(intent, client, Context.BIND_AUTO_CREATE))
            try {
                check(ready.await(8, TimeUnit.SECONDS))
                block(checkNotNull(service))
            } finally {
                context.unbindService(client)
            }
        }
        fun RemoteModel.checkWaiting(ticket: String) {
            check(!authorized && needsConnectionService && found.isEmpty())
            check(connectionSetup.getString("phase") == "waiting")
            check(connectionSetup.getString("waitTicket") == ticket)
            check(!connectionSetup.has("nearbyTicket") && connectionSetup.getBoolean("resumeOnOpen"))
        }
        var first = ""
        try {
            stage = "start service with saved player"
            bind { owner ->
                model = owner.model
                main {
                    remoteVisibilityChanged(true)
                    resumeSavedPlayer { checkNotNull(context.startForegroundService(intent)) }
                }
                result.putLong("untilWaitMs", await(60_000) {
                    check(!authorized)
                    connectionSetup.getString("phase") == "waiting"
                })
                main {
                    first = connectionSetup.getString("waitTicket")
                    remoteVisibilityChanged(false)
                    checkWaiting(first)
                }
            }
            stage = "unbound during ordinary wait"
            result.putLong("waitMs", await(PlayerLinkRecovery.WAIT_MS + 5_000) {
                check(!authorized && needsConnectionService)
                connectionSetup.getString("phase") != "waiting"
            })
            check(result.getLong("waitMs") in PlayerLinkRecovery.WAIT_MS - 1_000..PlayerLinkRecovery.WAIT_MS + 4_000)
            stage = "unbound during final wait"
            result.putLong("lastDirectMs", await(20_000) {
                check(!authorized && needsConnectionService)
                connectionSetup.getString("phase") == "waiting"
            })
            var last = ""
            main {
                last = connectionSetup.getString("waitTicket")
                check(last.isNotEmpty() && last != first)
                checkWaiting(last)
                check(runCatching { searchNearby(null, last) }.isFailure)
            }
            stage = "rebind and leave chooser"
            bind { owner ->
                main {
                    check(this === owner.model)
                    remoteVisibilityChanged(true)
                    resumeSavedPlayer { error("wait restarted") }
                    checkWaiting(last)
                    searchNearby(null, last)
                    check(connectionSetup.getString("nearbyPhase") == "searching")
                    remoteVisibilityChanged(false)
                    checkWaiting(last)
                }
            }
            stage = "old search timer and explicit stop"
            SystemClock.sleep(12_000)
            bind { owner ->
                main {
                    check(this === owner.model)
                    checkWaiting(last)
                    check(context.getSharedPreferences("approved-player", Context.MODE_PRIVATE)
                        .getString("id", null) == saved)
                    remoteVisibilityChanged(true)
                    owner.stopConnection()
                    resumeSavedPlayer { error("resumed after cancel") }
                    check(!needsConnectionService && !connectionSetup.getBoolean("resumeOnOpen"))
                    check(!connectionSetup.has("waitTicket") && connectionSetup.getString("phase") == "idle")
                }
            }
            result.putString("result", "service-wait-preserved")
        } finally {
            context.stopService(intent)
        }
    }

    fun run(scenario: Scenario) {
        val alternate = scenario != Scenario.EMPTY
        val late = scenario == Scenario.LATE
        val result = Bundle()
        val ok = runCatching {
            check(context.packageName == "org.dx340.remote.controller.core.test")
            check(Build.HARDWARE in setOf("ranchu", "goldfish") && Build.MODEL.startsWith("sdk_gphone"))
            val adapter = checkNotNull(context.getSystemService(BluetoothManager::class.java).adapter)
            check(adapter.isEnabled)
            val saved = adapter.bondedDevices.single().address
            // This preference belongs to the test APK alone. It requests a
            // reconnect but grants no access and holds no player credentials.
            val prefs = context.getSharedPreferences("approved-player", Context.MODE_PRIVATE)
            check(prefs.all.isEmpty())
            try {
                check(prefs.edit().putString("id", saved).putString("name", "Absent virtual player")
                    .putString("appAuth", InstallationRequest.VERSION).putBoolean("resume", true).commit())
                if (scenario == Scenario.SERVICE) {
                    serviceWait(saved, result)
                    return@runCatching
                }
                stage = "resume"
                test.runOnMainSync { model = RemoteModel(context) }
                main {
                    remoteVisibilityChanged(true)
                    resumeSavedPlayer {}
                }
                result.putLong("untilWaitMs", await(60_000) {
                    check(!authorized)
                    connectionSetup.optString("phase") == "waiting"
                })
                val start = SystemClock.elapsedRealtime()
                var wait = ""
                var first = ""
                stage = "search"
                main {
                    val nameScope = connectionSetup.getString("savedNameScope")
                    check(nameScope == RecentPlayers.scope(saved))
                    check(nameScope == knownNameScope(adapter.getRemoteDevice(saved)))
                    check(!connectionSetup.has("coverScope"))
                    wait = connectionSetup.getString("waitTicket")
                    check(wait.isNotEmpty())
                    check(runCatching { searchNearby(null, "stale") }.isFailure)
                    check(runCatching { searchNearby("not-an-active-link", wait) }.isFailure)
                    searchNearby(null, wait)
                    first = connectionSetup.getString("nearbyTicket")
                    check(connectionSetup.getString("nearbyPhase") == "searching")
                    check(runCatching { searchNearby(null, wait) }.isFailure)
                    cancelNearby(first)
                    check(!connectionSetup.has("nearbyTicket"))
                    searchNearby(null, wait)
                    val next = connectionSetup.getString("nearbyTicket")
                    check(next != first)
                    cancelNearby(first)
                    check(connectionSetup.getString("nearbyTicket") == next)
                    remoteVisibilityChanged(false)
                    check(!connectionSetup.has("nearbyTicket"))
                    remoteVisibilityChanged(true)
                    resumeSavedPlayer { error("renewed wait") }
                    check(connectionSetup.getString("waitTicket") == wait)
                    check(connectionSetup.getBoolean("resumeOnOpen"))
                    searchNearby(null, wait)
                }
                stage = "scan completion"
                result.putLong("scanMs", await(15_000) {
                    check(!authorized && connectionSetup.getString("waitTicket") == wait)
                    connectionSetup.optString("nearbyPhase") == if (alternate) "ready" else "empty"
                })
                var completed = ""
                var choice = ""
                main {
                    completed = connectionSetup.getString("nearbyTicket")
                    if (alternate) {
                        val other = found.single()
                        choice = other.address
                        check(choice != saved && knownNameScope(other) == null)
                        check(runCatching { switchPlayer(first, choice) }.isFailure)
                        check(runCatching { switchPlayer(completed, saved) }.isFailure)
                    } else check(found.isEmpty())
                    result.putInt("otherPlayers", found.size)
                }
                if (scenario == Scenario.RETURN) {
                    returningPlayer(completed, choice, saved, result)
                    return@runCatching
                }
                if (scenario == Scenario.SWITCH) {
                    stage = "choose the unverified player"
                    main {
                        switchPlayer(completed, choice)
                        check(!connectionSetup.getBoolean("resumeOnOpen"))
                        check(!connectionSetup.has("waitTicket") && !connectionSetup.has("nearbyTicket"))
                        check(runCatching { switchPlayer(completed, choice) }.isFailure)
                    }
                    result.putLong("switchMs", await(35_000) {
                        check(!authorized && !connectionSetup.has("coverScope"))
                        check(prefs.getString("id", null) == saved)
                        connectionSetup.optString("phase") == "failed"
                    })
                    main {
                        check(connectionSetup.getString("discoveryIssue") == "service")
                        check(!connectionSetup.getBoolean("resumeOnOpen"))
                        check(connectionSetup.getBoolean("hasSavedPlayer"))
                        check(!connectionSetup.getBoolean("needsAppSetup"))
                        check(found.isEmpty())
                        resumeSavedPlayer { error("resumed the previous player after explicit switch") }
                        check(connectionSetup.optString("phase") == "failed")
                        check(adapter.bondedDevices.single().address == saved)
                    }
                    result.putString("result", "saved-identity-preserved")
                    return@runCatching
                }
                stage = "original deadline"
                await(PlayerLinkRecovery.WAIT_MS) {
                    check(!authorized)
                    check(prefs.getString("id", null) == saved)
                    connectionSetup.optString("phase") != "waiting"
                }
                val elapsed = SystemClock.elapsedRealtime() - start
                result.putLong("waitMs", elapsed)
                check(elapsed in PlayerLinkRecovery.WAIT_MS - 1_000..PlayerLinkRecovery.WAIT_MS + 4_000)
                main {
                    check(!connectionSetup.has("waitTicket") && !connectionSetup.has("nearbyTicket"))
                    check(connectionSetup.getBoolean("resumeOnOpen"))
                    check(prefs.getString("id", null) == saved)
                    check(runCatching { searchNearby(null, wait) }.isFailure)
                    check(found.isEmpty())
                    if (alternate) check(runCatching { switchPlayer(completed, choice) }.isFailure)
                }
                stage = "foreground extension"
                result.putLong("lastDirectMs", await(20_000) {
                    check(!authorized)
                    connectionSetup.optString("phase") == "waiting"
                })
                val extensionStart = SystemClock.elapsedRealtime()
                var last = ""
                main {
                    last = connectionSetup.getString("waitTicket")
                    check(last.isNotEmpty() && last != wait)
                    check(runCatching { searchNearby(null, wait) }.isFailure)
                    searchNearby(null, last)
                    check(connectionSetup.getString("nearbyPhase") == "searching")
                    if (alternate) check(runCatching { switchPlayer(completed, choice) }.isFailure)
                }
                // Yield to the scanner. A late result cannot survive leaving
                // the foreground-only wait, even if Bluetooth is still on.
                if (alternate) {
                    stage = "rediscovery"
                    result.putLong("rediscoveryMs", await(9_000) {
                        found.singleOrNull()?.address == choice
                    })
                    main { check(runCatching { switchPlayer(completed, choice) }.isFailure) }
                } else SystemClock.sleep(400)
                if (late) {
                    stage = "beyond the old foreground deadline"
                    // Straddle the former cutoff with a live chooser. It
                    // must be Home, not a timer, that retires both tickets.
                    val formerLimit = 180_000L
                    await(formerLimit) {
                        check(!authorized && connectionSetup.getString("waitTicket") == last)
                        check(prefs.getString("id", null) == saved)
                        SystemClock.elapsedRealtime() - extensionStart >= formerLimit - 5_000
                    }
                    var pending = ""
                    main {
                        check(connectionSetup.getString("nearbyPhase") == "expired" && found.isEmpty())
                        val expired = connectionSetup.getString("nearbyTicket")
                        check(runCatching { switchPlayer(expired, choice) }.isFailure)
                        check(connectionSetup.getString("waitTicket") == last)
                        searchNearby(null, last)
                        pending = connectionSetup.getString("nearbyTicket")
                    }
                    await(4_000) { found.singleOrNull()?.address == choice }
                    main { check(connectionSetup.getString("nearbyPhase") == "searching") }
                    await(10_000) {
                        check(!authorized && connectionSetup.getString("waitTicket") == last)
                        check(connectionSetup.getString("nearbyTicket") == pending)
                        check(connectionSetup.optString("phase") == "waiting")
                        SystemClock.elapsedRealtime() - extensionStart >= formerLimit + 2_000
                    }
                    val duration = SystemClock.elapsedRealtime() - extensionStart
                    result.putLong("extensionMs", duration)
                    main {
                        check(found.singleOrNull()?.address == choice)
                        check(prefs.getString("id", null) == saved && !authorized && connectionSetup.getString("waitTicket") == last)
                        remoteVisibilityChanged(false)
                        check(runCatching { switchPlayer(pending, choice) }.isFailure)
                    }
                } else {
                    stage = "leave foreground"
                    main { remoteVisibilityChanged(false) }
                }
                main {
                    check(connectionSetup.optString("phase") == "failed")
                    check(!connectionSetup.has("waitTicket") && !connectionSetup.has("nearbyTicket"))
                    check(connectionSetup.getBoolean("resumeOnOpen"))
                    check(prefs.getString("id", null) == saved && !authorized)
                    check(runCatching { searchNearby(null, last) }.isFailure)
                }
                // In late mode wait beyond the abandoned scan's own timer.
                SystemClock.sleep(if (late) 7_000 else 2_500)
                main {
                    check(connectionSetup.optString("phase") == "failed")
                    check(!connectionSetup.has("nearbyTicket") && !connectionSetup.has("waitTicket"))
                    check(found.isEmpty() && !authorized && connectionSetup.getBoolean("resumeOnOpen"))
                    disconnect()
                    check(!connectionSetup.getBoolean("resumeOnOpen") && !authorized)
                }
                result.putString("result", "saved-wait-preserved")
            } finally {
                if (scenario != Scenario.SERVICE && ::model.isInitialized) main { close() }
                check(prefs.edit().clear().commit())
            }
        }.onFailure {
            result.putString("failure", "$stage / ${it.javaClass.simpleName}")
        }.isSuccess
        test.finish(if (ok) Activity.RESULT_OK else Activity.RESULT_CANCELED, result)
    }
}
