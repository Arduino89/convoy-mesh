#!/usr/bin/env bash
# Keep the checkout's state codec, SQLite reads/writes and envelope intact.
# Substitute only Android platform bindings and disposable key storage.
set -euo pipefail
here=$(dirname "$0")
sourceFile="$1/SharedOutingArchive.kt"
test "$(grep -c 'val signer = checkNotNull(keyStore.getKey' "$sourceFile")" = 1
sed -n '1,/^import java.security.spec.X509EncodedKeySpec/p' "$here/Store.kt.in"
cat <<'KT'
import java.nio.ByteBuffer
import javax.crypto.Cipher
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import com.example.convoy_mesh.SharedOutingWire.blob
KT
cat "$here/Sqlite.kt.in"
sed -n '/^internal object OutingArchiveEnvelope/,$p' "$1/OutingArchive.kt"
sed -n '/^internal class SharedOutingArchive/,/^    private val dir /p' "$here/Store.kt.in"
cat <<'KT'
    private val file = File(dir, "shared-outing-v1.db")
    private val encryptionKey by lazy {
        val path = File(dir, "test.aes")
        if (!path.exists()) { check(!file.exists()); path.writeBytes(SharedOutingWire.random(32)) }
        javax.crypto.spec.SecretKeySpec(path.readBytes(), "AES")
    }
KT
sed -n '/^    private val db by lazy/,/^    }$/p' "$sourceFile"
sed -n '/^    fun newMember/,/^    }$/p' "$here/Store.kt.in" | sed 's/alias/currentAlias/g'
sed -n '/^    private var currentAlias/,/^            val (state, alias)/p' "$sourceFile"
cat <<'KT'
            val factory = KeyFactory.getInstance("EC")
            val signer = factory.generatePrivate(PKCS8EncodedKeySpec(File(dir,"$alias.pk8").readBytes()))
            val identity = factory.generatePublic(X509EncodedKeySpec(File(dir,"$alias.pub").readBytes()))
KT
sed -n '/^            currentAlias = alias$/,$p' "$sourceFile"
