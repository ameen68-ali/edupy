package com.example.edupy

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Message
import android.os.Messenger
import android.os.RemoteException
import java.io.Serializable
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap

object KernelServiceClient {
    private data class PendingCall(
        val onSuccess: (Any?) -> Unit,
        val onError: (String) -> Unit,
        val timeoutRunnable: Runnable,
    )

    private data class QueuedRequest(
        val what: Int,
        val data: Bundle,
        val requestId: String,
    )

    private val mainHandler = Handler(Looper.getMainLooper())
    private val pendingCalls = ConcurrentHashMap<String, PendingCall>()
    private val queue = mutableListOf<QueuedRequest>()

    private var serviceMessenger: Messenger? = null
    private var replyMessenger: Messenger? = null
    private var boundContext: Context? = null
    private var isBinding = false

    private val incomingHandler =
        object : Handler(Looper.getMainLooper()) {
            override fun handleMessage(msg: Message) {
                val data = msg.data ?: Bundle()
                val requestId = data.getString(KernelIsolatedService.KEY_REQUEST_ID) ?: return
                val pending = pendingCalls.remove(requestId) ?: return
                mainHandler.removeCallbacks(pending.timeoutRunnable)
                val ok = data.getBoolean(KernelIsolatedService.KEY_OK, false)
                if (ok) {
                    pending.onSuccess(data.getSerializable(KernelIsolatedService.KEY_RESULT))
                } else {
                    pending.onError(
                        data.getString(KernelIsolatedService.KEY_ERROR)
                            ?: "Kernel service call failed",
                    )
                }
            }
        }

    private val connection =
        object : ServiceConnection {
            override fun onServiceConnected(name: ComponentName?, service: IBinder?) {
                serviceMessenger = if (service != null) Messenger(service) else null
                isBinding = false
                flushQueue()
            }

            override fun onServiceDisconnected(name: ComponentName?) {
                serviceMessenger = null
            }
        }

    fun createKernel(
        context: Context,
        projectId: String,
        projectPath: String,
        onSuccess: (String) -> Unit,
        onError: (String) -> Unit,
    ) {
        val data = Bundle().apply {
            putString(KernelIsolatedService.KEY_PROJECT_ID, projectId)
            putString(KernelIsolatedService.KEY_PROJECT_PATH, projectPath)
        }
        sendRequest(
            context = context,
            what = KernelIsolatedService.MSG_CREATE,
            data = data,
            timeoutMs = 15_000L,
            onSuccess = { value -> onSuccess(value?.toString() ?: projectId) },
            onError = onError,
        )
    }

    fun runCode(
        context: Context,
        projectId: String,
        projectPath: String,
        code: String,
        cellId: String,
        onSuccess: (Map<String, Any?>) -> Unit,
        onError: (String) -> Unit,
    ) {
        val data = Bundle().apply {
            putString(KernelIsolatedService.KEY_PROJECT_ID, projectId)
            putString(KernelIsolatedService.KEY_PROJECT_PATH, projectPath)
            putString(KernelIsolatedService.KEY_CODE, code)
            putString(KernelIsolatedService.KEY_CELL_ID, cellId)
        }
        sendRequest(
            context = context,
            what = KernelIsolatedService.MSG_RUN,
            data = data,
            timeoutMs = 140_000L,
            onSuccess = { value ->
                if (value is Map<*, *>) {
                    @Suppress("UNCHECKED_CAST")
                    onSuccess(value as Map<String, Any?>)
                } else {
                    onError("Kernel run result format is invalid")
                }
            },
            onError = onError,
        )
    }

    fun restartKernel(
        context: Context,
        projectId: String,
        projectPath: String,
        onSuccess: () -> Unit,
        onError: (String) -> Unit,
    ) {
        val data = Bundle().apply {
            putString(KernelIsolatedService.KEY_PROJECT_ID, projectId)
            putString(KernelIsolatedService.KEY_PROJECT_PATH, projectPath)
        }
        sendRequest(
            context = context,
            what = KernelIsolatedService.MSG_RESTART,
            data = data,
            timeoutMs = 15_000L,
            onSuccess = { onSuccess() },
            onError = onError,
        )
    }

