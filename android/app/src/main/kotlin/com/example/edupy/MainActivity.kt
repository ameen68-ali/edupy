package com.example.edupy

import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val channelName = "edupy/kernel"
    private val ioExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setBaseDir" -> {
                        val path = call.argument<String>("path")
                        if (path == null) {
                            result.error("bad_args", "Missing path", null)
                            return@setMethodCallHandler
                        }
                        ProjectRepository.setBaseDir(path)
                        result.success(null)
                    }
                    "projectCreate" -> ioExecutor.execute {
                        val name = call.argument<String>("name") ?: "Untitled"
                        val created = ProjectRepository.createProject(applicationContext, name)
                        mainHandler.post { result.success(created) }
                    }
                    "projectList" -> ioExecutor.execute {
                        val projects = ProjectRepository.listProjects(applicationContext)
                        mainHandler.post { result.success(projects) }
                    }
                    "projectDelete" -> ioExecutor.execute {
                        val projectId = call.argument<String>("projectId")
                        if (projectId == null) {
                            mainHandler.post { result.error("bad_args", "Missing projectId", null) }
                            return@execute
                        }
                        ProjectRepository.deleteProject(applicationContext, projectId)
                        mainHandler.post { result.success(null) }
                    }
                    "projectRename" -> ioExecutor.execute {
                        val projectId = call.argument<String>("projectId")
                        val newName = call.argument<String>("newName")
                        if (projectId == null || newName == null) {
                            mainHandler.post { result.error("bad_args", "Missing projectId/newName", null) }
                            return@execute
                        }
                        ProjectRepository.renameProject(applicationContext, projectId, newName)
                        mainHandler.post { result.success(null) }
                    }
                    "projectGetInfo" -> ioExecutor.execute {
                        val projectId = call.argument<String>("projectId")
                        if (projectId == null) {
                            mainHandler.post { result.error("bad_args", "Missing projectId", null) }
                            return@execute
                        }
                        val info = ProjectRepository.getProjectInfo(applicationContext, projectId)
                        mainHandler.post { result.success(info) }
                    }
                    "projectListFiles" -> ioExecutor.execute {
                        val projectId = call.argument<String>("projectId")
                        val relativeDir = call.argument<String>("relativeDir")
                        if (projectId == null || relativeDir == null) {
                            mainHandler.post { result.error("bad_args", "Missing projectId/relativeDir", null) }
                            return@execute
                        }
                        val files = ProjectRepository.listFiles(applicationContext, projectId, relativeDir)
                        mainHandler.post { result.success(files) }
                    }
                    "projectImportFile" -> ioExecutor.execute {
                        val projectId = call.argument<String>("projectId")
                        val filename = call.argument<String>("filename")
                        val bytes = call.argument<ByteArray>("bytes")
                        val targetSubdir = call.argument<String>("targetSubdir") ?: "data"
                        if (projectId == null || filename == null || bytes == null) {
                            mainHandler.post { result.error("bad_args", "Missing projectId/filename/bytes", null) }
                            return@execute
                        }
                        ProjectRepository.importFile(applicationContext, projectId, filename, bytes, targetSubdir)
                        mainHandler.post { result.success(null) }
                    }
                    "projectReadFile" -> ioExecutor.execute {
                        val projectId = call.argument<String>("projectId")
                        val relativePath = call.argument<String>("relativePath")
                        if (projectId == null || relativePath == null) {
                            mainHandler.post { result.error("bad_args", "Missing projectId/relativePath", null) }
                            return@execute
                        }
                        val bytes = ProjectRepository.readFile(applicationContext, projectId, relativePath)
                        mainHandler.post { result.success(bytes) }
                    }
                    "projectSaveNotebook" -> ioExecutor.execute {
                        val projectId = call.argument<String>("projectId")
                        val notebookJson = call.argument<String>("notebookJson")
                        if (projectId == null || notebookJson == null) {
                            mainHandler.post { result.error("bad_args", "Missing projectId/notebookJson", null) }
                            return@execute
                        }
                        ProjectRepository.saveNotebook(applicationContext, projectId, notebookJson)
                        mainHandler.post { result.success(null) }
                    }
                    "kernelCreate" -> ioExecutor.execute {
                        val projectId = call.argument<String>("projectId")
                        val projectPath = call.argument<String>("projectPath")
                        if (projectId == null) {
                            mainHandler.post { result.error("bad_args", "Missing projectId", null) }
                            return@execute
                        }
                        if (projectPath.isNullOrBlank()) {
                            mainHandler.post { result.error("bad_args", "Missing projectPath", null) }
                            return@execute
                        }
                        val kernelId = KernelManager.createKernel(
                            applicationContext,
                            projectId,
                            java.io.File(projectPath),
                        )
                        mainHandler.post { result.success(kernelId) }
                    }
                    "kernelRun" -> {
                        ioExecutor.execute {
                            val projectId = call.argument<String>("projectId")
                            val projectPath = call.argument<String>("projectPath")
                            val code = call.argument<String>("code") ?: ""
                            val cellId = call.argument<String>("cellId") ?: ""
                            if (projectId == null) {
                                mainHandler.post { result.error("bad_args", "Missing projectId", null) }
                                return@execute
                            }
                            if (projectPath.isNullOrBlank()) {
                                mainHandler.post { result.error("bad_args", "Missing projectPath", null) }
                                return@execute
                            }
                            val timeoutSeconds = (call.argument<Int>("timeoutSeconds") ?: 125).toLong()
                            try {
                                val payload = KernelManager.runCodeBlocking(
                                    applicationContext,
                                    projectId,
                                    java.io.File(projectPath),
                                    code,
                                    cellId,
                                    timeoutSeconds,
                                )
                                mainHandler.post { result.success(payload) }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error("kernel_error", e.message ?: "Kernel execution failed", null)
                                }
                            }
                        }
                    }
                    "kernelInterrupt" -> ioExecutor.execute {
                        val projectId = call.argument<String>("projectId")
                        if (projectId == null) {
                            mainHandler.post { result.error("bad_args", "Missing projectId", null) }
                            return@execute
                        }
                        KernelManager.interrupt(applicationContext, projectId)
                        mainHandler.post { result.success(null) }
                    }
                    "kernelRestart" -> ioExecutor.execute {
                        val projectId = call.argument<String>("projectId")
                        val projectPath = call.argument<String>("projectPath")
                        if (projectId == null) {
                            mainHandler.post { result.error("bad_args", "Missing projectId", null) }
                            return@execute
                        }
                        if (projectPath.isNullOrBlank()) {
                            mainHandler.post { result.error("bad_args", "Missing projectPath", null) }
                            return@execute
                        }
                        KernelManager.restartKernel(applicationContext, projectId, java.io.File(projectPath))
                        mainHandler.post { result.success(null) }
                    }
                    "kernelDispose" -> ioExecutor.execute {
                        val projectId = call.argument<String>("projectId")
                        if (projectId == null) {
                            mainHandler.post { result.error("bad_args", "Missing projectId", null) }
                            return@execute
                        }
                        KernelManager.disposeKernel(applicationContext, projectId)
                        mainHandler.post { result.success(null) }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
