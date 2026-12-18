package com.komodo.devicevault;

import android.content.Context;
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.Bundle;
import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.util.HashMap;
import java.util.Map;
import java.util.UUID;

/** Pins the app's private install marker while this engine is alive. A
 * changed or missing marker never gives this engine access to another
 * install's records.
 *
 * <p>Turned on by the manifest meta-data
 * {@code com.komodo.devicevault.REQUIRE_INSTALL_MARKER} (true), with the
 * marker's file name in the app's no-backup directory in
 * {@code com.komodo.devicevault.INSTALL_MARKER}. */
final class InstallScope {
    private final boolean passwordManagerSave;
    private final boolean required;
    private final File marker;
    private final String identity;

    InstallScope(Context context) {
        Bundle meta;
        boolean needsMarker;
        try {
            meta = context.getPackageManager().getApplicationInfo(
                    context.getPackageName(), PackageManager.GET_META_DATA).metaData;
            needsMarker = meta != null && meta.getBoolean("com.komodo.devicevault.REQUIRE_INSTALL_MARKER");
        } catch (PackageManager.NameNotFoundException error) {
            // An unreadable manifest fails closed.
            meta = null;
            needsMarker = true;
        }
        required = needsMarker;
        String name = meta == null ? null : meta.getString("com.komodo.devicevault.INSTALL_MARKER");
        boolean plainName = name != null && !name.isEmpty() && !name.contains("/") && !name.equals("..");
        marker = plainName ? new File(context.getNoBackupFilesDir(), name) : null;
        // Password credentials on Android belong to the calling package.
        passwordManagerSave = Build.VERSION.SDK_INT >= 34 &&
                context.getSystemService(Context.CREDENTIAL_SERVICE) != null;
        identity = required ? read() : null;
    }

    private String read() {
        if (marker == null) return null;
        try {
            if (!Files.isRegularFile(marker.toPath(), LinkOption.NOFOLLOW_LINKS) || marker.length() != 36) return null;
            String value = new String(Files.readAllBytes(marker.toPath()), StandardCharsets.US_ASCII);
            UUID uuid = UUID.fromString(value);
            return uuid.version() == 4 && uuid.toString().equals(value) ? value : null;
        } catch (Exception ignored) {
            return null;
        }
    }

    boolean allowsAccess() {
        return !required || (identity != null && identity.equals(read()));
    }

    Map<String, Object> descriptionForHost() {
        if (!required || !allowsAccess()) return null;
        Map<String, Object> result = new HashMap<>();
        result.put("passwordManagerSave", passwordManagerSave);
        result.put("marker", marker.getAbsolutePath());
        result.put("identity", identity);
        return result;
    }
}
