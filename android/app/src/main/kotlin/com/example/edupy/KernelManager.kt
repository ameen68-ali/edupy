package com.example.edupy

import android.content.Context
import com.chaquo.python.Python
import com.chaquo.python.PyObject
import com.chaquo.python.android.AndroidPlatform
import java.io.File
import java.util.HashMap
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException

object KernelManager {
    private const val MIN_RUN_TIMEOUT_SECONDS = 30L
    private const val MAX_RUN_TIMEOUT_SECONDS = 600L
    private const val DISPOSE_GRACE_MILLIS = 1500L

    private data class KernelSession(
        val id: String,
        val projectDir: File,
        val executor: ExecutorService,
    )

    private val kernels = ConcurrentHashMap<String, KernelSession>()
    private val sessionLock = Any()

    private fun ensurePython(context: Context) {
        if (!Python.isStarted()) {
            Python.start(AndroidPlatform(context))
        }
    }

    private fun createSession(
        context: Context,
        projectId: String,
        projectDir: File,
    ): KernelSession {
        synchronized(sessionLock) {
            val previous = kernels.remove(projectId)
            previous?.executor?.shutdownNow()
            ensurePython(context)
            val created = KernelSession(
                id = projectId,
                projectDir = projectDir,
                executor = Executors.newSingleThreadExecutor(),
            )
            val py = Python.getInstance()
            py.getModule("kernel").callAttr("create_kernel", projectId, projectDir.absolutePath)
            kernels[projectId] = created
            return created
        }
    }

    private fun getOrCreateSession(
        context: Context,
        projectId: String,
        projectDir: File,
    ): KernelSession {
        synchronized(sessionLock) {
            val existing = kernels[projectId]
            return if (existing == null || existing.executor.isShutdown || existing.executor.isTerminated) {
                createSession(context, projectId, projectDir)
            } else {
                existing
            }
        }
    }

    fun createKernel(context: Context, projectId: String, projectDir: File): String {
        val session = getOrCreateSession(context, projectId, projectDir)
        return session.id
    }

    fun runCodeBlocking(
        context: Context,
        projectId: String,
        projectDir: File,
        code: String,
        cellId: String,
        timeoutSeconds: Long,
    ): Map<String, Any?> {
        val timeoutSec = timeoutSeconds.coerceIn(
            MIN_RUN_TIMEOUT_SECONDS,
            MAX_RUN_TIMEOUT_SECONDS,
        )
        ensurePython(context)
        val session = getOrCreateSession(context, projectId, projectDir)
        val future = session.executor.submit<Map<String, Any?>> {
            val py = Python.getInstance()
            val result = py.getModule("kernel").callAttr("run_code", projectId, code, cellId)
            val normalized = normalizeValue(result)
            if (normalized is Map<*, *>) {
                @Suppress("UNCHECKED_CAST")
                sanitizeKernelPayload(normalized as Map<String, Any?>, cellId)
            } else {
                mapOf(
                    "stdout" to "",
                    "stderr" to "",
                    "repr" to (normalized?.toString() ?: ""),
                    "error" to null,
                    "images" to emptyList<Map<String, Any?>>(),
                    "cellId" to cellId,
                )
            }
        }

        try {
            return future.get(timeoutSec, TimeUnit.SECONDS)
        } catch (_: TimeoutException) {
            future.cancel(true)
            safelyRestartKernel(context, projectId, projectDir)
            throw RuntimeException("Cell execution timed out. Kernel was restarted automatically.")
        } catch (e: Exception) {
            val message = e.cause?.message ?: e.message ?: "Kernel execution failed"
            throw RuntimeException(message, e)
        }
    }

    fun restartKernel(context: Context, projectId: String, projectDir: File) {
        createSession(context, projectId, projectDir)
    }

    /**
     * Force-stop any in-flight execution for this project by tearing down
     * the kernel thread pool and disposing Python-side state.
     */
    fun interrupt(context: Context, projectId: String) {
        ensurePython(context)
        val session = synchronized(sessionLock) {
            kernels.remove(projectId)
        }
        if (session != null) {
            try {
                session.executor.submit {
                    try {
                        val py = Python.getInstance()
                        py.getModule("kernel").callAttr("dispose_kernel", projectId)
                    } catch (_: Exception) {
                        // Best-effort cleanup.
                    }
                }
            } catch (_: Exception) {
                // Ignore submission failures.
            } finally {
                session.executor.shutdownNow()
            }
        }
    }

