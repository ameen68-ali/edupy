package com.example.edupy

import android.app.Service
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Message
import android.os.Messenger
import java.io.File
import java.io.Serializable
import java.util.concurrent.Executors

class KernelIsolatedService : Service() {
    companion object {
        const val MSG_CREATE = 1
        const val MSG_RUN = 2
        const val MSG_RESTART = 3
        const val MSG_DISPOSE = 4

        const val KEY_REQUEST_ID = "requestId"
        const val KEY_PROJECT_ID = "projectId"
        const val KEY_PROJECT_PATH = "projectPath"
        const val KEY_CODE = "code"
        const val KEY_CELL_ID = "cellId"

        const val KEY_OK = "ok"
        const val KEY_RESULT = "result"
        const val KEY_ERROR = "error"
    }

    private val workExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val incomingHandler = IncomingHandler()
    private val messenger = Messenger(incomingHandler)

    override fun onBind(intent: Intent?): IBinder {
        return messenger.binder
    }

    override fun onDestroy() {
        super.onDestroy()
        workExecutor.shutdownNow()
    }

    private inner class IncomingHandler : Handler(Looper.getMainLooper()) {
        override fun handleMessage(msg: Message) {
            val data = msg.data ?: Bundle()
            val replyTo = msg.replyTo
            if (replyTo == null) {
                return
            }
            val requestId = data.getString(KEY_REQUEST_ID) ?: return
            when (msg.what) {
                MSG_CREATE -> handleCreate(requestId, data, replyTo)
                MSG_RUN -> handleRun(requestId, data, replyTo)
                MSG_RESTART -> handleRestart(requestId, data, replyTo)
                MSG_DISPOSE -> handleDispose(requestId, data, replyTo)
                else -> sendError(replyTo, requestId, "Unknown message type: ${msg.what}")
            }
        }
    }

    private fun handleCreate(requestId: String, data: Bundle, replyTo: Messenger) {
        val projectId = data.getString(KEY_PROJECT_ID)
        val projectPath = data.getString(KEY_PROJECT_PATH)
        if (projectId.isNullOrBlank() || projectPath.isNullOrBlank()) {
            sendError(replyTo, requestId, "Missing projectId/projectPath")
            return
        }
        workExecutor.execute {
            try {
                val kernelId = KernelManager.createKernel(applicationContext, projectId, File(projectPath))
                sendSuccess(replyTo, requestId, kernelId)
            } catch (e: Exception) {
                sendError(replyTo, requestId, e.message ?: "Kernel create failed")
            }
        }
    }

    private fun handleRun(requestId: String, data: Bundle, replyTo: Messenger) {
        val projectId = data.getString(KEY_PROJECT_ID)
        val projectPath = data.getString(KEY_PROJECT_PATH)
        val code = data.getString(KEY_CODE) ?: ""
        val cellId = data.getString(KEY_CELL_ID) ?: ""
        if (projectId.isNullOrBlank() || projectPath.isNullOrBlank()) {
            sendError(replyTo, requestId, "Missing projectId/projectPath")
            return
        }
        workExecutor.execute {
            try {
                val payload = KernelManager.runCodeBlocking(
                    applicationContext,
                    projectId,
                    File(projectPath),
                    code,
                    cellId,
                    125L,
                )
                sendSuccess(replyTo, requestId, payload as Serializable)
            } catch (e: Exception) {
                sendError(replyTo, requestId, e.message ?: "Kernel run failed")
            }
        }
    }

    private fun handleRestart(requestId: String, data: Bundle, replyTo: Messenger) {
        val projectId = data.getString(KEY_PROJECT_ID)
        val projectPath = data.getString(KEY_PROJECT_PATH)
        if (projectId.isNullOrBlank() || projectPath.isNullOrBlank()) {
            sendError(replyTo, requestId, "Missing projectId/projectPath")
            return
        }
        workExecutor.execute {
            try {
                KernelManager.restartKernel(applicationContext, projectId, File(projectPath))
                sendSuccess(replyTo, requestId, null)
            } catch (e: Exception) {
                sendError(replyTo, requestId, e.message ?: "Kernel restart failed")
            }
        }
    }

    private fun handleDispose(requestId: String, data: Bundle, replyTo: Messenger) {
        val projectId = data.getString(KEY_PROJECT_ID)
        if (projectId.isNullOrBlank()) {
            sendError(replyTo, requestId, "Missing projectId")
            return
        }
        workExecutor.execute {
            try {
                KernelManager.disposeKernel(applicationContext, projectId)
                sendSuccess(replyTo, requestId, null)
            } catch (e: Exception) {
                sendError(replyTo, requestId, e.message ?: "Kernel dispose failed")
            }
        }
    }

    private fun sendSuccess(replyTo: Messenger, requestId: String, payload: Serializable?) {
        val bundle = Bundle().apply {
            putString(KEY_REQUEST_ID, requestId)
            putBoolean(KEY_OK, true)
            if (payload != null) {
                putSerializable(KEY_RESULT, payload)
            }
        }
        sendReply(replyTo, bundle)
    }

    private fun sendError(replyTo: Messenger, requestId: String, message: String) {
        val bundle = Bundle().apply {
            putString(KEY_REQUEST_ID, requestId)
            putBoolean(KEY_OK, false)
            putString(KEY_ERROR, message)
        }
        sendReply(replyTo, bundle)
    }

    private fun sendReply(replyTo: Messenger, bundle: Bundle) {
        mainHandler.post {
            try {
                val reply = Message.obtain(null, 0).apply { data = bundle }
                replyTo.send(reply)
            } catch (_: Exception) {
                // Caller may be gone.
            }
        }
    }
}
