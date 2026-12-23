package dev.haccoo.datax

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import io.flutter.embedding.engine.plugins.FlutterPlugin
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Platform side of data_x_flutter: directories and key storage.
 *
 * Database keys are wrapped with an AES-256-GCM key that never leaves the
 * Android Keystore and stored under `noBackupFilesDir`, so neither the wrapped
 * keys nor the databases that use them are restored onto another device.
 */
class DataXFlutterPlugin :
    FlutterPlugin,
    DataXHostApi {
    private lateinit var context: Context

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        DataXHostApi.setUp(binding.binaryMessenger, this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        DataXHostApi.setUp(binding.binaryMessenger, null)
    }

    override fun directories(): PlatformDirectories =
        PlatformDirectories(
            support = context.filesDir.absolutePath,
            noBackup = context.noBackupFilesDir.absolutePath,
        )

    // ---- Keys -------------------------------------------------------------

    private val keyDir: File
        get() = File(context.noBackupFilesDir, "data_x_keys").apply { mkdirs() }

    private fun keyFile(alias: String): File {
        val name = Base64.encodeToString(alias.toByteArray(), Base64.URL_SAFE or Base64.NO_PADDING or Base64.NO_WRAP)
        return File(keyDir, "$name.key")
    }

    private fun masterKey(): SecretKey {
        val store = KeyStore.getInstance(KEYSTORE).apply { load(null) }
        // An app that stored keys before 0.1.4 keeps its old master key: the
        // stored keys are wrapped with it.
        for (alias in listOf(LEGACY_MASTER_ALIAS, MASTER_ALIAS)) {
            (store.getKey(alias, null) as? SecretKey)?.let { return it }
        }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE)
        generator.init(
            KeyGenParameterSpec
                .Builder(MASTER_ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build(),
        )
        return generator.generateKey()
    }

    @Synchronized
    override fun readKey(alias: String): ByteArray? {
        val file = keyFile(alias)
        if (!file.exists()) return null
        val blob = file.readBytes()
        if (blob.size <= IV_SIZE) throw FlutterError("key", "stored key $alias is truncated", null)
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.DECRYPT_MODE, masterKey(), GCMParameterSpec(TAG_BITS, blob, 0, IV_SIZE))
        // The alias is authenticated, so a key file cannot be swapped for another.
        cipher.updateAAD(alias.toByteArray())
        return try {
            cipher.doFinal(blob, IV_SIZE, blob.size - IV_SIZE)
        } catch (e: Exception) {
            throw FlutterError("key", "stored key $alias cannot be unwrapped: ${e.message}", null)
        }
    }

    @Synchronized
    override fun writeKey(alias: String, key: ByteArray) {
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, masterKey())
        cipher.updateAAD(alias.toByteArray())
        val sealed = cipher.doFinal(key)
        val iv = cipher.iv
        check(iv.size == IV_SIZE) { "unexpected GCM IV size ${iv.size}" }
        val target = keyFile(alias)
        val tmp = File(target.parentFile, "${target.name}.tmp")
        tmp.outputStream().use {
            it.write(iv)
            it.write(sealed)
            it.fd.sync()
        }
        if (!tmp.renameTo(target)) throw FlutterError("key", "cannot store key $alias", null)
    }

    @Synchronized
    override fun deleteKey(alias: String) {
        keyFile(alias).delete()
    }

    // ---- Files ------------------------------------------------------------

    // Android has no per-file backup flag: use PlatformDirectories.noBackup.
    override fun excludeFromBackup(path: String): Boolean = false

    override fun setFileProtection(
        path: String,
        protection: FileProtection,
    ): Boolean = false

    private companion object {
        const val KEYSTORE = "AndroidKeyStore"
        const val MASTER_ALIAS = "dev.haccoo.datax.master"

        /** Name of the master key up to 0.1.3. Never remove: it opens existing databases. */
        const val LEGACY_MASTER_ALIAS = "dev.datax.master"
        const val TRANSFORMATION = "AES/GCM/NoPadding"
        const val IV_SIZE = 12
        const val TAG_BITS = 128
    }
}