    fun disposeKernel(context: Context, projectId: String) {
        ensurePython(context)
        val session = synchronized(sessionLock) {
            kernels.remove(projectId)
        }
        if (session != null) {
            try {
                val disposeFuture = session.executor.submit {
                    val py = Python.getInstance()
                    py.getModule("kernel").callAttr("dispose_kernel", projectId)
                }
                disposeFuture.get(1, TimeUnit.SECONDS)
            } catch (_: Exception) {
                // Ignore dispose failures during teardown.
            } finally {
                session.executor.shutdown()
                if (!session.executor.awaitTermination(DISPOSE_GRACE_MILLIS, TimeUnit.MILLISECONDS)) {
                    session.executor.shutdownNow()
                }
            }
        }
    }

    private fun safelyRestartKernel(context: Context, projectId: String, projectDir: File) {
        try {
            createSession(context, projectId, projectDir)
        } catch (_: Exception) {
            // If restart fails, caller still receives timeout error.
        }
    }

    private fun normalizeValue(value: Any?): Any? {
        return when (value) {
            null -> null
            is PyObject -> normalizePyObject(value)
            is Map<*, *> -> {
                val out = HashMap<String, Any?>()
                for ((key, entry) in value) {
                    out[key.toString()] = normalizeValue(entry)
                }
                out
            }
            is List<*> -> value.map { normalizeValue(it) }
            is Number, is Boolean, is String -> value
            else -> value.toString()
        }
    }

    private fun sanitizeKernelPayload(map: Map<String, Any?>, cellId: String): Map<String, Any?> {
        val stdout = map["stdout"]?.toString() ?: ""
        val stderr = map["stderr"]?.toString() ?: ""
        val repr = map["repr"]?.toString() ?: ""
        val error = normalizeError(map["error"])
        val images = normalizeImages(map["images"])
        val payloadCellId = map["cellId"]?.toString() ?: cellId
        return mapOf(
            "stdout" to stdout,
            "stderr" to stderr,
            "repr" to repr,
            "error" to error,
            "images" to images,
            "cellId" to payloadCellId,
        )
    }

    private fun normalizeError(value: Any?): Map<String, Any?>? {
        if (value !is Map<*, *>) {
            return null
        }
        return mapOf(
            "type" to (value["type"]?.toString() ?: "Exception"),
            "message" to (value["message"]?.toString() ?: ""),
            "traceback" to (value["traceback"]?.toString() ?: ""),
        )
    }

    private fun normalizeImages(value: Any?): List<Map<String, Any?>> {
        if (value !is List<*>) {
            return emptyList()
        }
        val out = mutableListOf<Map<String, Any?>>()
        for (item in value) {
            if (item !is Map<*, *>) {
                continue
            }
            out.add(
                mapOf(
                    "mime" to (item["mime"]?.toString() ?: "image/png"),
                    "base64" to (item["base64"]?.toString() ?: ""),
                    "savedPath" to (item["savedPath"]?.toString() ?: ""),
                ),
            )
        }
        return out
    }

    private fun normalizePyObject(value: PyObject): Any? {
        val none = Python.getInstance().getBuiltins().get("None")
        if (value == none) {
            return null
        }

        // Convert scalar python values first to avoid recursive iterable
        // coercion (e.g. Python strings treated as iterables of strings).
        try {
            return value.toJava(Boolean::class.java)
        } catch (_: Exception) {
            // Not a boolean.
        }
        try {
            return value.toJava(Int::class.java)
        } catch (_: Exception) {
            // Not an int.
        }
        try {
            return value.toJava(Long::class.java)
        } catch (_: Exception) {
            // Not a long.
        }
        try {
            return value.toJava(Double::class.java)
        } catch (_: Exception) {
            // Not a floating-point number.
        }
        try {
            return value.toJava(String::class.java)
        } catch (_: Exception) {
            // Not a plain string.
        }

        try {
            val map = value.asMap()
            val out = HashMap<String, Any?>()
            for ((key, entry) in map) {
                out[key.toString()] = normalizeValue(entry)
            }
            return out
        } catch (_: Exception) {
            // Not a mapping.
        }

        try {
            val list = value.asList()
            return list.map { normalizeValue(it) }
        } catch (_: Exception) {
            // Not a list.
        }

        return value.toString()
    }
}
