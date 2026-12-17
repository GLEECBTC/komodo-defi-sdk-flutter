package com.komodo.devicevault;

import android.content.Intent;
import androidx.annotation.NonNull;
import androidx.fragment.app.FragmentActivity;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.embedding.engine.plugins.activity.ActivityAware;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.PluginRegistry.ActivityResultListener;

/** Keeps the vault tied to the currently attached Activity. The owner's
 * check needs a FragmentActivity (FlutterFragmentActivity); without one the
 * vault answers every call as unavailable. */
public final class DeviceVaultPlugin implements FlutterPlugin, ActivityAware, ActivityResultListener {
    private MethodChannel channel;
    private DeviceVaultSettings settings;
    private InstallScope install;
    private ActivityPluginBinding activityBinding;
    private DeviceVault vault;

    @Override
    public void onAttachedToEngine(@NonNull FlutterPluginBinding binding) {
        channel = new MethodChannel(binding.getBinaryMessenger(), "komodo_device_vault");
        settings = new DeviceVaultSettings(binding.getApplicationContext());
        install = new InstallScope(binding.getApplicationContext());
        answerUnavailable();
    }

    @Override
    public void onAttachedToActivity(@NonNull ActivityPluginBinding binding) {
        activityBinding = binding;
        binding.addActivityResultListener(this);
        if (binding.getActivity() instanceof FragmentActivity) {
            try {
                vault = new DeviceVault((FragmentActivity) binding.getActivity(), channel, settings, install);
                return;
            } catch (Exception ignored) {
                // Platform exception payloads can contain credential data.
            }
        }
        answerUnavailable();
    }

    private void answerUnavailable() {
        channel.setMethodCallHandler((call, result) -> {
            if (call.method.equals("installScope")) result.success(install.descriptionForHost());
            else result.error("unavailable", "Credential storage unavailable", null);
        });
    }

    @Override
    public boolean onActivityResult(int requestCode, int resultCode, Intent data) {
        return vault != null && vault.onActivityResult(requestCode, resultCode);
    }

    @Override
    public void onDetachedFromActivity() {
        if (activityBinding == null) return;
        activityBinding.removeActivityResultListener(this);
        activityBinding = null;
        if (vault != null) vault.dispose();
        vault = null;
        answerUnavailable();
    }

    @Override
    public void onDetachedFromActivityForConfigChanges() {
        onDetachedFromActivity();
    }

    @Override
    public void onReattachedToActivityForConfigChanges(@NonNull ActivityPluginBinding binding) {
        onAttachedToActivity(binding);
    }

    @Override
    public void onDetachedFromEngine(@NonNull FlutterPluginBinding binding) {
        onDetachedFromActivity();
        channel.setMethodCallHandler(null);
        channel = null;
    }
}
