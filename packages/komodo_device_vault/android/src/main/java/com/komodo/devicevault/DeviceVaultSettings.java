package com.komodo.devicevault;

import android.content.Context;
import android.content.pm.PackageManager;
import android.os.Bundle;

/** Storage names read once from the app's manifest meta-data. Dart cannot
 * change them, so it cannot move the app's records.
 *
 * <ul>
 * <li>{@code com.komodo.devicevault.PREFERENCES}: the shared-preferences file
 * that holds the sealed records.</li>
 * <li>{@code com.komodo.devicevault.KEY_PREFIX}: the prefix of every Keystore
 * alias the vault creates. Records name their aliases, and the vault opens
 * only aliases with this prefix.</li>
 * </ul>
 * Changing either hides every record stored under the old one. */
final class DeviceVaultSettings {
    static final String DEFAULT_PREFERENCES = "device_vault_v1";
    static final String DEFAULT_KEY_PREFIX = "device_vault.v1.";

    final String preferences;
    final String keyPrefix;

    DeviceVaultSettings(Context context) {
        Bundle meta = metaData(context);
        preferences = value(meta, "com.komodo.devicevault.PREFERENCES", DEFAULT_PREFERENCES);
        keyPrefix = value(meta, "com.komodo.devicevault.KEY_PREFIX", DEFAULT_KEY_PREFIX);
    }

    static Bundle metaData(Context context) {
        try {
            return context.getPackageManager().getApplicationInfo(
                    context.getPackageName(), PackageManager.GET_META_DATA).metaData;
        } catch (PackageManager.NameNotFoundException error) {
            return null;
        }
    }

    private static String value(Bundle meta, String name, String fallback) {
        String value = meta == null ? null : meta.getString(name);
        return value == null || value.isEmpty() ? fallback : value;
    }
}
