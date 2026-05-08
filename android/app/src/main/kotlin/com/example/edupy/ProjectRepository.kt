package com.example.edupy

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.nio.charset.StandardCharsets
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

object ProjectRepository {
    private const val PROJECTS_DIR = "notebooks"
    private const val LEGACY_PROJECTS_DIR = "projects"
    private const val NOTEBOOK_FILE = "notebook.json"
    private const val DATA_DIR = "data"
    private const val OUTPUTS_DIR = "outputs"
    private const val CACHE_DIR = ".cache"

    private var baseDirOverride: File? = null

    fun setBaseDir(path: String) {
        baseDirOverride = File(path)
        ensureDir(baseDirOverride!!)
    }

    fun getBaseDir(context: Context): File {
        val base = baseDirOverride ?: File(context.filesDir, "edupy")
        ensureDir(base)
        return base
    }

    private fun getProjectsDir(context: Context): File {
        val base = getBaseDir(context)
        val legacy = File(base, LEGACY_PROJECTS_DIR)
        val notebooks = File(base, PROJECTS_DIR)
        if (!notebooks.exists() && legacy.exists()) {
            legacy.renameTo(notebooks)
        }
        ensureDir(notebooks)
        return notebooks
    }

    fun createProject(context: Context, name: String): Map<String, Any?> {
        val projectRoot = getProjectsDir(context)
        val baseName = sanitizeProjectName(name)
        val id = resolveUniqueId(projectRoot, baseName)
        val projectDir = File(projectRoot, id)
        ensureProjectStructure(projectDir)
        val notebookJson = defaultNotebookJson(id, name)
        writeNotebook(projectDir, notebookJson)
        return projectInfoMap(id, name, projectDir, notebookJson)
    }

    fun listProjects(context: Context): List<Map<String, Any?>> {
        val projectsDir = getProjectsDir(context)
        val dirs = projectsDir.listFiles()?.filter { it.isDirectory } ?: return emptyList()
        return dirs.map { dir ->
            val notebookJson = readNotebook(dir)
            val notebook = JSONObject(notebookJson)
            val name = notebook.optString("name", dir.name)
            val updatedAt = notebook.optString("updatedAt", "")
            mapOf(
                "id" to dir.name,
                "name" to name,
                "path" to dir.absolutePath,
                "updatedAt" to updatedAt,
            )
        }
    }

    fun deleteProject(context: Context, projectId: String) {
        val projectDir = File(getProjectsDir(context), projectId)
        if (projectDir.exists()) {
            projectDir.deleteRecursively()
        }
    }

    fun renameProject(context: Context, projectId: String, newName: String) {
        val projectDir = File(getProjectsDir(context), projectId)
        val notebookJson = readNotebook(projectDir)
        val notebook = JSONObject(notebookJson)
        notebook.put("name", newName)
        notebook.put("updatedAt", nowIso())
        writeNotebook(projectDir, notebook.toString(2))
    }

    fun getProjectInfo(context: Context, projectId: String): Map<String, Any?> {
        val projectDir = File(getProjectsDir(context), projectId)
        ensureProjectStructure(projectDir)
        val notebookJson = readNotebook(projectDir)
        val notebook = JSONObject(notebookJson)
        val name = notebook.optString("name", projectId)
        return projectInfoMap(projectId, name, projectDir, notebookJson)
    }

    fun listFiles(context: Context, projectId: String, relativeDir: String): List<Map<String, Any?>> {
        val projectDir = File(getProjectsDir(context), projectId)
        val targetDir = File(projectDir, relativeDir)
        if (!targetDir.exists() || !targetDir.isDirectory) {
            return emptyList()
        }
        val files = targetDir.listFiles()?.toList() ?: emptyList()
        return files.map { file ->
            mapOf(
                "name" to file.name,
                "relativePath" to "${relativeDir.trimEnd('/')}/${file.name}",
                "size" to file.length(),
                "isDir" to file.isDirectory,
            )
        }
    }