    fun disposeKernel(
        context: Context,
        projectId: String,
        onSuccess: () -> Unit,
        onError: (String) -> Unit,
    ) {
        val data = Bundle().apply {
            putString(KernelIsolatedService.KEY_PROJECT_ID, projectId)
        }
        sendRequest(
            context = context,
            what = KernelIsolatedService.MSG_DISPOSE,
            data = data,
            timeoutMs = 10_000L,
            onSuccess = { onSuccess() },
            onError = onError,
        )
    }

    fun shutdown() {
        val context = boundContext
        if (context != null) {
            try {
                context.unbindService(connection)
            } catch (_: Exception) {
                // Already unbound.
            }
        }
        boundContext = null
        serviceMessenger = null
        isBinding = false
        queue.clear()
        for ((_, pending) in pendingCalls) {
            mainHandler.removeCallbacks(pending.timeoutRunnable)
            pending.onError("Kernel service disconnected")
        }
        pendingCalls.clear()
    }

    private fun sendRequest(
        context: Context,
        what: Int,
        data: Bundle,
        timeoutMs: Long,
        onSuccess: (Any?) -> Unit,
        onError: (String) -> Unit,
    ) {
        if (replyMessenger == null) {
            replyMessenger = Messenger(incomingHandler)
        }
        ensureBound(context.applicationContext)
        val requestId = UUID.randomUUID().toString()
        data.putString(KernelIsolatedService.KEY_REQUEST_ID, requestId)
        val timeoutRunnable = Runnable {
            val removed = pendingCalls.remove(requestId)
            if (removed != null) {
                removed.onError("Kernel service request timed out")
            }
        }
        pendingCalls[requestId] = PendingCall(onSuccess, onError, timeoutRunnable)
        mainHandler.postDelayed(timeoutRunnable, timeoutMs)
        enqueueOrSend(QueuedRequest(what, data, requestId))
    }

    private fun ensureBound(context: Context) {
        if (serviceMessenger != null || isBinding) {
            return
        }
        boundContext = context
        val intent = Intent(context, KernelIsolatedService::class.java)
        isBinding = context.bindService(intent, connection, Context.BIND_AUTO_CREATE)
        if (!isBinding) {
            failAllPending("Failed to bind kernel service")
        }
    }

    private fun enqueueOrSend(request: QueuedRequest) {
        val messenger = serviceMessenger
        if (messenger == null) {
            synchronized(queue) {
                queue.add(request)
            }
            return
        }
        sendToService(messenger, request)
    }

    private fun flushQueue() {
        val messenger = serviceMessenger ?: return
        val copy: List<QueuedRequest> = synchronized(queue) {
            val items = queue.toList()
            queue.clear()
            items
        }
        for (request in copy) {
            sendToService(messenger, request)
        }
    }

    private fun sendToService(messenger: Messenger, request: QueuedRequest) {
        val reply = replyMessenger
        if (reply == null) {
            completeWithError(request.requestId, "Kernel reply channel unavailable")
            return
        }
        val msg = Message.obtain(null, request.what).apply {
            data = request.data
            replyTo = reply
        }
        try {
            messenger.send(msg)
        } catch (_: RemoteException) {
            completeWithError(request.requestId, "Kernel service unavailable")
        }
    }

    private fun completeWithError(requestId: String, message: String) {
        val pending = pendingCalls.remove(requestId) ?: return
        mainHandler.removeCallbacks(pending.timeoutRunnable)
        pending.onError(message)
    }

    private fun failAllPending(message: String) {
        val ids = pendingCalls.keys.toList()
        for (id in ids) {
            completeWithError(id, message)
        }
    }
}