    fun importFile(
        context: Context,
        projectId: String,
        filename: String,
        bytes: ByteArray,
        targetSubdir: String,
    ) {
        val projectDir = File(getProjectsDir(context), projectId)
        val safeName = File(filename).name
        val relative = "${targetSubdir.trimEnd('/')}/$safeName"
        val target = resolveProjectPath(projectDir, relative) ?: return
        ensureDir(target.parentFile)
        FileOutputStream(target).use { it.write(bytes) }
    }

    fun readFile(context: Context, projectId: String, relativePath: String): ByteArray {
        val projectDir = File(getProjectsDir(context), projectId)
        val file = resolveProjectPath(projectDir, relativePath) ?: return ByteArray(0)
        return if (file.exists()) file.readBytes() else ByteArray(0)
    }

    fun saveNotebook(context: Context, projectId: String, notebookJson: String) {
        val projectDir = File(getProjectsDir(context), projectId)
        writeNotebook(projectDir, notebookJson)
    }

    private fun projectInfoMap(
        id: String,
        name: String,
        projectDir: File,
        notebookJson: String,
    ): Map<String, Any?> {
        return mapOf(
            "id" to id,
            "name" to name,
            "path" to projectDir.absolutePath,
            "dataPath" to File(projectDir, DATA_DIR).absolutePath,
            "outputsPath" to File(projectDir, OUTPUTS_DIR).absolutePath,
            "notebookJson" to notebookJson,
        )
    }

    private fun ensureProjectStructure(projectDir: File) {
        ensureDir(projectDir)
        ensureDir(File(projectDir, DATA_DIR))
        ensureDir(File(projectDir, OUTPUTS_DIR))
        ensureDir(File(projectDir, CACHE_DIR))
    }

    private fun ensureDir(dir: File) {
        if (!dir.exists()) {
            dir.mkdirs()
        }
    }

    private fun resolveProjectPath(projectDir: File, relativePath: String): File? {
        val normalized = relativePath.replace('\\', '/').trim()
        if (normalized.startsWith("../") || normalized == ".." || normalized.startsWith("/")) {
            return null
        }
        val target = File(projectDir, normalized)
        return try {
            val projectCanonical = projectDir.canonicalFile
            val targetCanonical = target.canonicalFile
            val projectPath = projectCanonical.path + File.separator
            if (targetCanonical.path != projectCanonical.path && !targetCanonical.path.startsWith(projectPath)) {
                null
            } else {
                target
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun readNotebook(projectDir: File): String {
        val notebookFile = File(projectDir, NOTEBOOK_FILE)
        if (!notebookFile.exists()) {
            val defaultJson = defaultNotebookJson(projectDir.name, projectDir.name)
            writeNotebook(projectDir, defaultJson)
            return defaultJson
        }
        return notebookFile.readText(StandardCharsets.UTF_8)
    }

    private fun writeNotebook(projectDir: File, notebookJson: String) {
        val notebookFile = File(projectDir, NOTEBOOK_FILE)
        notebookFile.writeText(notebookJson, StandardCharsets.UTF_8)
    }

    private fun defaultNotebookJson(id: String, name: String): String {
        val now = nowIso()
        val json = JSONObject()
        json.put("id", id)
        json.put("name", name)
        json.put("createdAt", now)
        json.put("updatedAt", now)
        json.put("cells", JSONArray())
        return json.toString(2)
    }

    private fun sanitizeProjectName(name: String): String {
        val trimmed = name.trim()
        if (trimmed.isEmpty()) {
            return "Project"
        }
        return trimmed.replace(Regex("[\\\\/:*?\"<>|]"), "_")
    }

    private fun resolveUniqueId(root: File, baseName: String): String {
        var candidate = if (baseName.isBlank()) "Project" else baseName
        var counter = 1
        while (File(root, candidate).exists()) {
            candidate = "${baseName}_${counter}"
            counter += 1
        }
        return candidate
    }

    private fun nowIso(): String {
        val formatter = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US)
        formatter.timeZone = TimeZone.getTimeZone("UTC")
        return formatter.format(Date())
    }
}
